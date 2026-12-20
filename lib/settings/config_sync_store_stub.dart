/// Fallback sync-metadata storage selection.
library;

import 'config_sync_store.dart';

/// Throws because no sync-metadata storage backend is available here.
ConfigSyncStore createPlatformConfigSyncStore({String? filePath}) {
  throw UnsupportedError(
    'no config sync metadata storage backend is available for this platform; '
    'inject a ConfigSyncBackend',
  );
}
