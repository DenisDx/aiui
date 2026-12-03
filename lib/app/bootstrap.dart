/// Application bootstrap: assemble build-time plugins and run their lifecycle
/// (SPEC 11.2, 11.3).
library;

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../generated/plugins.g.dart';

/// The assembled application runtime.
///
/// It owns the registry and the plugin host so the shell can dispose them on
/// shutdown. Feature services are added to the registry by later steps.
final class AiuiRuntime {
  /// Creates a runtime from an already started assembly.
  AiuiRuntime({
    required this.registry,
    required this.host,
    required this.context,
  });

  /// The application registry.
  final AiuiRegistryImpl registry;

  /// The plugin lifecycle runner.
  final AiuiPluginHost host;

  /// Read-only context given to plugins at start.
  final AiuiContext context;

  Future<void>? _disposeFuture;

  /// Disposes plugins (reverse order) and application-scope services.
  ///
  /// Idempotent: repeated calls return the same future. Plugin disposal runs
  /// first; application services are disposed even when a plugin disposer
  /// throws (P3-06).
  Future<void> dispose() => _disposeFuture ??= _disposeOnce();

  Future<void> _disposeOnce() async {
    Object? hostError;
    StackTrace? hostStackTrace;
    try {
      await host.disposeAll();
    } catch (error, stackTrace) {
      hostError = error;
      hostStackTrace = stackTrace;
    }
    Object? registryError;
    try {
      registry.dispose();
    } catch (error) {
      registryError = error;
    }
    if (hostError != null) {
      Error.throwWithStackTrace(hostError, hostStackTrace!);
    }
    if (registryError != null) throw registryError;
  }
}

/// Registers the build-time plugins, freezes the registry and starts them.
///
/// The generated [registerGeneratedPlugins] supplies the fixed plugin order
/// (SPEC 11.3). The router is registered as the standard application-scope
/// [Router] service so plugins may replace it during registration; the full
/// graph wiring that creates the production router remains a later step, so
/// callers may inject one now. Resolving `Router` without an injected instance
/// fails with a clear [StateError].
///
/// [ToolRegistry] and [TaskStore] are registered as standard app-scope
/// services. The registry resolves plugin/core tool registrations and applies
/// the injected [toolEnabled] state (`tools.<name>.enabled` from the settings
/// layer arrives at SPEC 15 step 8). The injected [taskStore] defaults to the
/// in-memory implementation until the persistent platform store lands; it is
/// initialized here and may be replaced by a plugin during registration.
///
/// Registry hook failures are published as non-fatal `session.error` events
/// through the resolved [Router] service (F-01); without a reachable router
/// they are logged.
Future<AiuiRuntime> bootstrapAiui({
  String? locale,
  Router? router,
  ToolRegistry? toolRegistry,
  TaskStore? taskStore,
  ToolEnabledState? toolEnabled,
  RouterDiagnosticSink? diagnostics,
}) async {
  AiuiRegistryImpl? registryRef;
  final errorReporter = RegistryErrorSessionReporter(
    router: () {
      final current = registryRef;
      if (current != null && current.isFrozen) {
        try {
          return current.services.get<Router>();
        } on StateError {
          // No Router is wired yet; fall back to the injected instance.
        }
      }
      return router;
    },
    diagnostics: diagnostics,
  );
  final registry = AiuiRegistryImpl(errorReporter: errorReporter.call);
  registryRef = registry;
  final taskStoreInstance = taskStore ?? InMemoryTaskStore();
  await taskStoreInstance.init();
  registry.registerStandardService<ToolRegistry>(
    () =>
        toolRegistry ??
        ToolRegistryImpl(catalog: registry, enabled: toolEnabled),
  );
  registry.registerStandardService<TaskStore>(() => taskStoreInstance);
  registry.registerStandardService<Router>(() {
    final instance = router;
    if (instance == null) {
      throw StateError(
        'no Router is configured; pass router: to bootstrapAiui (core service '
        'wiring is completed in step 4)',
      );
    }
    return instance;
  });
  registerGeneratedPlugins(registry);

  final host = AiuiPluginHost(registry);
  host.registerAll();
  host.freeze();

  final context = AiuiContextImpl(services: registry.services, locale: locale);
  await host.startAll(context);

  return AiuiRuntime(registry: registry, host: host, context: context);
}
