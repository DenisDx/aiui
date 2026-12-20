/// Whole-config synchronization by content hash and server `updated_at`.
///
/// The server copy of the whole configuration lives in the account file store
/// at [serverSettingsFileKey]. All comparison happens against metadata kept
/// outside the configuration ([ConfigSyncStore]) and the server's own
/// timestamps/revisions:
///
/// - `local_dirty`: the hash of the current exported plaintext differs from
///   the last synced local hash;
/// - `server_changed`: the server file `revision` (its content hash) differs
///   from the saved revision.
///
/// The [sync] decision table:
/// 1. no origin/token or server unreachable → nothing;
/// 2. no `app_settings` file on the server → `configStored = false`, nothing;
/// 3. clean + server unchanged → nothing;
/// 4. clean + server changed → silently download and load the server copy;
/// 5. dirty + server unchanged → upload only when [configStored] is true;
/// 6. dirty + server changed → publish a pending [ConfigSyncConflict].
///
/// The conflict popup resolves through [takeServer] (also [dismiss]) or
/// [replaceServer]. Writes always use the server revision as the CAS token.
// The public constructor parameter names seed private fields with different
// names, so initializing formals cannot carry them.
// ignore_for_file: prefer_initializing_formals
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/foundation.dart' show ChangeNotifier;
import 'package:pointycastle/digests/sha256.dart';

import '../server/aiui_server_client.dart';
import '../server/server_models.dart';
import '../tools/http_client.dart';
import 'app_config_runtime.dart';
import 'config_sync_store.dart';

/// Fixed server file-store key of the whole client configuration.
const String serverSettingsFileKey = 'app_settings';

/// Outcome category of a [ConfigSyncState] operation.
enum ConfigSyncStatus {
  /// Nothing was attempted (no server/token, busy, or unreachable server).
  skipped,

  /// No `app_settings` file exists on the server.
  noFile,

  /// Local and server copies are already in sync.
  unchanged,

  /// The server copy was downloaded and loaded.
  adopted,

  /// The local configuration was uploaded.
  uploaded,

  /// Local edits were kept because `configStored` is false.
  deferred,

  /// Both sides changed; a [ConfigSyncConflict] is pending.
  conflict,

  /// The operation failed; [ConfigSyncResult.error]/[ConfigSyncResult.message]
  /// explains why.
  failed,
}

/// Result of one [ConfigSyncState] operation.
final class ConfigSyncResult {
  /// Creates a result.
  const ConfigSyncResult(this.status, {this.error, this.message});

  /// The outcome category.
  final ConfigSyncStatus status;

  /// The typed server error, when one caused the result.
  final AiuiServerException? error;

  /// English failure detail, or `null`.
  final String? message;

  /// Whether the configuration was replaced by the server copy.
  bool get adopted => status == ConfigSyncStatus.adopted;

  /// Whether the configuration was uploaded.
  bool get uploaded => status == ConfigSyncStatus.uploaded;

  /// Whether the operation did not complete successfully.
  bool get failed => status == ConfigSyncStatus.failed;
}

/// A server/local conflict awaiting the popup resolution.
final class ConfigSyncConflict {
  /// Creates a pending conflict.
  const ConfigSyncConflict({
    required this.serverSource,
    required this.serverRevision,
    this.serverUpdatedAt,
  });

  /// Standard base64 of the server file bytes.
  final String serverSource;

  /// The server file revision (its content hash).
  final String serverRevision;

  /// The server `updated_at` in epoch milliseconds, when reported.
  final int? serverUpdatedAt;
}

/// Outcome of loading text into the local configuration.
final class ConfigSyncLoadOutcome {
  /// Creates a load outcome.
  const ConfigSyncLoadOutcome({required this.stored, this.failureMessage});

  /// Whether the text was stored as the current configuration.
  final bool stored;

  /// English failure detail, or `null`.
  final String? failureMessage;
}

/// SHA-256 content hash of plaintext configuration text.
///
/// The `sha256:` prefix matches the server file store's revision form, so a
/// local hash and a server content hash compare by the same representation.
String configSyncHash(String text) {
  final digest = SHA256Digest().process(
    Uint8List.fromList(utf8.encode(text)),
  );
  final buffer = StringBuffer('sha256:');
  for (final byte in digest) {
    buffer.write(byte.toRadixString(16).padLeft(2, '0'));
  }
  return buffer.toString();
}

/// Holds the in-memory `configStored` flag, pending conflict and sync logic.
final class ConfigSyncState extends ChangeNotifier {
  /// Creates the sync service.
  ///
  /// [controller] is the config controller; [exportText] and [loadText]
  /// optionally replace its export/load calls (tests or embedding). The
  /// server origin/token are resolved on every call. A caller may pass
  /// [resolveClient] instead to supply an already-built client.
  ConfigSyncState({
    AppConfigController? controller,
    AppConfigController? Function()? resolveController,
    Future<String?> Function()? exportText,
    Future<ConfigSyncLoadOutcome> Function(String text)? loadText,
    required this.store,
    this.fileName = serverSettingsFileKey,
    Uri? Function()? resolveOrigin,
    String? Function()? resolveApiToken,
    HttpClientPort? httpClient,
    AiuiServerClient? Function()? resolveClient,
    this.timeout = aiuiServerRequestTimeout,
  }) : _controller = controller,
       _resolveController = resolveController,
       _exportText = exportText,
       _loadText = loadText,
       _resolveOrigin = resolveOrigin,
       _resolveApiToken = resolveApiToken,
       _httpClient = httpClient,
       _resolveClient = resolveClient;

  /// The external metadata store.
  final ConfigSyncStore store;

  /// Server file key (normally [serverSettingsFileKey]).
  final String fileName;

  /// Deadline for one HTTP exchange.
  final Duration timeout;

  final AppConfigController? _controller;
  final AppConfigController? Function()? _resolveController;
  final Future<String?> Function()? _exportText;
  final Future<ConfigSyncLoadOutcome> Function(String text)? _loadText;
  final Uri? Function()? _resolveOrigin;
  final String? Function()? _resolveApiToken;
  final HttpClientPort? _httpClient;
  final AiuiServerClient? Function()? _resolveClient;

  bool _configStored = false;
  bool _busy = false;
  bool _disposed = false;
  ConfigSyncConflict? _pendingConflict;
  ConfigSyncResult? _lastResult;

  /// In-memory flag: false at startup, true after a successful upload or load.
  bool get configStored => _configStored;

  /// Whether an operation is in flight.
  bool get busy => _busy;

  /// The conflict awaiting popup resolution, or `null`.
  ConfigSyncConflict? get pendingConflict => _pendingConflict;

  /// The last operation result, or `null` before the first operation.
  ConfigSyncResult? get lastResult => _lastResult;

  /// Whether a server client and config content source are available.
  bool get available => _hasContent && _client() != null;

  AppConfigController? get _currentController =>
      _resolveController?.call() ?? _controller;

  bool get _hasContent =>
      _currentController != null ||
      (_exportText != null && _loadText != null);

  /// Runs the sync decision table.
  Future<ConfigSyncResult> sync() async {
    if (_busy) return const ConfigSyncResult(ConfigSyncStatus.skipped);
    if (!_hasContent) return const ConfigSyncResult(ConfigSyncStatus.skipped);
    final client = _client();
    if (client == null) return const ConfigSyncResult(ConfigSyncStatus.skipped);
    _busy = true;
    _notify();
    ConfigSyncResult result;
    try {
      result = await _syncWithClient(client);
    } on Object catch (error) {
      result = ConfigSyncResult(
        ConfigSyncStatus.failed,
        error: error is AiuiServerException ? error : null,
        message: error is AiuiServerException
            ? error.message
            : 'The configuration could not be synchronized.',
      );
    } finally {
      _busy = false;
    }
    _lastResult = result;
    _notify();
    return result;
  }

  Future<ConfigSyncResult> _syncWithClient(AiuiServerClient client) async {
    final metadata = await _loadMetadata();
    final text = await _export();
    if (text == null) {
      return const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The configuration could not be exported.',
      );
    }
    final currentHash = configSyncHash(text);
    List<ServerFileInfo> files;
    try {
      files = await client.fetchFiles();
    } on AiuiServerException catch (error) {
      if (_isMissingFile(error)) {
        _configStored = false;
        return ConfigSyncResult(ConfigSyncStatus.noFile, error: error);
      }
      return ConfigSyncResult(
        ConfigSyncStatus.skipped,
        error: error,
        message: error.message,
      );
    }
    ServerFileInfo? info;
    for (final file in files) {
      if (file.key == fileName) {
        info = file;
        break;
      }
    }
    if (info == null) {
      _configStored = false;
      return const ConfigSyncResult(ConfigSyncStatus.noFile);
    }

    final savedHash = metadata.savedLocalHash;
    final localDirty =
        savedHash != null && savedHash.isNotEmpty && savedHash != currentHash;
    final serverChanged = info.revision != metadata.savedRevision;

    if (!localDirty && !serverChanged) {
      return const ConfigSyncResult(ConfigSyncStatus.unchanged);
    }
    if (!localDirty && serverChanged) {
      final ServerFileDocument file;
      try {
        file = await client.fetchFile(fileName);
      } on AiuiServerException catch (error) {
        if (_isMissingFile(error)) {
          _configStored = false;
          return ConfigSyncResult(ConfigSyncStatus.noFile, error: error);
        }
        rethrow;
      }
      return _adoptFile(file, fallbackUpdatedAt: info.updatedAt);
    }
    if (localDirty && !serverChanged) {
      if (!_configStored) {
        return const ConfigSyncResult(ConfigSyncStatus.deferred);
      }
      return _upload(
        client,
        text,
        currentHash,
        expectedRevision: info.revision,
      );
    }
    final ServerFileDocument file;
    try {
      file = await client.fetchFile(fileName);
    } on AiuiServerException catch (error) {
      if (_isMissingFile(error)) {
        _configStored = false;
        return ConfigSyncResult(ConfigSyncStatus.noFile, error: error);
      }
      rethrow;
    }
    _pendingConflict = ConfigSyncConflict(
      serverSource: file.source,
      serverRevision: file.revision,
      serverUpdatedAt: file.updatedAt ?? info.updatedAt,
    );
    return const ConfigSyncResult(ConfigSyncStatus.conflict);
  }

  /// Explicit "save configuration to server" action.
  ///
  /// Fetches the current server revision for the CAS token, uploads the
  /// exported local configuration and records the resulting metadata.
  Future<bool> saveNow() async {
    if (_busy) return false;
    if (!_hasContent) return false;
    final client = _client();
    if (client == null) return false;
    _busy = true;
    _notify();
    var result = const ConfigSyncResult(ConfigSyncStatus.failed);
    try {
      final text = await _export();
      if (text == null) {
        result = const ConfigSyncResult(
          ConfigSyncStatus.failed,
          message: 'The configuration could not be exported.',
        );
        return false;
      }
      final hash = configSyncHash(text);
      String? expectedRevision;
      try {
        final file = await client.fetchFile(fileName);
        expectedRevision = file.revision;
      } on AiuiServerException catch (error) {
        if (_isMissingFile(error)) {
          expectedRevision = null;
        } else {
          rethrow;
        }
      }
      result = await _upload(
        client,
        text,
        hash,
        expectedRevision: expectedRevision,
      );
      return result.status == ConfigSyncStatus.uploaded;
    } on AiuiServerException catch (error) {
      result = ConfigSyncResult(
        ConfigSyncStatus.failed,
        error: error,
        message: error.message,
      );
      return false;
    } on Object {
      result = const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The configuration could not be stored on the server.',
      );
      return false;
    } finally {
      _lastResult = result;
      _busy = false;
      _notify();
    }
  }

  /// Explicit "restore settings from server" action.
  Future<bool> loadNow() async {
    if (_busy) return false;
    if (!_hasContent) return false;
    final client = _client();
    if (client == null) return false;
    _busy = true;
    _notify();
    var result = const ConfigSyncResult(ConfigSyncStatus.failed);
    try {
      final file = await client.fetchFile(fileName);
      result = await _adoptFile(file);
      return result.status == ConfigSyncStatus.adopted;
    } on AiuiServerException catch (error) {
      if (_isMissingFile(error)) {
        _configStored = false;
        result = ConfigSyncResult(ConfigSyncStatus.noFile, error: error);
      } else {
        result = ConfigSyncResult(
          ConfigSyncStatus.failed,
          error: error,
          message: error.message,
        );
      }
      return false;
    } on Object {
      result = const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The configuration could not be loaded from the server.',
      );
      return false;
    } finally {
      _lastResult = result;
      _busy = false;
      _notify();
    }
  }

  /// Resolves the pending conflict by adopting the server copy.
  Future<bool> takeServer() async {
    final conflict = _pendingConflict;
    if (conflict == null || _busy) return false;
    _busy = true;
    _notify();
    var result = const ConfigSyncResult(ConfigSyncStatus.failed);
    try {
      final text = utf8.decode(base64Decode(conflict.serverSource));
      final outcome = await _load(text);
      if (!outcome.stored) {
        result = ConfigSyncResult(
          ConfigSyncStatus.failed,
          message:
              outcome.failureMessage ??
              'The configuration could not be loaded from the server.',
        );
        return false;
      }
      final hash = await _hashCurrentOr(text);
      await store.save(
        ConfigSyncMetadata(
          savedRevision: conflict.serverRevision,
          savedUpdatedAt: conflict.serverUpdatedAt,
          savedLocalHash: hash,
        ),
      );
      _configStored = true;
      _pendingConflict = null;
      result = const ConfigSyncResult(ConfigSyncStatus.adopted);
      return true;
    } on Object {
      result = const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The configuration could not be loaded from the server.',
      );
      return false;
    } finally {
      _lastResult = result;
      _busy = false;
      _notify();
    }
  }

  /// Dismissing the conflict popup takes the server copy.
  Future<bool> dismiss() => takeServer();

  /// Resolves the pending conflict by overwriting the server copy.
  Future<bool> replaceServer() async {
    final conflict = _pendingConflict;
    if (conflict == null || _busy) return false;
    if (!_hasContent) return false;
    final client = _client();
    if (client == null) return false;
    _busy = true;
    _notify();
    var result = const ConfigSyncResult(ConfigSyncStatus.failed);
    try {
      final text = await _export();
      if (text == null) {
        result = const ConfigSyncResult(
          ConfigSyncStatus.failed,
          message: 'The configuration could not be exported.',
        );
        return false;
      }
      result = await _upload(
        client,
        text,
        configSyncHash(text),
        expectedRevision: conflict.serverRevision,
      );
      return result.status == ConfigSyncStatus.uploaded;
    } on AiuiServerException catch (error) {
      result = ConfigSyncResult(
        ConfigSyncStatus.failed,
        error: error,
        message: error.message,
      );
      return false;
    } on Object {
      result = const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The configuration could not be stored on the server.',
      );
      return false;
    } finally {
      _lastResult = result;
      _busy = false;
      _notify();
    }
  }

  Future<ConfigSyncResult> _adoptFile(
    ServerFileDocument file, {
    int? fallbackUpdatedAt,
  }) async {
    final String text;
    try {
      text = utf8.decode(base64Decode(file.source));
    } on Object {
      return const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The server copy could not be decoded.',
      );
    }
    final outcome = await _load(text);
    if (!outcome.stored) {
      return ConfigSyncResult(
        ConfigSyncStatus.failed,
        message:
            outcome.failureMessage ??
            'The configuration could not be loaded from the server.',
      );
    }
    final hash = await _hashCurrentOr(text);
    try {
      await store.save(
        ConfigSyncMetadata(
          savedRevision: file.revision,
          savedUpdatedAt: file.updatedAt ?? fallbackUpdatedAt,
          savedLocalHash: hash,
        ),
      );
    } on Object {
      return const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The sync metadata could not be stored.',
      );
    }
    _configStored = true;
    _pendingConflict = null;
    return const ConfigSyncResult(ConfigSyncStatus.adopted);
  }

  Future<ConfigSyncResult> _upload(
    AiuiServerClient client,
    String text,
    String hash, {
    required String? expectedRevision,
  }) async {
    final revision = await _putWithConflict(client, text, expectedRevision);
    if (revision == null) {
      return const ConfigSyncResult(ConfigSyncStatus.conflict);
    }
    final updatedAt = await _lookupUpdatedAt(client, revision);
    try {
      await store.save(
        ConfigSyncMetadata(
          savedRevision: revision,
          savedUpdatedAt: updatedAt,
          savedLocalHash: hash,
        ),
      );
    } on Object {
      return const ConfigSyncResult(
        ConfigSyncStatus.failed,
        message: 'The sync metadata could not be stored.',
      );
    }
    _configStored = true;
    _pendingConflict = null;
    return const ConfigSyncResult(ConfigSyncStatus.uploaded);
  }

  /// Uploads and returns the new revision, or `null` after publishing a
  /// conflict when the server CAS rejects the write.
  Future<String?> _putWithConflict(
    AiuiServerClient client,
    String text,
    String? expectedRevision,
  ) async {
    try {
      return await client.putFile(
        fileName,
        base64Encode(utf8.encode(text)),
        expectedRevision: expectedRevision,
      );
    } on AiuiServerException catch (error) {
      if (!_isConflict(error)) rethrow;
      final ServerFileDocument file = await client.fetchFile(fileName);
      _pendingConflict = ConfigSyncConflict(
        serverSource: file.source,
        serverRevision: file.revision,
        serverUpdatedAt: file.updatedAt,
      );
      return null;
    }
  }

  Future<int?> _lookupUpdatedAt(
    AiuiServerClient client,
    String revision,
  ) async {
    try {
      final files = await client.fetchFiles();
      for (final file in files) {
        if (file.key == fileName && file.revision == revision) {
          return file.updatedAt;
        }
      }
    } on Object {
      // A metadata refresh failure never invalidates a stored upload.
    }
    return null;
  }

  Future<ConfigSyncMetadata> _loadMetadata() async {
    try {
      return await store.load();
    } on Object {
      // Corrupt local metadata is treated as an absent baseline.
      return ConfigSyncMetadata.empty;
    }
  }

  Future<String?> _export() async {
    final override = _exportText;
    if (override != null) return override();
    final controller = _currentController;
    if (controller == null) return null;
    try {
      final export = await controller.export();
      return export.sourceText;
    } on Object {
      return null;
    }
  }

  Future<ConfigSyncLoadOutcome> _load(String text) async {
    final override = _loadText;
    if (override != null) return override(text);
    final controller = _currentController;
    if (controller == null) {
      return const ConfigSyncLoadOutcome(
        stored: false,
        failureMessage: 'The configuration is unavailable.',
      );
    }
    final result = await controller.loadText(text);
    return ConfigSyncLoadOutcome(
      stored: result.stored,
      failureMessage: result.failureMessage,
    );
  }

  Future<String> _hashCurrentOr(String fallbackText) async {
    final text = await _export();
    return configSyncHash(text ?? fallbackText);
  }

  AiuiServerClient? _client() {
    final override = _resolveClient?.call();
    if (override != null) return override;
    final origin = _resolveOrigin?.call();
    final token = _resolveApiToken?.call()?.trim();
    final http = _httpClient;
    if (origin == null || token == null || token.isEmpty || http == null) {
      return null;
    }
    try {
      return AiuiServerClient(
        origin: origin,
        apiToken: token,
        httpClient: http,
        timeout: timeout,
      );
    } on ArgumentError {
      return null;
    }
  }

  static bool _isMissingFile(AiuiServerException error) =>
      error.code == 'FILE_EMPTY' || error.statusCode == 404;

  static bool _isConflict(AiuiServerException error) =>
      error.code == 'REVISION_CONFLICT' || error.statusCode == 409;

  void _notify() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }
}
