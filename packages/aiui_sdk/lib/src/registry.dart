/// The plugin registry: hooks, service overrides, UI slots, node and tool
/// registrations, the freeze gate and the plugin lifecycle (SPEC 11.4–11.9).
library;

import 'dart:async';
import 'dart:developer' as developer;

import 'contracts.dart';
import 'hooks.dart';
import 'plugin.dart';

/// Service lifetime (SPEC 11.7).
enum ServiceScope {
  /// One instance per application.
  app,

  /// One instance per session, destroyed with it.
  session,
}

/// A service that releases resources when its scope ends.
abstract interface class AiuiDisposable {
  /// Releases the service.
  void dispose();
}

/// Lazy service access (SPEC 11.6).
abstract interface class AiuiServices {
  /// Returns the service of type [T].
  ///
  /// The instance is created lazily on first access and cached in its scope.
  /// [session] is required for a session-scoped service and ignored for an
  /// application-scoped one (SPEC 11.7).
  ///
  /// Services are for the start/runtime lifecycle: access before
  /// [AiuiRegistryImpl.freeze] throws [StateError], because the override chain
  /// is incomplete until every plugin has registered (P3-03).
  T get<T>({AiuiSessionScope? session});
}

/// Identity and instance cache of one session-scoped service scope.
///
/// The router creates one per session and calls [dispose] when the session
/// ends; every session-scoped service created through the registry is then
/// disposed and forgotten.
final class AiuiSessionScope {
  /// Creates a scope for session [sid].
  AiuiSessionScope(this.sid) {
    if (sid.isEmpty) {
      throw ArgumentError.value(sid, 'sid', 'session id must not be empty');
    }
  }

  /// Session id.
  final String sid;

  final Map<Type, Object?> _instances = <Type, Object?>{};
  bool _disposed = false;

  /// Whether [dispose] has run.
  bool get isDisposed => _disposed;

  /// Disposes every service implementing [AiuiDisposable] and clears the
  /// cache. Calling it twice is a no-op.
  ///
  /// Every disposer is attempted even when one throws; collected failures are
  /// rethrown as [AiuiLifecycleException] after the cache is cleared.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final instances = List<Object?>.of(_instances.values);
    _instances.clear();
    final errors = <Object>[];
    for (final instance in instances) {
      if (instance is! AiuiDisposable) continue;
      try {
        instance.dispose();
      } catch (error) {
        errors.add(error);
      }
    }
    if (errors.isNotEmpty) {
      throw AiuiLifecycleException(
        'failed to dispose session-scope services for "$sid"',
        disposalErrors: errors,
      );
    }
  }
}

/// Kind of a registry failure reported by a hook (SPEC 11.5).
enum RegistryErrorKind {
  /// The hook threw.
  hookException,

  /// The hook exceeded its point timeout.
  hookTimeout,
}

/// Where a reported failure originated.
enum RegistryErrorOrigin {
  /// A registered plugin hook.
  plugin,

  /// The core standard function at the end of the hook chain.
  standard,
}

/// Plugin id used when a failure is attributed to the core standard function.
const String corePluginId = '<core>';

/// A non-fatal hook failure.
///
/// The chain continues after reporting; [pluginId] and [point] identify the
/// skipped hook (SPEC 11.5, PLG-07). [origin] is [RegistryErrorOrigin.plugin]
/// for a genuine plugin failure and [RegistryErrorOrigin.standard] when the
/// core standard function timed out; a pass-through plugin is never blamed
/// for a downstream failure.
///
/// [sid], [epoch] and [seq] are optional non-sensitive invocation metadata for
/// session, tool, context and event hooks (P3-11). Hook inputs are never
/// copied into a report. Global hooks such as `ui.theme` have no session and
/// leave the metadata null; their failures are published through the same
/// [RegistryErrorReporter] (the router `session.error` wiring arrives with
/// step 4).
final class RegistryError {
  /// Creates a failure record.
  const RegistryError({
    required this.kind,
    required this.pluginId,
    required this.point,
    required this.error,
    this.stackTrace,
    this.origin = RegistryErrorOrigin.plugin,
    this.sid,
    this.epoch,
    this.seq,
  });

  /// Failure kind.
  final RegistryErrorKind kind;

  /// Plugin whose hook failed, or [corePluginId] for a standard failure.
  final String pluginId;

  /// Name of the hook point.
  final String point;

  /// Original exception.
  final Object error;

  /// Original stack trace, when available.
  final StackTrace? stackTrace;

  /// Whether the failure belongs to a plugin or to the core standard.
  final RegistryErrorOrigin origin;

  /// Session id the hook ran for, when applicable.
  final String? sid;

  /// Session epoch the hook ran for, when applicable.
  final int? epoch;

  /// Packet sequence number the hook ran for, when applicable.
  final int? seq;

  @override
  String toString() {
    final metadata = <String>[
      if (sid != null) 'sid=$sid',
      if (epoch != null) 'epoch=$epoch',
      if (seq != null) 'seq=$seq',
    ];
    final suffix = metadata.isEmpty ? '' : ' (${metadata.join(', ')})';
    return '${kind.name} in ${origin == RegistryErrorOrigin.standard ? "standard" : "plugin"} '
        '"$pluginId" at "$point"$suffix: $error';
  }
}

/// Receives non-fatal registry failures.
typedef RegistryErrorReporter = void Function(RegistryError error);

/// Aggregated failure of a lifecycle operation.
///
/// [cause] is the original failure (for a failed start) and [disposalErrors]
/// lists failures of cleanup steps that ran afterwards. Cleanup always
/// attempts every step before this exception is thrown.
final class AiuiLifecycleException implements Exception {
  /// Creates a lifecycle failure.
  AiuiLifecycleException(
    this.message, {
    this.cause,
    this.stackTrace,
    List<Object> disposalErrors = const <Object>[],
  }) : disposalErrors = List<Object>.unmodifiable(disposalErrors);

  /// Human-readable summary.
  final String message;

  /// Original failure, when the operation itself failed.
  final Object? cause;

  /// Stack trace of [cause].
  final StackTrace? stackTrace;

  /// Failures collected while cleaning up.
  final List<Object> disposalErrors;

  @override
  String toString() {
    final details = <String>[
      if (cause != null) 'cause: $cause',
      if (disposalErrors.isNotEmpty)
        'cleanup errors: ${disposalErrors.join('; ')}',
    ];
    return details.isEmpty ? message : '$message (${details.join('; ')})';
  }
}

void _defaultErrorReporter(RegistryError error) {
  developer.log('$error', name: 'aiui.plugin');
}

/// The plugin-facing registry API (SPEC 11.9).
///
/// Registration is only possible before [AiuiRegistryImpl.freeze]; afterwards
/// every registration method throws [StateError] (SPEC 11.3, PLG-02).
abstract interface class AiuiRegistry {
  /// Adds a hook at [point] (SPEC 11.5).
  ///
  /// Higher [priority] is outer and runs earlier; the core standard function
  /// runs last.
  void hook<I, O>(HookPoint<I, O> point, HookFn<I, O> fn, {int priority = 0});

  /// Replaces the service of type [T] (SPEC 11.6).
  ///
  /// [factory] receives the implementation with the next lower priority; the
  /// chain ends in the core standard object.
  void overrideService<T>(T Function(T base) factory, {int priority = 0});

  /// Replaces the content of the UI slot [slot] (SPEC 11.6, 11.8).
  void overrideWidget(String slot, SlotBuilder builder, {int priority = 0});

  /// Registers a node factory under [type] (SPEC 11.9).
  void registerNode(String type, NodeFactoryFn factory, {int priority = 0});

  /// Registers a tool (SPEC 7.2, 11.9).
  void registerTool(ToolSpec spec, ToolHandler handler, {int priority = 0});

  /// Registers a settings branch (SPEC 11.9).
  void registerSettings(SettingsBranch branch);

  /// Registers a screen builder (SPEC 11.9).
  void registerScreen(String route, ScreenBuilder builder);

  /// Adds a main-menu item (SPEC 11.9).
  void addMenuItem(MenuItem item, {int priority = 0});

  /// Registers a selectable theme preset (SPEC 16.3, 11.9).
  void registerTheme(ThemePreset preset, {int priority = 0});

  /// Registers a namespaced ARB bundle (SPEC 16.5, 11.9).
  void registerLocalization(ArbBundle bundle);

  /// Registers a handler of `plugin.event` events (SPEC 11.9).
  void registerEventHandler(String pluginId, EventHandlerFn fn);

  /// Registers a provider factory under [kind] (SPEC 11.9).
  void registerProvider(
    String kind,
    ProviderFactoryFn factory, {
    int priority = 0,
  });

  /// Registers a codex (SPEC 11.9).
  void registerCodex(CodexSpec codex);

  /// Lazy service access (SPEC 11.6).
  AiuiServices get services;
}

/// Registry capable of receiving build-time plugin instances.
///
/// The generated `plugins.g.dart` obtains plugin factories in the fixed order
/// and hands them to the artificial registry through [aiuiRegisterPlugin].
abstract interface class AiuiPluginCatalog implements AiuiRegistry {
  /// Adds [plugin] to the build-time plugin list; call before registration.
  void addPlugin(AiuiPlugin plugin);
}

/// Public enumeration of resolved tool registrations (SPEC 7.2, 12.4).
///
/// The runtime view used by the ContextBuilder. It exposes the winning
/// registration per name after replacement; disabled tools are NOT filtered
/// here — the core `ToolRegistry` service applies `ToolSpec.enabled` and the
/// injected `tools.<name>.enabled` state (step 4).
abstract interface class AiuiToolCatalog {
  /// Winning tool registrations after replacement, in effective order.
  ///
  /// Deduplicated by [ToolSpec.name]: the first entry for a name is the
  /// winner (highest priority; plugin order; registration order) and later
  /// entries of the same name form its replacement chain but are not
  /// returned. Core defaults sort after plugins, so a plugin tool replaces a
  /// core default of the same name (SPEC 11.4).
  List<ToolRegistration> get resolvedTools;
}

/// A resolved tool entry.
final class ToolRegistration {
  /// Creates a tool registration.
  const ToolRegistration(this.spec, this.handler);

  /// Tool declaration.
  final ToolSpec spec;

  /// Tool executor.
  final ToolHandler handler;
}

/// The default in-memory registry (SPEC 11.9).
///
/// The core and the tests use this class directly; plugins only see
/// [AiuiRegistry]. The class additionally owns lifecycle operations: the
/// freeze gate, standard (core) services and the slots accessor.
final class AiuiRegistryImpl
    implements AiuiPluginCatalog, AiuiServices, AiuiToolCatalog {
  /// Creates an empty registry.
  ///
  /// [errorReporter] receives non-fatal hook failures. When omitted, failures
  /// are logged through `dart:developer` with the plugin id.
  AiuiRegistryImpl({RegistryErrorReporter? errorReporter, bool? logChains})
    : _errorReporter = errorReporter ?? _defaultErrorReporter,
      _logChains = logChains ?? !const bool.fromEnvironment('dart.vm.product');

  final RegistryErrorReporter _errorReporter;
  final bool _logChains;

  final List<AiuiPlugin> _plugins = <AiuiPlugin>[];
  final Map<String, List<Object>> _hooks = <String, List<Object>>{};
  final Map<Type, _ServiceDefinition> _serviceDefinitions =
      <Type, _ServiceDefinition>{};
  final Map<Type, List<_ServiceOverride>> _serviceOverrides =
      <Type, List<_ServiceOverride>>{};
  final Map<String, List<_SlotRecord>> _slots = <String, List<_SlotRecord>>{};
  final Map<String, SlotBuilder> _defaultSlots = <String, SlotBuilder>{};
  final List<_NodeRecord> _nodes = <_NodeRecord>[];
  final List<_ToolRecord> _tools = <_ToolRecord>[];
  final List<_SettingsRecord> _settings = <_SettingsRecord>[];
  final List<_ScreenRecord> _screens = <_ScreenRecord>[];
  final List<_MenuRecord> _menus = <_MenuRecord>[];
  final List<_ThemeRecord> _themes = <_ThemeRecord>[];
  final List<_LocalizationRecord> _localizations = <_LocalizationRecord>[];
  final Map<String, List<EventHandlerFn>> _eventHandlers =
      <String, List<EventHandlerFn>>{};
  final Map<String, List<_ProviderRecord>> _providers =
      <String, List<_ProviderRecord>>{};
  final List<_CodexRecord> _codices = <_CodexRecord>[];
  final Map<Type, Object?> _appServices = <Type, Object?>{};
  final Set<String> _runtimeDisabledPlugins = <String>{};

  int _registrationOrder = 0;
  String _currentPluginId = '<direct>';
  int _currentPluginOrder = _corePluginOrder;
  bool _pluginsSealed = false;
  bool _frozen = false;
  bool _disposed = false;

  /// Plugin order that sorts direct (core) registrations after every plugin.
  ///
  /// SPEC 11.4: the core's own implementation is always innermost. Direct
  /// registrations are core registrations; plugin orders are dense indices, so
  /// this sentinel is larger than any real plugin order.
  static const int _corePluginOrder = 1 << 30;

  /// Whether [freeze] has run (SPEC 11.3, PLG-02).
  bool get isFrozen => _frozen;

  /// Build-time plugin instances in registration order.
  List<AiuiPlugin> get plugins => List<AiuiPlugin>.unmodifiable(_plugins);

  /// Slots accessor used by the core (SPEC 11.6).
  AiuiSlots get slots => AiuiSlots._(this);

  @override
  AiuiServices get services => this;

  /// Registers the application-scope standard (core) implementation of [T].
  ///
  /// This is core infrastructure, not a plugin extension point: the override
  /// chain built by [overrideService] always ends in this object. Call it
  /// before [freeze].
  void registerStandardService<T>(
    T Function() factory, {
    ServiceScope scope = ServiceScope.app,
  }) {
    _ensureMutable('register the standard $T service');
    if (_serviceDefinitions.containsKey(T)) {
      throw StateError('the standard $T service is already registered');
    }
    _serviceDefinitions[T] = _ServiceDefinition(
      factory: (_) => factory(),
      scope: scope,
    );
  }

  /// Registers a session-scoped standard service that receives its scope.
  ///
  /// The factory is called once per session when the service is first resolved
  /// through [AiuiServices.get] with that [AiuiSessionScope] (SPEC 11.7). The
  /// scope gives the service its session id and lets it observe disposal.
  /// Plugin overrides registered with [overrideService] still wrap the
  /// standard object and win (PLG-06).
  void registerStandardSessionService<T>(
    T Function(AiuiSessionScope session) factory,
  ) {
    _ensureMutable('register the standard session-scoped $T service');
    if (_serviceDefinitions.containsKey(T)) {
      throw StateError('the standard $T service is already registered');
    }
    _serviceDefinitions[T] = _ServiceDefinition(
      factory: (session) {
        if (session == null) {
          throw StateError(
            'the $T service is session-scoped; a session scope is required',
          );
        }
        return factory(session);
      },
      scope: ServiceScope.session,
    );
  }

  /// Registers the core default builder of a UI slot.
  ///
  /// Plugins replace it through [overrideWidget]; the default builder is the
  /// innermost link of the chain.
  void registerStandardSlot(String name, SlotBuilder builder) {
    _ensureMutable('register the standard "$name" slot');
    if (_defaultSlots.containsKey(name)) {
      throw StateError('the standard "$name" slot is already registered');
    }
    _defaultSlots[name] = builder;
  }

  @override
  void addPlugin(AiuiPlugin plugin) {
    _ensureMutable('add a plugin');
    if (_pluginsSealed) {
      throw StateError(
        'plugins are sealed: addPlugin is only valid before registration',
      );
    }
    if (plugin.id.isEmpty) {
      throw ArgumentError.value(plugin.id, 'id', 'plugin id must not be empty');
    }
    if (_plugins.any((existing) => existing.id == plugin.id)) {
      throw StateError('duplicate plugin id "${plugin.id}"');
    }
    _plugins.add(plugin);
  }

  /// Freezes the registry: later registration throws [StateError] (PLG-02).
  ///
  /// In a debug build the resulting hook, service and slot chains are written
  /// to the log at startup (SPEC 11.4).
  void freeze() {
    if (_frozen) return;
    _frozen = true;
    if (_logChains) _logChainContents();
  }

  /// Marks [pluginId] runtime-disabled before [freeze] (SPEC 11.2, §10.4).
  ///
  /// The host calls this after opening the main configuration, so the plugin's
  /// `plugins.<id>.enabled` flag can be honoured at startup. A disabled
  /// plugin's settings contribution stays collected (its `enabled` flag lives
  /// in the configuration and must remain editable), but its runtime surface is
  /// inert: hooks, service overrides, slots, nodes, tools, screens, menu items,
  /// themes, localization bundles, event handlers, providers and codices are
  /// not resolved, and [AiuiPluginHost.startAll] does not start it.
  void disablePlugin(String pluginId) {
    _ensureMutable('disable plugin "$pluginId"');
    _runtimeDisabledPlugins.add(pluginId);
  }

  /// Whether [pluginId] is active at runtime (not disabled by configuration).
  bool isPluginRuntimeEnabled(String pluginId) =>
      !_runtimeDisabledPlugins.contains(pluginId);

  /// Plugin ids disabled by configuration before freeze.
  Set<String> get runtimeDisabledPlugins =>
      Set<String>.unmodifiable(_runtimeDisabledPlugins);

  @override
  void hook<I, O>(HookPoint<I, O> point, HookFn<I, O> fn, {int priority = 0}) {
    _ensureMutable('register a hook at "${point.name}"');
    final records = _hooks.putIfAbsent(point.name, () => <Object>[]);
    final record = _HookRecord<I, O>(
      point: point,
      fn: fn,
      priority: priority,
      pluginId: _currentPluginId,
      pluginOrder: _currentPluginOrder,
      registrationOrder: _nextRegistrationOrder(),
    );
    records.add(record);
    records.sort((a, b) => _compareOrder(a as _Ordered, b as _Ordered));
  }

  @override
  void overrideService<T>(T Function(T base) factory, {int priority = 0}) {
    _ensureMutable('override the $T service');
    final record = _ServiceOverride(
      factory: (Object? base) => factory(base as T),
      priority: priority,
      pluginId: _currentPluginId,
      pluginOrder: _currentPluginOrder,
      registrationOrder: _nextRegistrationOrder(),
    );
    (_serviceOverrides[T] ??= <_ServiceOverride>[]).add(record);
    _serviceOverrides[T]!.sort(_compareOrder);
  }

  @override
  void overrideWidget(String slot, SlotBuilder builder, {int priority = 0}) {
    _ensureMutable('override the "$slot" slot');
    final record = _SlotRecord(
      slot: slot,
      builder: builder,
      priority: priority,
      pluginId: _currentPluginId,
      pluginOrder: _currentPluginOrder,
      registrationOrder: _nextRegistrationOrder(),
    );
    (_slots[slot] ??= <_SlotRecord>[]).add(record);
    _slots[slot]!.sort(_compareOrder);
  }

  @override
  void registerNode(String type, NodeFactoryFn factory, {int priority = 0}) {
    _ensureMutable('register node type "$type"');
    _nodes.add(
      _NodeRecord(
        kind: type,
        factory: factory,
        priority: priority,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
        registrationOrder: _nextRegistrationOrder(),
      ),
    );
    _nodes.sort(_compareOrder);
  }

  @override
  void registerTool(ToolSpec spec, ToolHandler handler, {int priority = 0}) {
    _ensureMutable('register tool "${spec.name}"');
    _tools.add(
      _ToolRecord(
        spec: spec,
        handler: handler,
        priority: priority,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
        registrationOrder: _nextRegistrationOrder(),
      ),
    );
    _tools.sort(_compareOrder);
  }

  @override
  void registerSettings(SettingsBranch branch) {
    _ensureMutable('register settings branch "${branch.path}"');
    _settings.add(
      _SettingsRecord(
        branch: branch,
        priority: 0,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
        registrationOrder: _nextRegistrationOrder(),
      ),
    );
    _settings.sort(_compareOrder);
  }

  @override
  void registerScreen(String route, ScreenBuilder builder) {
    _ensureMutable('register screen "$route"');
    _screens.add(
      _ScreenRecord(
        route: route,
        builder: builder,
        priority: 0,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
        registrationOrder: _nextRegistrationOrder(),
      ),
    );
    _screens.sort(_compareOrder);
  }

  @override
  void addMenuItem(MenuItem item, {int priority = 0}) {
    _ensureMutable('add menu item "${item.id}"');
    _menus.add(
      _MenuRecord(
        item: item,
        priority: priority,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
        registrationOrder: _nextRegistrationOrder(),
      ),
    );
    _menus.sort(_compareOrder);
  }

  @override
  void registerTheme(ThemePreset preset, {int priority = 0}) {
    _ensureMutable('register theme preset "${preset.id}"');
    _themes.add(
      _ThemeRecord(
        preset: preset,
        priority: priority,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
        registrationOrder: _nextRegistrationOrder(),
      ),
    );
    _themes.sort(_compareOrder);
  }

  @override
  void registerLocalization(ArbBundle bundle) {
    _ensureMutable('register the "${bundle.locale}" localization bundle');
    _localizations.add(
      _LocalizationRecord(
        bundle: bundle,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
      ),
    );
  }

  @override
  void registerEventHandler(String pluginId, EventHandlerFn fn) {
    _ensureMutable('register a "$pluginId" event handler');
    (_eventHandlers[pluginId] ??= <EventHandlerFn>[]).add(fn);
  }

  @override
  void registerProvider(
    String kind,
    ProviderFactoryFn factory, {
    int priority = 0,
  }) {
    _ensureMutable('register provider "$kind"');
    final record = _ProviderRecord(
      kind: kind,
      factory: factory,
      priority: priority,
      pluginId: _currentPluginId,
      pluginOrder: _currentPluginOrder,
      registrationOrder: _nextRegistrationOrder(),
    );
    (_providers[kind] ??= <_ProviderRecord>[]).add(record);
    _providers[kind]!.sort(_compareOrder);
  }

  @override
  void registerCodex(CodexSpec codex) {
    _ensureMutable('register codex "${codex.id}"');
    _codices.add(
      _CodexRecord(
        codex: codex,
        pluginId: _currentPluginId,
        pluginOrder: _currentPluginOrder,
      ),
    );
  }

  @override
  T get<T>({AiuiSessionScope? session}) {
    if (_disposed) {
      throw StateError('the registry is disposed; cannot resolve $T');
    }
    if (!_frozen) {
      throw StateError(
        'services are available after freeze(); the $T override chain is '
        'incomplete until every plugin has registered (SPEC 11.3)',
      );
    }
    final definition = _serviceDefinitions[T];
    if (definition == null) {
      throw StateError(
        'no standard $T service is registered; the core must call '
        'registerStandardService before plugins resolve it',
      );
    }
    switch (definition.scope) {
      case ServiceScope.app:
        final existing = _appServices[T];
        if (existing != null) return existing as T;
        final created = _createService<T>(definition, null);
        _appServices[T] = created;
        return created;
      case ServiceScope.session:
        if (session == null) {
          throw StateError(
            'the $T service is session-scoped; a session scope is required',
          );
        }
        if (session.isDisposed) {
          throw StateError(
            'the session scope "${session.sid}" is disposed; cannot resolve '
            '$T',
          );
        }
        final existing = session._instances[T];
        if (existing != null) return existing as T;
        final created = _createService<T>(definition, session);
        session._instances[T] = created;
        return created;
    }
  }

  /// Runs the hook chain of [point] and then the core [standard] function
  /// (SPEC 11.5).
  ///
  /// Hooks run from the highest priority to the lowest one. A hook that does
  /// not call `next` replaces the rest of the chain. A hook exception or
  /// timeout is reported through the registry error reporter, the hook is
  /// skipped and the chain continues.
  ///
  /// Timeout budget (H3-01): [HookPoint.timeout] bounds one hook invocation
  /// *including* an awaited `next`, so a hook cannot extend the budget by
  /// delegating. Only the framework timer is treated as a timeout; a
  /// [TimeoutException] thrown by plugin code is an ordinary plugin exception
  /// and is reported against that hook (N3-02). Failures and timeouts that
  /// originate downstream are tagged internally and are never reported against
  /// the pass-through hook: a lower hook is reported with its own id, and a
  /// slow or throwing standard function is reported (timeout) or rethrown
  /// (exception) as [RegistryErrorOrigin.standard]. If a hook times out after
  /// `next` completed, the lower result is reused without executing it twice.
  ///
  /// [sid], [epoch] and [seq] are optional non-sensitive invocation metadata
  /// copied into a [RegistryError]; the hook input itself is never recorded.
  Future<O> runHook<I, O>(
    HookPoint<I, O> point,
    I input,
    FutureOr<O> Function(I input) standard, {
    String? sid,
    int? epoch,
    int? seq,
  }) async {
    final raw = _hooks[point.name];
    if (raw == null || raw.isEmpty) {
      return await Future<O>.sync(() => standard(input));
    }
    final records = raw
        .cast<_HookRecord<I, O>>()
        .where((record) => isPluginRuntimeEnabled(record.pluginId))
        .toList(growable: false);
    if (records.isEmpty) {
      return await Future<O>.sync(() => standard(input));
    }

    Future<O> runStandard(I current) async {
      try {
        return await Future<O>.sync(() => standard(current));
      } catch (error, stackTrace) {
        throw _HookChainFailure(
          error,
          stackTrace,
          RegistryErrorOrigin.standard,
        );
      }
    }

    Future<O> invoke(int index, I current) async {
      if (index >= records.length) return runStandard(current);
      final record = records[index];
      Future<O>? nextFuture;
      var nextCompleted = false;
      Future<O> next(I nextInput) {
        return nextFuture ??= invoke(index + 1, nextInput).whenComplete(() {
          nextCompleted = true;
        });
      }

      try {
        return await Future<O>.value(record.fn(current, next)).timeout(
          point.timeout,
          onTimeout: () => throw _FrameworkTimeout(point.timeout),
        );
      } on _HookChainFailure {
        // A downstream hook or the standard function failed; the origin was
        // already reported (or intentionally not reported) there.
        rethrow;
      } on _FrameworkTimeout catch (error, stackTrace) {
        final pending = nextFuture;
        if (pending == null) {
          // This hook did not delegate: the timeout belongs to it.
          _reportHookError(
            record,
            point,
            error,
            stackTrace,
            kind: RegistryErrorKind.hookTimeout,
            sid: sid,
            epoch: epoch,
            seq: seq,
          );
          return invoke(index + 1, current);
        }
        if (!nextCompleted && index + 1 >= records.length) {
          // The only pending work is the core standard call.
          _reportStandardTimeout(
            point,
            error,
            stackTrace,
            sid: sid,
            epoch: epoch,
            seq: seq,
          );
          throw _HookChainFailure(
            error,
            stackTrace,
            RegistryErrorOrigin.standard,
          );
        }
        if (!nextCompleted) {
          // A lower hook is still running and owns the attribution.
          return await pending;
        }
        // `next` completed but this hook then exceeded its budget.
        _reportHookError(
          record,
          point,
          error,
          stackTrace,
          kind: RegistryErrorKind.hookTimeout,
          sid: sid,
          epoch: epoch,
          seq: seq,
        );
        return await pending;
      } catch (error, stackTrace) {
        // A plugin exception — including a TimeoutException thrown by plugin
        // code — is reported against this hook, never as a framework timeout
        // (N3-02).
        _reportHookError(
          record,
          point,
          error,
          stackTrace,
          kind: RegistryErrorKind.hookException,
          sid: sid,
          epoch: epoch,
          seq: seq,
        );
        final pending = nextFuture;
        if (pending != null) return await pending;
        return invoke(index + 1, current);
      }
    }

    try {
      return await invoke(0, input);
    } on _HookChainFailure catch (failure) {
      Error.throwWithStackTrace(failure.error, failure.stackTrace);
    }
  }

  /// Builds the content of [slot] through its override chain (SPEC 11.6).
  Object? buildSlot(String name, SlotBuildContext context) {
    final standard = _defaultSlots[name];
    var content = standard == null ? null : standard(context, null);
    final records = _slots[name];
    if (records == null) return content;
    for (final record in records.reversed) {
      if (!isPluginRuntimeEnabled(record.pluginId)) continue;
      content = record.builder(context, content);
    }
    return content;
  }

  /// Resolves the winning node factory for [type], or `null`.
  NodeFactoryFn? nodeFactory(String type) {
    for (final record in _nodes) {
      if (record.kind == type && isPluginRuntimeEnabled(record.pluginId)) {
        return record.factory;
      }
    }
    return null;
  }

  /// Resolves the winning tool registration for [name], or `null`.
  ToolRegistration? tool(String name) {
    for (final record in _tools) {
      if (record.spec.name == name && isPluginRuntimeEnabled(record.pluginId)) {
        return ToolRegistration(record.spec, record.handler);
      }
    }
    return null;
  }

  /// Winning tool registrations after replacement, deduplicated by name.
  ///
  /// This is the public discovery view for the ContextBuilder (SPEC 12.4,
  /// DEMO-05): core defaults and plugin tools appear here with the winner
  /// first. Runtime-disabled plugins are filtered out, so their tools never
  /// reach the model (F-2). [ToolSpec.enabled] is preserved but not applied;
  /// the core `ToolRegistry` service applies enable filtering (SPEC 7.7,
  /// TOOL-01).
  @override
  List<ToolRegistration> get resolvedTools {
    final seen = <String>{};
    final result = <ToolRegistration>[];
    for (final record in _tools) {
      if (!isPluginRuntimeEnabled(record.pluginId)) continue;
      if (!seen.add(record.spec.name)) continue;
      result.add(ToolRegistration(record.spec, record.handler));
    }
    return List<ToolRegistration>.unmodifiable(result);
  }

  /// Settings branches in registration order.
  List<SettingsBranch> get settingsBranches =>
      List<SettingsBranch>.unmodifiable(
        _settings.map((record) => record.branch),
      );

  /// Settings branches with their owning plugin id, in registration order.
  ///
  /// The main configuration branch is registered by the host after the
  /// settings runtime opens, so it is not present while plugins are being
  /// collected before that open.
  List<RegisteredSettingsBranch> get settingsBranchRegistrations =>
      List<RegisteredSettingsBranch>.unmodifiable(
        _settings.map(
          (record) => RegisteredSettingsBranch(
            pluginId: record.pluginId,
            branch: record.branch,
          ),
        ),
      );

  /// Screens in priority order.
  List<ScreenRegistration> get screens => List<ScreenRegistration>.unmodifiable(
    _screens
        .where((record) => isPluginRuntimeEnabled(record.pluginId))
        .map((record) => ScreenRegistration(record.route, record.builder)),
  );

  /// Menu items in priority order.
  List<MenuItem> get menuItems => List<MenuItem>.unmodifiable(
    _menus
        .where((record) => isPluginRuntimeEnabled(record.pluginId))
        .map((record) => record.item),
  );

  /// Theme presets in priority order.
  List<ThemePreset> get themePresets => List<ThemePreset>.unmodifiable(
    _themes
        .where((record) => isPluginRuntimeEnabled(record.pluginId))
        .map((record) => record.preset),
  );

  /// Localization bundles in registration order.
  List<ArbBundle> get localizationBundles => List<ArbBundle>.unmodifiable(
    _localizations
        .where((record) => isPluginRuntimeEnabled(record.pluginId))
        .map((record) => record.bundle),
  );

  /// Event handlers by plugin id.
  Map<String, List<EventHandlerFn>> get eventHandlers =>
      Map<String, List<EventHandlerFn>>.unmodifiable({
        for (final entry in _eventHandlers.entries)
          if (isPluginRuntimeEnabled(entry.key))
            entry.key: List<EventHandlerFn>.unmodifiable(entry.value),
      });

  /// Provider factories by kind (winner per kind).
  Map<String, ProviderFactoryFn> get providers {
    final result = <String, ProviderFactoryFn>{};
    for (final entry in _providers.entries) {
      for (final record in entry.value) {
        if (!isPluginRuntimeEnabled(record.pluginId)) continue;
        result[entry.key] = record.factory;
        break;
      }
    }
    return Map<String, ProviderFactoryFn>.unmodifiable(result);
  }

  /// Registered codices in registration order.
  List<CodexSpec> get codices => List<CodexSpec>.unmodifiable(
    _codices
        .where((record) => isPluginRuntimeEnabled(record.pluginId))
        .map((record) => record.codex),
  );

  /// Plugin ids of the hook chain at [pointName], outermost first.
  List<String> hookChain(String pointName) => List<String>.unmodifiable(
    (_hooks[pointName] ?? const <Object>[])
        .cast<_Ordered>()
        .where((record) => isPluginRuntimeEnabled(record.pluginId))
        .map((record) => record.pluginId),
  );

  /// Disposes application-scope services implementing [AiuiDisposable].
  ///
  /// Every disposer is attempted even when one throws; collected failures are
  /// rethrown as [AiuiLifecycleException]. Calling it twice is a no-op.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    final instances = List<Object?>.of(_appServices.values);
    _appServices.clear();
    final errors = <Object>[];
    for (final instance in instances) {
      if (instance is! AiuiDisposable) continue;
      try {
        instance.dispose();
      } catch (error) {
        errors.add(error);
      }
    }
    if (errors.isNotEmpty) {
      throw AiuiLifecycleException(
        'failed to dispose application-scope services',
        disposalErrors: errors,
      );
    }
  }

  /// Starts registration of the plugin at [order] (lifecycle runner only).
  void beginPluginRegistration(String pluginId, int order) {
    if (_frozen) {
      throw StateError(
        'registry is frozen; cannot register plugin "$pluginId"',
      );
    }
    _pluginsSealed = true;
    _currentPluginId = pluginId;
    _currentPluginOrder = order;
  }

  /// Ends registration of the current plugin.
  void endPluginRegistration() {
    _currentPluginId = '<direct>';
    _currentPluginOrder = _corePluginOrder;
  }

  void _ensureMutable(String action) {
    if (_disposed) {
      throw StateError('registry is disposed; cannot $action');
    }
    if (_frozen) {
      throw StateError('registry is frozen; cannot $action (PLG-02)');
    }
  }

  int _nextRegistrationOrder() => _registrationOrder++;

  T _createService<T>(
    _ServiceDefinition definition,
    AiuiSessionScope? session,
  ) {
    var current = definition.factory(session) as T;
    final overrides = _serviceOverrides[T];
    if (overrides == null) return current;
    for (final record in overrides.reversed) {
      if (!isPluginRuntimeEnabled(record.pluginId)) continue;
      current = record.factory(current) as T;
    }
    return current;
  }

  void _reportHookError<I, O>(
    _HookRecord<I, O> record,
    HookPoint<I, O> point,
    Object error,
    StackTrace stackTrace, {
    required RegistryErrorKind kind,
    String? sid,
    int? epoch,
    int? seq,
  }) {
    _report(
      RegistryError(
        kind: kind,
        pluginId: record.pluginId,
        point: point.name,
        error: error,
        stackTrace: stackTrace,
        sid: sid,
        epoch: epoch,
        seq: seq,
      ),
    );
  }

  void _reportStandardTimeout<I, O>(
    HookPoint<I, O> point,
    TimeoutException error,
    StackTrace stackTrace, {
    String? sid,
    int? epoch,
    int? seq,
  }) {
    _report(
      RegistryError(
        kind: RegistryErrorKind.hookTimeout,
        pluginId: corePluginId,
        point: point.name,
        error: error,
        stackTrace: stackTrace,
        origin: RegistryErrorOrigin.standard,
        sid: sid,
        epoch: epoch,
        seq: seq,
      ),
    );
  }

  void _report(RegistryError failure) {
    try {
      _errorReporter(failure);
    } catch (_) {
      // A failing reporter must not break the hook chain.
    }
  }

  void _logChainContents() {
    for (final entry in _hooks.entries) {
      final ids = entry.value.cast<_Ordered>().map((record) => record.pluginId);
      developer.log(
        'hook ${entry.key}: ${ids.join(' -> ')}',
        name: 'aiui.registry',
      );
    }
    for (final entry in _serviceOverrides.entries) {
      final ids = entry.value.map((record) => record.pluginId);
      developer.log(
        'service ${entry.key}: ${ids.join(' -> ')}',
        name: 'aiui.registry',
      );
    }
    for (final entry in _slots.entries) {
      final ids = entry.value.map((record) => record.pluginId);
      developer.log(
        'slot ${entry.key}: ${ids.join(' -> ')}',
        name: 'aiui.registry',
      );
    }
  }
}

/// Slots accessor of one registry (SPEC 11.6).
final class AiuiSlots {
  const AiuiSlots._(this._registry);

  final AiuiRegistryImpl _registry;

  /// Builds the content of [name] with [context].
  ///
  /// The highest-priority builder is outermost; [SlotBuilder] `base` is the
  /// content of the lower-priority builder or the core default.
  Object? build(String name, SlotBuildContext context) {
    if (context.slot != name) {
      throw ArgumentError.value(
        context.slot,
        'context.slot',
        'slot context must name "$name"',
      );
    }
    return _registry.buildSlot(name, context);
  }
}

/// One registered screen.
final class ScreenRegistration {
  /// Creates a screen registration.
  const ScreenRegistration(this.route, this.builder);

  /// Route of the screen.
  final String route;

  /// Screen builder.
  final ScreenBuilder builder;
}

/// Runs the plugin lifecycle: register all → freeze → start all → dispose all
/// (SPEC 11.3).
final class AiuiPluginHost {
  /// Creates a host over [registry].
  AiuiPluginHost(this.registry);

  /// The registry the plugins register into.
  final AiuiRegistryImpl registry;

  bool _registered = false;
  bool _frozen = false;
  bool _started = false;
  bool _pluginsDisposed = false;
  bool _disposed = false;
  Future<void>? _disposePluginsFuture;
  Future<void>? _disposeAllFuture;

  /// Plugin ids in the build-time order.
  List<String> get pluginIds =>
      List<String>.unmodifiable(registry.plugins.map((plugin) => plugin.id));

  /// Calls `register` on every plugin in order, synchronously.
  ///
  /// Plugin order is the generated order (topological by `requires`, then by
  /// id, SPEC 11.3), which is also the tie-break order for equal priorities.
  void registerAll() {
    if (_registered) {
      throw StateError('plugins are already registered');
    }
    if (_frozen) {
      throw StateError('the registry is already frozen');
    }
    final plugins = registry.plugins;
    for (var index = 0; index < plugins.length; index++) {
      final plugin = plugins[index];
      registry.beginPluginRegistration(plugin.id, index);
      try {
        plugin.register(registry);
      } finally {
        registry.endPluginRegistration();
      }
    }
    _registered = true;
  }

  /// Freezes the registry after registration (PLG-02).
  void freeze() {
    if (!_registered) {
      throw StateError('registerAll() must run before freeze()');
    }
    if (_frozen) return;
    registry.freeze();
    _frozen = true;
  }

  /// Starts every plugin in order (SPEC 11.3).
  ///
  /// The plugins whose `start` completed are tracked. If a later `start`
  /// throws, those plugins are disposed in reverse order (every disposer is
  /// attempted), application services are disposed, and the start failure is
  /// rethrown; cleanup failures are aggregated in an
  /// [AiuiLifecycleException] (P3-06).
  Future<void> startAll(AiuiContext context) async {
    if (!_frozen) {
      throw StateError('freeze() must run before startAll()');
    }
    if (_disposed || _pluginsDisposed) {
      throw StateError(
        'the plugin host is already disposed; startAll() is '
        'no longer valid',
      );
    }
    if (_started) {
      throw StateError('plugins are already started');
    }
    final started = <AiuiPlugin>[];
    try {
      for (final plugin in registry.plugins) {
        // Runtime-disabled plugins do not start; their settings contribution is
        // still collected so the enable flag stays editable (F-2, SPEC §11.2).
        if (!registry.isPluginRuntimeEnabled(plugin.id)) continue;
        await plugin.start(context);
        started.add(plugin);
      }
    } catch (error, stackTrace) {
      final cleanupErrors = await _disposePlugins(started.reversed.toList());
      _pluginsDisposed = true;
      // Mark the shared disposal future as completed: a later disposePlugins()
      // must not dispose the not-yet-started plugins after this cleanup.
      _disposePluginsFuture = Future<void>.value();
      try {
        registry.dispose();
      } catch (cleanupError) {
        cleanupErrors.add(cleanupError);
      }
      _disposed = true;
      if (cleanupErrors.isEmpty) {
        Error.throwWithStackTrace(error, stackTrace);
      }
      throw AiuiLifecycleException(
        'plugin start failed and cleanup reported errors',
        cause: error,
        stackTrace: stackTrace,
        disposalErrors: cleanupErrors,
      );
    }
    _started = true;
  }

  /// Disposes every plugin in reverse order, leaving application-scope services
  /// running.
  ///
  /// This is the first shutdown phase: plugins may still use injected services
  /// (for example a task store) and enqueue writes. A later bounded flush and
  /// [AiuiRegistryImpl.dispose] run after it. Safe to call more than once and
  /// from concurrent callers: every caller awaits the SAME future, so a second
  /// caller cannot proceed to close application services while the plugin
  /// disposers are still running (N4B-01). Calling it before [startAll] disposes
  /// the registered plugins; they are not started, and no start may follow
  /// afterwards. Failures are aggregated as [AiuiLifecycleException].
  Future<void> disposePlugins() =>
      _disposePluginsFuture ??= _disposePluginsOnce();

  Future<void> _disposePluginsOnce() async {
    _pluginsDisposed = true;
    final errors = await _disposePlugins(registry.plugins.reversed.toList());
    if (errors.isNotEmpty) {
      throw AiuiLifecycleException(
        'failed to dispose plugins',
        disposalErrors: errors,
      );
    }
  }

  /// Disposes every plugin in reverse order; safe to call more than once and
  /// from concurrent callers.
  ///
  /// Every disposer is attempted even when an earlier one throws. Application
  /// services are disposed in a `finally`-equivalent step, and collected
  /// failures are rethrown as [AiuiLifecycleException] after cleanup (P3-06).
  /// Concurrent calls share one future, so [AiuiRegistryImpl.dispose] never
  /// runs underneath a still-running plugin disposer (N4B-01).
  Future<void> disposeAll() => _disposeAllFuture ??= _disposeAllOnce();

  Future<void> _disposeAllOnce() async {
    _disposed = true;
    final errors = <Object>[];
    try {
      await disposePlugins();
    } on AiuiLifecycleException catch (error) {
      errors.addAll(error.disposalErrors);
    } catch (error) {
      errors.add(error);
    }
    try {
      registry.dispose();
    } catch (error) {
      errors.add(error);
    }
    if (errors.isNotEmpty) {
      throw AiuiLifecycleException(
        'failed to dispose plugins or application services',
        disposalErrors: errors,
      );
    }
  }

  Future<List<Object>> _disposePlugins(List<AiuiPlugin> plugins) async {
    final errors = <Object>[];
    for (final plugin in plugins) {
      try {
        await plugin.dispose();
      } catch (error) {
        errors.add(error);
      }
    }
    return errors;
  }
}

/// Adds [plugin] to a build-time registry (used by generated `plugins.g.dart`).
///
/// [registry] must be an [AiuiPluginCatalog]; the generated assembly passes the
/// application registry before the lifecycle starts.
void aiuiRegisterPlugin(AiuiRegistry registry, AiuiPlugin plugin) {
  if (registry is! AiuiPluginCatalog) {
    throw ArgumentError.value(
      registry,
      'registry',
      'the build-time registry must implement AiuiPluginCatalog',
    );
  }
  registry.addPlugin(plugin);
}

/// Verifies that [plugin] reports the id declared by its `plugin.yaml`.
///
/// The generated `plugins.g.dart` wraps every factory call in this check, so a
/// mismatch between the manifest and the instance fails startup with a clear
/// message instead of registering the wrong plugin under a manifest name
/// (P3-09). [source] is the generated import, included in the message.
AiuiPlugin aiuiExpectPluginId(
  AiuiPlugin plugin, {
  required String expectedId,
  String? source,
}) {
  if (plugin.id == expectedId) return plugin;
  final origin = source == null ? '' : ' (from $source)';
  throw StateError(
    'generated plugin id mismatch$origin: plugin.yaml declares '
    '"$expectedId" but the factory returned an instance with id '
    '"${plugin.id}"',
  );
}

/// Internal marker for a failure owned by a downstream hook or the core
/// standard function. It travels through pass-through hooks without being
/// reported as their failure and is unwrapped at the [AiuiRegistryImpl.runHook]
/// boundary (P3-05).
final class _HookChainFailure implements Exception {
  const _HookChainFailure(this.error, this.stackTrace, this.origin);

  final Object error;
  final StackTrace stackTrace;
  final RegistryErrorOrigin origin;
}

/// Framework timeout produced by [AiuiRegistryImpl.runHook]'s `.timeout`.
///
/// It is a [TimeoutException] so callers observe the documented timeout type,
/// but its distinct type keeps a [TimeoutException] thrown by plugin code on
/// the ordinary plugin-exception path (N3-02).
final class _FrameworkTimeout extends TimeoutException {
  _FrameworkTimeout(Duration duration) : super('hook timed out', duration);
}

/// Common ordering fields of a registration (SPEC 11.4).
abstract interface class _Ordered {
  int get priority;
  int get pluginOrder;
  int get registrationOrder;
  String get pluginId;
}

int _compareOrder(_Ordered a, _Ordered b) {
  final aIsCore = a.pluginOrder >= AiuiRegistryImpl._corePluginOrder;
  final bIsCore = b.pluginOrder >= AiuiRegistryImpl._corePluginOrder;
  if (aIsCore != bIsCore) return aIsCore ? 1 : -1;
  final byPriority = b.priority.compareTo(a.priority);
  if (byPriority != 0) return byPriority;
  final byPlugin = a.pluginOrder.compareTo(b.pluginOrder);
  if (byPlugin != 0) return byPlugin;
  return a.registrationOrder.compareTo(b.registrationOrder);
}

final class _HookRecord<I, O> implements _Ordered {
  _HookRecord({
    required this.point,
    required this.fn,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final HookPoint<I, O> point;
  final HookFn<I, O> fn;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _ServiceDefinition {
  _ServiceDefinition({required this.factory, required this.scope});

  final Object? Function(AiuiSessionScope? session) factory;
  final ServiceScope scope;
}

final class _ServiceOverride implements _Ordered {
  _ServiceOverride({
    required this.factory,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final Object? Function(Object? base) factory;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _SlotRecord implements _Ordered {
  _SlotRecord({
    required this.slot,
    required this.builder,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final String slot;
  final SlotBuilder builder;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _NodeRecord implements _Ordered {
  _NodeRecord({
    required this.kind,
    required this.factory,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final String kind;
  final NodeFactoryFn factory;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _ToolRecord implements _Ordered {
  _ToolRecord({
    required this.spec,
    required this.handler,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final ToolSpec spec;
  final ToolHandler handler;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

/// One registered settings branch and the plugin that registered it.
final class RegisteredSettingsBranch {
  /// Creates a registration view.
  const RegisteredSettingsBranch({
    required this.pluginId,
    required this.branch,
  });

  /// Owning plugin id (`<core>` or `<direct>` for host registrations).
  final String pluginId;

  /// The registered branch.
  final SettingsBranch branch;
}

final class _SettingsRecord implements _Ordered {
  _SettingsRecord({
    required this.branch,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final SettingsBranch branch;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _ScreenRecord implements _Ordered {
  _ScreenRecord({
    required this.route,
    required this.builder,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final String route;
  final ScreenBuilder builder;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _MenuRecord implements _Ordered {
  _MenuRecord({
    required this.item,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final MenuItem item;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _ThemeRecord implements _Ordered {
  _ThemeRecord({
    required this.preset,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final ThemePreset preset;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

final class _ProviderRecord implements _Ordered {
  _ProviderRecord({
    required this.kind,
    required this.factory,
    required this.priority,
    required this.pluginId,
    required this.pluginOrder,
    required this.registrationOrder,
  });

  final String kind;
  final ProviderFactoryFn factory;

  @override
  final int priority;

  @override
  final String pluginId;

  @override
  final int pluginOrder;

  @override
  final int registrationOrder;
}

/// One localization bundle and the plugin that registered it.
final class _LocalizationRecord {
  const _LocalizationRecord({
    required this.bundle,
    required this.pluginId,
    required this.pluginOrder,
  });

  final ArbBundle bundle;
  final String pluginId;
  final int pluginOrder;
}

/// One codex and the plugin that registered it.
final class _CodexRecord {
  const _CodexRecord({
    required this.codex,
    required this.pluginId,
    required this.pluginOrder,
  });

  final CodexSpec codex;
  final String pluginId;
  final int pluginOrder;
}
