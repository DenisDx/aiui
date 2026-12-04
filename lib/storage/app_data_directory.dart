/// Pure app-private data directory resolution (SPEC §10.2).
///
/// The resolver has no `dart:io` dependency so it can be unit-tested on any
/// host. The native wrapper supplies the platform values. The temporary
/// directory is never used as a destination: on Android it is only inspected
/// to derive the sibling app-private `files` directory of the same package.
library;

/// Resolves the aiui application data directory.
///
/// [environment] is the process environment. [homeDirectory] and
/// [currentDirectory] let an embedder supply values when the platform does not
/// expose them through the environment. [cacheDirectory] is used only on
/// Android to locate the app-private `files` directory; it is never returned.
String resolveAppDataDirectory({
  required String operatingSystem,
  required Map<String, String> environment,
  String? cacheDirectory,
  String? homeDirectory,
  String? currentDirectory,
}) {
  final separator = _separatorFor(operatingSystem);
  final home = _firstNonEmpty(<String?>[
    homeDirectory,
    environment['HOME'],
    environment['USERPROFILE'],
  ]);
  switch (operatingSystem) {
    case 'windows':
      final appData = _firstNonEmpty(<String?>[environment['APPDATA']]);
      if (appData != null) return _join(separator, appData, 'aiui');
      if (home != null) return _join(separator, home, '.aiui');
    case 'macos':
      if (home != null) {
        return _join(separator, home, 'Library', 'Application Support', 'aiui');
      }
    case 'ios':
      if (home != null) {
        return _join(separator, home, 'Library', 'Application Support', 'aiui');
      }
    case 'android':
      final cache = cacheDirectory;
      if (cache != null && cache.isNotEmpty) {
        // Android's cache directory is app-private; its parent is the
        // package's private root and `files` is the durable sibling.
        final parent = _parentOf(separator, cache);
        if (parent != null) {
          final candidate = _join(separator, parent, 'files', 'aiui');
          if (!candidate.startsWith('${separator}cache')) return candidate;
        }
      }
      if (home != null && home != '/') {
        return _join(separator, home, '.aiui');
      }
    case 'linux':
      final xdg = _firstNonEmpty(<String?>[environment['XDG_DATA_HOME']]);
      if (xdg != null) return _join(separator, xdg, 'aiui');
      if (home != null) {
        return _join(separator, home, '.local', 'share', 'aiui');
      }
    default:
      if (home != null) return _join(separator, home, '.aiui');
  }
  final current = _firstNonEmpty(<String?>[currentDirectory]);
  if (current != null) return _join(separator, current, '.aiui');
  // An explicit, non-temporary, process-relative last resort. A host in this
  // situation should inject a store; nothing is silently placed in temp.
  return _join(separator, '.', '.aiui');
}

/// Resolves one named subdirectory of [resolveAppDataDirectory].
String resolveAppDataSubdirectory(
  String name, {
  required String operatingSystem,
  required Map<String, String> environment,
  String? cacheDirectory,
  String? homeDirectory,
  String? currentDirectory,
}) {
  final separator = _separatorFor(operatingSystem);
  return _join(
    separator,
    resolveAppDataDirectory(
      operatingSystem: operatingSystem,
      environment: environment,
      cacheDirectory: cacheDirectory,
      homeDirectory: homeDirectory,
      currentDirectory: currentDirectory,
    ),
    name,
  );
}

String _separatorFor(String operatingSystem) =>
    operatingSystem == 'windows' ? r'\' : '/';

String? _firstNonEmpty(List<String?> values) {
  for (final value in values) {
    if (value != null && value.trim().isNotEmpty) return value;
  }
  return null;
}

String _join(
  String separator,
  String first, [
  String? second,
  String? third,
  String? fourth,
  String? fifth,
]) {
  final parts = <String>[first, ?second, ?third, ?fourth, ?fifth];
  var result = parts.first;
  for (final part in parts.skip(1)) {
    if (result.endsWith(separator)) {
      result += part;
    } else {
      result += '$separator$part';
    }
  }
  return result;
}

String? _parentOf(String separator, String path) {
  final normalized = path.endsWith(separator)
      ? path.substring(0, path.length - 1)
      : path;
  final index = normalized.lastIndexOf(separator);
  if (index <= 0) return null;
  return normalized.substring(0, index);
}
