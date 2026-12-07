/// Persistence for the 12-word recovery key (proposal T3).
///
/// The recovery key is the user's only secret. It is stored as its OWN platform
/// document (`aiui.recovery-key`), separate from the `AppConfig` document, so it
/// can never be copied into an exported configuration. The API token is NOT
/// stored here: it is short-lived and re-obtained by re-signing.
///
/// The backend is a tiny injectable port; the platform constructors live behind
/// conditional imports, exactly like the existing `AppConfig` storage adapters.
/// On native builds the document is a file under the app-private data directory;
/// on Web it is a separate IndexedDB key. [RecoveryKeyStore.toString] never
/// renders the phrase.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

import 'mnemonic.dart';

import 'recovery_key_store_stub.dart'
    if (dart.library.io) 'recovery_key_store_io.dart'
    if (dart.library.js_interop) 'recovery_key_store_web.dart'
    as platform;

/// Schema version of the stored recovery-key document.
const int recoveryKeyDocumentVersion = 1;

/// IndexedDB namespace used by the Web adapter.
const String recoveryKeyNamespace = 'aiui';

/// Document id, deliberately different from `appConfigDocumentId`.
const String recoveryKeyDocumentId = 'aiui.recovery-key';

/// The minimal storage port behind [RecoveryKeyStore].
///
/// Implementations persist opaque document text. [read] returns `null` when
/// nothing is stored; a failure to reach the backend must throw, not report
/// absence.
abstract interface class RecoveryKeyBackend {
  /// Reads the stored document text, or `null` when absent.
  Future<String?> read();

  /// Stores [text] verbatim.
  Future<void> write(String text);

  /// Removes the stored document.
  Future<void> clear();
}

/// A typed recovery-key storage failure; never carries the phrase.
final class RecoveryKeyStoreException implements Exception {
  /// Creates a failure.
  const RecoveryKeyStoreException(this.code, this.message);

  /// Stable machine-readable code.
  final String code;

  /// Human-readable explanation; never contains the recovery phrase.
  final String message;

  @override
  String toString() => 'RecoveryKeyStoreException($code)';
}

/// Stores, loads and clears the 12-word recovery key.
final class RecoveryKeyStore {
  /// Creates a store over [backend].
  RecoveryKeyStore(this.backend);

  /// The underlying document port.
  final RecoveryKeyBackend backend;

  /// Loads the stored words, or `null` when no phrase is stored.
  ///
  /// Throws [RecoveryKeyStoreException] when the document or the phrase is
  /// corrupt; it never returns a partially valid key.
  Future<List<String>?> loadWords() async {
    final text = await backend.read();
    if (text == null || text.trim().isEmpty) return null;
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const RecoveryKeyStoreException(
        'invalid_document',
        'The stored recovery key is not valid JSON.',
      );
    }
    if (decoded is! Map) {
      throw const RecoveryKeyStoreException(
        'invalid_document',
        'The stored recovery key document is malformed.',
      );
    }
    final mnemonic = decoded['mnemonic'];
    if (mnemonic == null) return null;
    if (mnemonic is! String) {
      throw const RecoveryKeyStoreException(
        'invalid_document',
        'The stored recovery key has no valid phrase.',
      );
    }
    final words = mnemonic.trim().split(RegExp(r'\s+'));
    if (!validateMnemonic(words).isValid) {
      throw const RecoveryKeyStoreException(
        'invalid_mnemonic',
        'The stored recovery key is not a valid 12-word phrase.',
      );
    }
    return words;
  }

  /// Loads the stored phrase, or `null` when none is stored.
  Future<String?> loadPhrase() async {
    final words = await loadWords();
    return words == null ? null : mnemonicToString(words);
  }

  /// Saves [words] after validating them.
  ///
  /// Throws [RecoveryKeyStoreException] for an invalid phrase or a backend
  /// failure.
  Future<void> save(List<String> words) async {
    if (!validateMnemonic(words).isValid) {
      throw const RecoveryKeyStoreException(
        'invalid_mnemonic',
        'Only a complete, checksum-valid 12-word phrase can be stored.',
      );
    }
    final document = jsonEncode(<String, Object?>{
      'version': recoveryKeyDocumentVersion,
      'mnemonic': mnemonicToString(words),
    });
    await backend.write(document);
  }

  /// Saves [phrase] after validating it.
  Future<void> savePhrase(String phrase) {
    final trimmed = phrase.trim();
    final words = trimmed.isEmpty
        ? const <String>[]
        : trimmed.split(RegExp(r'\s+'));
    return save(words);
  }

  /// Removes the stored phrase.
  Future<void> clear() => backend.clear();

  /// Whether a valid phrase is currently stored.
  Future<bool> get isConfigured async => await loadWords() != null;

  @override
  String toString() => 'RecoveryKeyStore';
}

/// Adapter from an aiset storage port to [RecoveryKeyBackend].
///
/// The recovery-key document uses the same conditional-write contract as the
/// `AppConfig` document but is a distinct document id. A missing document is
/// reported as `null`; any other storage failure is wrapped in a typed
/// [RecoveryKeyStoreException].
final class AisetStorageRecoveryKeyBackend implements RecoveryKeyBackend {
  /// Creates a backend over [storage].
  AisetStorageRecoveryKeyBackend(this.storage);

  /// The underlying document adapter.
  final AisetStorage storage;

  @override
  Future<String?> read() async {
    try {
      final document = await storage.read();
      return document.sourceText;
    } on AisetFailure catch (failure) {
      if (failure.code == AisetErrorCode.notFound) return null;
      throw RecoveryKeyStoreException(
        'storage_error',
        'The recovery key document could not be read.',
      );
    } on Object {
      throw const RecoveryKeyStoreException(
        'storage_error',
        'The recovery key document could not be read.',
      );
    }
  }

  @override
  Future<void> write(String text) => _write(text);

  @override
  Future<void> clear() => _write('');

  Future<void> _write(String text) async {
    for (var attempt = 0; attempt < 2; attempt++) {
      String? revision;
      try {
        revision = (await storage.read()).revision;
      } on AisetFailure catch (failure) {
        if (failure.code != AisetErrorCode.notFound) {
          throw const RecoveryKeyStoreException(
            'storage_error',
            'The recovery key document could not be read.',
          );
        }
      } on Object {
        throw const RecoveryKeyStoreException(
          'storage_error',
          'The recovery key document could not be read.',
        );
      }

      if (revision == null) {
        final created = await storage.createIfAbsent(text);
        if (created.status == AisetCommitStatus.committed) return;
        final existing = created.revision;
        if (created.status == AisetCommitStatus.alreadyExists &&
            existing != null) {
          final result = await storage.compareAndSwap(
            expectedRevision: existing,
            sourceText: text,
          );
          if (result.status == AisetCommitStatus.committed) return;
          continue;
        }
      } else {
        final result = await storage.compareAndSwap(
          expectedRevision: revision,
          sourceText: text,
        );
        if (result.status == AisetCommitStatus.committed) return;
      }
    }
    throw const RecoveryKeyStoreException(
      'storage_error',
      'The recovery key document could not be stored.',
    );
  }
}

/// Creates the platform recovery-key store.
///
/// Native: a file under the app-private data directory (`AIUI_RECOVERY_KEY_FILE`
/// overrides the path). Web: a dedicated IndexedDB document. A build with no
/// backend throws.
RecoveryKeyStore createPlatformRecoveryKeyStore({String? filePath}) =>
    platform.createPlatformRecoveryKeyStore(filePath: filePath);
