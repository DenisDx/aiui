/// Versioned sync of the `server_config` branch with `/api/v1/config`.
///
/// The server config lives in the root `server_config` branch of the one
/// `AppConfig`. Its content (`nodes`, `codices`, `selection`, future keys) is
/// exactly what a sync uploads; three reserved names are client metadata and
/// are never sent:
///
/// - `revision` — the server layer revision (CAS token) from the last
///   successful read/write;
/// - `saved_at` — the server's last-modified time in ms (display only); the
///   client clock is used only when the server reports no `updated_at`;
/// - `dirty` — unsynced local edits.
///
/// **Dirty flag choice.** The flag is a persisted boolean inside the free-form
/// `server_config` object rather than a content comparison: the user edits the
/// branch directly, and comparing content against a baseline would need a
/// second stored copy (another non-declared field) anyway. A successful adopt
/// or upload writes `dirty: false`; an edit writes `dirty: true` through
/// [ServerConfigSync.save] before the same upload helper runs.
///
/// **Sync decision** (`sync`):
/// 1. `GET /api/v1/config` → server config + revision.
/// 2. Not dirty → adopt the server content, storing its revision.
/// 3. Dirty → `PUT` with the local revision as `expected_revision`; a success
///    is a fast-forward, a `REVISION_CONFLICT` (409) means both sides changed
///    and returns a [ServerConfigSyncConflict] for the user to resolve.
///
/// A conflict is never resolved automatically: the result is also published as
/// [ServerConfigSync.pendingConflict] so a UI can show the conflict dialog and
/// call [ServerConfigSync.useDevice] or [ServerConfigSync.useServer].
///
/// The Settings panel uploads with [ServerConfigSync.saveAndRefresh] (`PUT`,
/// then `GET` and adopt the normalized response), resets with
/// [ServerConfigSync.reset] (`DELETE`, then `GET` and adopt the default), and
/// applies an operator graph preset with [ServerConfigSync.applyTemplate]
/// (`POST …/graph/templates/{id}/apply`, then adopt the response config).
///
/// **Identity overlay.** Account identity fields (`timezone`, `location`) live
/// in the client's `application` branch. An optional resolver supplies their
/// non-empty values for uploads only; a `timezone` outside `ianaTimezones` is
/// omitted rather than sent. They are never stored in the local `server_config`
/// branch, and those two keys are stripped when server content is adopted so an
/// adopt/upload round-trip leaves the branch clean.
library;

// The public callback names differ from the private fields they seed; an
// initializing formal cannot carry the public name.
// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart' show ChangeNotifier;

import '../settings/timezones.dart';
import '../tools/http_client.dart';
import 'aiui_server_client.dart';
import 'server_models.dart';

/// Reserved `server_config` names that carry client metadata, not content.
const Set<String> serverConfigMetadataKeys = <String>{
  'revision',
  'saved_at',
  'dirty',
};

/// Server document root keys overlaid from the client's `application` branch.
const Set<String> _identityOverlayKeys = <String>{'timezone', 'location'};

/// Server-accepted timezone values; an off-list device zone is never pushed.
final Set<String> _ianaTimezoneSet = ianaTimezones.toSet();

/// Returns [content] with server graph node voices normalized.
///
/// `server_config.nodes.<id>.voice` is optional and an empty value falls back
/// to the account's `selection.voice`. Non-empty strings are trimmed; empty or
/// whitespace-only strings are omitted so an empty voice is never stored or
/// sent. Other content (including other node fields and non-string values) is
/// returned unchanged.
Map<String, Object?> normalizeServerConfigNodeVoices(
  Map<String, Object?> content,
) {
  final nodes = content['nodes'];
  if (nodes is! Map) return content;
  Map<String, Object?>? normalizedNodes;
  for (final entry in nodes.entries) {
    final raw = entry.value;
    if (raw is! Map || !raw.containsKey('voice')) continue;
    final voice = raw['voice'];
    if (voice is! String) continue;
    final trimmed = voice.trim();
    if (trimmed.isNotEmpty && trimmed == voice) continue;
    normalizedNodes ??= <String, Object?>{
      for (final existing in nodes.entries) '${existing.key}': existing.value,
    };
    final node = <String, Object?>{
      for (final field in raw.entries) '${field.key}': field.value,
    };
    if (trimmed.isEmpty) {
      node.remove('voice');
    } else {
      node['voice'] = trimmed;
    }
    normalizedNodes['${entry.key}'] = node;
  }
  if (normalizedNodes == null) return content;
  return <String, Object?>{...content, 'nodes': normalizedNodes};
}

/// The local `server_config` state (content plus sync metadata).
final class ServerConfigLocalState {
  /// Creates a local state; absent content is an empty object.
  const ServerConfigLocalState({
    this.content = const <String, Object?>{},
    this.revision,
    this.savedAt,
    this.dirty = false,
  });

  /// The server config content, excluding [serverConfigMetadataKeys].
  final Map<String, Object?> content;

  /// The server layer revision from the last successful sync, or `null`.
  final String? revision;

  /// Last successful sync wall-clock time in ms, or `null`.
  final int? savedAt;

  /// Whether the local content has edits that were not uploaded.
  final bool dirty;

  /// Returns a copy with the given fields replaced.
  ServerConfigLocalState copyWith({
    Map<String, Object?>? content,
    String? revision,
    int? savedAt,
    bool? dirty,
  }) => ServerConfigLocalState(
    content: content ?? this.content,
    revision: revision ?? this.revision,
    savedAt: savedAt ?? this.savedAt,
    dirty: dirty ?? this.dirty,
  );

  /// Extracts the content of a raw stored `server_config` map.
  static Map<String, Object?> contentOf(Object? branch) {
    if (branch is! Map) return const <String, Object?>{};
    return <String, Object?>{
      for (final entry in branch.entries)
        if (!serverConfigMetadataKeys.contains(entry.key))
          '${entry.key}': entry.value,
    };
  }
}

/// Persists the local `server_config` branch.
abstract interface class ServerConfigStore {
  /// Reads the current local state from the stored document.
  ServerConfigLocalState read();

  /// Replaces the branch with [state]; `true` means it was applied.
  Future<bool> write(ServerConfigLocalState state);
}

/// Outcome of one sync, upload or conflict resolution.
enum ServerConfigSyncStatus { skipped, adopted, uploaded, conflict, failed }

/// Base result of a sync operation.
sealed class ServerConfigSyncResult {
  const ServerConfigSyncResult(this.status);

  /// The outcome category.
  final ServerConfigSyncStatus status;
}

/// No server origin/token is available, or a sync is already in flight.
final class ServerConfigSyncSkipped extends ServerConfigSyncResult {
  /// Creates a skipped result.
  const ServerConfigSyncSkipped() : super(ServerConfigSyncStatus.skipped);
}

/// The server config was adopted (local was clean, or the user chose it).
final class ServerConfigSyncAdopted extends ServerConfigSyncResult {
  /// Creates an adopted result.
  const ServerConfigSyncAdopted({required this.config, required this.revision})
    : super(ServerConfigSyncStatus.adopted);

  /// The adopted server content.
  final Map<String, Object?> config;

  /// The adopted server revision.
  final String revision;
}

/// The local config was uploaded (fast-forward).
final class ServerConfigSyncUploaded extends ServerConfigSyncResult {
  /// Creates an uploaded result.
  const ServerConfigSyncUploaded({required this.config, required this.revision})
    : super(ServerConfigSyncStatus.uploaded);

  /// The uploaded local content.
  final Map<String, Object?> config;

  /// The new server revision returned by the write.
  final String revision;
}

/// Both sides changed; the user must choose which settings to keep.
final class ServerConfigSyncConflict extends ServerConfigSyncResult {
  /// Creates a conflict result.
  const ServerConfigSyncConflict({required this.server, required this.local})
    : super(ServerConfigSyncStatus.conflict);

  /// The server config read for this conflict.
  final ServerConfigDocument server;

  /// The local state at the time of the conflict.
  final ServerConfigLocalState local;
}

/// The operation could not complete; nothing was resolved.
final class ServerConfigSyncFailed extends ServerConfigSyncResult {
  /// Creates a failed result.
  const ServerConfigSyncFailed({
    this.error,
    this.message = 'The server configuration could not be synced.',
    this.localWriteFailed = false,
  }) : super(ServerConfigSyncStatus.failed);

  /// The typed server failure, or `null` for a local failure.
  final AiuiServerException? error;

  /// English explanation; never contains a credential.
  final String message;

  /// Whether the request succeeded but the local branch could not be written.
  final bool localWriteFailed;
}

/// Reads/writes the server config and resolves the four sync outcomes.
final class ServerConfigSync extends ChangeNotifier {
  /// Creates a syncer over [store].
  ///
  /// [resolveOrigin] and [resolveApiToken] are read at call time, so a server
  /// address or token change applies without recreating the syncer. The token
  /// may come from the account session or the resolved debug secret; it is
  /// never logged.
  ///
  /// [resolveIdentityFields] optionally returns the client's `timezone` and
  /// `location` values; non-empty strings are merged into uploaded content and
  /// never stored in the local `server_config` branch.
  ServerConfigSync({
    required this.store,
    required Uri? Function() resolveOrigin,
    required String? Function() resolveApiToken,
    required HttpClientPort httpClient,
    Map<String, Object?> Function()? resolveIdentityFields,
    this.timeout = aiuiServerRequestTimeout,
    DateTime Function()? clock,
  }) : _resolveOrigin = resolveOrigin,
       _resolveApiToken = resolveApiToken,
       _resolveIdentityFields = resolveIdentityFields,
       _httpClient = httpClient,
       _clock = clock ?? DateTime.now;

  /// The local branch storage.
  final ServerConfigStore store;

  /// Deadline for one HTTP exchange.
  final Duration timeout;

  final Uri? Function() _resolveOrigin;
  final String? Function() _resolveApiToken;
  final Map<String, Object?> Function()? _resolveIdentityFields;
  final HttpClientPort _httpClient;
  final DateTime Function() _clock;

  bool _busy = false;
  bool _disposed = false;
  ServerConfigSyncConflict? _pendingConflict;

  /// Whether an operation is in flight.
  bool get busy => _busy;

  /// The unresolved conflict, or `null`.
  ///
  /// A UI observes this notifier and shows the conflict dialog; resolving with
  /// [useDevice] or [useServer] clears it. A failed or skipped operation leaves
  /// an existing conflict pending.
  ServerConfigSyncConflict? get pendingConflict => _pendingConflict;

  /// Reads the server config, then adopts or uploads it.
  ///
  /// Returns [ServerConfigSyncSkipped] when no origin/token is available or a
  /// sync is already running; never throws.
  Future<ServerConfigSyncResult> sync() async {
    final client = _client();
    if (client == null || _busy) return const ServerConfigSyncSkipped();
    _busy = true;
    try {
      final server = await client.fetchServerConfig();
      final local = store.read();
      final result = !local.dirty
          ? await _adoptOrPushIdentity(client, local, server)
          : await _upload(client, local, server: server);
      return _finish(result);
    } on AiuiServerException catch (error) {
      return ServerConfigSyncFailed(error: error, message: error.message);
    } on Object {
      return const ServerConfigSyncFailed();
    } finally {
      _busy = false;
    }
  }

  /// Uploads the local dirty content through the fast-forward path.
  ///
  /// Used by the save hook after [save] marks the branch dirty. A clean branch
  /// is [ServerConfigSyncSkipped]; a rejected CAS becomes a
  /// [ServerConfigSyncConflict] (the server config is fetched for the user's
  /// choice). Never throws.
  Future<ServerConfigSyncResult> upload() async {
    final client = _client();
    if (client == null) return const ServerConfigSyncSkipped();
    final local = store.read();
    if (!local.dirty) return const ServerConfigSyncSkipped();
    if (_busy) return const ServerConfigSyncSkipped();
    _busy = true;
    try {
      return _finish(await _upload(client, local));
    } on AiuiServerException catch (error) {
      return ServerConfigSyncFailed(error: error, message: error.message);
    } on Object {
      return const ServerConfigSyncFailed();
    } finally {
      _busy = false;
    }
  }

  /// Stores edited [content] as dirty and uploads it through [_upload].
  ///
  /// This is the save path for a `server_config` edit; `null` is not used
  /// because replacing the content with an empty object is a valid edit. It
  /// holds the shared busy guard for the whole write and upload so it never
  /// interleaves with an in-flight sync or panel action. Without a client, or
  /// while busy, the branch is left untouched and
  /// [ServerConfigSyncSkipped] is returned.
  Future<ServerConfigSyncResult> save(Map<String, Object?> content) async {
    final client = _client();
    if (client == null || _busy) return const ServerConfigSyncSkipped();
    _busy = true;
    try {
      final local = store.read();
      final edited = local.copyWith(
        content: _prepareContent(content),
        dirty: true,
      );
      final written = await store.write(edited);
      if (!written) {
        return const ServerConfigSyncFailed(
          message: 'The local server configuration could not be stored.',
          localWriteFailed: true,
        );
      }
      return _finish(await _upload(client, edited));
    } on AiuiServerException catch (error) {
      return ServerConfigSyncFailed(error: error, message: error.message);
    } on Object {
      return const ServerConfigSyncFailed();
    } finally {
      _busy = false;
    }
  }

  /// Uploads [content] and then adopts the config the server stored.
  ///
  /// Unlike [save], this does not stage the edit locally first: a successful
  /// write is followed by a `GET` whose normalized/masked content replaces the
  /// local branch, so the UI immediately sees what the server accepted. The
  /// CAS base follows [upload] (a null local revision claims an empty server
  /// layer; server content without a local revision is a conflict). A rejected
  /// CAS becomes a [ServerConfigSyncConflict] carrying both sides. Never
  /// throws; [ServerConfigSyncSkipped] means no client or a busy syncer.
  Future<ServerConfigSyncResult> saveAndRefresh(
    Map<String, Object?> content,
  ) async {
    final client = _client();
    if (client == null || _busy) return const ServerConfigSyncSkipped();
    _busy = true;
    try {
      final local = store.read();
      // The uploaded content is not staged locally, so a conflict must carry
      // the edit itself: `useDevice` re-uploads `conflict.local.content`.
      final cleanContent = _prepareContent(content);
      final edited = local.copyWith(content: cleanContent, dirty: true);
      var expected = local.revision;
      if (expected == null) {
        final current = await client.fetchServerConfig();
        // A brand-new local branch can safely claim an empty server layer.
        if (_prepareContent(current.config).isEmpty) {
          expected = current.revision;
        } else {
          return _finish(
            ServerConfigSyncConflict(server: current, local: edited),
          );
        }
      }
      try {
        await client.writeServerConfig(
          config: _withIdentityOverlay(cleanContent),
          expectedRevision: expected,
        );
      } on AiuiServerException catch (error) {
        if (error.code == 'REVISION_CONFLICT' || error.statusCode == 409) {
          final current = await client.fetchServerConfig();
          return _finish(
            ServerConfigSyncConflict(server: current, local: edited),
          );
        }
        rethrow;
      }
      final refreshed = await client.fetchServerConfig();
      return _finish(await _adopt(refreshed));
    } on AiuiServerException catch (error) {
      return ServerConfigSyncFailed(error: error, message: error.message);
    } on Object {
      return const ServerConfigSyncFailed();
    } finally {
      _busy = false;
    }
  }

  /// Deletes the server's user layer, then adopts the fresh default.
  ///
  /// A successful `DELETE` is followed by a `GET` whose content replaces the
  /// local branch, so the local copy matches the server default. Never throws;
  /// [ServerConfigSyncSkipped] means no client or a busy syncer.
  Future<ServerConfigSyncResult> reset() async {
    final client = _client();
    if (client == null || _busy) return const ServerConfigSyncSkipped();
    _busy = true;
    try {
      await client.deleteServerConfig();
      final refreshed = await client.fetchServerConfig();
      return _finish(await _adopt(refreshed));
    } on AiuiServerException catch (error) {
      return ServerConfigSyncFailed(error: error, message: error.message);
    } on Object {
      return const ServerConfigSyncFailed();
    } finally {
      _busy = false;
    }
  }

  /// Fetches `GET /api/v1/account` for the settings panels, or `null` when no
  /// origin/token is available.
  ///
  /// A server or network failure is an [AiuiServerException] for the caller to
  /// present or degrade from.
  Future<ServerAccount?> fetchAccount() async {
    final client = _client();
    if (client == null) return null;
    return client.fetchAccount();
  }

  /// Fetches the operator graph templates for the settings picker.
  ///
  /// Returns an empty list when no origin/token is available, so a
  /// disconnected panel shows its empty state instead of an error. A server
  /// or network failure is an [AiuiServerException] for the caller to present.
  Future<List<GraphTemplate>> fetchGraphTemplates() async {
    final client = _client();
    if (client == null) return const <GraphTemplate>[];
    return client.fetchGraphTemplates();
  }

  /// Switches the account's live graph sessions to [codexId] (ephemeral).
  ///
  /// This is not a sync operation: it does not touch the local branch, the
  /// dirty flag or the CAS revision. Returns `null` when no server client is
  /// available; throws [AiuiServerException] on failure.
  Future<ServerCodexSwitch?> useCodex(
    String codexId, {
    bool passContext = true,
  }) async {
    final client = _client();
    if (client == null) return null;
    return client.useCodex(codexId, passContext: passContext);
  }

  /// Applies graph template [id] and adopts the server's resulting config.
  ///
  /// Reuses [_adopt], so the local `server_config` branch (and the MCP drafts a
  /// UI derives from it) reflects the new server content. Never throws;
  /// [ServerConfigSyncSkipped] means no client or a busy syncer.
  Future<ServerConfigSyncResult> applyTemplate(String id) async {
    final client = _client();
    if (client == null || _busy) return const ServerConfigSyncSkipped();
    _busy = true;
    try {
      final applied = await client.applyGraphTemplate(id);
      return _finish(await _adopt(applied));
    } on AiuiServerException catch (error) {
      return ServerConfigSyncFailed(error: error, message: error.message);
    } on Object {
      return const ServerConfigSyncFailed();
    } finally {
      _busy = false;
    }
  }

  /// Resolves a conflict by keeping the device's settings.
  ///
  /// Re-uploads the local content with the server revision from [conflict] as
  /// the new CAS base. A further conflict is reported as a failure, not
  /// auto-resolved again.
  Future<ServerConfigSyncResult> useDevice(
    ServerConfigSyncConflict conflict,
  ) async {
    final client = _client();
    if (client == null) return const ServerConfigSyncSkipped();
    try {
      final content = _prepareContent(conflict.local.content);
      final write = await client.writeServerConfig(
        config: _withIdentityOverlay(content),
        expectedRevision: conflict.server.revision,
      );
      return _finish(
        await _storeUploaded(
          content,
          write.revision,
          write.updatedAt,
        ),
      );
    } on AiuiServerException catch (error) {
      return ServerConfigSyncFailed(error: error, message: error.message);
    } on Object {
      return const ServerConfigSyncFailed();
    }
  }

  /// Resolves a conflict by adopting the server's settings.
  Future<ServerConfigSyncResult> useServer(
    ServerConfigSyncConflict conflict,
  ) async => _finish(await _adopt(conflict.server));

  /// Marks the local branch dirty without changing its content.
  Future<bool> markDirty() {
    final local = store.read();
    return store.write(local.copyWith(dirty: true));
  }

  ServerConfigSyncResult _finish(ServerConfigSyncResult result) {
    final previous = _pendingConflict;
    if (result is ServerConfigSyncConflict) {
      _pendingConflict = result;
    } else if (result is ServerConfigSyncAdopted ||
        result is ServerConfigSyncUploaded) {
      _pendingConflict = null;
    }
    // Listeners also observe successful adopt/upload: the local `server_config`
    // branch changed even when the pending conflict stayed null.
    if (!_disposed &&
        (!identical(previous, _pendingConflict) ||
            result is ServerConfigSyncAdopted ||
            result is ServerConfigSyncUploaded)) {
      notifyListeners();
    }
    return result;
  }

  @override
  void dispose() {
    _disposed = true;
    super.dispose();
  }

  AiuiServerClient? _client() {
    final origin = _resolveOrigin();
    final token = _resolveApiToken()?.trim();
    if (origin == null || token == null || token.isEmpty) return null;
    try {
      return AiuiServerClient(
        origin: origin,
        apiToken: token,
        httpClient: _httpClient,
        timeout: timeout,
      );
    } on ArgumentError {
      return null;
    }
  }

  Future<ServerConfigSyncResult> _adopt(ServerConfigDocument server) async {
    final content = _prepareContent(server.config);
    final saved = await store.write(
      ServerConfigLocalState(
        content: content,
        revision: server.revision,
        savedAt: server.updatedAt ?? _nowMs(),
        dirty: false,
      ),
    );
    if (!saved) {
      return const ServerConfigSyncFailed(
        message: 'The server configuration could not be stored locally.',
        localWriteFailed: true,
      );
    }
    return ServerConfigSyncAdopted(
      config: content,
      revision: server.revision,
    );
  }

  /// Attempts a fast-forward upload of [local].
  ///
  /// [server] is the config read by [sync]; [upload] fetches it after a 409 so
  /// the conflict carries both sides even when the caller only had the local
  /// branch.
  Future<ServerConfigSyncResult> _upload(
    AiuiServerClient client,
    ServerConfigLocalState local, {
    ServerConfigDocument? server,
  }) async {
    var expected = local.revision;
    if (expected == null) {
      final current = server ?? await client.fetchServerConfig();
      // A brand-new local branch can safely claim an empty server layer.
      if (_prepareContent(current.config).isEmpty) {
        expected = current.revision;
      } else {
        return ServerConfigSyncConflict(server: current, local: local);
      }
    }
    final content = _prepareContent(local.content);
    try {
      final write = await client.writeServerConfig(
        config: _withIdentityOverlay(content),
        expectedRevision: expected,
      );
      return await _storeUploaded(
        content,
        write.revision,
        write.updatedAt,
      );
    } on AiuiServerException catch (error) {
      if (error.code == 'REVISION_CONFLICT' || error.statusCode == 409) {
        final current = server ?? await client.fetchServerConfig();
        return ServerConfigSyncConflict(server: current, local: local);
      }
      rethrow;
    }
  }

  Future<ServerConfigSyncResult> _storeUploaded(
    Map<String, Object?> content,
    String revision,
    int? updatedAt,
  ) async {
    final saved = await store.write(
      ServerConfigLocalState(
        content: content,
        revision: revision,
        savedAt: updatedAt ?? _nowMs(),
        dirty: false,
      ),
    );
    if (!saved) {
      return const ServerConfigSyncFailed(
        message: 'The server configuration could not be stored locally.',
        localWriteFailed: true,
      );
    }
    return ServerConfigSyncUploaded(config: content, revision: revision);
  }

  Map<String, Object?> _prepareContent(Map<String, Object?> content) =>
      normalizeServerConfigNodeVoices(_withoutIdentityOverlay(content));

  Map<String, Object?> _withoutIdentityOverlay(Map<String, Object?> content) {
    if (!content.keys.any(_identityOverlayKeys.contains)) return content;
    return <String, Object?>{
      for (final entry in content.entries)
        if (!_identityOverlayKeys.contains(entry.key)) entry.key: entry.value,
    };
  }

  /// Returns the trimmed value to overlay for [key], or `null` to omit it.
  ///
  /// `timezone` must be one of [ianaTimezones] (the server descriptor enum);
  /// an off-list device zone is omitted instead of causing a 422 validation
  /// failure on every upload.
  static String? _identityOverlayValue(String key, Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    if (text.isEmpty) return null;
    if (key == 'timezone' && !_ianaTimezoneSet.contains(text)) return null;
    return text;
  }

  Map<String, Object?> _withIdentityOverlay(Map<String, Object?> content) {
    final base = _prepareContent(content);
    final fields = _resolveIdentityFields?.call() ?? const <String, Object?>{};
    if (fields.isEmpty) return base;
    Map<String, Object?>? merged;
    for (final key in _identityOverlayKeys) {
      final text = _identityOverlayValue(key, fields[key]);
      if (text == null) continue;
      merged ??= <String, Object?>{...base};
      merged[key] = text;
    }
    return merged ?? base;
  }

  /// Whether [fields]' non-empty identity values differ from [serverConfig].
  ///
  /// Identity fields are overlaid on uploads but never stored in the local
  /// branch, so a clean branch must still push when the client's identity has
  /// drifted from the server's copy.
  bool _identityDiffers(
    Map<String, Object?> serverConfig,
    Map<String, Object?> fields,
  ) {
    for (final key in _identityOverlayKeys) {
      final text = _identityOverlayValue(key, fields[key]);
      if (text == null) continue;
      if (serverConfig[key] != text) return true;
    }
    return false;
  }

  /// Adopts the server copy, or pushes the identity overlay when it drifted.
  Future<ServerConfigSyncResult> _adoptOrPushIdentity(
    AiuiServerClient client,
    ServerConfigLocalState local,
    ServerConfigDocument server,
  ) async {
    final fields = _resolveIdentityFields?.call() ?? const <String, Object?>{};
    if (_identityDiffers(server.config, fields)) {
      return _upload(client, local, server: server);
    }
    return _adopt(server);
  }

  int _nowMs() => _clock().millisecondsSinceEpoch;
}
