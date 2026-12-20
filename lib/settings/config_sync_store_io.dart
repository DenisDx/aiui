/// Native sync-metadata storage: a dedicated aiset file adapter.
///
/// The document is separate from the `AppConfig` file so exporting the
/// configuration never carries the sync metadata. `AIUI_CONFIG_SYNC_FILE`
/// wins; otherwise the file lives under the app-private data directory.
library;

import 'dart:io';

import 'package:aiset_storage_io/aiset_storage_io.dart';

import '../storage/app_data_directory.dart';
import 'config_sync_store.dart';

/// Creates the native sync-metadata store.
ConfigSyncStore createPlatformConfigSyncStore({String? filePath}) {
  final path = _resolvePath(filePath);
  return ConfigSyncStore(
    AisetStorageConfigSyncBackend(AisetNativeFileStorage(path)),
  );
}

String _resolvePath(String? filePath) {
  if (filePath != null && filePath.trim().isNotEmpty) return filePath;
  final override = Platform.environment['AIUI_CONFIG_SYNC_FILE'];
  if (override != null && override.trim().isNotEmpty) return override;
  final separator = Platform.pathSeparator;
  final directory = resolveAppDataSubdirectory(
    'settings',
    operatingSystem: Platform.operatingSystem,
    environment: Platform.environment,
    cacheDirectory: Directory.systemTemp.path,
    homeDirectory: _homeDirectory,
    currentDirectory: Directory.current.path,
  );
  return '$directory${separator}config-sync.json';
}

String? get _homeDirectory {
  final home = Platform.environment['HOME'];
  if (home != null && home.trim().isNotEmpty) return home;
  final profile = Platform.environment['USERPROFILE'];
  if (profile != null && profile.trim().isNotEmpty) return profile;
  return null;
}
