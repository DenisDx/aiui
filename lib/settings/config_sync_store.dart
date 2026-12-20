/// Persistence for the whole-config sync metadata (proposal P2).
///
/// The sync metadata lives in its own platform document
/// (`aiui.config-sync`), outside the `AppConfig`, so it can never be exported
/// with the configuration. It records the server file revision (the content
/// hash of the encrypted file), the server `updated_at` in ms, and the SHA-256
/// of the current plaintext configuration.
///
/// The backend is a tiny injectable port with the same conditional-import
/// platform adapters as the recovery-key store: a native file under the
/// app-private data directory, a dedicated IndexedDB document on Web, or a
/// throwing stub elsewhere.
library;

import 'dart:convert';

import 'package:aiset_core/aiset_core.dart';

import 'config_sync_store_stub.dart'
    if (dart.library.io) 'config_sync_store_io.dart'
    if (dart.library.js_interop) 'config_sync_store_web.dart'
    as platform;

/// Schema version of the stored sync-metadata document.
const int configSyncDocumentVersion = 1;

/// IndexedDB namespace used by the Web adapter.
const String configSyncNamespace = 'aiui';

/// Document id, deliberately different from `appConfigDocumentId`.
const String configSyncDocumentId = 'aiui.config-sync';

/// The immutable metadata kept outside the configuration.
final class ConfigSyncMetadata {
  /// Creates sync metadata; absent fields are `null`.
  const ConfigSyncMetadata({
    this.savedRevision,
    this.savedUpdatedAt,
    this.savedLocalHash,
  });

  /// Empty metadata: no server copy has been observed yet.
  static const ConfigSyncMetadata empty = ConfigSyncMetadata();

  /// The server file revision (content hash) last written or adopted.
  final String? savedRevision;

  /// The server `updated_at` in epoch milliseconds last observed.
  final int? savedUpdatedAt;

  /// SHA-256 of the plaintext configuration at the last sync.
  final String? savedLocalHash;

  /// Returns a copy with the supplied fields replaced.
  ConfigSyncMetadata copyWith({
    String? savedRevision,
    int? savedUpdatedAt,
    String? savedLocalHash,
  }) => ConfigSyncMetadata(
    savedRevision: savedRevision ?? this.savedRevision,
    savedUpdatedAt: savedUpdatedAt ?? this.savedUpdatedAt,
    savedLocalHash: savedLocalHash ?? this.savedLocalHash,
  );

  @override
  bool operator ==(Object other) =>
      other is ConfigSyncMetadata &&
      other.savedRevision == savedRevision &&
      other.savedUpdatedAt == savedUpdatedAt &&
      other.savedLocalHash == savedLocalHash;

  @override
  int get hashCode =>
      Object.hash(savedRevision, savedUpdatedAt, savedLocalHash);

  @override
  String toString() =>
      'ConfigSyncMetadata(savedRevision: $savedRevision, '
      'savedUpdatedAt: $savedUpdatedAt, '
      'savedLocalHash: $savedLocalHash)';
}

/// The minimal storage port behind [ConfigSyncStore].
///
/// Implementations persist opaque document text. [read] returns `null` when
/// nothing is stored; a failure to reach the backend must throw, not report
/// absence.
abstract interface class ConfigSyncBackend {
  /// Reads the stored document text, or `null` when absent.
  Future<String?> read();

  /// Stores [text] verbatim.
  Future<void> write(String text);

  /// Removes the stored document.
  Future<void> clear();
}

/// A typed sync-metadata storage failure.
final class ConfigSyncStoreException implements Exception {
  /// Creates a failure.
  const ConfigSyncStoreException(this.code, this.message);

  /// Stable machine-readable code.
  final String code;

  /// Human-readable explanation.
  final String message;

  @override
  String toString() => 'ConfigSyncStoreException($code)';
}

/// Reads and writes the sync metadata document.
final class ConfigSyncStore {
  /// Creates a store over [backend].
  ConfigSyncStore(this.backend);

  /// The underlying document port.
  final ConfigSyncBackend backend;

  /// Loads the stored metadata, or [ConfigSyncMetadata.empty] when absent.
  ///
  /// Throws [ConfigSyncStoreException] when the document is corrupt.
  Future<ConfigSyncMetadata> load() async {
    final text = await backend.read();
    if (text == null || text.trim().isEmpty) return ConfigSyncMetadata.empty;
    Object? decoded;
    try {
      decoded = jsonDecode(text);
    } on FormatException {
      throw const ConfigSyncStoreException(
        'invalid_document',
        'The stored config sync metadata is not valid JSON.',
      );
    }
    if (decoded is! Map) {
      throw const ConfigSyncStoreException(
        'invalid_document',
        'The stored config sync metadata is malformed.',
      );
    }
    final revision = decoded['revision'];
    final updatedAt = decoded['updated_at'];
    final localHash = decoded['local_hash'];
    return ConfigSyncMetadata(
      savedRevision: revision is String && revision.trim().isNotEmpty
          ? revision.trim()
          : null,
      savedUpdatedAt: updatedAt is int
          ? updatedAt
          : updatedAt is String
          ? int.tryParse(updatedAt)
          : null,
      savedLocalHash: localHash is String && localHash.trim().isNotEmpty
          ? localHash.trim()
          : null,
    );
  }

  /// Saves [metadata] as the sync metadata document.
  Future<void> save(ConfigSyncMetadata metadata) async {
    final document = jsonEncode(<String, Object?>{
      'version': configSyncDocumentVersion,
      'revision': metadata.savedRevision,
      'updated_at': metadata.savedUpdatedAt,
      'local_hash': metadata.savedLocalHash,
    });
    await backend.write(document);
  }

  /// Removes the stored metadata document.
  Future<void> clear() => backend.clear();
}

/// Adapter from an aiset storage port to [ConfigSyncBackend].
///
/// Uses the same conditional-write contract as the `AppConfig` document but
/// is a distinct document id. A missing document is reported as `null`; any
/// other storage failure is wrapped in [ConfigSyncStoreException].
final class AisetStorageConfigSyncBackend implements ConfigSyncBackend {
  /// Creates a backend over [storage].
  AisetStorageConfigSyncBackend(this.storage);

  /// The underlying document adapter.
  final AisetStorage storage;

  @override
  Future<String?> read() async {
    try {
      final document = await storage.read();
      return document.sourceText;
    } on AisetFailure catch (failure) {
      if (failure.code == AisetErrorCode.notFound) return null;
      throw const ConfigSyncStoreException(
        'storage_error',
        'The config sync metadata could not be read.',
      );
    } on Object {
      throw const ConfigSyncStoreException(
        'storage_error',
        'The config sync metadata could not be read.',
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
          throw const ConfigSyncStoreException(
            'storage_error',
            'The config sync metadata could not be read.',
          );
        }
      } on Object {
        throw const ConfigSyncStoreException(
          'storage_error',
          'The config sync metadata could not be read.',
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
    throw const ConfigSyncStoreException(
      'storage_error',
      'The config sync metadata could not be stored.',
    );
  }
}

/// Ephemeral in-memory backend for tests, embedding and fallback screens.
final class InMemoryConfigSyncBackend implements ConfigSyncBackend {
  /// Creates a backend holding [initialText] when supplied.
  InMemoryConfigSyncBackend({String? initialText}) : _text = initialText;

  String? _text;

  /// The stored document text, or `null` when absent.
  String? get text => _text;

  @override
  Future<String?> read() async => _text;

  @override
  Future<void> write(String text) async {
    _text = text;
  }

  @override
  Future<void> clear() async {
    _text = null;
  }
}

/// Creates the platform sync-metadata store.
///
/// Native: a file under the app-private data directory
/// (`AIUI_CONFIG_SYNC_FILE` overrides the path). Web: a dedicated IndexedDB
/// document. A build with no backend throws.
ConfigSyncStore createPlatformConfigSyncStore({String? filePath}) =>
    platform.createPlatformConfigSyncStore(filePath: filePath);
