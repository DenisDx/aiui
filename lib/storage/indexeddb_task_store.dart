/// Web IndexedDB task store (SPEC 10.2, decision 5).
///
/// The shared [IndexedDbSnapshotBackend] provides the one-document-plus-backup
/// storage; [DurableTaskStore] owns ordering, restart marking and corruption
/// fallback. Browser runtime verification is deferred to the UI test step.
library;

import 'package:aiui_core/aiui_core.dart';

import 'indexeddb_snapshot_backend.dart';

/// IndexedDB-backed durable task store.
final class IndexedDbTaskStore extends DurableTaskStore {
  /// Creates an IndexedDB store.
  factory IndexedDbTaskStore({
    String databaseName = 'aiui',
    String storeName = 'tasks',
    int Function()? clock,
  }) => IndexedDbTaskStore._(databaseName, storeName, clock);

  IndexedDbTaskStore._(
    String databaseName,
    String storeName,
    int Function()? clock,
  ) : super(
        IndexedDbSnapshotBackend(
          databaseName: databaseName,
          storeName: storeName,
        ),
        clock: clock,
      );
}
