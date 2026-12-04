/// Native file primitives shared by the durable task and memory stores.
///
/// Both stores keep one JSON snapshot file plus a last-known-good backup. This
/// backend is the single implementation of that protocol (SPEC 7.4, 10.2):
///
/// 1. write the new contents to `<file>.tmp`, flush, close;
/// 2. rotate the current primary into the backup through `<file>.bak.tmp`,
///    flush, then rename it over `<file>.bak` (atomic backup replacement);
/// 3. rename `<file>.tmp` over the primary (atomic primary replacement).
///
/// A rename or copy failure is propagated and never deletes the primary; the
/// previous primary and backup stay readable. The temp files are overwritten by
/// the next write. Power-loss durability is best-effort: Dart has no portable
/// directory fsync.
///
/// **Single-writer.** Writes take an advisory OS lock on `<file>.lock` so two
/// processes do not interleave the file protocol. The lock does not merge
/// snapshots: two live store instances are still last-writer-wins and are not
/// supported (see [SnapshotBackend]).
library;

import 'dart:io';

import '../snapshot_backend.dart';

/// Filesystem operations used by [FileSnapshotBackend].
///
/// The seam exists so failure windows (write/copy/rename) can be injected and
/// tested deterministically. Production code uses [RealSnapshotFileSystem].
abstract interface class SnapshotFileSystem {
  /// Whether [file] exists.
  Future<bool> exists(File file);

  /// Reads [file] as UTF-8 text.
  Future<String> readAsString(File file);

  /// Creates [file]'s parent directory when missing.
  Future<void> ensureParent(File file);

  /// Writes [contents] to [file] and flushes it to the OS.
  Future<void> writeAndFlush(File file, String contents);

  /// Copies [source] over [destination] and flushes the destination.
  Future<void> copyAndFlush(File source, File destination);

  /// Renames [source] over [destination], replacing an existing destination.
  Future<void> rename(File source, File destination);
}

/// Real `dart:io` implementation of [SnapshotFileSystem].
final class RealSnapshotFileSystem implements SnapshotFileSystem {
  /// Creates the real filesystem operations.
  const RealSnapshotFileSystem();

  @override
  Future<bool> exists(File file) => file.exists();

  @override
  Future<String> readAsString(File file) => file.readAsString();

  @override
  Future<void> ensureParent(File file) => file.parent.create(recursive: true);

  @override
  Future<void> writeAndFlush(File file, String contents) async {
    final handle = await file.open(mode: FileMode.write);
    try {
      await handle.writeString(contents);
      await handle.flush();
    } finally {
      await handle.close();
    }
  }

  @override
  Future<void> copyAndFlush(File source, File destination) async {
    // Read and rewrite so the destination is flushed through the same handle
    // contract as a normal temp write.
    final contents = await source.readAsString();
    await writeAndFlush(destination, contents);
  }

  @override
  Future<void> rename(File source, File destination) =>
      source.rename(destination.path);
}

/// File-backed [SnapshotBackend] with an atomic primary and backup rotation.
final class FileSnapshotBackend implements SnapshotBackend {
  /// Creates a backend for the snapshot [file].
  ///
  /// [fileSystem] is injectable for failure tests.
  FileSnapshotBackend(this.file, {SnapshotFileSystem? fileSystem})
    : _fileSystem = fileSystem ?? const RealSnapshotFileSystem();

  /// The primary snapshot file.
  final File file;

  final SnapshotFileSystem _fileSystem;

  /// The last-known-good backup file.
  File get backupFile => File('${file.path}.bak');

  File get _tempFile => File('${file.path}.tmp');
  File get _backupTempFile => File('${file.path}.bak.tmp');
  File get _lockFile => File('${file.path}.lock');

  @override
  Future<String?> readSnapshot() async {
    if (!await _fileSystem.exists(file)) return null;
    return _fileSystem.readAsString(file);
  }

  @override
  Future<String?> readBackup() async {
    final backup = backupFile;
    if (!await _fileSystem.exists(backup)) return null;
    return _fileSystem.readAsString(backup);
  }

  @override
  Future<void> writeSnapshot(String contents) => _withWriteLock(() async {
    await _fileSystem.writeAndFlush(_tempFile, contents);
    if (await _fileSystem.exists(file)) {
      // Rotate a complete, flushed copy of the current primary into the backup
      // through its own temp file, so backup replacement is atomic too.
      await _fileSystem.copyAndFlush(file, _backupTempFile);
      await _fileSystem.rename(_backupTempFile, backupFile);
    }
    // The primary is replaced only now. On failure the previous primary and the
    // rotated backup stay readable and the exception propagates.
    await _fileSystem.rename(_tempFile, file);
  });

  @override
  Future<void> restoreSnapshot(String contents) => _withWriteLock(() async {
    await _fileSystem.writeAndFlush(_tempFile, contents);
    await _fileSystem.rename(_tempFile, file);
  });

  Future<T> _withWriteLock<T>(Future<T> Function() action) async {
    await _fileSystem.ensureParent(file);
    final handle = await _lockFile.open(mode: FileMode.append);
    var locked = false;
    try {
      try {
        await handle.lock(FileLock.blockingExclusive);
        locked = true;
      } on UnsupportedError {
        // Some filesystems have no advisory locking; the write protocol is
        // still atomic, so continue without it.
      }
      return await action();
    } finally {
      if (locked) {
        try {
          await handle.unlock();
        } on Object {
          // Closing the handle below releases the OS lock in any case.
        }
      }
      try {
        await handle.close();
      } on Object {
        // The lock handle is best-effort cleanup.
      }
    }
  }
}
