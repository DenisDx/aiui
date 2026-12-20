/// Web sync-metadata storage: a dedicated IndexedDB document.
///
/// The document id differs from `appConfigDocumentId`, so the metadata is
/// never part of an exported configuration. IndexedDB may be unavailable
/// (private mode); the adapter reports that at read/write time and offers no
/// silent fallback.
library;

import 'package:aiset_storage_web/aiset_storage_web.dart';

import 'config_sync_store.dart';

/// Creates the Web sync-metadata store.
ConfigSyncStore createPlatformConfigSyncStore({String? filePath}) {
  final storage = AisetWebIndexedDbStorage.forDocument(
    namespace: configSyncNamespace,
    documentId: configSyncDocumentId,
  );
  return ConfigSyncStore(AisetStorageConfigSyncBackend(storage));
}
