/// Web IndexedDB memory store (SPEC 7.5, 10.2).
///
/// The shared [IndexedDbSnapshotBackend] provides the one-document-plus-backup
/// storage; [DurableMemoryStore] owns ordering and corruption fallback. Memory
/// data lives in its own database (default `aiui_memory`), so opening the task
/// and memory stores cannot race on object-store creation in one database.
/// Browser runtime verification is deferred to the UI test step; the adapter is
/// compile-verified in the Web build.
library;

import 'package:aiui_core/aiui_core.dart';

import 'indexeddb_snapshot_backend.dart';

/// IndexedDB-backed durable memory store.
final class IndexedDbMemoryStore extends DurableMemoryStore {
  /// Creates an IndexedDB store.
  factory IndexedDbMemoryStore({
    String databaseName = 'aiui_memory',
    String storeName = 'memory',
  }) => IndexedDbMemoryStore._(databaseName, storeName);

  IndexedDbMemoryStore._(String databaseName, String storeName)
    : super(
        IndexedDbSnapshotBackend(
          databaseName: databaseName,
          storeName: storeName,
          snapshotKey: 'memory',
          backupKey: 'memory.backup',
        ),
      );
}
