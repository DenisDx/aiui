/// Persistent user notes and the memory store contract (SPEC 7.5, 10.2, 10.3).
///
/// The `memory` built-in tool saves and reads user notes. This file defines the
/// record, the asynchronous store contract, an in-memory implementation and a
/// durable snapshot implementation shared by the native file store and the Web
/// IndexedDB adapter.
///
/// **Record shape.** SPEC 7.5 fixes the record fields as `id`, `text` and
/// `time`; [MemoryRecord] uses the same names. `time` is the creation time in
/// milliseconds since the Unix epoch.
///
/// **Durability.** [MemoryStore.save] returns only after the record is durably
/// persisted by a durable implementation. [InMemoryMemoryStore] is a
/// development implementation and makes no durability claim.
///
/// **Ordering.** Writes are applied in call order through one queue in
/// [DurableMemoryStore], so a later save can never overtake an earlier one.
///
/// **Failure propagation.** Storage failures are propagated to the caller; they
/// are never swallowed or silently retried. The memory tool turns a failed
/// operation into an explicit `tool.result` error.
///
/// **Timeouts.** The port itself has no deadline; callers bound startup and
/// shutdown operations. A hung backend does not block application startup or
/// shutdown indefinitely.
///
/// **Single-writer (Stage 1).** One store instance per storage location or
/// database is the supported writer. Two instances (including two Web tabs on
/// one IndexedDB database) are last-writer-wins and are NOT supported; there is
/// no cross-instance merge. Multi-writer support is a tracked future item.
///
/// **Export/import.** [MemoryJson5Codec] serializes the records as a JSON5
/// document (JSON is valid JSON5) and validates an imported document strictly.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:aiset_core/aiset_core.dart' show Json5SourceException, parse;

import '../snapshot_backend.dart';

/// One persistent user note (SPEC 7.5).
final class MemoryRecord {
  /// Creates a memory record.
  const MemoryRecord({
    required this.id,
    required this.text,
    required this.time,
  });

  /// Opaque record id.
  final String id;

  /// Note text.
  final String text;

  /// Creation time in milliseconds since the Unix epoch.
  final int time;

  /// Serializes this record for persistence and export.
  Map<String, Object?> toJson() => <String, Object?>{
    'id': id,
    'text': text,
    'time': time,
  };

  /// Parses a record written by [toJson].
  ///
  /// Throws [FormatException] for a malformed record.
  factory MemoryRecord.fromJson(Map<String, Object?> json) {
    final id = json['id'];
    if (id is! String || id.isEmpty) {
      throw const FormatException('memory record has no id');
    }
    final text = json['text'];
    if (text is! String) {
      throw FormatException('memory record "$id" has no text');
    }
    final time = json['time'];
    if (time is! int || time < 0) {
      throw FormatException('memory record "$id" has an invalid time');
    }
    return MemoryRecord(id: id, text: text, time: time);
  }
}

/// A source of fresh memory record ids.
typedef MemoryIdGenerator = String Function();

/// Generates a fresh memory record id.
///
/// Format: `mem_` followed by 16 random bytes (32 lowercase hex characters).
/// Randomness comes from [Random.secure], so ids stay unique across restarts
/// without a persisted counter or a hosted dependency.
String newMemoryId() {
  final random = Random.secure();
  final bytes = List<int>.generate(16, (_) => random.nextInt(256));
  final buffer = StringBuffer('mem_');
  for (final byte in bytes) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// A persisted memory document is malformed or has an unknown schema.
final class MemoryStoreFormatException implements Exception {
  /// Creates a format failure with a human-readable [message].
  const MemoryStoreFormatException(this.message);

  /// Failure description, including the offending field when known.
  final String message;

  @override
  String toString() => 'memory store format error: $message';
}

/// A memory-store operation exceeded the caller's deadline.
///
/// The port does not cancel the underlying I/O; the caller stops waiting and
/// reports the failure explicitly.
final class MemoryStoreTimeoutException implements Exception {
  /// Creates a timeout for [operation] after [timeout].
  const MemoryStoreTimeoutException(this.operation, this.timeout);

  /// Human-readable operation name.
  final String operation;

  /// Configured deadline.
  final Duration timeout;

  @override
  String toString() =>
      'memory store operation "$operation" timed out after '
      '${timeout.inMilliseconds} ms';
}

/// Persistent user-note store contract (SPEC 7.5, 10.2).
///
/// The store is an application-scope replaceable service (SPEC 11.7). The
/// interface is asynchronous because the durable platform adapters perform
/// I/O; [InMemoryMemoryStore] is the development implementation.
///
/// Lifecycle: call [init] once before the first use; [flush] completes pending
/// writes before shutdown. Both are no-ops for the in-memory store.
abstract interface class MemoryStore {
  /// Initializes the backing storage.
  ///
  /// Safe to await more than once; a failed initialization is not retried
  /// implicitly.
  Future<void> init();

  /// Inserts or replaces [record] by id.
  Future<void> save(MemoryRecord record);

  /// Returns the record with [id], or `null`.
  Future<MemoryRecord?> find(String id);

  /// All records in insertion order.
  Future<List<MemoryRecord>> records();

  /// Removes every stored record.
  ///
  /// A durable implementation completes only after the persisted records are
  /// gone, so a reopened store starts empty; a storage failure is propagated to
  /// the caller. Does not return silently when the backend cannot clear.
  Future<void> clear();

  /// Completes pending writes. Safe to call when nothing is pending.
  Future<void> flush();
}

/// In-memory [MemoryStore] for development and tests.
///
/// Writes are visible immediately and are lost when the process ends.
final class InMemoryMemoryStore implements MemoryStore {
  final Map<String, MemoryRecord> _records = <String, MemoryRecord>{};

  @override
  Future<void> init() async {}

  @override
  Future<void> save(MemoryRecord record) async {
    _records[record.id] = record;
  }

  @override
  Future<MemoryRecord?> find(String id) async => _records[id];

  @override
  Future<List<MemoryRecord>> records() async =>
      List<MemoryRecord>.unmodifiable(_records.values);

  @override
  Future<void> clear() async {
    _records.clear();
  }

  @override
  Future<void> flush() async {}
}

/// Durable [MemoryStore] over a [SnapshotBackend].
///
/// The whole store is one JSON document (schema `aiui.memory`, version 1).
///
/// **Ordering.** All writes run through one queue. [save] first persists the
/// new snapshot and only then publishes it to the in-memory view, so a failed
/// write does not leave a record that looks saved. [flush] waits for the queue;
/// an already-reported failed write is not rethrown by [flush].
///
/// **Corruption.** A malformed primary snapshot falls back to the backup. The
/// recovered backup contents are written back to the primary through
/// [SnapshotBackend.restoreSnapshot] before [init] completes, so a later write
/// rotates a valid primary instead of copying the corrupt file over the good
/// backup. If both are malformed, [init] throws [MemoryStoreFormatException]
/// explicitly instead of silently starting empty. When the primary is missing
/// but a backup exists, the backup is used and restored the same way. A failed
/// restore is propagated: startup does not continue with a primary known to be
/// corrupt.
///
/// **Clearing.** [clear] durably removes every record through the same write
/// path, so the pre-clear snapshot is also replaced in the backup.
base class DurableMemoryStore implements MemoryStore {
  /// Creates a durable store over [backend].
  DurableMemoryStore(this._backend);

  static const String schema = 'aiui.memory';
  static const int schemaVersion = 1;

  final SnapshotBackend _backend;

  final Map<String, MemoryRecord> _records = <String, MemoryRecord>{};
  final List<String> _order = <String>[];

  Future<void>? _initFuture;
  Future<void> _tail = Future<void>.value();

  @override
  Future<void> init() => _initFuture ??= _initialize();

  Future<void> _initialize() async {
    String? primary;
    MemoryStoreFormatException? primaryFailure;
    try {
      primary = await _backend.readSnapshot();
    } on MemoryStoreFormatException catch (error) {
      primaryFailure = error;
    }
    if (primary != null) {
      try {
        _parseSnapshot(primary);
      } on MemoryStoreFormatException catch (error) {
        primaryFailure = error;
      }
    }

    final primaryLoaded = primary != null && primaryFailure == null;
    if (!primaryLoaded) {
      final backup = await _backend.readBackup();
      if (backup != null) {
        _parseSnapshot(backup);
        // Repair the primary from the verified backup before any later write
        // can rotate the corrupt primary over it.
        await _backend.restoreSnapshot(backup);
      } else if (primaryFailure != null) {
        throw primaryFailure;
      }
    }
  }

  void _parseSnapshot(String contents) {
    final Object? decoded;
    try {
      decoded = jsonDecode(contents);
    } on FormatException catch (error) {
      throw MemoryStoreFormatException('invalid JSON: ${error.message}');
    }
    if (decoded is! Map) {
      throw const MemoryStoreFormatException('the snapshot is not an object');
    }
    final document = Map<String, Object?>.from(decoded);
    if (document['schema'] != schema) {
      throw const MemoryStoreFormatException('unknown schema');
    }
    if (document['version'] != schemaVersion) {
      throw MemoryStoreFormatException(
        'unsupported version ${document['version']}',
      );
    }
    final rawRecords = document['records'];
    if (rawRecords is! List) {
      throw const MemoryStoreFormatException('records is not a list');
    }

    final records = <String, MemoryRecord>{};
    final order = <String>[];
    for (var index = 0; index < rawRecords.length; index++) {
      final entry = rawRecords[index];
      if (entry is! Map) {
        throw MemoryStoreFormatException('record $index is not an object');
      }
      final MemoryRecord record;
      try {
        record = MemoryRecord.fromJson(Map<String, Object?>.from(entry));
      } on FormatException catch (error) {
        throw MemoryStoreFormatException(
          'malformed record $index: ${error.message}',
        );
      } on Object {
        throw MemoryStoreFormatException(
          'malformed record $index: non-string keys',
        );
      }
      if (records.containsKey(record.id)) {
        throw MemoryStoreFormatException('duplicate record id "${record.id}"');
      }
      records[record.id] = record;
      order.add(record.id);
    }
    _records
      ..clear()
      ..addAll(records);
    _order
      ..clear()
      ..addAll(order);
  }

  /// Runs [action] after every earlier queued write settled.
  Future<T> _serialize<T>(Future<T> Function() action) {
    final completer = Completer<T>();
    final previous = _tail;
    _tail = completer.future.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    Future<void>.sync(() async {
      await previous;
      try {
        completer.complete(await action());
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    });
    return completer.future;
  }

  @override
  Future<void> save(MemoryRecord record) async {
    await init();
    await _serialize(() async {
      final nextRecords = Map<String, MemoryRecord>.of(_records);
      final nextOrder = List<String>.of(_order);
      final isNew = !nextRecords.containsKey(record.id);
      nextRecords[record.id] = record;
      if (isNew) nextOrder.add(record.id);
      final contents = _encodeWith(nextRecords, nextOrder);
      await _backend.writeSnapshot(contents);
      _records
        ..clear()
        ..addAll(nextRecords);
      _order
        ..clear()
        ..addAll(nextOrder);
    });
  }

  String _encodeWith(Map<String, MemoryRecord> records, List<String> order) =>
      jsonEncode(<String, Object?>{
        'schema': schema,
        'version': schemaVersion,
        'records': <Object?>[for (final id in order) records[id]!.toJson()],
      });

  @override
  Future<MemoryRecord?> find(String id) async {
    await init();
    return _records[id];
  }

  @override
  Future<List<MemoryRecord>> records() async {
    await init();
    return List<MemoryRecord>.unmodifiable(_order.map((id) => _records[id]!));
  }

  @override
  Future<void> clear() async {
    await init();
    await _serialize(() async {
      final empty = _encodeWith(
        const <String, MemoryRecord>{},
        const <String>[],
      );
      // The first write rotates the pre-clear snapshot into the last-known-good
      // backup; the second rotates the empty snapshot over that backup, so a
      // later corruption fallback cannot resurrect cleared notes.
      await _backend.writeSnapshot(empty);
      await _backend.writeSnapshot(empty);
      _records.clear();
      _order.clear();
    });
  }

  @override
  Future<void> flush() async {
    await init();
    await _serialize(() async {});
  }
}

/// JSON5 export and import of memory records (SPEC 10.3, SHOULD).
///
/// The exported document is JSON, which is valid JSON5, so it can be read by a
/// JSON5 parser and is deterministic. Import validates the document shape and
/// every record, rejects duplicate ids, and never silently skips malformed
/// data. Unknown extra fields are ignored for forward compatibility.
abstract final class MemoryJson5Codec {
  /// Serializes [records] as a JSON5-compatible document.
  static String export(List<MemoryRecord> records) =>
      const JsonEncoder.withIndent('  ').convert(<String, Object?>{
        'schema': DurableMemoryStore.schema,
        'version': DurableMemoryStore.schemaVersion,
        'records': <Object?>[for (final record in records) record.toJson()],
      });

  /// Parses and validates a document produced by [export] (or an equivalent
  /// JSON5 document with the same shape).
  ///
  /// Throws [MemoryStoreFormatException] for malformed input or an unsupported
  /// schema/version.
  static List<MemoryRecord> import(String source) {
    final Object? root;
    try {
      root = parse(source, origin: '<memory>').storedValue();
    } on Json5SourceException catch (error) {
      throw MemoryStoreFormatException('invalid JSON5: ${error.message}');
    }
    if (root is! Map) {
      throw const MemoryStoreFormatException(
        'the document root must be an object',
      );
    }
    final Map<String, Object?> document;
    try {
      document = Map<String, Object?>.from(root);
    } on Object {
      throw const MemoryStoreFormatException(
        'the document root has non-string keys',
      );
    }
    if (document['schema'] != DurableMemoryStore.schema) {
      throw const MemoryStoreFormatException('unknown schema');
    }
    if (document['version'] != DurableMemoryStore.schemaVersion) {
      throw MemoryStoreFormatException(
        'unsupported version ${document['version']}',
      );
    }
    final rawRecords = document['records'];
    if (rawRecords is! List) {
      throw const MemoryStoreFormatException('records is not a list');
    }
    final records = <MemoryRecord>[];
    final seen = <String>{};
    for (var index = 0; index < rawRecords.length; index++) {
      final entry = rawRecords[index];
      if (entry is! Map) {
        throw MemoryStoreFormatException('record $index is not an object');
      }
      final MemoryRecord record;
      try {
        record = MemoryRecord.fromJson(Map<String, Object?>.from(entry));
      } on FormatException catch (error) {
        throw MemoryStoreFormatException(
          'malformed record $index: ${error.message}',
        );
      } on Object {
        throw MemoryStoreFormatException(
          'malformed record $index: non-string keys',
        );
      }
      if (!seen.add(record.id)) {
        throw MemoryStoreFormatException('duplicate record id "${record.id}"');
      }
      records.add(record);
    }
    return List<MemoryRecord>.unmodifiable(records);
  }
}
