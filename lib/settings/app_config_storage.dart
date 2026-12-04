/// The storage choice of the single main `AppConfig` (SPEC §10.2).
///
/// The backend is selected explicitly: IndexedDB on Web, a file in the
/// app-private data directory on native, and an in-memory store only when a
/// host (tests, embedding) asks for one. There is no hidden fallback between
/// backends. The platform-specific constructors live behind conditional
/// imports so `dart:io` and `dart:js_interop` never enter the wrong build.
library;

import 'package:aiset_core/aiset_core.dart';

import 'app_config_storage_stub.dart'
    if (dart.library.io) 'app_config_storage_io.dart'
    if (dart.library.js_interop) 'app_config_storage_web.dart'
    as platform;

/// One resolved `AppConfig` storage source.
final class AppConfigStorageChoice {
  /// Creates a storage choice.
  const AppConfigStorageChoice({
    required this.storage,
    required this.source,
    required this.label,
    this.lastKnownGood,
    this.beginEditingSession,
    this.backupBeforeMigration,
  });

  /// The authoritative adapter.
  final AisetStorage storage;

  /// The bootstrap source that names the adapter's mode.
  final AisetBootstrapSource source;

  /// Stable storage label used by diagnostics and the UI.
  final String label;

  /// The adapter's last-known-good read, when it declares backup support.
  final Future<AisetStoredDocument> Function()? lastKnownGood;

  /// Marks a new editing session on an adapter with a backup chain.
  final void Function()? beginEditingSession;

  /// Writes an explicit backup before a migration, or `null` when this backend
  /// cannot provide one (migration is then refused).
  final Future<void> Function()? backupBeforeMigration;
}

/// Creates the platform `AppConfig` storage for [documentId].
///
/// On Web the namespace and document id form the IndexedDB key. On native
/// [filePath] (or `AIUI_CONFIG_FILE`, or the app-private default) is the
/// authoritative file.
AppConfigStorageChoice createPlatformAppConfigStorage({
  required String documentId,
  required String namespace,
  String? filePath,
}) => platform.createPlatformAppConfigStorage(
  documentId: documentId,
  namespace: namespace,
  filePath: filePath,
);

/// Creates an explicit in-memory `AppConfig` storage for tests and embedding.
///
/// The memory store declares itself non-persistent, so it is never presented as
/// a saved user configuration.
AppConfigStorageChoice createMemoryAppConfigStorage({AisetStorage? storage}) {
  final resolved = storage ?? AisetMemoryStorage(absent: true);
  return AppConfigStorageChoice(
    storage: resolved,
    source: AisetBootstrapSourceMemory(resolved),
    label: 'memory',
  );
}
