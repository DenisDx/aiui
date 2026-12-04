/// Shared Web IndexedDB snapshot backend (SPEC 10.2, decision 5).
///
/// Used by the task store and the memory store. It uses only
/// `dart:js_interop` (standard library, no hosted package) and keeps one JSON
/// document plus a last-known-good backup, so the durable store base classes own
/// ordering, corruption fallback and publication.
///
/// One database (default `aiui`) and one object store hold the snapshot and its
/// backup under configurable keys. Writes happen in one readwrite transaction;
/// the future completes on the transaction's `complete` event (the IndexedDB
/// commit point), never on a bare request success. Readwrite transactions on
/// one object store are serialized by the platform, and the durable base classes
/// also serialize their own writes.
///
/// **Single-writer.** One store instance per database is supported. Two tabs
/// using the same database are last-writer-wins and are NOT supported; there is
/// no cross-tab merge (Stage 1 contract, tracked future item).
///
/// The adapter is compiled into the Web build; browser runtime verification is
/// deferred to the UI test step.
library;

import 'dart:async';
import 'dart:js_interop';

import 'package:aiui_core/aiui_core.dart';

/// IndexedDB-backed [SnapshotBackend].
final class IndexedDbSnapshotBackend implements SnapshotBackend {
  /// Creates a backend for [storeName] in [databaseName].
  IndexedDbSnapshotBackend({
    this.databaseName = 'aiui',
    required this.storeName,
    this.snapshotKey = 'snapshot',
    this.backupKey = 'snapshot.backup',
  });

  /// IndexedDB database name.
  final String databaseName;

  /// Object store name.
  final String storeName;

  /// Key of the primary snapshot.
  final String snapshotKey;

  /// Key of the last-known-good backup.
  final String backupKey;

  static const int _databaseVersion = 1;

  Future<_IdbDatabase>? _databaseFuture;

  Future<_IdbDatabase> _open() => _databaseFuture ??= _openDatabase();

  Future<_IdbDatabase> _openDatabase() async {
    final factoryObject = _indexedDbFactory;
    if (factoryObject == null) {
      throw StateError(
        'window.indexedDB is unavailable in this context; the store '
        'cannot be opened',
      );
    }
    final factory = _IdbFactory._(factoryObject);
    final _IdbOpenRequest request;
    try {
      request = factory.open(databaseName, _databaseVersion);
    } on Object catch (error) {
      throw StateError('window.indexedDB.open failed: $error');
    }
    final completer = Completer<_IdbDatabase>();
    request.onupgradeneeded = ((JSAny? _) {
      try {
        final database = _IdbDatabase._(request.result! as JSObject);
        if (!database.objectStoreNames.contains(storeName)) {
          database.createObjectStore(storeName);
        }
      } catch (error, stackTrace) {
        if (!completer.isCompleted) {
          completer.completeError(error, stackTrace);
        }
      }
    }).toJS;
    request.onsuccess = ((JSAny? _) {
      if (completer.isCompleted) return;
      try {
        completer.complete(_IdbDatabase._(request.result! as JSObject));
      } catch (error, stackTrace) {
        completer.completeError(error, stackTrace);
      }
    }).toJS;
    request.onerror = ((JSAny? _) {
      if (completer.isCompleted) return;
      completer.completeError(
        StateError(
          'opening IndexedDB "$databaseName" failed '
          '(${_describe(request.error)})',
        ),
      );
    }).toJS;
    return completer.future;
  }

  @override
  Future<String?> readSnapshot() => _read(snapshotKey);

  @override
  Future<String?> readBackup() => _read(backupKey);

  Future<String?> _read(String key) async {
    final database = await _open();
    final transaction = database.transaction(storeName.toJS, 'readonly');
    final request = transaction.objectStore(storeName).get(key.toJS);
    final completer = Completer<String?>();
    request.onsuccess = ((JSAny? _) {
      if (completer.isCompleted) return;
      final result = request.result;
      if (result == null || result.isUndefinedOrNull) {
        completer.complete(null);
        return;
      }
      final value = result;
      if (value.isA<JSString>()) {
        completer.complete((value as JSString).toDart);
        return;
      }
      completer.completeError(
        StateError('the stored snapshot "$key" is not a string'),
      );
    }).toJS;
    request.onerror = ((JSAny? _) {
      if (completer.isCompleted) return;
      completer.completeError(
        StateError(
          'reading snapshot "$key" failed (${_describe(request.error)})',
        ),
      );
    }).toJS;
    return completer.future;
  }

  @override
  Future<void> writeSnapshot(String contents) async {
    final database = await _open();
    final transaction = database.transaction(storeName.toJS, 'readwrite');
    final store = transaction.objectStore(storeName);
    final done = Completer<void>();
    transaction.oncomplete = ((JSAny? _) {
      if (!done.isCompleted) done.complete();
    }).toJS;
    transaction.onabort = ((JSAny? _) {
      if (done.isCompleted) return;
      done.completeError(
        StateError(
          'writing the snapshot was aborted (${_describe(transaction.error)})',
        ),
      );
    }).toJS;

    final previousRequest = store.get(snapshotKey.toJS);
    previousRequest.onsuccess = ((JSAny? _) {
      try {
        final previous = previousRequest.result;
        if (previous != null && !previous.isUndefinedOrNull) {
          store.put(previous, backupKey.toJS);
        }
        store.put(contents.toJS, snapshotKey.toJS);
      } catch (error, stackTrace) {
        try {
          transaction.abort();
        } on Object {
          // Already finished; the abort handler reports or the commit stands.
        }
        if (!done.isCompleted) done.completeError(error, stackTrace);
      }
    }).toJS;
    previousRequest.onerror = ((JSAny? _) {
      try {
        transaction.abort();
      } on Object {
        // See above.
      }
    }).toJS;
    await done.future;
  }

  @override
  Future<void> restoreSnapshot(String contents) async {
    final database = await _open();
    final transaction = database.transaction(storeName.toJS, 'readwrite');
    final store = transaction.objectStore(storeName);
    final done = Completer<void>();
    transaction.oncomplete = ((JSAny? _) {
      if (!done.isCompleted) done.complete();
    }).toJS;
    transaction.onabort = ((JSAny? _) {
      if (done.isCompleted) return;
      done.completeError(
        StateError(
          'restoring the snapshot was aborted '
          '(${_describe(transaction.error)})',
        ),
      );
    }).toJS;
    try {
      // Replace the primary only; the verified backup is left untouched.
      store.put(contents.toJS, snapshotKey.toJS);
    } catch (error, stackTrace) {
      try {
        transaction.abort();
      } on Object {
        // Already finished; the abort handler reports or the commit stands.
      }
      if (!done.isCompleted) done.completeError(error, stackTrace);
    }
    await done.future;
  }
}

String _describe(_IdbException? error) =>
    error == null ? 'unknown error' : '${error.name}: ${error.message}';

@JS('indexedDB')
external JSObject? get _indexedDbFactory;

extension type _IdbException._(JSObject _) implements JSObject {
  external String get name;
  external String get message;
}

extension type _IdbRequest._(JSObject _) implements JSObject {
  external JSAny? get result;
  external _IdbException? get error;
  external set onsuccess(JSFunction? value);
  external set onerror(JSFunction? value);
}

extension type _IdbOpenRequest._(JSObject _) implements _IdbRequest, JSObject {
  external set onupgradeneeded(JSFunction? value);
}

extension type _IdbDomStringList._(JSObject _) implements JSObject {
  external bool contains(String value);
}

extension type _IdbObjectStore._(JSObject _) implements JSObject {
  external _IdbRequest get(JSAny key);
  external _IdbRequest put(JSAny? value, JSAny key);
}

extension type _IdbTransaction._(JSObject _) implements JSObject {
  external _IdbObjectStore objectStore(String name);
  external _IdbException? get error;
  external void abort();
  external set oncomplete(JSFunction? value);
  external set onabort(JSFunction? value);
}

extension type _IdbDatabase._(JSObject _) implements JSObject {
  external _IdbDomStringList get objectStoreNames;
  external _IdbObjectStore createObjectStore(String name);
  external _IdbTransaction transaction(JSAny storeNames, [String mode]);
}

extension type _IdbFactory._(JSObject _) implements JSObject {
  external _IdbOpenRequest open(String name, [int version]);
}
