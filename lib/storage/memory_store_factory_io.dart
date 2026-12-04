/// Native default memory store: a JSON file under the app-private data
/// directory.
///
/// `AIUI_MEMORY_STORE_DIR` wins. Otherwise the directory is resolved by
/// [resolveAppDataSubdirectory] from the platform environment, exactly like
/// the task store; the temporary directory is never the destination.
library;

import 'dart:io';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';

import 'app_data_directory.dart';

/// Creates the native file store.
MemoryStore createPlatformMemoryStore() =>
    FileMemoryStore(defaultMemoryStoreDirectory());

/// Returns the directory used by the native default memory store.
///
/// Not part of the memory-store contract; exposed for diagnostics and
/// embedding.
Directory defaultMemoryStoreDirectory() {
  final override = Platform.environment['AIUI_MEMORY_STORE_DIR'];
  if (override != null && override.trim().isNotEmpty) {
    return Directory(override);
  }
  return Directory(
    resolveAppDataSubdirectory(
      'memory',
      operatingSystem: Platform.operatingSystem,
      environment: Platform.environment,
      cacheDirectory: Directory.systemTemp.path,
      homeDirectory: _homeDirectory,
      currentDirectory: Directory.current.path,
    ),
  );
}

String? get _homeDirectory {
  final home = Platform.environment['HOME'];
  if (home != null && home.trim().isNotEmpty) return home;
  final profile = Platform.environment['USERPROFILE'];
  if (profile != null && profile.trim().isNotEmpty) return profile;
  return null;
}
