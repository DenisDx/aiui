/// Native default memory store: a JSON file under the user's data directory.
///
/// The application data location is resolved without a hosted plugin:
/// `AIUI_MEMORY_STORE_DIR` wins, then the platform data directory. When none is
/// available (for example a restricted embedded runtime) the temporary
/// directory is used, which is **not** durable; a production host should set
/// `AIUI_MEMORY_STORE_DIR` or inject a store. The settings step (SPEC 15 step 8)
/// can replace this policy without changing the memory store.
library;

import 'dart:io';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';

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
  final separator = Platform.pathSeparator;
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return Directory('$appData${separator}aiui${separator}memory');
    }
  } else if (Platform.isMacOS) {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return Directory(
        '$home${separator}Library${separator}Application Support'
        '${separator}aiui${separator}memory',
      );
    }
  } else {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && xdg.isNotEmpty) {
      return Directory('$xdg${separator}aiui${separator}memory');
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return Directory(
        '$home$separator.local$separator.share$separator.aiui'
        '${separator}memory',
      );
    }
  }
  return Directory('${Directory.systemTemp.path}${separator}aiui-memory');
}
