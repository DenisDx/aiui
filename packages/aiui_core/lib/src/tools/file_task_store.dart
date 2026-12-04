/// Native (dart:io) durable [TaskStore] implementation (SPEC 7.4, 10.2).
///
/// The store keeps one JSON snapshot document in [FileTaskStore.file] and a
/// last-known-good copy in [FileTaskStore.backupFile]. Writes are serialized by
/// [DurableTaskStore]; [FileSnapshotBackend] owns atomic replacement and backup
/// rotation.
///
/// **Single-writer.** One live store per file is supported; see the
/// `SnapshotBackend` contract for the multi-instance/multi-tab limitation.
library;

import 'dart:io';

import '../io/file_snapshot_backend.dart';
import 'task_store.dart';

/// Durable task store backed by a JSON file in [directory].
final class FileTaskStore extends DurableTaskStore {
  /// Creates a file store in [directory].
  ///
  /// [fileName] is relative to [directory]; [clock] supplies restart-marking
  /// timestamps (tests inject a fixed clock).
  factory FileTaskStore(
    Directory directory, {
    String fileName = 'tasks.json',
    int Function()? clock,
  }) {
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    return FileTaskStore._(file, clock);
  }

  FileTaskStore._(this.file, int Function()? clock)
    : super(FileSnapshotBackend(file), clock: clock);

  /// The primary snapshot file.
  final File file;

  /// The last-known-good backup file.
  File get backupFile => File('${file.path}.bak');
}
