/// MCP Streamable HTTP client (SPEC 7.6, SPEC 15 step 4c).
///
/// Lifecycle: `initialize` (protocol version negotiation, capabilities) →
/// `notifications/initialized` → `tools/list` → `tools/call`. Every JSON-RPC
/// message is one HTTP POST to the configured endpoint with
/// `Accept: application/json, text/event-stream`. Responses are accepted both
/// as a single JSON object and as an SSE stream. The `Mcp-Session-Id` returned
/// by the initialize response is echoed on every later request;
/// `MCP-Protocol-Version` carries the negotiated version.
///
/// **Capabilities.** The server MUST declare `capabilities.tools` before
/// `tools/list` may be sent (MCP 2025-06-18). A server that did not negotiate
/// it yields an empty tool set without a request (R4C-04).
///
/// **Retry policy (SPEC 7.10).** A session expiry (`404`) re-initializes and
/// replays a read-only request exactly once; a second `404` fails. A
/// side-effecting (`execute`/`task`) call is NEVER replayed: it reports an
/// uncertain outcome and leaves the deliberate retry to the model or user
/// (R4C-01). A transport failure is retried once only for read-only
/// (`request`-mode) tools, selected by the caller. Reconnection beyond that is
/// an explicit re-discovery (see the tool provider), not a background loop.
///
/// **Streaming.** Responses are read incrementally with a configurable raw byte
/// cap, and the HTTP exchange is aborted as soon as the JSON-RPC response with
/// the matching id arrives, even if the server keeps the SSE stream open
/// (R4C-03). A server-initiated GET stream is not used.
///
/// **Results are untrusted.** Known content variants are checked for their
/// required fields, `structuredContent` must be a JSON object and is validated
/// against the tool's `outputSchema` when one was declared; an unknown content
/// type is preserved without interpretation (R4C-06).
///
/// **Secrets.** A token is resolved through the injected [SecretsProvider] when
/// a request is built and sent only as `Authorization: Bearer`. It never
/// appears in an exception or log; the provider additionally redacts every
/// configured secret from server-originated text (R4C-02).
library;

import 'dart:convert';

import 'package:aiui_core/aiui_core.dart'
    show
        ToolArgumentException,
        ToolArgumentValidator,
        UnsupportedToolSchemaException;
import 'package:aiui_sdk/aiui_sdk.dart' show ToolMode;

import '../http_client.dart';
import '../secrets.dart';
import 'mcp_config.dart';
import 'mcp_transport.dart';

/// One tool declared by an MCP server (`tools/list`).
final class McpRemoteTool {
  /// Creates a remote tool declaration.
  const McpRemoteTool({
    required this.name,
    required this.description,
    required this.inputSchema,
    this.outputSchema,
    this.title,
    this.readOnlyHint = false,
  });

  /// Remote (un-namespaced) tool name.
  final String name;

  /// Optional display title.
  final String? title;

  /// Model-facing description from the server; may be empty.
  final String description;

  /// JSON Schema of the tool arguments.
  final Map<String, Object?> inputSchema;

  /// The server's optional `outputSchema` for `structuredContent`.
  ///
  /// Retained so a `tools/call` result can be validated against it (R4C-06,
  /// MCP 2025-06-18 tools). It is untrusted like every other server declaration.
  final Map<String, Object?>? outputSchema;

  /// The server's `annotations.readOnlyHint` (untrusted hint, used only for
  /// the default mode mapping; it never grants permissions by itself).
  final bool readOnlyHint;
}

/// The `tools/call` result (`content[]`, `isError`, `structuredContent`).
final class McpToolCallResult {
  /// Creates a result.
  const McpToolCallResult({
    required this.content,
    required this.isError,
    this.structuredContent,
  });

  /// Content items mapped to JSON-compatible maps (text, resource,
  /// resource_link, image/audio and unknown types are preserved).
  final List<Object?> content;

  /// Whether the server marked the result as a tool execution error.
  final bool isError;

  /// Optional structured content.
  final Object? structuredContent;

  /// Short text summary used when [isError] is true.
  String get errorSummary {
    final parts = <String>[];
    for (final item in content) {
      if (item is Map && item['type'] == 'text' && item['text'] is String) {
        final text = (item['text'] as String).trim();
        if (text.isNotEmpty) parts.add(text);
      }
    }
    if (parts.isEmpty) return 'the MCP tool reported an error';
    final joined = parts.join(' ');
    return joined.length <= 500 ? joined : '${joined.substring(0, 497)}...';
  }
}

/// Streamable HTTP MCP client for one server.
final class McpClient {
  /// Creates a client.
  ///
  /// [clientName]/[clientVersion] identify this application in `initialize`.
  McpClient({
    required this.config,
    required this.httpClient,
    required this.secrets,
    this.clientName = 'aiui',
    this.clientVersion = '0.1.0',
  });

  /// Server configuration.
  final McpServerConfig config;

  /// Transport used for every request.
  final HttpClientPort httpClient;

  /// Secret lookup for the configured token reference.
  final SecretsProvider secrets;

  /// Application name sent in `clientInfo`.
  final String clientName;

  /// Application version sent in `clientInfo`.
  final String clientVersion;

  int _nextId = 1;
  String? _sessionId;
  String? _negotiatedVersion;
  Map<String, Object?> _serverCapabilities = const <String, Object?>{};
  bool _initialized = false;
  Future<void>? _initializing;

  /// Negotiated protocol version, or `null` before initialization.
  String? get protocolVersion => _negotiatedVersion;

  /// Server capabilities reported by the initialize response.
  Map<String, Object?> get serverCapabilities => _serverCapabilities;

  /// Whether the server declared the `tools` capability.
  bool get supportsTools => _serverCapabilities.containsKey('tools');

  /// Current session id, or `null` when the server does not use sessions.
  String? get sessionId => _sessionId;

  /// Whether initialization completed.
  bool get isInitialized => _initialized;

  /// Initializes the MCP session (idempotent).
  Future<void> initialize() {
    if (_initialized) return Future<void>.value();
    return _initializing ??= _initialize().whenComplete(
      () => _initializing = null,
    );
  }

  /// Fetches every page of `tools/list`.
  ///
  /// Returns an empty list without sending `tools/list` when the server did not
  /// negotiate the `tools` capability (MCP 2025-06-18; R4C-04). Read-only, so a
  /// transport failure is retried once after re-initialization.
  Future<List<McpRemoteTool>> listTools() => _withSession(
    _listTools,
    retryTransport: true,
    replayOnSessionExpiry: true,
  );

  /// Calls one remote tool.
  ///
  /// [retryTransport] must be `true` only for read-only tools; side-effecting
  /// calls are retried only when the server rejected the session (no execution
  /// could have happened). A side-effecting session expiry is never replayed:
  /// it fails with [McpUncertainOutcomeException] (R4C-01).
  ///
  /// [outputSchema] is the tool's declared output schema; when present and the
  /// result carries `structuredContent`, the value is validated against it.
  Future<McpToolCallResult> callTool(
    String name,
    Map<String, Object?> arguments, {
    required bool retryTransport,
    Map<String, Object?>? outputSchema,
  }) => _withSession(
    () => _callTool(name, arguments, outputSchema),
    retryTransport: retryTransport,
    replayOnSessionExpiry: retryTransport,
  );

  /// Terminates the session when the server supports it (best effort).
  ///
  /// Failures are swallowed: shutdown must not be blocked by a server that does
  /// not implement `DELETE` (405 is expected) or is already gone.
  Future<void> dispose() async {
    final session = _sessionId;
    if (session == null) {
      _resetSession();
      return;
    }
    try {
      final headers = _headers(sessionId: session, includeVersion: true);
      await httpClient.send(
        HttpTransportRequest(
          method: 'DELETE',
          url: config.endpointUri,
          headers: headers,
        ),
        timeout: config.timeout,
      );
    } on Object {
      // Best effort: the local session is dropped either way.
    } finally {
      _resetSession();
    }
  }

  Future<void> _initialize() async {
    _resetSession();
    final id = _nextId++;
    final exchange = await _post(<String, Object?>{
      'jsonrpc': McpProtocol.jsonRpcVersion,
      'id': id,
      'method': 'initialize',
      'params': <String, Object?>{
        'protocolVersion': McpProtocol.latestVersion,
        'capabilities': const <String, Object?>{},
        'clientInfo': <String, Object?>{
          'name': clientName,
          'version': clientVersion,
        },
      },
    });

    final response = _responseFor(exchange.messages, id);
    _throwIfError(response);
    final result = response['result'];
    if (result is! Map) {
      throw const McpProtocolException(
        'the initialize result is not an object',
      );
    }
    final version = result['protocolVersion'];
    if (version is! String ||
        !McpProtocol.supportedVersions.contains(version)) {
      throw const McpProtocolException(
        'the server selected an unsupported protocol version',
      );
    }
    _negotiatedVersion = version;
    final rawCapabilities = result['capabilities'];
    _serverCapabilities = rawCapabilities is Map
        ? _plainMap(rawCapabilities)
        : const <String, Object?>{};

    final rawSession = exchange.response.headerValue('mcp-session-id')?.trim();
    _sessionId = (rawSession == null || rawSession.isEmpty) ? null : rawSession;

    await _post(<String, Object?>{
      'jsonrpc': McpProtocol.jsonRpcVersion,
      'method': 'notifications/initialized',
    }, notification: true);
    _initialized = true;
  }

  Future<List<McpRemoteTool>> _listTools() async {
    await initialize();
    if (!supportsTools) {
      // MCP 2025-06-18: a server MUST declare the tools capability; a client
      // must not call tools/list otherwise. An empty set is non-fatal.
      return const <McpRemoteTool>[];
    }
    final tools = <McpRemoteTool>[];
    String? cursor;
    for (var page = 0; page < 100; page++) {
      final params = <String, Object?>{};
      if (cursor != null) params['cursor'] = cursor;
      final result = await _request('tools/list', params);
      final rawTools = result['tools'];
      if (rawTools is! List) {
        throw const McpProtocolException(
          'the tools/list result has no tools array',
        );
      }
      for (final raw in rawTools) {
        tools.add(_parseTool(raw));
      }
      final next = result['nextCursor'];
      if (next is! String || next.isEmpty) return tools;
      cursor = next;
    }
    throw const McpProtocolException(
      'tools/list exceeded the pagination safety limit',
    );
  }

  McpRemoteTool _parseTool(Object? raw) {
    if (raw is! Map) {
      throw const McpProtocolException('a tool declaration is not an object');
    }
    final name = raw['name'];
    if (name is! String || name.trim().isEmpty) {
      throw const McpProtocolException('a tool declaration has no name');
    }
    final rawSchema = raw['inputSchema'];
    if (rawSchema is! Map) {
      throw const McpProtocolException(
        'a tool declaration has no inputSchema object',
      );
    }
    final schema = <String, Object?>{};
    for (final entry in rawSchema.entries) {
      if (entry.key is! String) {
        throw const McpProtocolException(
          'a tool inputSchema has a non-string key',
        );
      }
      schema[entry.key as String] = entry.value;
    }
    final rawOutputSchema = raw['outputSchema'];
    Map<String, Object?>? outputSchema;
    if (rawOutputSchema != null) {
      if (rawOutputSchema is! Map) {
        throw const McpProtocolException(
          'a tool outputSchema is not an object',
        );
      }
      final plainOutput = _plainMap(rawOutputSchema);
      if (plainOutput['type'] != 'object') {
        // MCP 2025-06-18: outputSchema is a JSON Schema object whose root type
        // is "object"; anything else is a malformed declaration (N4C-02).
        throw const McpProtocolException(
          'a tool outputSchema must have root type "object"',
        );
      }
      outputSchema = plainOutput;
    }
    final annotations = raw['annotations'];
    final readOnlyHint =
        annotations is Map && annotations['readOnlyHint'] == true;
    final description = raw['description'];
    final title = raw['title'];
    return McpRemoteTool(
      name: name,
      description: description is String ? description : '',
      inputSchema: schema,
      outputSchema: outputSchema,
      title: title is String ? title : null,
      readOnlyHint: readOnlyHint,
    );
  }

  Future<McpToolCallResult> _callTool(
    String name,
    Map<String, Object?> arguments,
    Map<String, Object?>? outputSchema,
  ) async {
    await initialize();
    final result = await _request('tools/call', <String, Object?>{
      'name': name,
      'arguments': arguments,
    });
    // MCP 2025-06-18: `content` is REQUIRED (an absent or explicit null value
    // is a malformed result, not an empty one) and `isError`, when present,
    // must be a boolean (N4C-02).
    if (!result.containsKey('content') || result['content'] == null) {
      throw const McpInvalidResultException(
        'the tools/call result has no content array',
      );
    }
    final rawContent = result['content'];
    if (rawContent is! List) {
      throw const McpInvalidResultException(
        'the tools/call content is not an array',
      );
    }
    final content = <Object?>[
      for (final item in rawContent) _mapContentItem(item),
    ];
    var isError = false;
    if (result.containsKey('isError')) {
      final rawIsError = result['isError'];
      if (rawIsError is! bool) {
        throw const McpInvalidResultException(
          'the tools/call isError is not a boolean',
        );
      }
      isError = rawIsError;
    }
    Object? structuredContent;
    // An explicit `structuredContent: null` is malformed; only an absent key
    // means "no structured content" (N4C-02).
    if (result.containsKey('structuredContent')) {
      final rawStructured = result['structuredContent'];
      if (rawStructured is! Map) {
        throw const McpInvalidResultException(
          'the tools/call structuredContent is not a JSON object',
        );
      }
      final plain = _plainMap(rawStructured);
      if (outputSchema != null) {
        _validateStructuredContent(name, outputSchema, plain);
      }
      structuredContent = plain;
    }
    return McpToolCallResult(
      content: content,
      isError: isError,
      structuredContent: structuredContent,
    );
  }

  void _validateStructuredContent(
    String tool,
    Map<String, Object?> outputSchema,
    Map<String, Object?> value,
  ) {
    const validator = ToolArgumentValidator();
    try {
      validator.validate(tool, outputSchema, value);
    } on ToolArgumentException catch (error) {
      throw McpInvalidResultException(
        'the structuredContent of "$tool" does not match its outputSchema: '
        '${error.issues.join('; ')}',
      );
    } on UnsupportedToolSchemaException catch (error) {
      throw McpInvalidResultException(
        'the outputSchema of "$tool" uses an unsupported construct '
        '(${error.path}: ${error.keyword}); the result was not accepted',
      );
    }
  }

  Object? _mapContentItem(Object? raw) {
    if (raw is! Map) {
      throw const McpInvalidResultException(
        'a tool result content item is not an object',
      );
    }
    final item = <String, Object?>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) {
        throw const McpInvalidResultException(
          'a tool result content item has a non-string key',
        );
      }
      item[entry.key as String] = entry.value;
    }
    final type = item['type'];
    switch (type) {
      case 'text':
        final text = item['text'];
        if (text is! String) {
          throw const McpInvalidResultException(
            'a text content item has no text',
          );
        }
        return <String, Object?>{'type': 'text', 'text': text};
      case 'image':
      case 'audio':
        if (item['data'] is! String || item['mimeType'] is! String) {
          throw McpInvalidResultException(
            'an $type content item requires data and mimeType',
          );
        }
        return item;
      case 'resource':
        final resource = item['resource'];
        if (resource is! Map) {
          throw const McpInvalidResultException(
            'a resource content item has no resource object',
          );
        }
        final plain = _plainMap(resource);
        _validateResource(plain);
        return <String, Object?>{'type': 'resource', 'resource': plain};
      case 'resource_link':
        // MCP ResourceLink extends Resource extends BaseMetadata: `name` is
        // required. `mimeType` and `description` remain optional (N4C-02).
        final uri = item['uri'];
        if (uri is! String || uri.trim().isEmpty) {
          throw const McpInvalidResultException(
            'a resource_link content item has no uri',
          );
        }
        final name = item['name'];
        if (name is! String || name.trim().isEmpty) {
          throw const McpInvalidResultException(
            'a resource_link content item has no name',
          );
        }
        for (final key in const <String>['description', 'mimeType']) {
          if (item[key] != null && item[key] is! String) {
            throw McpInvalidResultException(
              'a resource_link content item has a non-string $key',
            );
          }
        }
        return <String, Object?>{
          'type': 'resource_link',
          'uri': uri,
          'name': name,
          if (item['description'] != null) 'description': item['description'],
          if (item['mimeType'] != null) 'mimeType': item['mimeType'],
        };
      default:
        // Unknown content types are preserved as JSON data so the runtime's
        // size/JSON checks still apply. Unknown data is never interpreted as a
        // policy or permission, and it never crashes the call.
        return item;
    }
  }

  void _validateResource(Map<String, Object?> resource) {
    final uri = resource['uri'];
    if (uri is! String || uri.trim().isEmpty) {
      throw const McpInvalidResultException('an embedded resource has no uri');
    }
    final hasText = resource.containsKey('text');
    final hasBlob = resource.containsKey('blob');
    if (hasText == hasBlob) {
      // MCP TextResourceContents/BlobResourceContents carry exactly one of the
      // two payload fields.
      throw const McpInvalidResultException(
        'an embedded resource must have exactly one of text or blob',
      );
    }
    if (hasText && resource['text'] is! String) {
      throw const McpInvalidResultException(
        'an embedded resource text is not a string',
      );
    }
    if (hasBlob && resource['blob'] is! String) {
      throw const McpInvalidResultException(
        'an embedded resource blob is not a string',
      );
    }
    if (resource['mimeType'] != null && resource['mimeType'] is! String) {
      throw const McpInvalidResultException(
        'an embedded resource mimeType is not a string',
      );
    }
  }

  Map<String, Object?> _plainMap(Map<dynamic, dynamic> raw) {
    final result = <String, Object?>{};
    for (final entry in raw.entries) {
      if (entry.key is! String) {
        throw const McpProtocolException(
          'a tool resource has a non-string key',
        );
      }
      result[entry.key as String] = entry.value;
    }
    return result;
  }

  Future<T> _withSession<T>(
    Future<T> Function() action, {
    required bool retryTransport,
    required bool replayOnSessionExpiry,
  }) async {
    try {
      return await action();
    } on McpSessionExpiredException {
      _resetSession();
      if (!replayOnSessionExpiry) {
        // A side-effecting request may have been executed before the session
        // was rejected. Never replay it automatically (SPEC 7.10).
        throw const McpUncertainOutcomeException();
      }
      try {
        return await action();
      } on McpSessionExpiredException {
        // Bounded replay: exactly one re-initialization and one replay.
        _resetSession();
        rethrow;
      }
    } on McpTransportException {
      if (!retryTransport) rethrow;
      _resetSession();
      return action();
    }
  }

  Future<Map<String, Object?>> _request(
    String method,
    Map<String, Object?> params,
  ) async {
    final id = _nextId++;
    final exchange = await _post(<String, Object?>{
      'jsonrpc': McpProtocol.jsonRpcVersion,
      'id': id,
      'method': method,
      'params': params,
    });
    final response = _responseFor(exchange.messages, id);
    _throwIfError(response);
    final result = response['result'];
    if (result is! Map) {
      throw McpProtocolException('the $method result is not an object');
    }
    return _plainMap(result);
  }

  Future<_McpExchange> _post(
    Map<String, Object?> message, {
    bool notification = false,
  }) async {
    final headers = _headers(
      sessionId: _sessionId,
      includeVersion: _negotiatedVersion != null,
    );
    final requestId = message['id'];
    final collected = <Map<String, Object?>>[];
    final accumulator = SseDataAccumulator();
    final body = StringBuffer();
    var sse = false;
    var json = false;
    var feedBufferedBody = false;
    var matched = false;

    bool consume(String data) {
      for (final decoded in decodeJsonRpcData(data)) {
        collected.add(decoded);
        if (!notification && _isResponseFor(decoded, requestId)) {
          matched = true;
          return true;
        }
      }
      return false;
    }

    bool onChunk(String chunk, String? contentType) {
      body.write(chunk);
      if (json) return false;
      if (!sse) {
        if (contentType == 'text/event-stream') {
          sse = true;
          feedBufferedBody = true;
        } else if (contentType == null) {
          final trimmed = body.toString().trimLeft();
          if (trimmed.isEmpty) return false;
          final first = trimmed[0];
          if (first == '{' || first == '[') {
            json = true;
            return false;
          }
          const ssePrefixes = <String>['data:', 'event:', 'id:', 'retry:', ':'];
          if (!ssePrefixes.any((prefix) => trimmed.startsWith(prefix))) {
            // A partial prefix such as "da"; wait for the next chunk.
            return false;
          }
          sse = true;
          feedBufferedBody = true;
        } else {
          json = true;
          return false;
        }
      }
      final payloads = feedBufferedBody
          ? accumulator.add(body.toString())
          : accumulator.add(chunk);
      feedBufferedBody = false;
      for (final data in payloads) {
        if (consume(data)) return true;
      }
      return false;
    }

    final HttpTransportResponse response;
    try {
      response = await httpClient.sendStreaming(
        HttpTransportRequest(
          method: 'POST',
          url: config.endpointUri,
          headers: headers,
          body: jsonEncode(message),
        ),
        timeout: config.timeout,
        maxResponseBytes: config.maxResponseBytes,
        onChunk: onChunk,
      );
    } on HttpTransportException catch (error) {
      throw McpTransportException(error.message);
    }

    if (_sessionId != null && response.statusCode == 404) {
      throw const McpSessionExpiredException();
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw McpHttpException(
        response.statusCode,
        'the MCP endpoint returned HTTP ${response.statusCode}',
      );
    }
    if (notification) {
      return _McpExchange(response, const <Map<String, Object?>>[]);
    }
    final List<Map<String, Object?>> messages;
    if (sse) {
      // Flush an event that ended without the final blank line because the
      // server closed the stream. After an early stop the matching response is
      // already in [collected]; a trailing partial event is ignored.
      if (!matched) {
        for (final data in accumulator.close()) {
          consume(data);
        }
      }
      messages = collected;
    } else {
      messages = decodeJsonRpcMessages(response);
    }
    if (messages.isEmpty) {
      throw const McpProtocolException(
        'the MCP endpoint returned no JSON-RPC response',
      );
    }
    return _McpExchange(response, messages);
  }

  Map<String, String> _headers({
    required String? sessionId,
    required bool includeVersion,
  }) {
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'Accept': 'application/json, text/event-stream',
    };
    if (sessionId != null) headers['Mcp-Session-Id'] = sessionId;
    final version = _negotiatedVersion;
    if (includeVersion && version != null) {
      headers['MCP-Protocol-Version'] = version;
    }
    final token = _token();
    if (token != null) headers['Authorization'] = 'Bearer $token';
    return headers;
  }

  String? _token() {
    final reference = config.tokenSecretName;
    if (reference == null) return null;
    final value = secrets.lookup(reference);
    if (value == null || value.trim().isEmpty) {
      throw const McpProtocolException(
        'the configured MCP credential is unavailable',
      );
    }
    return value.trim();
  }

  Map<String, Object?> _responseFor(
    List<Map<String, Object?>> messages,
    int id,
  ) {
    for (final message in messages) {
      if (_isResponseFor(message, id)) return message;
    }
    throw const McpProtocolException(
      'the MCP endpoint returned no response for the request',
    );
  }

  /// Whether [message] is a JSON-RPC response for [id].
  ///
  /// A server-initiated request has its own id space and also carries `id`; it
  /// must never be mistaken for the response, in early completion or when
  /// selecting the reply (N4C-03). A response has no `method` and carries
  /// either `result` or `error`.
  bool _isResponseFor(Map<String, Object?> message, Object? id) =>
      message['id'] != null &&
      message['id'] == id &&
      !message.containsKey('method') &&
      (message.containsKey('result') || message.containsKey('error'));

  void _throwIfError(Map<String, Object?> response) {
    final error = response['error'];
    if (error == null) return;
    var code = 'unknown';
    if (error is Map) {
      final rawCode = error['code'];
      // JSON-RPC defines `code` as an integer. A string (or any other type) is
      // not a usable diagnostic and is reported as unknown (N4C-01).
      if (rawCode is int) code = '$rawCode';
    }
    // Server-supplied text is untrusted and may reflect a credential. Only the
    // stable numeric code is reported; details are never copied into a
    // diagnostic or the model-visible error (R4C-02).
    throw McpProtocolException(
      'the MCP server returned a JSON-RPC error (code $code)',
    );
  }

  void _resetSession() {
    _initialized = false;
    _sessionId = null;
    _negotiatedVersion = null;
    _serverCapabilities = const <String, Object?>{};
  }
}

final class _McpExchange {
  const _McpExchange(this.response, this.messages);

  final HttpTransportResponse response;
  final List<Map<String, Object?>> messages;
}

/// Maps a remote tool to the runtime cancellation mode.
///
/// SPEC 7.6 / SPEC 20.3 decision: `readOnlyHint: true` → `request`, otherwise
/// `execute`; a configured per-server [McpServerConfig.defaultMode] wins.
ToolMode mcpToolMode(McpServerConfig config, McpRemoteTool tool) =>
    config.defaultMode ??
    (tool.readOnlyHint ? ToolMode.request : ToolMode.execute);
