/// Minimal `.env` parser used by the native secrets provider.
///
/// The parser is pure and never logs values. It accepts the subset used by the
/// tracked `.env.example`: `KEY=VALUE`, optional `export`, `#` comments,
/// single/double quoted values and `\n`/`\t`/`\"` escapes inside double quotes.
library;

/// Parses [text] into an ordered map.
///
/// Later duplicate keys win. Lines without `=`, empty keys and malformed
/// quoting are ignored rather than guessed at.
Map<String, String> parseDotEnv(String text) {
  final result = <String, String>{};
  for (final rawLine in text.split(RegExp(r'\r?\n'))) {
    var line = rawLine.trim();
    if (line.isEmpty || line.startsWith('#')) continue;
    if (line.startsWith('export ')) {
      line = line.substring('export '.length).trimLeft();
    }
    final equals = line.indexOf('=');
    if (equals <= 0) continue;
    final key = line.substring(0, equals).trim();
    if (key.isEmpty || key.contains(RegExp(r'\s'))) continue;
    var value = line.substring(equals + 1).trim();
    if (value.length >= 2 && value.startsWith('"') && value.endsWith('"')) {
      value = _unescapeDoubleQuoted(value.substring(1, value.length - 1));
    } else if (value.length >= 2 &&
        value.startsWith("'") &&
        value.endsWith("'")) {
      value = value.substring(1, value.length - 1);
    } else {
      final comment = value.indexOf(' #');
      if (comment >= 0) value = value.substring(0, comment).trimRight();
    }
    result[key] = value;
  }
  return result;
}

String _unescapeDoubleQuoted(String value) {
  final buffer = StringBuffer();
  for (var index = 0; index < value.length; index++) {
    final character = value[index];
    if (character != r'\' || index + 1 >= value.length) {
      buffer.write(character);
      continue;
    }
    final next = value[++index];
    switch (next) {
      case 'n':
        buffer.write('\n');
      case 't':
        buffer.write('\t');
      case 'r':
        buffer.write('\r');
      case '"':
        buffer.write('"');
      case r'\':
        buffer.write(r'\');
      default:
        buffer
          ..write(character)
          ..write(next);
    }
  }
  return buffer.toString();
}
