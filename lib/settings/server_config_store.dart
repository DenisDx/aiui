/// Store the whole client configuration through the account server file store.
///
/// Shared by the Settings screen and the speaker-recognition screen so both
/// bump the revision/timestamp, export the full configuration and write the
/// fixed settings file with the same overwrite guard.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

import '../server/aiui_server_client.dart';
import '../server/server_models.dart';
import 'app_config_runtime.dart';
import 'app_config_sync_version.dart';

/// Fixed server file-store key of the whole client configuration.
const String serverSettingsFileKey = 'app_settings';

/// Outcome of [storeServerConfig].
enum ServerConfigStoreOutcome {
  /// The configuration was written to the server file store.
  stored,

  /// The user declined to overwrite a same-or-newer server copy.
  overwriteDeclined,

  /// No configuration was written; [storeServerConfig]'s message callback
  /// reported the failure.
  failed,
}

/// Serializes the whole configuration, bumps its store version and stores it
/// on the server.
///
/// [showMessage] receives the localized success or failure text;
/// [confirmOverwrite] asks whether an existing same-or-newer server copy may
/// be overwritten; [failureMessage] maps a failure detail (an
/// [AiuiServerException], an export failure text, or `null` for a generic
/// refusal) to localized text.
Future<ServerConfigStoreOutcome> storeServerConfig({
  required AiuiServerClient client,
  required AppConfigController controller,
  required String fileName,
  required Future<bool> Function() confirmOverwrite,
  required void Function(String message) showMessage,
  required String Function() storedMessage,
  required String Function(Object? failure) failureMessage,
}) async {
  try {
    final values = controller.values;
    final bumpedRevision = values.configRevision + 1;
    final bumpedTimestamp = DateTime.now().millisecondsSinceEpoch;

    // Overwrite an existing copy by passing its revision; an absent file
    // uses the create-exclusive null revision.
    String? expectedRevision;
    var serverConfigRevision = 0;
    var serverFileExists = false;
    try {
      final file = await client.fetchFile(fileName);
      expectedRevision = file.revision;
      serverFileExists = true;
      try {
        final serverText = utf8.decode(base64Decode(file.source));
        serverConfigRevision = ConfigSyncVersion.fromRoot(
          parse(serverText).storedValue(),
        ).revision;
      } on Object {
        // An unreadable legacy copy compares as revision 0.
        serverConfigRevision = 0;
      }
    } on AiuiServerException catch (error) {
      if (error.code == 'FILE_EMPTY' || error.statusCode == 404) {
        expectedRevision = null;
      } else {
        rethrow;
      }
    }

    // Protect a same-or-newer server copy saved by another device.
    if (serverFileExists && serverConfigRevision >= bumpedRevision) {
      if (!await confirmOverwrite()) {
        return ServerConfigStoreOutcome.overwriteDeclined;
      }
    }

    final bumped = await controller.writeConfigVersion(
      revision: bumpedRevision,
      timestamp: bumpedTimestamp,
    );
    if (!bumped) {
      showMessage(failureMessage(null));
      return ServerConfigStoreOutcome.failed;
    }
    final export = await controller.export();
    final text = export.sourceText;
    if (text == null) {
      showMessage(failureMessage(export.failureMessage));
      return ServerConfigStoreOutcome.failed;
    }
    await client.putFile(
      fileName,
      base64Encode(utf8.encode(text)),
      expectedRevision: expectedRevision,
    );
    showMessage(storedMessage());
    return ServerConfigStoreOutcome.stored;
  } on AiuiServerException catch (error) {
    showMessage(failureMessage(error));
    return ServerConfigStoreOutcome.failed;
  } on Object catch (error) {
    showMessage(failureMessage(error));
    return ServerConfigStoreOutcome.failed;
  }
}
