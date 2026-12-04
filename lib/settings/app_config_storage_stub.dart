/// Fallback `AppConfig` storage selection.
library;

import 'app_config_storage.dart';

/// Throws because no `AppConfig` storage backend is available here.
AppConfigStorageChoice createPlatformAppConfigStorage({
  required String documentId,
  required String namespace,
  String? filePath,
}) {
  throw UnsupportedError(
    'no AppConfig storage backend is available for this platform; inject a '
    'storage choice through the settings bootstrap',
  );
}
