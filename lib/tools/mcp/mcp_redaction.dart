/// Secret-free MCP text handling (SPEC 7.10, 13).
///
/// MCP servers are untrusted data sources. A server may reflect a credential
/// (its own or another configured server's) in an error message, a tool result,
/// a resource or a structured value. [McpSecretRedactor] removes every
/// configured secret from server-originated text before it reaches diagnostics
/// or the model (R4C-02). Redaction is a lossy, defense-in-depth measure: the
/// transport also never puts request headers into an exception, and JSON-RPC
/// protocol errors are reported generically with their numeric code only.
library;

/// Replaces occurrences of configured secrets with a bounded placeholder.
final class McpSecretRedactor {
  /// Creates a redactor over [secrets].
  ///
  /// Both the configured spelling and the trimmed form are registered: the
  /// transport sends `value.trim()` as the bearer token, so a whitespace-wrapped
  /// credential must be recognized in the exact form that was transmitted
  /// (N4C-01). Empty and whitespace-only values are ignored (redacting an empty
  /// string would be meaningless and would corrupt every text). Longer secrets
  /// are replaced first so a secret that contains another one is fully removed.
  McpSecretRedactor([Iterable<String> secrets = const <String>[]]) {
    final values = <String>{};
    for (final secret in secrets) {
      final trimmed = secret.trim();
      if (trimmed.isEmpty) continue;
      values.add(secret);
      values.add(trimmed);
    }
    final ordered = values.toList()
      ..sort((a, b) => b.length.compareTo(a.length));
    _secrets = List<String>.unmodifiable(ordered);
  }

  /// Text substituted for a secret at least as long as this marker.
  static const String placeholder = '[redacted]';

  late final List<String> _secrets;

  /// Whether no secret is configured.
  bool get isEmpty => _secrets.isEmpty;

  /// Removes every configured secret from [text].
  ///
  /// Redaction never expands the input: a secret shorter than [placeholder] is
  /// masked with an equal-length mask instead of the longer marker, so a
  /// one-character secret cannot amplify a large result (N4C-06).
  String redact(String text) {
    if (_secrets.isEmpty || text.isEmpty) return text;
    var result = text;
    for (final secret in _secrets) {
      result = result.replaceAll(secret, _maskFor(secret));
    }
    return result;
  }

  String _maskFor(String secret) => secret.length >= placeholder.length
      ? placeholder
      : '*'.padRight(secret.length, '*');

  /// Recursively copies [value] with every string redacted.
  ///
  /// Maps and lists are preserved; other JSON-compatible values are returned
  /// unchanged. Used for model-visible tool results.
  Object? redactJson(Object? value) {
    if (_secrets.isEmpty) return value;
    if (value is String) return redact(value);
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          if (entry.key is String)
            redact(entry.key as String): redactJson(entry.value),
      };
    }
    if (value is List) {
      return <Object?>[for (final item in value) redactJson(item)];
    }
    return value;
  }
}
