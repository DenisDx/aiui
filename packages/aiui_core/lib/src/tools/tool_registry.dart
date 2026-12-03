/// Tool discovery and enable/disable policy (SPEC 7.2, 7.7).
///
/// [ToolRegistry] is the application-scope replaceable service the router uses
/// to find tools by name. It resolves the unified tool set:
///
/// * SDK catalog registrations (`AiuiToolCatalog.resolvedTools`: plugin tools
///   and core registrations, including built-in tools registered at build
///   time);
/// * tool providers (built-in provider seam for step 4b, MCP seam for step
///   4c), in the order they were supplied.
///
/// The first registration of a name wins; a plugin tool therefore replaces a
/// core default of the same name because the SDK catalog already applies the
/// replacement order (SPEC 11.4). Disabled tools are absent from
/// [ToolRegistry.tools], [ToolRegistry.specs] and [ToolRegistry.find], so they
/// are never offered to the model (TOOL-01).
///
/// The enable decision is injected as a [ToolEnabledState] because the real
/// aiset-backed configuration (`tools.<name>.enabled`, default `true`) lands
/// with the settings step (SPEC 15 step 8). [ToolSpec.enabled] is applied in
/// addition, so a tool declared disabled stays disabled regardless of
/// configuration.
library;

import 'package:aiui_sdk/aiui_sdk.dart';

/// Source of the enable state of a tool (`tools.<name>.enabled`).
///
/// The configuration adapter for SPEC 15 step 8 implements this interface;
/// until then [AlwaysToolEnabled] is the default and every tool is enabled
/// unless its [ToolSpec.enabled] flag is `false`.
abstract interface class ToolEnabledState {
  /// Whether tool [name] is enabled by configuration. Default `true`.
  bool isToolEnabled(String name);
}

/// Enables every tool (the default seam implementation).
final class AlwaysToolEnabled implements ToolEnabledState {
  /// Creates the default state.
  const AlwaysToolEnabled();

  @override
  bool isToolEnabled(String name) => true;
}

/// Immutable map-backed enable state, useful for tests and the later config
/// adapter.
final class MapToolEnabledState implements ToolEnabledState {
  /// Creates a state from [values]; absent names are enabled.
  MapToolEnabledState([Map<String, bool> values = const <String, bool>{}])
    : _values = Map<String, bool>.unmodifiable(values);

  final Map<String, bool> _values;

  @override
  bool isToolEnabled(String name) => _values[name] ?? true;
}

/// Source of additional tool registrations.
///
/// Built-in tool providers (step 4b) and the MCP client (step 4c) implement
/// this seam. Discovery may be asynchronous inside the implementation; the
/// registry reads [tools] synchronously, so a provider must finish its
/// discovery before it is supplied (or expose the current completed set).
abstract interface class ToolProvider {
  /// Tool registrations currently supplied by this provider.
  List<ToolRegistration> get tools;
}

/// Resolved, enabled tool set (SPEC 7.2, 7.7).
abstract interface class ToolRegistry {
  /// Enabled tool registrations, in resolution order.
  List<ToolRegistration> get tools;

  /// Enabled tool declarations, in resolution order.
  List<ToolSpec> get specs;

  /// Returns the enabled registration for [name], or `null` when the tool is
  /// unknown or disabled.
  ToolRegistration? find(String name);

  /// Whether [name] is known to the catalog or a provider, enabled or not.
  bool isKnown(String name);

  /// Whether [name] is known and enabled.
  bool isEnabled(String name);
}

/// Standard [ToolRegistry] implementation (SPEC 7.2, 7.7).
final class ToolRegistryImpl implements ToolRegistry {
  /// Creates a registry over [catalog] and optional [providers].
  ///
  /// The catalog is read on every resolution; it is stable after the plugin
  /// registry freeze. Providers are consulted after the catalog, in order.
  ToolRegistryImpl({
    required this._catalog,
    ToolEnabledState? enabled,
    List<ToolProvider> providers = const <ToolProvider>[],
  }) : _enabled = enabled ?? const AlwaysToolEnabled(),
       _providers = List<ToolProvider>.unmodifiable(providers);

  final AiuiToolCatalog _catalog;
  final ToolEnabledState _enabled;
  final List<ToolProvider> _providers;

  @override
  List<ToolRegistration> get tools => List<ToolRegistration>.unmodifiable(
    _resolveAll().where(_isRegistrationEnabled),
  );

  @override
  List<ToolSpec> get specs =>
      List<ToolSpec>.unmodifiable(tools.map((entry) => entry.spec));

  @override
  ToolRegistration? find(String name) {
    final registration = _findRaw(name);
    if (registration == null) return null;
    return _isRegistrationEnabled(registration) ? registration : null;
  }

  @override
  bool isKnown(String name) => _findRaw(name) != null;

  @override
  bool isEnabled(String name) => find(name) != null;

  ToolRegistration? _findRaw(String name) {
    for (final registration in _resolveAll()) {
      if (registration.spec.name == name) return registration;
    }
    return null;
  }

  Iterable<ToolRegistration> _resolveAll() sync* {
    final seen = <String>{};
    for (final registration in _catalog.resolvedTools) {
      if (seen.add(registration.spec.name)) yield registration;
    }
    for (final provider in _providers) {
      for (final registration in provider.tools) {
        if (seen.add(registration.spec.name)) yield registration;
      }
    }
  }

  bool _isRegistrationEnabled(ToolRegistration registration) =>
      registration.spec.enabled &&
      _enabled.isToolEnabled(registration.spec.name);
}
