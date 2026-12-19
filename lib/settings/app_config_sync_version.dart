/// Version metadata and comparison for the whole-config server store/restore.
///
/// The exported configuration carries two root-level client-metadata fields
/// beside `schema_version`: a monotonic [ConfigSyncVersion.revision] and the
/// epoch-millisecond [ConfigSyncVersion.timestamp] of its save. A server copy
/// is offered only when it is newer than the local copy, so a fresh sign-in
/// never prompts over an unchanged or older server file.
library;

import 'package:aiset_core/aiset_core.dart';

/// The store/restore version carried at the top level of a configuration.
final class ConfigSyncVersion {
  /// Creates a version.
  const ConfigSyncVersion({this.revision = 0, this.timestamp = 0});

  /// The zero version used when a config lacks the fields.
  static const ConfigSyncVersion zero = ConfigSyncVersion();

  /// Monotonic revision; `0` when absent.
  final int revision;

  /// Epoch milliseconds of the save; `0` when absent.
  final int timestamp;

  /// Reads the version from a stored config root, treating absent or invalid
  /// values as `0`.
  factory ConfigSyncVersion.fromRoot(Object? root) {
    if (root is! Map) return zero;
    return ConfigSyncVersion(
      revision: _nonNegativeInt(root['revision']),
      timestamp: _nonNegativeInt(root['timestamp']),
    );
  }

  @override
  bool operator ==(Object other) =>
      other is ConfigSyncVersion &&
      other.revision == revision &&
      other.timestamp == timestamp;

  @override
  int get hashCode => Object.hash(revision, timestamp);

  @override
  String toString() =>
      'ConfigSyncVersion(revision: $revision, timestamp: $timestamp)';
}

/// How a server copy compares with the local configuration.
final class SettingsConfigComparison {
  /// Creates a comparison result.
  const SettingsConfigComparison({
    required this.server,
    required this.local,
    required this.serverIsNewer,
    required this.contentIdentical,
  });

  /// Version parsed from the server copy.
  final ConfigSyncVersion server;

  /// Version of the local configuration.
  final ConfigSyncVersion local;

  /// Whether the server version is strictly newer under the revision-first
  /// predicate.
  final bool serverIsNewer;

  /// Whether the stored content is identical once `revision` and `timestamp`
  /// are ignored.
  final bool contentIdentical;

  /// Whether the UI should offer to load the server copy.
  bool get shouldPrompt => serverIsNewer && !contentIdentical;

  /// Whether the server is newer only because of its timestamp (equal
  /// revision).
  bool get sameRevisionNewerTimestamp =>
      shouldPrompt && server.revision == local.revision;

  /// Whether the server is strictly older or the same version.
  bool get serverNotNewer => !serverIsNewer;
}

/// Compares a parsed server root and the local root/version.
SettingsConfigComparison compareSettingsConfig({
  required Object? serverRoot,
  required ConfigSyncVersion localVersion,
  required Object? localRoot,
}) {
  final server = ConfigSyncVersion.fromRoot(serverRoot);
  final serverIsNewer =
      server.revision > localVersion.revision ||
      (server.revision == localVersion.revision &&
          server.timestamp > localVersion.timestamp);
  return SettingsConfigComparison(
    server: server,
    local: localVersion,
    serverIsNewer: serverIsNewer,
    contentIdentical: _configContentEquals(serverRoot, localRoot),
  );
}

/// Parses [serverText] and compares it with [localVersion] and [localRoot].
///
/// Throws when [serverText] is not valid JSON5; callers treat an unreadable
/// server copy as not offerable.
SettingsConfigComparison compareSettingsConfigText(
  String serverText, {
  required ConfigSyncVersion localVersion,
  required Object? localRoot,
}) {
  final serverRoot = parse(serverText).storedValue();
  return compareSettingsConfig(
    serverRoot: serverRoot,
    localVersion: localVersion,
    localRoot: localRoot,
  );
}

int _nonNegativeInt(Object? value) => value is int && value >= 0 ? value : 0;

bool _configContentEquals(Object? a, Object? b) =>
    _deepEquals(_withoutVersionKeys(a), _withoutVersionKeys(b));

Object? _withoutVersionKeys(Object? root) {
  if (root is! Map) return root;
  return <String, Object?>{
    for (final entry in root.entries)
      if ('${entry.key}' != 'revision' && '${entry.key}' != 'timestamp')
        '${entry.key}': entry.value,
  };
}

bool _deepEquals(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    final bByKey = <String, Object?>{
      for (final entry in b.entries) '${entry.key}': entry.value,
    };
    for (final entry in a.entries) {
      final key = '${entry.key}';
      if (!bByKey.containsKey(key)) return false;
      if (!_deepEquals(entry.value, bByKey[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (!_deepEquals(a[index], b[index])) return false;
    }
    return true;
  }
  return a == b;
}
