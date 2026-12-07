/// Web recovery-key storage: a dedicated IndexedDB document.
///
/// The document id differs from `appConfigDocumentId`, so the recovery key is
/// never part of an exported configuration. IndexedDB may be unavailable
/// (private mode); the adapter reports that at read/write time and offers no
/// silent fallback.
library;

import 'package:aiset_storage_web/aiset_storage_web.dart';

import 'recovery_key_store.dart';

/// Creates the Web recovery-key store.
RecoveryKeyStore createPlatformRecoveryKeyStore({String? filePath}) {
  final storage = AisetWebIndexedDbStorage.forDocument(
    namespace: recoveryKeyNamespace,
    documentId: recoveryKeyDocumentId,
  );
  return RecoveryKeyStore(AisetStorageRecoveryKeyBackend(storage));
}
