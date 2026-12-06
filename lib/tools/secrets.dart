/// Injected secret lookup for the built-in tools (SPEC 7.5, 13, 10.4).
///
/// The `AppConfig` stores only `credential_ref` names; the values come from the
/// platform provider. Native builds read the process environment and `.env`;
/// Web builds expose no environment and default to empty (keys live on the
/// same-origin proxy). A missing key becomes a clear tool error at call time
/// and never blocks startup. Key values are never logged, exported or included
/// in tool results.
library;

import 'secrets_env_stub.dart'
    if (dart.library.io) 'secrets_env_io.dart'
    if (dart.library.js_interop) 'secrets_env_web.dart'
    as platform;

/// Well-known secret names.
abstract final class SecretNames {
  /// Brave Search key, shared by `web_search` and `web_fetch` (SPEC 7.5).
  static const String braveApiKey = 'BRAVE_API_KEY';

  /// DashScope key used by the Qwen Audio Live/Realtime adapters (SPEC 9.3).
  ///
  /// It is read at connect time and never written to a URL, log or diagnostic.
  static const String dashscopeApiKey = 'DASHSCOPE_API_KEY';

  /// Stable per-account aiui server API token for the provider proxy.
  ///
  /// The Web Qwen proxy sends it as a WebSocket subprotocol credential; it is
  /// read at connect time and never written to a URL, log or diagnostic.
  static const String serverApiToken = 'AIUI_SERVER_API_TOKEN';

  /// Every supported secret name, in a deterministic order.
  ///
  /// The debug secret injection only accepts these names, so an arbitrary key
  /// in a debug configuration cannot reach a lookup or a diagnostic.
  static const List<String> all = <String>[
    braveApiKey,
    dashscopeApiKey,
    serverApiToken,
  ];
}

/// Looks up secret values by name.
abstract interface class SecretsProvider {
  /// Returns the value of [name], or `null` when it is not configured.
  String? lookup(String name);
}

/// A provider with no secrets configured (the current app default).
final class EmptySecretsProvider implements SecretsProvider {
  /// Creates an empty provider.
  const EmptySecretsProvider();

  @override
  String? lookup(String name) => null;
}

/// An immutable in-memory provider for tests and embedding.
final class MapSecretsProvider implements SecretsProvider {
  /// Creates a provider from [values].
  MapSecretsProvider([Map<String, String> values = const <String, String>{}])
    : _values = Map<String, String>.unmodifiable(values);

  final Map<String, String> _values;

  @override
  String? lookup(String name) => _values[name];
}

/// A provider over an immutable environment-style map.
///
/// The map is not exposed; [toString] intentionally names only the class so a
/// diagnostic cannot dump a secret value.
final class EnvironmentSecretsProvider implements SecretsProvider {
  /// Creates a provider from [values].
  EnvironmentSecretsProvider(Map<String, String> values)
    : _values = Map<String, String>.unmodifiable(values);

  final Map<String, String> _values;

  @override
  String? lookup(String name) => _values[name];

  @override
  String toString() => 'EnvironmentSecretsProvider(${_values.length} names)';
}

/// A provider that overlays runtime values over a base source.
///
/// The debug configuration seeds raw secrets here so they override the process
/// environment and `.env` without being written anywhere else (SPEC_.md
/// debug-secrets amendment). Only non-empty overrides are stored, and
/// [toString] never renders a value.
final class OverlaySecretsProvider implements SecretsProvider {
  /// Creates a provider over [base] with [overrides] by name.
  OverlaySecretsProvider(this.base, Map<String, String> overrides)
    : _overrides = Map<String, String>.unmodifiable(<String, String>{
        for (final entry in overrides.entries)
          if (entry.value.isNotEmpty) entry.key: entry.value,
      });

  /// The underlying source.
  final SecretsProvider base;

  final Map<String, String> _overrides;

  @override
  String? lookup(String name) {
    final override = _overrides[name];
    if (override != null && override.isNotEmpty) return override;
    return base.lookup(name);
  }

  @override
  String toString() => 'OverlaySecretsProvider(${_overrides.length} overrides)';
}

/// Resolves canonical secret names through an `AppConfig` credential reference.
///
/// `AppConfig` stores `credential_ref` names; the rest of the runtime still asks
/// for the canonical names (`BRAVE_API_KEY`, `DASHSCOPE_API_KEY`). This adapter
/// maps the canonical name to the configured reference and falls back to the
/// canonical name when the reference is absent from the source. A reference
/// name is not a secret; the value never leaves [base].
final class CredentialRefSecretsProvider implements SecretsProvider {
  /// Creates a provider over [base] with [references] by canonical name.
  CredentialRefSecretsProvider(this.base, Map<String, String> references)
    : _references = Map<String, String>.unmodifiable(references);

  /// The underlying source.
  final SecretsProvider base;

  final Map<String, String> _references;

  @override
  String? lookup(String name) {
    final reference = _references[name];
    if (reference != null && reference.isNotEmpty) {
      final value = base.lookup(reference);
      if (value != null && value.isNotEmpty) return value;
    }
    return base.lookup(name);
  }

  @override
  String toString() =>
      'CredentialRefSecretsProvider(${_references.length} references)';
}

/// Creates the platform secret source.
///
/// Native: process environment + `.env`. Web: empty (an explicit host provider
/// may be injected instead).
SecretsProvider createPlatformSecretsProvider() =>
    platform.createPlatformSecretsProvider();
