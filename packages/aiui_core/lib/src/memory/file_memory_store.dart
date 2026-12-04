/// Native (dart:io) durable [MemoryStore] implementation (SPEC 7.5, 10.2).
///
/// The store keeps one JSON snapshot document in [FileMemoryStore.file] and a
/// last-known-good copy in [FileMemoryStore.backupFile]. Writes are serialized
/// by [DurableMemoryStore]; [FileSnapshotBackend] owns atomic replacement and
/// backup rotation.
///
/// **Single-writer.** One live store per file is supported; see the
/// `SnapshotBackend` contract for the multi-instance/multi-tab limitation.
library;

import 'dart:io';

import '../io/file_snapshot_backend.dart';
import 'memory_store.dart';

/// Durable memory store backed by a JSON file in [directory].
final class FileMemoryStore extends DurableMemoryStore {
  /// Creates a file store in [directory].
  ///
  /// [fileName] is relative to [directory].
  factory FileMemoryStore(
    Directory directory, {
    String fileName = 'memory.json',
  }) {
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    return FileMemoryStore._(file);
  }

  FileMemoryStore._(this.file) : super(FileSnapshotBackend(file));

  /// The primary snapshot file.
  final File file;

  /// The last-known-good backup file.
  File get backupFile => File('${file.path}.bak');
}
