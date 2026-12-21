/// HTTP client for the aiui.services account API (proposal T1).
///
/// The client reuses the injectable [HttpClientPort] (native `dart:io`, Web
/// `fetch`) and speaks the documented envelope:
///
/// - `GET /info` — unauthenticated discovery (`server_models.ServerInfo`);
/// - `GET /api/v1/account` — bearer-authenticated balance/state;
/// - `GET /api/v1/account/ledger?cursor=&limit=` — bearer-authenticated history;
/// - `GET/PUT/DELETE /api/v1/config` — bearer-authenticated user config with
///   the server revision as the compare-and-swap token; `DELETE` resets the
///   user layer to the default template;
/// - `GET /api/v1/graph/templates` and
///   `POST /api/v1/graph/templates/{id}/apply` — bearer-authenticated
///   operator graph presets;
/// - `POST /api/v1/graph/use_codex` — bearer-authenticated ephemeral codex
///   switch of the account's live graph sessions;
/// - `GET /api/v1/mcp/status` — bearer-authenticated MCP source connection
///   states;
/// - `GET/PUT /api/v1/files` — bearer-authenticated encrypted per-account file
///   store (`source` is standard base64 of the raw bytes);
/// - `GET /api/v1/assets` and `GET/PUT/DELETE /api/v1/assets/{name}` —
///   bearer-authenticated universal per-account raw asset store;
/// - `GET/PUT/DELETE /api/v1/music` and `/api/v1/music/{path}` —
///   bearer-authenticated per-account raw music file store (path-based, folders
///   allowed; `/` separates folders and is preserved in requests);
/// - `POST /api/v1/xiaozhi/bind`, `POST /api/v1/xiaozhi/share`,
///   `GET /api/v1/xiaozhi/shared`, `GET /api/v1/xiaozhi/devices`,
///   `GET /api/v1/xiaozhi/connect-log`,
///   `PUT /api/v1/xiaozhi/devices/{mac}/multi-account` and
///   `DELETE /api/v1/xiaozhi/devices/{mac}` — bearer-authenticated Xiaozhi
///   voice-device management and sharing.
///
/// Every `ok:false` answer becomes a typed [AiuiServerException] carrying the
/// server code/message, so the panel shows an explicit reason and never a
/// fabricated success. Money stays an exact string (SPEC §10.4 / client API §4).
library;

import 'dart:convert';
import 'dart:typed_data';

import '../tools/http_client.dart';
import 'server_models.dart';

/// Default per-exchange deadline for account requests.
const Duration aiuiServerRequestTimeout = Duration(seconds: 10);

/// Default first-page ledger size requested by the status panel.
const int aiuiServerLedgerPageSize = 20;

/// Typed client for the aiui.services account endpoints.
final class AiuiServerClient {
  /// Creates a client for [origin] using [apiToken] as the bearer credential.
  ///
  /// Throws [ArgumentError] when the origin is not absolute or the token is
  /// empty: a request without either cannot be authenticated, so failing at
  /// construction is more honest than sending a request that must fail.
  AiuiServerClient({
    required this.origin,
    required String apiToken,
    required this.httpClient,
    this.timeout = aiuiServerRequestTimeout,
  }) : _apiToken = apiToken.trim() {
    if (!origin.hasScheme || origin.host.isEmpty) {
      throw ArgumentError.value(
        origin,
        'origin',
        'an absolute origin is required',
      );
    }
    if (_apiToken.isEmpty) {
      throw ArgumentError.value(
        apiToken,
        'apiToken',
        'a non-empty token is required',
      );
    }
    if (timeout <= Duration.zero) {
      throw ArgumentError.value(
        timeout,
        'timeout',
        'the timeout must be positive',
      );
    }
  }

  /// Server origin (`https://host[:port]`, no path).
  final Uri origin;

  /// Deadline for one exchange.
  final Duration timeout;

  /// The injected transport (native `dart:io`, Web `fetch`).
  final HttpClientPort httpClient;

  final String _apiToken;

  /// Fetches `GET /info` (unauthenticated discovery).
  Future<ServerInfo> fetchInfo() async {
    final body = await _get(_endpoint('/info'), authenticated: false);
    return _serverInfo(body);
  }

  /// Fetches `GET /api/v1/account` with the bearer token.
  Future<ServerAccount> fetchAccount() async {
    final body = await _get(_endpoint('/api/v1/account'), authenticated: true);
    return _serverAccount(body);
  }

  /// Fetches one `GET /api/v1/account/ledger` page with the bearer token.
  ///
  /// [cursor] is the opaque cursor from the previous page; [limit] is the page
  /// size (validated by the server).
  Future<ServerLedgerPage> fetchLedger({String? cursor, int? limit}) async {
    final query = <String, String>{
      if (cursor != null && cursor.isNotEmpty) 'cursor': cursor,
      if (limit != null) 'limit': '$limit',
    };
    final body = await _get(
      _endpoint('/api/v1/account/ledger', query),
      authenticated: true,
    );
    return _serverLedgerPage(body);
  }

  /// Fetches `GET /api/v1/config` (the server's user layer).
  ///
  /// The response carries the config and the revision a later write must
  /// present. `REVISION_CONFLICT` (409) is not possible on a read.
  Future<ServerConfigDocument> fetchServerConfig() async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/config'),
      authenticated: true,
    );
    return _serverConfigDocument(body);
  }

  /// Fetches `GET /api/v1/graph/templates` (the operator graph presets).
  ///
  /// Only the template `id` and `description` are published; the config
  /// fragment stays on the server. A malformed response is a protocol error.
  Future<List<GraphTemplate>> fetchGraphTemplates() async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/graph/templates'),
      authenticated: true,
    );
    final raw = body['templates'];
    if (raw is! List) {
      throw _protocol('the templates response has no templates list');
    }
    final templates = <GraphTemplate>[];
    for (final item in raw) {
      final template = _object(item);
      if (template == null) {
        throw _protocol('a template entry is not an object');
      }
      templates.add(
        GraphTemplate(
          id: _requiredString(template, 'id'),
          description: _requiredString(template, 'description'),
        ),
      );
    }
    return List<GraphTemplate>.unmodifiable(templates);
  }

  /// Applies `POST /api/v1/graph/templates/{id}/apply` and returns the result.
  ///
  /// [id] is URL-encoded before it is embedded in the path. The response
  /// mirrors `GET /api/v1/config`; `TEMPLATE_NOT_FOUND` (404),
  /// `VALIDATION_ERROR` (422) and `REVISION_CONFLICT` (409) surface as typed
  /// [AiuiServerException]s.
  Future<ServerConfigDocument> applyGraphTemplate(String id) async {
    final body = await _send(
      'POST',
      _endpoint('/api/v1/graph/templates/${Uri.encodeComponent(id)}/apply'),
      authenticated: true,
      jsonBody: const <String, Object?>{},
    );
    return _serverConfigDocument(body);
  }

  /// Switches the account's live graph sessions to [codexId] (ephemeral).
  ///
  /// [passContext] keeps the accumulated conversation (`true`, the server
  /// default); `false` resets it. The switch never writes
  /// `selection.codex_id`. `INVALID_ARGUMENTS` (422) and `UNKNOWN_CODEX` (404)
  /// surface as typed [AiuiServerException]s.
  Future<ServerCodexSwitch> useCodex(
    String codexId, {
    bool passContext = true,
  }) async {
    final body = await _send(
      'POST',
      _endpoint('/api/v1/graph/use_codex'),
      authenticated: true,
      jsonBody: <String, Object?>{
        'codex_id': codexId,
        'pass_context': passContext,
      },
    );
    return ServerCodexSwitch(
      codexId: _requiredString(body, 'codex_id'),
      description: _optionalString(body['description']),
      passContext: body['pass_context'] == true,
      sessionsSwitched: _optionalInt(body['sessions_switched']),
    );
  }

  /// Writes `PUT /api/v1/config` and returns the new revision and server time.
  ///
  /// [expectedRevision] is the CAS token the server compares; a mismatch is a
  /// `REVISION_CONFLICT` (409), a missing token `REVISION_REQUIRED` (428) and
  /// an invalid config `VALIDATION_ERROR` (422). Every failure is a typed
  /// [AiuiServerException] like the read paths.
  Future<ServerConfigWrite> writeServerConfig({
    required Map<String, Object?> config,
    String? expectedRevision,
  }) async {
    final body = await _send(
      'PUT',
      _endpoint('/api/v1/config'),
      authenticated: true,
      jsonBody: <String, Object?>{
        'config': config,
        'expected_revision': expectedRevision,
      },
    );
    return ServerConfigWrite(
      revision: _requiredString(body, 'revision'),
      updatedAt: _optionalInt(body['updated_at']),
    );
  }

  /// Fetches `GET /api/v1/files` (the account's encrypted file metadata).
  Future<List<ServerFileInfo>> fetchFiles() async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/files'),
      authenticated: true,
    );
    final raw = body['files'];
    if (raw is! List) {
      throw _protocol('the files response has no files list');
    }
    final files = <ServerFileInfo>[];
    for (final item in raw) {
      final file = _object(item);
      if (file == null) throw _protocol('a file entry is not an object');
      files.add(
        ServerFileInfo(
          key: _requiredString(file, 'key'),
          revision: _requiredString(file, 'revision'),
          size: _requiredInt(file, 'size'),
          updatedAt: _optionalTimestampMs(file['updated_at']),
        ),
      );
    }
    return List<ServerFileInfo>.unmodifiable(files);
  }

  /// Fetches `GET /api/v1/files/{key}` (base64 source and revision).
  ///
  /// An absent key answers `FILE_EMPTY` (404), surfaced as a typed
  /// [AiuiServerException] with that code.
  Future<ServerFileDocument> fetchFile(String key) async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/files/${Uri.encodeComponent(key)}'),
      authenticated: true,
    );
    final source = body['source'];
    if (source is! String) {
      throw _protocol('the file response has no source string');
    }
    return ServerFileDocument(
      key: _requiredString(body, 'key'),
      source: source,
      revision: _requiredString(body, 'revision'),
      updatedAt: _optionalTimestampMs(body['updated_at']),
    );
  }

  /// Writes `PUT /api/v1/files/{key}` and returns the new revision.
  ///
  /// [source] is standard base64 of the raw bytes. [expectedRevision] `null`
  /// creates the file exclusively; a string performs compare-and-swap.
  Future<String> putFile(
    String key,
    String source, {
    String? expectedRevision,
  }) async {
    final body = await _send(
      'PUT',
      _endpoint('/api/v1/files/${Uri.encodeComponent(key)}'),
      authenticated: true,
      jsonBody: <String, Object?>{
        'source': source,
        'expected_revision': expectedRevision,
      },
    );
    return _requiredString(body, 'revision');
  }

  /// Fetches `GET /api/v1/assets` (the universal asset store listing).
  ///
  /// Each entry carries `name`, `size` and the ISO-8601 `updated` timestamp;
  /// names are slash-free keys such as `speakers.<id>`.
  Future<List<ServerAssetInfo>> fetchAssets() async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/assets'),
      authenticated: true,
    );
    final raw = body['files'];
    if (raw is! List) {
      throw _protocol('the assets response has no files list');
    }
    final assets = <ServerAssetInfo>[];
    for (final item in raw) {
      final asset = _object(item);
      if (asset == null) throw _protocol('an asset entry is not an object');
      assets.add(
        ServerAssetInfo(
          name: _requiredString(asset, 'name'),
          size: _requiredInt(asset, 'size'),
          updated: _optionalString(asset['updated']),
        ),
      );
    }
    return List<ServerAssetInfo>.unmodifiable(assets);
  }

  /// Downloads `GET /api/v1/assets/{name}` as raw bytes.
  ///
  /// [name] is URL-encoded before it is embedded in the path. A missing asset
  /// answers `ASSET_NOT_FOUND` (404), surfaced as a typed
  /// [AiuiServerException] with that code.
  Future<Uint8List> fetchAsset(String name) async {
    final response = await _exchange(
      'GET',
      _endpoint('/api/v1/assets/${Uri.encodeComponent(name)}'),
      authenticated: true,
      accept: 'application/octet-stream',
    );
    final status = response.statusCode;
    if (status >= 200 && status < 300) return response.bytes;
    _decodeEnvelope(response);
    throw _protocol('the asset download failed with HTTP $status');
  }

  /// Uploads or replaces `PUT /api/v1/assets/{name}` with raw [bytes].
  ///
  /// The server enforces the per-file and per-account quotas; a rejection
  /// (`LIMIT_REACHED`, `QUOTA_EXCEEDED`, both 413) or an invalid name
  /// (`VALIDATION_ERROR`, 422) surfaces as a typed [AiuiServerException].
  Future<void> putAsset(String name, Uint8List bytes) async {
    final response = await _exchange(
      'PUT',
      _endpoint('/api/v1/assets/${Uri.encodeComponent(name)}'),
      authenticated: true,
      bytesBody: bytes,
      contentType: 'application/octet-stream',
    );
    _decodeEnvelope(response);
  }

  /// Deletes `DELETE /api/v1/assets/{name}`.
  ///
  /// An absent asset answers `ASSET_NOT_FOUND` (404), surfaced as a typed
  /// [AiuiServerException] with that code.
  Future<void> deleteAsset(String name) async {
    await _send(
      'DELETE',
      _endpoint('/api/v1/assets/${Uri.encodeComponent(name)}'),
      authenticated: true,
    );
  }

  /// Fetches `GET /api/v1/music` (the account's uploaded recordings, newest
  /// first).
  ///
  /// Each entry carries the relative POSIX `path`, `size` and the ISO-8601
  /// `updated` timestamp.
  Future<List<MusicFile>> fetchMusic() async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/music'),
      authenticated: true,
    );
    final raw = body['files'];
    if (raw is! List) {
      throw _protocol('the music response has no files list');
    }
    final files = <MusicFile>[];
    for (final item in raw) {
      final file = _object(item);
      if (file == null) throw _protocol('a music entry is not an object');
      files.add(
        MusicFile(
          path: _requiredString(file, 'path'),
          size: _requiredInt(file, 'size'),
          updatedAt: DateTime.tryParse(_nonEmptyString(file['updated']) ?? ''),
        ),
      );
    }
    return List<MusicFile>.unmodifiable(files);
  }

  /// Uploads or replaces `PUT /api/v1/music/{path}` with raw [bytes].
  ///
  /// [path] is relative POSIX; each component is URL-encoded while `/` stays a
  /// folder separator (the server creates missing parent folders). The server
  /// enforces the per-file and per-account quotas; a rejection
  /// (`LIMIT_REACHED`, `QUOTA_EXCEEDED`, both 413) or an invalid path
  /// (`VALIDATION_ERROR`, 422) surfaces as a typed [AiuiServerException].
  Future<void> putMusic(String path, Uint8List bytes) async {
    final response = await _exchange(
      'PUT',
      _endpoint('/api/v1/music/${_encodeMusicPath(path)}'),
      authenticated: true,
      bytesBody: bytes,
      contentType: 'application/octet-stream',
    );
    _decodeEnvelope(response);
  }

  /// Deletes `DELETE /api/v1/music/{path}`.
  ///
  /// [path] is encoded per component with `/` preserved as the folder
  /// separator. An absent recording answers `MUSIC_NOT_FOUND` (404), surfaced
  /// as a typed [AiuiServerException] with that code.
  Future<void> deleteMusic(String path) async {
    await _send(
      'DELETE',
      _endpoint('/api/v1/music/${_encodeMusicPath(path)}'),
      authenticated: true,
    );
  }

  /// URL-encodes a relative POSIX music path per component so `/` separators
  /// survive while spaces, Cyrillic and other literal name bytes are escaped.
  String _encodeMusicPath(String path) =>
      path.split('/').map(Uri.encodeComponent).join('/');

  /// Fetches `GET /api/v1/mcp/status` (the account's MCP source states).
  ///
  /// Every source — the built-in tools, each configured user MCP server and the
  /// Xiaozhi device source — appears with its last-session status and, when it
  /// failed, the structured error. A malformed response is a protocol error.
  Future<List<McpSourceStatus>> fetchMcpStatus() async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/mcp/status'),
      authenticated: true,
    );
    final raw = body['servers'];
    if (raw is! List) {
      throw _protocol('the MCP status response has no servers list');
    }
    final servers = <McpSourceStatus>[];
    for (final item in raw) {
      final server = _object(item);
      if (server == null) {
        throw _protocol('an MCP status entry is not an object');
      }
      servers.add(_mcpSourceStatus(server));
    }
    return List<McpSourceStatus>.unmodifiable(servers);
  }

  /// Sends `DELETE /api/v1/config`, resetting the account's user layer.
  ///
  /// The server clears the stored user layer (the base template becomes
  /// effective again) and advances the revision; the response carries the new
  /// revision and server time, not a config body.
  Future<ServerConfigWrite> deleteServerConfig() async {
    final body = await _send(
      'DELETE',
      _endpoint('/api/v1/config'),
      authenticated: true,
    );
    return ServerConfigWrite(
      revision: _requiredString(body, 'revision'),
      updatedAt: _optionalInt(body['updated_at']),
    );
  }

  /// Binds a pending Xiaozhi device, or adds a shared device, to the account.
  ///
  /// Exactly one of [code] (the six-digit activation code), [mac] (the device
  /// address) or [shareCode] (a code from `POST /api/v1/xiaozhi/share`)
  /// identifies the device; [mac] is trimmed and lowercased, [code] and
  /// [shareCode] are trimmed. Passing zero or more than one credential throws
  /// [ArgumentError]: the request body must carry exactly one credential, so
  /// an ambiguous call is rejected before it leaves the client. A code/MAC
  /// that never contacted the server (or is bound to another account) and an
  /// invalid share code answer `DEVICE_NOT_FOUND` (404), surfaced as an
  /// [AiuiServerException] with that code.
  Future<XiaozhiBindResult> bindDevice({
    String? code,
    String? mac,
    String? shareCode,
  }) async {
    final normalizedCode = code?.trim();
    final normalizedMac = mac?.trim().toLowerCase();
    final normalizedShareCode = shareCode?.trim();
    final hasCode = normalizedCode != null && normalizedCode.isNotEmpty;
    final hasMac = normalizedMac != null && normalizedMac.isNotEmpty;
    final hasShareCode =
        normalizedShareCode != null && normalizedShareCode.isNotEmpty;
    final supplied =
        (hasCode ? 1 : 0) + (hasMac ? 1 : 0) + (hasShareCode ? 1 : 0);
    if (supplied != 1) {
      throw ArgumentError(
        'exactly one of "code", "mac" or "share_code" is required',
      );
    }
    final body = await _send(
      'POST',
      _endpoint('/api/v1/xiaozhi/bind'),
      authenticated: true,
      jsonBody: hasCode
          ? <String, Object?>{'code': normalizedCode}
          : hasMac
          ? <String, Object?>{'mac': normalizedMac}
          : <String, Object?>{'share_code': normalizedShareCode},
    );
    return XiaozhiBindResult(
      deviceId: _requiredString(body, 'device_id'),
      mac: _requiredString(body, 'mac'),
      shared: body['shared'] == true,
    );
  }

  /// Creates a 15-minute share code for the account's device [mac].
  ///
  /// `POST /api/v1/xiaozhi/share` answers the six-digit code another account
  /// can redeem through [bindDevice]'s `shareCode`. [mac] is trimmed and
  /// lowercased. An unknown device answers `DEVICE_NOT_FOUND` (404).
  Future<String> shareDevice(String mac) async {
    final normalizedMac = mac.trim().toLowerCase();
    if (normalizedMac.isEmpty) {
      throw ArgumentError.value(mac, 'mac', 'a non-empty MAC is required');
    }
    final body = await _send(
      'POST',
      _endpoint('/api/v1/xiaozhi/share'),
      authenticated: true,
      jsonBody: <String, Object?>{'mac': normalizedMac},
    );
    return _requiredString(body, 'share_code');
  }

  /// Fetches the devices shared with this account by their primary accounts.
  ///
  /// `GET /api/v1/xiaozhi/shared` returns the same device fields as
  /// [fetchDevices], so entries parse into [XiaozhiDevice].
  Future<List<XiaozhiDevice>> fetchSharedDevices() =>
      _fetchXiaozhiDevices('/api/v1/xiaozhi/shared');

  /// Fetches the account's bound Xiaozhi devices, newest first.
  ///
  /// Each entry carries `mac`, an optional `client_id`, an optional ISO-8601
  /// `last_seen_at`, an optional `tokens_used` counter (absent → `0`), and the
  /// persisted `multi_account` flag when the server publishes it (absent →
  /// `null`).
  Future<List<XiaozhiDevice>> fetchDevices() =>
      _fetchXiaozhiDevices('/api/v1/xiaozhi/devices');

  Future<List<XiaozhiDevice>> _fetchXiaozhiDevices(String path) async {
    final body = await _send(
      'GET',
      _endpoint(path),
      authenticated: true,
    );
    final rawDevices = body['devices'];
    if (rawDevices is! List) {
      throw _protocol('the devices response has no devices list');
    }
    final devices = <XiaozhiDevice>[];
    for (final raw in rawDevices) {
      final device = _object(raw);
      if (device == null) {
        throw _protocol('a Xiaozhi device entry is not an object');
      }
      devices.add(_xiaozhiDevice(device));
    }
    return List<XiaozhiDevice>.unmodifiable(devices);
  }

  /// Fetches the recent shared-device connection attempts (newest first).
  ///
  /// `GET /api/v1/xiaozhi/connect-log` returns at most 10 entries, each with
  /// the device MAC, the recognition-checked accounts, recognized voices and
  /// transcript, the routed account (or `null` when dropped) and the attempt
  /// time.
  Future<List<XiaozhiConnectLogEntry>> fetchConnectLog() async {
    final body = await _send(
      'GET',
      _endpoint('/api/v1/xiaozhi/connect-log'),
      authenticated: true,
    );
    final rawEntries = body['entries'];
    if (rawEntries is! List) {
      throw _protocol('the connect-log response has no entries list');
    }
    final entries = <XiaozhiConnectLogEntry>[];
    for (final raw in rawEntries) {
      final entry = _object(raw);
      if (entry == null) {
        throw _protocol('a connect-log entry is not an object');
      }
      entries.add(
        XiaozhiConnectLogEntry(
          deviceId: _requiredString(entry, 'device_id'),
          checkedAccountIds: _stringList(entry['checked_account_ids']),
          sttTranscript: _optionalString(entry['stt_transcript']),
          voices: _stringList(entry['voices']),
          routedAccountId: _optionalString(entry['routed_account_id']),
          reason: _optionalString(entry['reason']),
          attemptedAt: DateTime.tryParse(
            _nonEmptyString(entry['attempted_at']) ?? '',
          ),
        ),
      );
    }
    return List<XiaozhiConnectLogEntry>.unmodifiable(entries);
  }

  /// Sets the primary account's multi-account sharing flag for [mac].
  ///
  /// `PUT /api/v1/xiaozhi/devices/{mac}/multi-account` returns the stored
  /// `multi_account` value as a bool. An unknown or non-primary device answers
  /// `DEVICE_NOT_FOUND` (404); a bad request `VALIDATION_ERROR` (422).
  Future<bool> setMultiAccount(String mac, bool enabled) async {
    final normalizedMac = mac.trim().toLowerCase();
    if (normalizedMac.isEmpty) {
      throw ArgumentError.value(mac, 'mac', 'a non-empty MAC is required');
    }
    final body = await _send(
      'PUT',
      _endpoint(
        '/api/v1/xiaozhi/devices/${Uri.encodeComponent(normalizedMac)}'
        '/multi-account',
      ),
      authenticated: true,
      jsonBody: <String, Object?>{'enabled': enabled},
    );
    final value = body['multi_account'];
    if (value is! bool) {
      throw _protocol('missing server field "multi_account"');
    }
    return value;
  }

  /// Removes the binding for [mac] and invalidates the device token.
  ///
  /// An unknown MAC or a device of another account answers `DEVICE_NOT_FOUND`
  /// (404), surfaced as an [AiuiServerException] with that code.
  Future<void> removeDevice(String mac) async {
    await _send(
      'DELETE',
      _endpoint('/api/v1/xiaozhi/devices/${Uri.encodeComponent(mac)}'),
      authenticated: true,
    );
  }

  Uri _endpoint(
    String path, [
    Map<String, String> query = const <String, String>{},
  ]) {
    final base = origin.path;
    final prefix = base.isEmpty || base == '/'
        ? ''
        : (base.endsWith('/') ? base.substring(0, base.length - 1) : base);
    return origin.replace(
      path: '$prefix$path',
      queryParameters: query.isEmpty ? null : query,
    );
  }

  /// Sends an arbitrary bearer-authenticated JSON request to [path] on the
  /// account server, returning the decoded `{ok: true, ...}` envelope and the
  /// HTTP status.
  ///
  /// [path] starts with `/` and is appended to [origin]'s path prefix; [body]
  /// is sent as a JSON object. Transport failures, error envelopes and
  /// non-success statuses throw [AiuiServerException] exactly like the typed
  /// endpoints. Used by the plugin-facing `ServerAccess` adapter.
  Future<({int statusCode, Map<String, Object?> body})> sendJson(
    String method,
    String path, {
    Map<String, Object?>? body,
  }) => _sendWithStatus(
    method,
    _endpoint(path),
    authenticated: true,
    jsonBody: body,
  );

  Future<Map<String, Object?>> _get(Uri uri, {required bool authenticated}) =>
      _send('GET', uri, authenticated: authenticated);

  Future<Map<String, Object?>> _send(
    String method,
    Uri uri, {
    required bool authenticated,
    Map<String, Object?>? jsonBody,
  }) async {
    final result = await _sendWithStatus(
      method,
      uri,
      authenticated: authenticated,
      jsonBody: jsonBody,
    );
    return result.body;
  }

  Future<({int statusCode, Map<String, Object?> body})> _sendWithStatus(
    String method,
    Uri uri, {
    required bool authenticated,
    Map<String, Object?>? jsonBody,
  }) async {
    final response = await _exchange(
      method,
      uri,
      authenticated: authenticated,
      jsonBody: jsonBody,
    );
    return (statusCode: response.statusCode, body: _decodeEnvelope(response));
  }

  /// Sends one request through the injected transport and maps transport
  /// failures to the secret-free network error.
  Future<HttpTransportResponse> _exchange(
    String method,
    Uri uri, {
    required bool authenticated,
    Map<String, Object?>? jsonBody,
    Uint8List? bytesBody,
    String accept = 'application/json',
    String? contentType,
  }) async {
    final headers = <String, String>{'Accept': accept};
    if (jsonBody != null) headers['Content-Type'] = 'application/json';
    if (contentType != null) headers['Content-Type'] = contentType;
    if (authenticated) headers['Authorization'] = 'Bearer $_apiToken';
    try {
      return await httpClient.send(
        HttpTransportRequest(
          method: method,
          url: uri,
          headers: headers,
          body: jsonBody == null ? null : jsonEncode(jsonBody),
          bodyBytes: bytesBody,
        ),
        timeout: timeout,
      );
    } on HttpTransportException {
      throw const AiuiServerException(
        'network_error',
        'The server could not be reached.',
        kind: AiuiServerErrorKind.network,
      );
    } on Object {
      throw const AiuiServerException(
        'network_error',
        'The server could not be reached.',
        kind: AiuiServerErrorKind.network,
      );
    }
  }

  Map<String, Object?> _decodeEnvelope(HttpTransportResponse response) {
    final status = response.statusCode;
    final body = _tryDecodeObject(response.body);
    if (status == 401) {
      throw AiuiServerException(
        _errorCode(body) ?? 'UNAUTHORIZED',
        _redact(_errorMessage(body) ?? 'Invalid or expired API key.'),
        kind: AiuiServerErrorKind.unauthorized,
        statusCode: status,
      );
    }
    if (body == null) {
      throw AiuiServerException(
        'invalid_response',
        'The server returned a non-JSON response (HTTP $status).',
        kind: AiuiServerErrorKind.protocol,
        statusCode: status,
      );
    }
    if (body['ok'] == true) {
      if (status < 200 || status >= 300) {
        throw AiuiServerException(
          'invalid_response',
          'The server reported success with HTTP $status.',
          kind: AiuiServerErrorKind.protocol,
          statusCode: status,
        );
      }
      return body;
    }
    if (body['ok'] == false) {
      final code = _errorCode(body) ?? 'server_error';
      throw AiuiServerException(
        code,
        _redact(_errorMessage(body) ?? 'The server reported an error.'),
        kind: _kindFor(status, code),
        statusCode: status,
      );
    }
    throw AiuiServerException(
      'invalid_response',
      'The server response has no ok flag.',
      kind: AiuiServerErrorKind.protocol,
      statusCode: status,
    );
  }

  String _redact(String text) =>
      _apiToken.isEmpty ? text : text.replaceAll(_apiToken, '<redacted>');

  static AiuiServerErrorKind _kindFor(int status, String code) {
    if (status == 401 || code == 'UNAUTHORIZED') {
      return AiuiServerErrorKind.unauthorized;
    }
    return AiuiServerErrorKind.server;
  }

  static Map<String, Object?>? _tryDecodeObject(String body) {
    if (body.trim().isEmpty) return null;
    try {
      final decoded = jsonDecode(body);
      if (decoded is Map) {
        return <String, Object?>{
          for (final entry in decoded.entries) '${entry.key}': entry.value,
        };
      }
    } on FormatException {
      return null;
    }
    return null;
  }

  static Map<String, Object?>? _errorObject(Map<String, Object?>? body) {
    final error = body?['error'];
    if (error is Map) {
      return <String, Object?>{
        for (final entry in error.entries) '${entry.key}': entry.value,
      };
    }
    return null;
  }

  static String? _errorCode(Map<String, Object?>? body) =>
      _nonEmptyString(_errorObject(body)?['code']);

  static String? _errorMessage(Map<String, Object?>? body) =>
      _nonEmptyString(_errorObject(body)?['message']);

  static ServerConfigDocument _serverConfigDocument(Map<String, Object?> body) {
    final config = _object(body['config']);
    if (config == null) {
      throw _protocol('the config response has no config object');
    }
    return ServerConfigDocument(
      config: Map<String, Object?>.unmodifiable(config),
      revision: _requiredString(body, 'revision'),
      updatedAt: _optionalInt(body['updated_at']),
    );
  }

  static ServerInfo _serverInfo(Map<String, Object?> body) {
    final server = _object(body['server']);
    final capabilities = _object(body['capabilities']);
    final limits = _object(body['limits']);
    return ServerInfo(
      name: _requiredString(server, 'name'),
      version: _nonEmptyString(server?['version']),
      apiVersion: _requiredString(body, 'api_version'),
      apiVersions: _stringList(body['api_versions']),
      modes: _stringList(capabilities?['modes']),
      supportedAuthAlgorithms: _stringList(
        capabilities?['supported_auth_algorithms'],
      ),
      lowBalanceThresholdMicro: _optionalInt(
        limits?['low_balance_threshold_micro'],
      ),
    );
  }

  static ServerAccount _serverAccount(Map<String, Object?> body) {
    return ServerAccount(
      accountId: _requiredString(body, 'account_id'),
      status: _requiredString(body, 'status'),
      balance: _requiredExactString(body, 'balance'),
      balanceMicro: _requiredExactString(body, 'balance_micro'),
    );
  }

  static ServerLedgerPage _serverLedgerPage(Map<String, Object?> body) {
    final rawEntries = body['entries'];
    if (rawEntries is! List) {
      throw _protocol('the ledger response has no entries list');
    }
    final entries = <ServerLedgerEntry>[];
    for (final raw in rawEntries) {
      final entry = _object(raw);
      if (entry == null) {
        throw _protocol('a ledger entry is not an object');
      }
      entries.add(_serverLedgerEntry(entry));
    }
    return ServerLedgerPage(
      entries: List<ServerLedgerEntry>.unmodifiable(entries),
      nextCursor: _nonEmptyString(body['next_cursor']),
      hasMore: body['has_more'] == true,
    );
  }

  static ServerLedgerEntry _serverLedgerEntry(Map<String, Object?> body) {
    return ServerLedgerEntry(
      id: _requiredString(body, 'id'),
      ledgerSeq: _requiredInt(body, 'ledger_seq'),
      kind: _requiredString(body, 'kind'),
      amountMicro: _requiredExactString(body, 'amount_micro'),
      balanceAfterMicro: _requiredExactString(body, 'balance_after_micro'),
      createdAt: DateTime.tryParse(_nonEmptyString(body['created_at']) ?? ''),
      serviceId: _nonEmptyString(body['service_id']),
    );
  }

  static McpSourceStatus _mcpSourceStatus(Map<String, Object?> body) {
    final error = _object(body['error']);
    return McpSourceStatus(
      name: _requiredString(body, 'name'),
      label: _nonEmptyString(body['label']),
      address: _nonEmptyString(body['address']),
      status: _requiredString(body, 'status'),
      error: error == null
          ? null
          : McpSourceError(
              code: _requiredString(error, 'code'),
              message: _nonEmptyString(error['message']) ?? '',
              status: _optionalInt(error['status']),
            ),
    );
  }

  static XiaozhiDevice _xiaozhiDevice(Map<String, Object?> body) {
    return XiaozhiDevice(
      mac: _requiredString(body, 'mac'),
      clientId: _nonEmptyString(body['client_id']),
      lastSeenAt: DateTime.tryParse(
        _nonEmptyString(body['last_seen_at']) ?? '',
      ),
      tokensUsed: _optionalInt(body['tokens_used']) ?? 0,
      multiAccount: body['multi_account'] is bool
          ? body['multi_account'] as bool
          : null,
      shared: body['shared'] == true,
    );
  }

  static AiuiServerException _protocol(String message) => AiuiServerException(
    'invalid_response',
    message,
    kind: AiuiServerErrorKind.protocol,
  );

  static Map<String, Object?>? _object(Object? value) {
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries) '${entry.key}': entry.value,
      };
    }
    return null;
  }

  static String _requiredString(Map<String, Object?>? body, String field) {
    final value = _nonEmptyString(body?[field]);
    if (value == null) throw _protocol('missing server field "$field"');
    return value;
  }

  /// Reads a money field: the contract sends an exact string; a number is
  /// accepted only as a legacy fallback and rendered back as text.
  static String _requiredExactString(Map<String, Object?> body, String field) {
    final raw = body[field];
    final value = switch (raw) {
      String text => text.trim(),
      num number => '$number',
      _ => '',
    };
    if (value.isEmpty) throw _protocol('missing server field "$field"');
    return value;
  }

  static int _requiredInt(Map<String, Object?> body, String field) {
    final raw = body[field];
    final value = _optionalInt(raw);
    if (value == null) throw _protocol('missing server field "$field"');
    return value;
  }

  /// Parses an optional trimmed string field (`null` when absent/empty).
  static String? _optionalString(Object? value) => _nonEmptyString(value);

  /// Parses an optional integer field, tolerating a numeric string and absence.
  static int? _optionalInt(Object? raw) => switch (raw) {
    int number => number,
    String text => int.tryParse(text),
    _ => null,
  };

  /// Parses a server timestamp as epoch milliseconds.
  ///
  /// The config endpoints publish epoch milliseconds while the file/vault
  /// endpoints publish ISO-8601 strings; both shapes are accepted so a server
  /// copy always carries its real `updated_at` (never a client clock).
  static int? _optionalTimestampMs(Object? raw) {
    final direct = _optionalInt(raw);
    if (direct != null) return direct;
    if (raw is! String) return null;
    final parsed = DateTime.tryParse(raw.trim());
    return parsed?.millisecondsSinceEpoch;
  }

  static String? _nonEmptyString(Object? value) {
    if (value is! String) return null;
    final text = value.trim();
    return text.isEmpty ? null : text;
  }

  static List<String> _stringList(Object? value) {
    if (value is! List) return const <String>[];
    return List<String>.unmodifiable(<String>[
      for (final item in value) ?_nonEmptyString(item),
    ]);
  }
}
