/// Web `AppConfig` storage: the aiset IndexedDB adapter (SPEC decision 5).
library;

import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_storage_web/aiset_storage_web.dart';

import 'app_config_storage.dart';

/// Creates the IndexedDB storage for [namespace]/[documentId].
///
/// IndexedDB may be unavailable (private mode, blocked storage). The adapter
/// reports that as a storage failure on read; there is no fallback to
/// localStorage or to memory, because a hidden backend substitution would
/// misrepresent where the configuration is saved.
AppConfigStorageChoice createPlatformAppConfigStorage({
  required String documentId,
  required String namespace,
  String? filePath,
}) {
  final storage = AisetWebIndexedDbStorage.forDocument(
    namespace: namespace,
    documentId: documentId,
  );
  return AppConfigStorageChoice(
    storage: storage,
    source: AisetBootstrapSourceLocal(storage),
    label: 'web_indexed_db',
  );
}
