/// Import-safety rewrites and the canonical JSON5 rendering they need.
///
/// A whole-document import must never grant MCP permissions by itself
/// (SPEC §7.6 import safety). The stored document carries the user's approval
/// per server, so an incoming file could otherwise bring an `approved: true`
/// record from another installation. [resetImportedMcpApprovals] forces every
/// incoming server to unapproved before the candidate is reviewed and stored.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

/// Forces every `tools.mcp.servers[]` entry in [root] to `approved: false`.
///
/// Only an explicit `true` is rewritten, so a document that already carries
/// `false` (or omits the field, whose default is `false`) keeps its original
/// source text. Returns whether anything changed.
bool resetImportedMcpApprovals(Object? root) {
  if (root is! Map) return false;
  final tools = root['tools'];
  if (tools is! Map) return false;
  final mcp = tools['mcp'];
  if (mcp is! Map) return false;
  final servers = mcp['servers'];
  if (servers is! List) return false;
  var changed = false;
  for (final server in servers) {
    if (server is! Map) continue;
    if (server['approved'] == true) {
      server['approved'] = false;
      changed = true;
    }
  }
  return changed;
}

/// Removes the debug-only `debug_secrets` section from [root].
///
/// A release build must never read raw debug secrets, so an imported or
/// repaired document is stripped before it is stored (SPEC_.md debug-secrets
/// amendment). Debug builds keep the section so the runtime can seed the
/// `SecretsProvider`. Returns whether anything changed.
bool stripDebugSecrets(Object? root) {
  if (root is! Map) return false;
  return root.remove('debug_secrets') != null;
}

/// Renders a stored tree as JSON5.
///
/// This is the canonical whole-document rendering used after an import-safety
/// rewrite. Keys and strings are JSON-quoted (valid JSON5), and an unresolved
/// `${NAME}` placeholder is written back as its placeholder form rather than
/// as a literal string.
String encodeAppConfigStoredTree(Object? value) {
  final buffer = StringBuffer();
  _writeStoredValue(buffer, value, 0);
  return buffer.toString();
}

void _writeStoredValue(StringBuffer buffer, Object? value, int depth) {
  final indent = '\n${'  ' * depth}';
  switch (value) {
    case null:
      buffer.write('null');
    case final TemplateRef ref:
      buffer.write(ref.sourceText);
    case final bool flag:
      buffer.write(flag ? 'true' : 'false');
    case final int number:
      buffer.write('$number');
    case final BigInt number:
      buffer.write('$number');
    case final double number:
      if (!number.isFinite) {
        throw ArgumentError.value(
          number,
          'value',
          'a non-finite number has no stored form',
        );
      }
      buffer.write(
        number == number.roundToDouble() && number.abs() < 1e15
            ? number.toInt().toString()
            : '$number',
      );
    case final String text:
      buffer.write(jsonEncode(text));
    case final Map<Object?, Object?> map:
      final entries = <MapEntry<String, Object?>>[
        for (final entry in map.entries)
          if (entry.key is String)
            MapEntry<String, Object?>(entry.key! as String, entry.value),
      ];
      if (entries.isEmpty) {
        buffer.write('{}');
        return;
      }
      buffer.write('{');
      for (final entry in entries) {
        buffer
          ..write('$indent  ')
          ..write(jsonEncode(entry.key))
          ..write(': ');
        _writeStoredValue(buffer, entry.value, depth + 1);
        buffer.write(',');
      }
      buffer.write('\n${'  ' * depth}}');
    case final List<Object?> items:
      if (items.isEmpty) {
        buffer.write('[]');
        return;
      }
      buffer.write('[');
      for (final item in items) {
        buffer.write('$indent  ');
        _writeStoredValue(buffer, item, depth + 1);
        buffer.write(',');
      }
      buffer.write('\n${'  ' * depth}]');
    default:
      throw ArgumentError.value(
        value,
        'value',
        'a value of type ${value.runtimeType} has no stored form',
      );
  }
}
