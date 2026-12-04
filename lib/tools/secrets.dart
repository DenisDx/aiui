/// Injected secret lookup for the built-in tools (SPEC 7.5, 13).
///
/// The app does not read `.env` itself yet; the settings layer (SPEC 15 step 8)
/// supplies the real provider. Bootstrap uses [EmptySecretsProvider], so a
/// missing key becomes a clear tool error at call time and never blocks
/// startup. Key values are never logged, exported or included in tool results.
library;

/// Well-known secret names.
abstract final class SecretNames {
  /// Brave Search key, shared by `web_search` and `web_fetch` (SPEC 7.5).
  static const String braveApiKey = 'BRAVE_API_KEY';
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
