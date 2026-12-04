/// Native default task store: a JSON file under the app-private data directory.
///
/// `AIUI_TASK_STORE_DIR` wins. Otherwise the directory is resolved by
/// [resolveAppDataSubdirectory] from the platform environment: the XDG data
/// home / Application Support / `%APPDATA%` on desktop, the package-private
/// `files` directory on Android, and the app-private home elsewhere. The
/// temporary directory is never the destination. The settings step (SPEC 15
/// step 8) moved this policy off the old systemTemp fallback.
library;

import 'dart:io';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';

import 'app_data_directory.dart';

/// Creates the native file store.
TaskStore createPlatformTaskStore() =>
    FileTaskStore(defaultTaskStoreDirectory());

/// Returns the directory used by the native default task store.
///
/// Not part of the task-store contract; exposed for diagnostics and embedding.
Directory defaultTaskStoreDirectory() {
  final override = Platform.environment['AIUI_TASK_STORE_DIR'];
  if (override != null && override.trim().isNotEmpty) {
    return Directory(override);
  }
  return Directory(
    resolveAppDataSubdirectory(
      'tasks',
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
