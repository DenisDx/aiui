/// Minimal persistence backend shared by durable stores (SPEC 7.4, 10.2).
///
/// A durable store keeps one serialized snapshot document and a last-known-good
/// backup. The store owns ordering, corruption fallback and publication; a
/// backend owns atomic replacement and platform error mapping. A backend failure
/// is propagated unchanged.
///
/// **Single-writer ownership (Stage 1).** One store instance per storage
/// location/database is the only supported writer. The store serializes its own
/// writes, but it cannot merge concurrent writers: two instances (or two Web
/// tabs on one IndexedDB database) that loaded the same snapshot can overwrite
/// each other's distinct changes (last-writer-wins). Multi-writer/multi-tab
/// support is a tracked future item, not a Stage 1 behavior. A backend may take
/// a cheap advisory lock (the native file backend does) to serialize physical
/// writes, but that does not make concurrent instances safe.
///
/// **Failure contract.** [writeSnapshot] and [restoreSnapshot] must leave the
/// previous primary readable when they fail: write a complete temporary copy
/// first and replace the primary only with an atomic rename. A backend must not
/// delete the primary merely because a rename reported an error.
library;

/// The I/O primitives a durable snapshot store needs.
abstract interface class SnapshotBackend {
  /// Reads the primary snapshot, or `null` when none exists.
  Future<String?> readSnapshot();

  /// Reads the last-known-good backup, or `null` when none exists.
  Future<String?> readBackup();

  /// Atomically replaces the primary snapshot with [contents].
  ///
  /// The previous primary is rotated into the backup only after [contents] has
  /// been written completely. Backup replacement itself must be atomic; a
  /// failure must leave the previous primary and the previous backup readable.
  Future<void> writeSnapshot(String contents);

  /// Replaces the primary with [contents] without touching the backup.
  ///
  /// Used after recovery from the backup: the recovered (verified) contents are
  /// written back to the primary so a later [writeSnapshot] rotates a valid
  /// primary instead of copying a corrupt one over the good backup.
  ///
  /// A failure must leave the previous primary readable.
  Future<void> restoreSnapshot(String contents);
}
