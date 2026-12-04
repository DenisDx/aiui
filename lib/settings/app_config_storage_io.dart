/// Native `AppConfig` storage: the aiset `native_file` adapter.
library;

import 'dart:io';

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_io/aiset_storage_io.dart';

import '../storage/app_data_directory.dart';
import 'app_config_storage.dart';

/// Creates the native file storage.
///
/// The path is `filePath`, then `AIUI_CONFIG_FILE`, then
/// `<app-private data directory>/settings.json5`. The parent directory need not
/// exist: the adapter creates it on the first committed write.
AppConfigStorageChoice createPlatformAppConfigStorage({
  required String documentId,
  required String namespace,
  String? filePath,
}) {
  final path = _resolvePath(filePath);
  final storage = AisetNativeFileStorage(path);
  final chain = storage;
  return AppConfigStorageChoice(
    storage: storage,
    source: AisetBootstrapSourceLocal(storage),
    label: 'native_file',
    lastKnownGood: () => chain.loadLkg(),
    beginEditingSession: chain.beginEditingSession,
    backupBeforeMigration: () async {
      final file = File(path);
      if (!await file.exists()) return;
      final stamp = DateTime.now()
          .toUtc()
          .toIso8601String()
          .replaceAll(':', '-')
          .replaceAll('.', '-');
      await file.copy('$path.pre-migration-$stamp');
    },
  );
}

String _resolvePath(String? filePath) {
  if (filePath != null && filePath.trim().isNotEmpty) return filePath;
  final override = Platform.environment['AIUI_CONFIG_FILE'];
  if (override != null && override.trim().isNotEmpty) return override;
  final separator = Platform.pathSeparator;
  final directory = resolveAppDataDirectory(
    operatingSystem: Platform.operatingSystem,
    environment: Platform.environment,
    cacheDirectory: Directory.systemTemp.path,
    homeDirectory: _homeDirectory,
    currentDirectory: Directory.current.path,
  );
  return '$directory${separator}settings.json5';
}

String? get _homeDirectory {
  final home = Platform.environment['HOME'];
  if (home != null && home.trim().isNotEmpty) return home;
  final profile = Platform.environment['USERPROFILE'];
  if (profile != null && profile.trim().isNotEmpty) return profile;
  return null;
}
