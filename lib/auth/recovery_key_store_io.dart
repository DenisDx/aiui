/// Native recovery-key storage: a dedicated aiset file adapter.
///
/// The document is separate from the `AppConfig` file so exporting the app
/// configuration cannot copy the recovery key. `AIUI_RECOVERY_KEY_FILE` wins;
/// otherwise the file lives under `<app-private data directory>/auth/`.
library;

import 'dart:io';

import 'package:aiset_storage_io/aiset_storage_io.dart';

import '../storage/app_data_directory.dart';
import 'recovery_key_store.dart';

/// Creates the native recovery-key store.
RecoveryKeyStore createPlatformRecoveryKeyStore({String? filePath}) {
  final path = _resolvePath(filePath);
  return RecoveryKeyStore(
    AisetStorageRecoveryKeyBackend(AisetNativeFileStorage(path)),
  );
}

String _resolvePath(String? filePath) {
  if (filePath != null && filePath.trim().isNotEmpty) return filePath;
  final override = Platform.environment['AIUI_RECOVERY_KEY_FILE'];
  if (override != null && override.trim().isNotEmpty) return override;
  final separator = Platform.pathSeparator;
  final directory = resolveAppDataSubdirectory(
    'auth',
    operatingSystem: Platform.operatingSystem,
    environment: Platform.environment,
    cacheDirectory: Directory.systemTemp.path,
    homeDirectory: _homeDirectory,
    currentDirectory: Directory.current.path,
  );
  return '$directory${separator}recovery-key.json';
}

String? get _homeDirectory {
  final home = Platform.environment['HOME'];
  if (home != null && home.trim().isNotEmpty) return home;
  final profile = Platform.environment['USERPROFILE'];
  if (profile != null && profile.trim().isNotEmpty) return profile;
  return null;
}
