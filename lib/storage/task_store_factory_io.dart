/// Native default task store: a JSON file under the user's data directory.
///
/// The application data location is resolved without a hosted plugin:
/// `AIUI_TASK_STORE_DIR` wins, then the platform data directory. When none is
/// available (for example a restricted embedded runtime) the temporary
/// directory is used, which is **not** durable; a production host should set
/// `AIUI_TASK_STORE_DIR` or inject a store. The settings step (SPEC 15 step 8)
/// can replace this policy without changing the task store.
library;

import 'dart:io';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';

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
  final separator = Platform.pathSeparator;
  if (Platform.isWindows) {
    final appData = Platform.environment['APPDATA'];
    if (appData != null && appData.isNotEmpty) {
      return Directory('$appData${separator}aiui${separator}tasks');
    }
  } else if (Platform.isMacOS) {
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return Directory(
        '$home${separator}Library${separator}Application Support'
        '${separator}aiui${separator}tasks',
      );
    }
  } else {
    final xdg = Platform.environment['XDG_DATA_HOME'];
    if (xdg != null && xdg.isNotEmpty) {
      return Directory('$xdg${separator}aiui${separator}tasks');
    }
    final home = Platform.environment['HOME'];
    if (home != null && home.isNotEmpty) {
      return Directory(
        '$home$separator.local$separator.share$separator.aiui'
        '${separator}tasks',
      );
    }
  }
  return Directory('${Directory.systemTemp.path}${separator}aiui-tasks');
}
