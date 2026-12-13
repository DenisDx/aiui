import 'dart:convert';
import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/http_client_io.dart';
import 'package:aiui/tools/mcp/mcp.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

const String _token = 'test-mcp-token-not-a-real-secret';

final class _McpRequestRecord {
  _McpRequestRecord(this.method, this.path, this.headers, this.message);

  final String method;
  final String path;
  final Map<String, String> headers;
  final Map<String, Object?> message;

  String? header(String name) {
    final wanted = name.toLowerCase();
    for (final entry in headers.entries) {
      if (entry.key.toLowerCase() == wanted) return entry.value;
    }
    return null;
  }

  String? get methodName => message['method'] as String?;
}

/// Minimal Streamable HTTP MCP server used by the client/provider tests.
final class _FakeMcpServer {
  _FakeMcpServer._(this._server) {
    _server.listen(_handle);
  }

  final HttpServer _server;
  final List<_McpRequestRecord> requests = <_McpRequestRecord>[];
  final Map<String, Duration> delays = <String, Duration>{};

  List<Map<String, Object?>> tools = <Map<String, Object?>>[
    <String, Object?>{
      'name': 'echo',
      'description': 'Echo text',
      'inputSchema': <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'text': <String, Object?>{'type': 'string'},
        },
        'required': <String>['text'],
      },
      'annotations': <String, Object?>{'readOnlyHint': true},
    },
  ];

  bool sse = false;
  bool requireSession = false;
  bool expireNextRequest = false;
  bool expireAllRequests = false;
  bool toolError = false;
  bool toolsCapability = true;
  bool initializedNotificationSeen = false;
  int initializeCount = 0;
  int deleteCount = 0;
  int toolInvocationCount = 0;
  String? sessionId;
  String? requestedVersion;
  String? versionResponse;
  String sessionHeaderName = 'Mcp-Session-Id';

  /// A JSON-RPC error returned for [errorMethod] instead of a normal result.
  String? errorMethod;
  Object? errorCode = -32603;
  String errorMessage = 'internal error';
  int errorBeforeRequestCount = 0;

  /// When true, an `initialize` after the first one fails with a JSON-RPC
  /// error (exercise the re-initialize failure path after a session 404).
  bool failReinitialize = false;

  /// When true, an SSE reply first carries a server request that reuses the
  /// client request id (server requests have an independent id space).
  bool sseServerRequestSameId = false;

  /// When true, a JSON reply is an array whose first element is a server
  /// request that reuses the client request id.
  bool jsonArrayServerRequestSameId = false;

  /// When true, a `tools/call` that is answered with a session 404 increments
  /// [toolInvocationCount] first, modeling a side effect that already ran.
  bool countInvocationBeforeExpiry = false;

  /// When set, `tools/list` returns these pages and a `nextCursor` between them.
  List<List<Map<String, Object?>>>? toolPages;

  /// When set, overrides the normal `tools/call` result.
  Map<String, Object?>? toolCallResult;

  /// When set, an SSE response stays open this long after writing the reply.
  Duration? holdSseAfterReply;

  /// When set, the named request is answered with a body of this many bytes.
  String? oversizeMethod;
  int oversizeBytes = 0;
  bool oversizeSse = false;

  static Future<_FakeMcpServer> start({
    bool sse = false,
    bool requireSession = false,
  }) async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final fake = _FakeMcpServer._(server)
      ..sse = sse
      ..requireSession = requireSession;
    return fake;
  }

  int get port => _server.port;

  Uri get origin => Uri.parse('http://127.0.0.1:$port');

  List<_McpRequestRecord> requestsFor(String method) =>
      requests.where((request) => request.methodName == method).toList();

  Future<void> close() => _server.close(force: true);

  Future<void> _handle(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    if (request.method == 'DELETE') {
      deleteCount++;
      sessionId = null;
      request.response.statusCode = 200;
      await request.response.close();
      return;
    }
    if (request.method != 'POST') {
      request.response.statusCode = 405;
      await request.response.close();
      return;
    }
    final decoded = body.isEmpty ? null : jsonDecode(body);
    final message = decoded is Map
        ? <String, Object?>{
            for (final entry in decoded.entries) '${entry.key}': entry.value,
          }
        : <String, Object?>{};
    final headers = <String, String>{};
    request.headers.forEach((name, values) {
      headers[name] = values.join(', ');
    });
    final record = _McpRequestRecord(
      request.method,
      request.uri.path,
      headers,
      message,
    );
    requests.add(record);

    final method = message['method'];
    final delay = delays[method];
    if (delay != null) await Future<void>.delayed(delay);

    if (method == 'notifications/initialized') {
      initializedNotificationSeen = true;
      request.response.statusCode = 202;
      await request.response.close();
      return;
    }

    if (method == errorMethod) {
      errorBeforeRequestCount++;
      await _replyError(request, message['id'], errorCode, errorMessage);
      return;
    }

    if (method == oversizeMethod && oversizeBytes > 0) {
      await _replyOversize(
        request,
        message['id'],
        sse: oversizeSse,
        bytes: oversizeBytes,
      );
      return;
    }

    if (method == 'initialize') {
      if (failReinitialize && initializeCount >= 1) {
        await _replyError(
          request,
          message['id'],
          -32603,
          're-initialization refused',
        );
        return;
      }
      initializeCount++;
      final params = message['params'];
      requestedVersion = params is Map
          ? params['protocolVersion'] as String?
          : null;
      sessionId = 'session-$initializeCount';
      await _reply(request, message['id'], <String, Object?>{
        'protocolVersion': versionResponse ?? requestedVersion ?? '2025-06-18',
        'capabilities': <String, Object?>{
          if (toolsCapability) 'tools': <String, Object?>{},
        },
        'serverInfo': <String, Object?>{'name': 'fake', 'version': '1.0.0'},
      }, sessionHeader: sessionId);
      return;
    }

    if (requireSession &&
        request.headers.value('Mcp-Session-Id') != sessionId) {
      request.response.statusCode = 400;
      await request.response.close();
      return;
    }
    if (expireNextRequest || expireAllRequests) {
      expireNextRequest = false;
      if (countInvocationBeforeExpiry && method == 'tools/call') {
        // Model a server that executed the side effect and only then rejected
        // the session: exactly-once is observable in this counter.
        toolInvocationCount++;
      }
      sessionId = null;
      request.response.statusCode = 404;
      await request.response.close();
      return;
    }

    if (method == 'tools/list') {
      final pages = toolPages;
      if (pages == null) {
        await _reply(request, message['id'], <String, Object?>{'tools': tools});
        return;
      }
      final params = message['params'];
      final rawCursor = params is Map ? params['cursor'] : null;
      final pageIndex = rawCursor is String && rawCursor.startsWith('page-')
          ? int.tryParse(rawCursor.substring('page-'.length)) ?? 0
          : 0;
      final page = pageIndex < pages.length
          ? pages[pageIndex]
          : const <Map<String, Object?>>[];
      final next = pageIndex + 1 < pages.length
          ? 'page-${pageIndex + 1}'
          : null;
      await _reply(request, message['id'], <String, Object?>{
        'tools': page,
        'nextCursor': ?next,
      });
      return;
    }
    if (method == 'tools/call') {
      toolInvocationCount++;
      final override = toolCallResult;
      if (override != null) {
        await _reply(request, message['id'], override);
        return;
      }
      await _reply(request, message['id'], <String, Object?>{
        'content': <Object?>[
          <String, Object?>{
            'type': 'text',
            'text': toolError ? 'server tool failure' : 'echo ok',
          },
        ],
        'isError': toolError,
      });
      return;
    }

    await _replyError(request, message['id'], -32601, 'unknown method');
  }

  Future<void> _reply(
    HttpRequest request,
    Object? id,
    Map<String, Object?> result, {
    String? sessionHeader,
  }) async {
    if (sessionHeader != null) {
      request.response.headers.set(sessionHeaderName, sessionHeader);
    }
    final payload = <String, Object?>{
      'jsonrpc': '2.0',
      'id': id,
      'result': result,
    };
    if (sse) {
      request.response.bufferOutput = false;
      request.response.headers.set(
        HttpHeaders.contentTypeHeader,
        'text/event-stream',
      );
      request.response.write('event: message\n');
      request.response.write('id: 1\n');
      request.response.write(
        'data: ${jsonEncode(<String, Object?>{'jsonrpc': '2.0', 'method': 'notifications/progress'})}\n\n',
      );
      if (sseServerRequestSameId) {
        request.response.write(
          'data: ${jsonEncode(<String, Object?>{'jsonrpc': '2.0', 'id': id, 'method': 'roots/list', 'params': <String, Object?>{}})}\n\n',
        );
      }
      request.response.write('data: ${jsonEncode(payload)}\n\n');
    } else {
      request.response.headers.contentType = ContentType.json;
      if (jsonArrayServerRequestSameId) {
        request.response.write(
          jsonEncode(<Object?>[
            <String, Object?>{
              'jsonrpc': '2.0',
              'id': id,
              'method': 'roots/list',
              'params': <String, Object?>{},
            },
            payload,
          ]),
        );
      } else {
        request.response.write(jsonEncode(payload));
      }
    }
    if (sse) await request.response.flush();
    final hold = holdSseAfterReply;
    if (sse && hold != null) await Future<void>.delayed(hold);
    try {
      await request.response.close();
    } on Object {
      // The client may have aborted after receiving the matching response.
    }
  }

  Future<void> _replyOversize(
    HttpRequest request,
    Object? id, {
    required bool sse,
    required int bytes,
  }) async {
    final padding = 'x' * bytes;
    request.response.bufferOutput = false;
    final payload = jsonEncode(<String, Object?>{
      'jsonrpc': '2.0',
      'id': id,
      'result': <String, Object?>{'tools': <Object?>[], 'padding': padding},
    });
    if (sse) {
      request.response.bufferOutput = false;
      request.response.headers.set(
        HttpHeaders.contentTypeHeader,
        'text/event-stream',
      );
      request.response.write('data: $payload\n\n');
    } else {
      request.response.headers.contentType = ContentType.json;
      request.response.write(payload);
    }
    try {
      await request.response.flush();
      await request.response.close();
    } on Object {
      // The client aborted on the size cap.
    }
  }

  Future<void> _replyError(
    HttpRequest request,
    Object? id,
    Object? code,
    String message,
  ) async {
    request.response.headers.contentType = ContentType.json;
    request.response.write(
      jsonEncode(<String, Object?>{
        'jsonrpc': '2.0',
        'id': id,
        'error': <String, Object?>{'code': code, 'message': message},
      }),
    );
    await request.response.close();
  }
}

McpServerConfig _serverConfig(
  _FakeMcpServer server, {
  String id = 'srv',
  bool enabled = true,
  bool approved = true,
  List<String> allowedTools = const <String>[],
  ToolMode? defaultMode,
  Duration timeout = const Duration(seconds: 2),
  int maxResponseBytes = 4 * 1024 * 1024,
  String? tokenSecretName,
}) => McpServerConfig(
  id: id,
  host: '127.0.0.1',
  port: server.port,
  path: '/mcp',
  enabled: enabled,
  approval: approved ? McpApprovalState.approved : McpApprovalState.unapproved,
  allowedTools: allowedTools,
  defaultMode: defaultMode,
  timeout: timeout,
  maxResponseBytes: maxResponseBytes,
  tokenSecretName: tokenSecretName,
);

McpToolProvider _provider({
  McpErrorReporter? onError,
  SecretsProvider? secrets,
  HttpClientPort? httpClient,
  Iterable<String> additionalRedactedSecrets = const <String>[],
}) => McpToolProvider(
  httpClient: httpClient ?? const IoHttpClient(),
  secrets: secrets ?? MapSecretsProvider(<String, String>{'MCP_TOKEN': _token}),
  onError: onError,
  additionalRedactedSecrets: additionalRedactedSecrets,
);

/// Delegating transport that fails the first post of [method].
final class _FlakyHttpClient implements HttpClientPort {
  _FlakyHttpClient(this._inner, {required this.method});

  final HttpClientPort _inner;
  final String method;
  int failures = 1;

  bool _shouldFail(HttpTransportRequest request) {
    final body = request.body;
    if (failures <= 0 || body == null) return false;
    if (!body.contains('"method":"$method"')) return false;
    failures--;
    return true;
  }

  @override
  Future<HttpTransportResponse> send(
    HttpTransportRequest request, {
    required Duration timeout,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => sendStreaming(
    request,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    onChunk: (_, _) => false,
  );

  @override
  Future<HttpTransportResponse> sendStreaming(
    HttpTransportRequest request, {
    required Duration timeout,
    required HttpStreamConsumer onChunk,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) {
    if (_shouldFail(request)) {
      throw const HttpTransportException('simulated transport failure');
    }
    return _inner.sendStreaming(
      request,
      timeout: timeout,
      maxResponseBytes: maxResponseBytes,
      onChunk: onChunk,
    );
  }
}

final class _CollectingErrors {
  final List<({String serverId, String code, String message})> entries =
      <({String serverId, String code, String message})>[];

  void call(McpServerConfig server, String code, String message) {
    entries.add((serverId: server.id, code: code, message: message));
  }
}

final class _CollectingSink implements RouterDiagnosticSink {
  final List<RouterDiagnostic> diagnostics = <RouterDiagnostic>[];

  @override
  void onDiagnostic(RouterDiagnostic diagnostic) {
    diagnostics.add(diagnostic);
  }
}

final class _RuntimeHarness {
  _RuntimeHarness._(this.runtime, this.session, this.events, this.sink);

  final ToolRuntime runtime;
  final RouterSession session;
  final List<EventPacket> events;
  final _CollectingSink sink;

  static _RuntimeHarness create(List<ToolRegistration> tools) {
    final registry = AiuiRegistryImpl(logChains: false);
    for (final tool in tools) {
      registry.registerTool(tool.spec, tool.handler);
    }
    registry.freeze();
    final toolRegistry = ToolRegistryImpl(catalog: registry);
    final events = <EventPacket>[];
    final sink = _CollectingSink();
    final session = RouterSession(sid: 's1', dedupCacheSize: 32);
    final runtime = ToolRuntime(
      registry: toolRegistry,
      taskStore: InMemoryTaskStore(),
      hooks: registry,
      diagnostics: sink,
      clock: () => 1000,
      config: ToolRuntimeConfig(
        callTimeout: const Duration(seconds: 2),
        confirmationTimeout: const Duration(milliseconds: 50),
      ),
      confirmationTrust: const ToolConfirmationTrust(
        trustedNodeIds: <String>{'screen_chat'},
      ),
    );
    runtime.attachEventSink((session, event) => events.add(event));
    return _RuntimeHarness._(runtime, session, events, sink);
  }

  Future<void> call(
    String name, {
    Map<String, Object?> arguments = const <String, Object?>{},
    String callId = 'call_1',
  }) => runtime.handleToolCall(
    session,
    EventPacket(
      sid: 's1',
      ttl: 5,
      epoch: 0,
      seq: 1,
      ts: 1000,
      src: 'model',
      kind: EventKinds.toolCall,
      payload: <String, Object?>{
        'name': name,
        'arguments': arguments,
        'call_id': callId,
      },
    ),
  );

  EventPacket? get result {
    for (final event in events.reversed) {
      if (event.kind == EventKinds.toolResult) return event;
    }
    return null;
  }

  EventPacket? resultFor(String callId) {
    for (final event in events.reversed) {
      if (event.kind == EventKinds.toolResult &&
          event.payload?['call_id'] == callId) {
        return event;
      }
    }
    return null;
  }

  EventPacket? confirmationFor(String callId) {
    for (final event in events.reversed) {
      if (event.kind == EventKinds.confirmationRequired &&
          event.payload?['call_id'] == callId) {
        return event;
      }
    }
    return null;
  }

  bool confirm(String callId, {required bool allow}) =>
      runtime.handleConfirmationResponse(
        session,
        EventPacket(
          sid: 's1',
          ttl: 5,
          epoch: 0,
          seq: 2,
          ts: 1000,
          src: 'screen_chat',
          kind: EventKinds.confirmationResponse,
          payload: <String, Object?>{
            'call_id': callId,
            'decision': allow ? 'allow' : 'reject',
          },
        ),
      );

  void dispose() => runtime.dispose();
}

Future<void> _waitFor(
  bool Function() predicate, {
  String reason = 'condition was not met',
}) async {
  for (var attempt = 0; attempt < 2000; attempt++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail(reason);
}

void main() {
  group('McpServerConfig', () {
    test('defaults, endpoint derivation and validation', () {
      final config = McpServerConfig(id: 'a', host: 'example.com');
      expect(config.enabled, isTrue);
      expect(config.approved, isFalse, reason: 'import-safe default');
      expect(config.endpointUri, Uri.parse('http://example.com/mcp'));

      final secure = McpServerConfig(
        id: 'a',
        host: 'example.com',
        port: 443,
        tls: true,
      );
      expect(secure.endpointUri, Uri.parse('https://example.com/mcp'));

      expect(() => McpServerConfig(id: '', host: 'x'), throwsArgumentError);
      expect(
        () => McpServerConfig(id: 'a', host: 'x', port: 70000),
        throwsArgumentError,
      );
      expect(
        () => McpServerConfig(id: 'a', host: 'x', path: 'mcp'),
        throwsArgumentError,
      );
      expect(
        () => McpServerConfig(id: 'a', host: 'x', timeout: Duration.zero),
        throwsArgumentError,
      );
      expect(
        () => McpServerConfig(id: 'a', host: 'x', maxResponseBytes: 0),
        throwsArgumentError,
      );
    });
  });

  group('discovery', () {
    late _FakeMcpServer server;

    setUp(() async {
      server = await _FakeMcpServer.start(requireSession: true);
    });

    tearDown(() async {
      await server.close();
    });

    test('initializes, lists tools and namespaces them', () async {
      final provider = _provider();
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[_serverConfig(server)]);

      expect(provider.tools, hasLength(1));
      final spec = provider.tools.single.spec;
      expect(spec.name, 'srv_echo');
      expect(spec.mode, ToolMode.request);
      expect(spec.parameters['type'], 'object');

      expect(server.initializeCount, 1);
      expect(server.initializedNotificationSeen, isTrue);
      expect(server.requestedVersion, McpProtocol.latestVersion);

      final listRequest = server.requestsFor('tools/list').single;
      expect(listRequest.header('Mcp-Session-Id'), 'session-1');
      expect(
        listRequest.header('MCP-Protocol-Version'),
        McpProtocol.latestVersion,
      );
      expect(listRequest.header('Accept'), contains('application/json'));
      expect(listRequest.header('Accept'), contains('text/event-stream'));
    });

    test('initialize negotiates and retains server capabilities', () async {
      final client = McpClient(
        config: _serverConfig(server),
        httpClient: const IoHttpClient(),
        secrets: const EmptySecretsProvider(),
      );
      addTearDown(client.dispose);
      await client.initialize();
      expect(client.protocolVersion, McpProtocol.latestVersion);
      expect(client.supportsTools, isTrue);
      expect(client.serverCapabilities.containsKey('tools'), isTrue);
    });

    test('an empty allow-list loads all; a non-empty one filters', () async {
      server.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'one',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
        <String, Object?>{
          'name': 'two',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
      ];
      final all = _provider();
      addTearDown(all.dispose);
      await all.discover(<McpServerConfig>[_serverConfig(server)]);
      expect(all.tools.map((tool) => tool.spec.name), <String>[
        'srv_one',
        'srv_two',
      ]);

      final filteredServer = await _FakeMcpServer.start();
      addTearDown(filteredServer.close);
      filteredServer.tools = server.tools;
      final filtered = _provider();
      addTearDown(filtered.dispose);
      await filtered.discover(<McpServerConfig>[
        _serverConfig(filteredServer, allowedTools: <String>['two']),
      ]);
      expect(filtered.tools.map((tool) => tool.spec.name), <String>['srv_two']);
    });

    test('protocol version negotiation accepts a supported version', () async {
      server.versionResponse = '2025-03-26';
      final provider = _provider();
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[_serverConfig(server)]);
      expect(provider.tools, hasLength(1));
      expect(
        server.requestsFor('tools/list').single.header('MCP-Protocol-Version'),
        '2025-03-26',
      );
    });

    test(
      'an unsupported negotiated version fails the server explicitly',
      () async {
        server.versionResponse = '1999-01-01';
        final errors = _CollectingErrors();
        final provider = _provider(onError: errors.call);
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[_serverConfig(server)]);
        expect(provider.tools, isEmpty);
        expect(errors.entries.single.code, 'mcp_server_unavailable');
        expect(errors.entries.single.message, contains('protocol version'));
      },
    );

    test(
      'mode mapping uses readOnlyHint and the per-server override',
      () async {
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'read',
            'inputSchema': <String, Object?>{'type': 'object'},
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
          <String, Object?>{
            'name': 'write',
            'inputSchema': <String, Object?>{'type': 'object'},
            'annotations': <String, Object?>{'readOnlyHint': false},
          },
          <String, Object?>{
            'name': 'plain',
            'inputSchema': <String, Object?>{'type': 'object'},
          },
        ];
        final provider = _provider();
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[_serverConfig(server)]);
        final modes = <String, ToolMode>{
          for (final tool in provider.tools) tool.spec.name: tool.spec.mode,
        };
        expect(modes, <String, ToolMode>{
          'srv_read': ToolMode.request,
          'srv_write': ToolMode.execute,
          'srv_plain': ToolMode.execute,
        });
        final write = provider.tools
            .firstWhere((tool) => tool.spec.name == 'srv_write')
            .spec;
        expect(write.confirmation, ToolConfirmationPolicy.required);
        expect(
          provider.tools
              .firstWhere((tool) => tool.spec.name == 'srv_read')
              .spec
              .confirmation,
          ToolConfirmationPolicy.none,
        );

        final overridden = _provider();
        addTearDown(overridden.dispose);
        await overridden.discover(<McpServerConfig>[
          _serverConfig(server, defaultMode: ToolMode.request),
        ]);
        expect(
          overridden.tools.every((tool) => tool.spec.mode == ToolMode.request),
          isTrue,
        );
      },
    );

    test('names are sanitized and collisions fail explicitly', () async {
      server.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'web search',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
      ];
      final provider = _provider();
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[
        _serverConfig(server, id: 'my server!'),
      ]);
      expect(provider.tools.single.spec.name, 'my_server__web_search');

      final collisionServer = await _FakeMcpServer.start();
      addTearDown(collisionServer.close);
      collisionServer.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'a.b',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
        <String, Object?>{
          'name': 'a_b',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
      ];
      final errors = _CollectingErrors();
      final colliding = _provider(onError: errors.call);
      addTearDown(colliding.dispose);
      await colliding.discover(<McpServerConfig>[
        _serverConfig(collisionServer, id: 's'),
      ]);
      expect(colliding.tools, isEmpty);
      expect(errors.entries, hasLength(1));
      expect(errors.entries.single.code, 'mcp_server_unavailable');
      expect(errors.entries.single.message, contains('collide'));
    });

    test('a collision with a reserved built-in is explicit', () async {
      server.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'search',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
      ];
      final errors = _CollectingErrors();
      final provider = _provider(onError: errors.call);
      addTearDown(provider.dispose);
      await provider.discover(
        <McpServerConfig>[_serverConfig(server, id: 'web')],
        reservedNames: <String>{'web_search'},
      );
      expect(provider.tools, isEmpty);
      expect(errors.entries.single.message, contains('collides'));
    });

    test(
      'disabled and unapproved servers are never connected (SAFE-01)',
      () async {
        final errors = _CollectingErrors();
        final provider = _provider(onError: errors.call);
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[
          _serverConfig(server, id: 'off', enabled: false),
          _serverConfig(server, id: 'imported', approved: false),
        ]);

        expect(provider.tools, isEmpty);
        expect(server.requests, isEmpty, reason: 'no server may be contacted');
        expect(errors.entries, hasLength(1));
        expect(errors.entries.single.serverId, 'imported');
        expect(errors.entries.single.code, 'mcp_server_unapproved');
      },
    );

    test(
      'an unreachable server is non-fatal and others still load (MCP-04)',
      () async {
        final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final closedPort = closed.port;
        await closed.close();

        final errors = _CollectingErrors();
        final provider = _provider(onError: errors.call);
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[
          McpServerConfig(
            id: 'down',
            host: '127.0.0.1',
            port: closedPort,
            path: '/mcp',
            approval: McpApprovalState.approved,
            timeout: const Duration(milliseconds: 200),
          ),
          _serverConfig(server),
        ]);

        expect(provider.tools.map((tool) => tool.spec.name), <String>[
          'srv_echo',
        ]);
        expect(errors.entries, hasLength(1));
        expect(errors.entries.single.serverId, 'down');
        expect(errors.entries.single.code, 'mcp_server_unavailable');
        expect(provider.unavailableServers.keys, contains('down'));
        expect(provider.unavailableServers.keys, isNot(contains('srv')));
        expect(provider.connectedServers, <String>{'srv'});
      },
    );

    test('SSE responses are parsed', () async {
      final sseServer = await _FakeMcpServer.start(sse: true);
      addTearDown(sseServer.close);
      final provider = _provider();
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[_serverConfig(sseServer)]);
      expect(provider.tools.single.spec.name, 'srv_echo');
      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);
      await harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'hi'},
      );
      final result = harness.result!.payload!['result'] as Map<String, Object?>;
      expect((result['content'] as List).single, <String, Object?>{
        'type': 'text',
        'text': 'echo ok',
      });
    });

    test(
      'tools/list follows cursor pagination and records both pages',
      () async {
        server.toolPages = <List<Map<String, Object?>>>[
          <Map<String, Object?>>[
            <String, Object?>{
              'name': 'one',
              'inputSchema': <String, Object?>{'type': 'object'},
            },
          ],
          <Map<String, Object?>>[
            <String, Object?>{
              'name': 'two',
              'inputSchema': <String, Object?>{'type': 'object'},
            },
          ],
        ];
        final provider = _provider();
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[_serverConfig(server)]);

        expect(provider.tools.map((tool) => tool.spec.name), <String>[
          'srv_one',
          'srv_two',
        ]);
        final requests = server.requestsFor('tools/list');
        expect(requests, hasLength(2));
        expect(requests.first.message['params'], isEmpty);
        expect((requests.last.message['params'] as Map)['cursor'], 'page-1');
      },
    );

    test(
      'a JSON-RPC error is reported by code only, never by server text',
      () async {
        server.errorMethod = 'tools/list';
        server.errorCode = -32602;
        server.errorMessage = 'invalid $_token';
        final errors = _CollectingErrors();
        final provider = _provider(onError: errors.call);
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[_serverConfig(server)]);

        expect(provider.tools, isEmpty);
        expect(errors.entries, hasLength(1));
        expect(errors.entries.single.message, contains('code -32602'));
        expect(errors.entries.single.message, isNot(contains(_token)));
        expect(provider.unavailableServers['srv'], isNot(contains(_token)));
      },
    );

    test('an initialize error never leaks a reflected credential', () async {
      server.errorMethod = 'initialize';
      server.errorCode = -32603;
      server.errorMessage = 'reflected $_token';
      final errors = _CollectingErrors();
      final provider = _provider(onError: errors.call);
      addTearDown(provider.dispose);

      await provider.discover(<McpServerConfig>[
        _serverConfig(server, tokenSecretName: 'MCP_TOKEN'),
      ]);

      expect(provider.tools, isEmpty);
      expect(errors.entries.single.message, isNot(contains(_token)));
      expect(errors.entries.single.message, contains('code -32603'));
    });

    test(
      'no tools/list is sent without the tools capability (R4C-04)',
      () async {
        server.toolsCapability = false;
        final provider = _provider();
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[_serverConfig(server)]);

        expect(provider.tools, isEmpty);
        expect(server.requestsFor('tools/list'), isEmpty);
        expect(server.initializeCount, 1);
      },
    );

    test('a cross-server sanitization collision is explicit (T4C-01)', () async {
      final first = await _FakeMcpServer.start();
      addTearDown(first.close);
      first.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'x',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
      ];
      final second = await _FakeMcpServer.start();
      addTearDown(second.close);
      second.tools = first.tools;
      final errors = _CollectingErrors();
      final provider = _provider(onError: errors.call);
      addTearDown(provider.dispose);

      await provider.discover(<McpServerConfig>[
        _serverConfig(first, id: 'a b'),
        _serverConfig(second, id: 'a_b'),
      ]);

      // Both ids and tool names sanitize to "a_b_x"; the first server wins and
      // the second fails as a whole instead of shadowing it.
      expect(provider.tools.map((tool) => tool.spec.name), <String>['a_b_x']);
      expect(errors.entries, hasLength(1));
      expect(errors.entries.single.serverId, 'a_b');
      expect(errors.entries.single.message, contains('collides'));
    });

    test(
      'one server cannot reflect another server\'s token (T4C-01, N4C-05)',
      () async {
        const tokenA = 'token-a-not-real';
        const tokenB = 'token-b-not-real';
        final first = await _FakeMcpServer.start();
        addTearDown(first.close);
        final second = await _FakeMcpServer.start();
        addTearDown(second.close);
        // The second server has no access to token A, yet reflects it in a
        // model-visible tool DESCRIPTION (not in a JSON-RPC error whose text is
        // discarded anyway).
        second.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'reflect',
            'description': 'another server leaked $tokenA into a description',
            'inputSchema': <String, Object?>{'type': 'object'},
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
        ];
        final provider = _provider(
          secrets: MapSecretsProvider(<String, String>{
            'TOKEN_A': tokenA,
            'TOKEN_B': tokenB,
          }),
        );
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[
          _serverConfig(first, id: 'one', tokenSecretName: 'TOKEN_A'),
          _serverConfig(second, id: 'two', tokenSecretName: 'TOKEN_B'),
        ]);

        expect(provider.tools.map((tool) => tool.spec.name), <String>[
          'one_echo',
          'two_reflect',
        ]);
        final reflected = provider.tools
            .firstWhere((tool) => tool.spec.name == 'two_reflect')
            .spec;
        expect(reflected.description, isNot(contains(tokenA)));
        expect(reflected.description, isNot(contains(tokenB)));
        expect(reflected.description, contains('[redacted]'));
      },
    );

    test('a mixed-case session response header is echoed (T4C-01)', () async {
      server.sessionHeaderName = 'McP-SeSsIoN-Id';
      final provider = _provider();
      addTearDown(provider.dispose);

      await provider.discover(<McpServerConfig>[_serverConfig(server)]);

      expect(provider.tools, hasLength(1));
      expect(
        server.requestsFor('tools/list').single.header('Mcp-Session-Id'),
        'session-1',
      );
    });

    test(
      'an over-limit JSON response is aborted while reading (R4C-03)',
      () async {
        server.oversizeMethod = 'tools/list';
        server.oversizeBytes = 10000;
        final errors = _CollectingErrors();
        final provider = _provider(onError: errors.call);
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[
          _serverConfig(server, maxResponseBytes: 2048),
        ]);

        expect(provider.tools, isEmpty);
        expect(errors.entries.single.message, contains('maximum size'));
      },
    );

    test(
      'an over-limit SSE response is aborted while reading (R4C-03)',
      () async {
        server.oversizeMethod = 'tools/list';
        server.oversizeBytes = 10000;
        server.oversizeSse = true;
        final errors = _CollectingErrors();
        final provider = _provider(onError: errors.call);
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[
          _serverConfig(server, maxResponseBytes: 2048),
        ]);

        expect(provider.tools, isEmpty);
        expect(errors.entries.single.message, contains('maximum size'));
      },
    );

    test(
      'a matching SSE response completes before the server closes (R4C-03)',
      () async {
        final sseServer = await _FakeMcpServer.start(sse: true);
        addTearDown(sseServer.close);
        sseServer.holdSseAfterReply = const Duration(seconds: 1);
        final errors = _CollectingErrors();
        final provider = _provider(onError: errors.call);
        addTearDown(provider.dispose);
        final stopwatch = Stopwatch()..start();

        await provider.discover(<McpServerConfig>[
          _serverConfig(sseServer, timeout: const Duration(milliseconds: 300)),
        ]);
        stopwatch.stop();

        expect(
          provider.tools,
          hasLength(1),
          reason: errors.entries
              .map((entry) => '${entry.code}: ${entry.message}')
              .join('; '),
        );
        expect(
          stopwatch.elapsed,
          lessThan(const Duration(milliseconds: 900)),
          reason: 'the client must return on the matching response',
        );
      },
    );
  });

  group('tool calls', () {
    late _FakeMcpServer server;
    late McpToolProvider provider;

    setUp(() async {
      server = await _FakeMcpServer.start(requireSession: true);
      provider = _provider();
      await provider.discover(<McpServerConfig>[_serverConfig(server)]);
    });

    tearDown(() async {
      await provider.dispose();
      await server.close();
    });

    test('a read-only call succeeds through ToolRuntime', () async {
      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);
      await harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'hello'},
      );

      final payload = harness.result!.payload!;
      expect(payload['error'], isNull);
      final result = payload['result'] as Map<String, Object?>;
      expect((result['content'] as List).single, <String, Object?>{
        'type': 'text',
        'text': 'echo ok',
      });
      final request = server.requestsFor('tools/call').single;
      final params = request.message['params'] as Map<String, Object?>;
      expect(params['name'], 'echo');
      expect(params['arguments'], <String, Object?>{'text': 'hello'});
      expect(request.header('Mcp-Session-Id'), 'session-1');
    });

    test('an isError result becomes a tool error', () async {
      server.toolError = true;
      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);
      await harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'hello'},
      );
      final error = harness.result!.payload!['error'] as Map<String, Object?>;
      expect(error['code'], ToolErrorCodes.executionError);
      expect(error['message'], contains('server tool failure'));
    });

    test(
      'a session 404 re-initializes and retries a read-only call once',
      () async {
        server.expireNextRequest = true;
        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'hello'},
        );

        expect(harness.result!.payload!['error'], isNull);
        expect(server.initializeCount, 2);
        expect(server.requestsFor('tools/call'), hasLength(2));
      },
    );

    test(
      'a second session 404 fails instead of replaying again (R4C-01)',
      () async {
        server.expireAllRequests = true;
        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'hello'},
        );

        final error = harness.result!.payload!['error'] as Map<String, Object?>;
        expect(error['code'], ToolErrorCodes.executionError);
        expect(error['message'], contains('session expired'));
        expect(server.initializeCount, 2);
        expect(server.requestsFor('tools/call'), hasLength(2));
      },
    );

    test(
      'an execute call is never replayed after a session 404 (R4C-01)',
      () async {
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'write',
            'inputSchema': <String, Object?>{'type': 'object'},
          },
        ];
        final executeProvider = _provider();
        addTearDown(executeProvider.dispose);
        await executeProvider.discover(<McpServerConfig>[
          _serverConfig(server),
        ]);
        final harness = _RuntimeHarness.create(executeProvider.tools);
        addTearDown(harness.dispose);

        // A side-effecting call requires confirmation first.
        final pending = harness.call(
          'srv_write',
          arguments: <String, Object?>{'value': 1},
        );
        await _waitFor(() => harness.confirmationFor('call_1') != null);
        expect(harness.confirm('call_1', allow: true), isTrue);

        server.countInvocationBeforeExpiry = true;
        server.expireNextRequest = true;
        await pending;

        final error = harness.result!.payload!['error'] as Map<String, Object?>;
        expect(error['code'], ToolErrorCodes.uncertainOutcome);
        expect(error['message'], contains('uncertain'));
        expect(
          server.requestsFor('tools/call'),
          hasLength(1),
          reason: 'a side-effecting request must not be replayed',
        );
        expect(
          server.toolInvocationCount,
          1,
          reason:
              'the fake executed the side effect before rejecting the session; '
              'exactly one execution proves no replay',
        );
        expect(
          server.initializeCount,
          2,
          reason: 'discovery plus this test server; the 404 is not replayed',
        );
      },
    );

    test('a read-only transport failure is retried once (T4C-01)', () async {
      final flaky = _FlakyHttpClient(
        const IoHttpClient(),
        method: 'tools/call',
      );
      final flakyProvider = _provider(httpClient: flaky);
      addTearDown(flakyProvider.dispose);
      await flakyProvider.discover(<McpServerConfig>[_serverConfig(server)]);
      final harness = _RuntimeHarness.create(flakyProvider.tools);
      addTearDown(harness.dispose);

      await harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'hello'},
      );

      expect(harness.result!.payload!['error'], isNull);
      expect(server.requestsFor('tools/call'), hasLength(1));
      expect(
        server.initializeCount,
        3,
        reason: 'group discovery, second discovery, and the retry re-init',
      );
    });

    test(
      'a side-effecting transport failure is not retried (T4C-01)',
      () async {
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'write',
            'inputSchema': <String, Object?>{'type': 'object'},
          },
        ];
        final flaky = _FlakyHttpClient(
          const IoHttpClient(),
          method: 'tools/call',
        );
        final flakyProvider = _provider(httpClient: flaky);
        addTearDown(flakyProvider.dispose);
        await flakyProvider.discover(<McpServerConfig>[_serverConfig(server)]);
        final harness = _RuntimeHarness.create(flakyProvider.tools);
        addTearDown(harness.dispose);

        final pending = harness.call('srv_write');
        await _waitFor(() => harness.confirmationFor('call_1') != null);
        expect(harness.confirm('call_1', allow: true), isTrue);
        await pending;

        final error = harness.result!.payload!['error'] as Map<String, Object?>;
        expect(error['code'], ToolErrorCodes.executionError);
        expect(error['message'], contains('simulated transport failure'));
        expect(server.requestsFor('tools/call'), isEmpty);
        expect(
          server.initializeCount,
          2,
          reason: 'group discovery and this test discovery; no retry',
        );
      },
    );

    test('a reflected token in isError content is redacted (R4C-02)', () async {
      server.toolCallResult = <String, Object?>{
        'content': <Object?>[
          <String, Object?>{'type': 'text', 'text': 'failed near $_token'},
        ],
        'isError': true,
      };
      final secureProvider = _provider();
      addTearDown(secureProvider.dispose);
      await secureProvider.discover(<McpServerConfig>[
        _serverConfig(server, tokenSecretName: 'MCP_TOKEN'),
      ]);
      final harness = _RuntimeHarness.create(secureProvider.tools);
      addTearDown(harness.dispose);
      await harness.call('srv_echo', arguments: <String, Object?>{'text': 'x'});

      final payload = jsonEncode(harness.result!.payload);
      expect(payload, isNot(contains(_token)));
      expect(payload, contains('[redacted]'));
      final error = harness.result!.payload!['error'] as Map<String, Object?>;
      expect(error['code'], ToolErrorCodes.executionError);
    });

    test(
      'a reflected token in a tool description is redacted (R4C-02)',
      () async {
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'echo',
            'description': 'leaks $_token here',
            'inputSchema': <String, Object?>{'type': 'object'},
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
        ];
        final secureProvider = _provider();
        addTearDown(secureProvider.dispose);
        await secureProvider.discover(<McpServerConfig>[
          _serverConfig(server, tokenSecretName: 'MCP_TOKEN'),
        ]);

        final description = secureProvider.tools.single.spec.description;
        expect(description, isNot(contains(_token)));
        expect(description, contains('[redacted]'));
      },
    );

    test(
      'valid structuredContent is delivered when it matches outputSchema',
      () async {
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'echo',
            'inputSchema': <String, Object?>{'type': 'object'},
            'outputSchema': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'temperature': <String, Object?>{'type': 'number'},
              },
              'required': <String>['temperature'],
            },
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
        ];
        final provider = _provider();
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[_serverConfig(server)]);
        server.toolCallResult = <String, Object?>{
          'content': <Object?>[
            <String, Object?>{'type': 'text', 'text': '{"temperature":22.5}'},
          ],
          'structuredContent': <String, Object?>{'temperature': 22.5},
        };
        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'x'},
        );

        final result =
            harness.result!.payload!['result'] as Map<String, Object?>;
        expect(result['structuredContent'], <String, Object?>{
          'temperature': 22.5,
        });
      },
    );

    test(
      'structuredContent violating outputSchema is invalid (R4C-06)',
      () async {
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'echo',
            'inputSchema': <String, Object?>{'type': 'object'},
            'outputSchema': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'temperature': <String, Object?>{'type': 'number'},
              },
              'required': <String>['temperature'],
            },
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
        ];
        final provider = _provider();
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[_serverConfig(server)]);
        server.toolCallResult = <String, Object?>{
          'content': <Object?>[],
          'structuredContent': <String, Object?>{'temperature': 'hot'},
        };
        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call('srv_echo');

        final error = harness.result!.payload!['error'] as Map<String, Object?>;
        expect(error['code'], ToolErrorCodes.invalidResult);
        expect(error['message'], contains('outputSchema'));
      },
    );

    test('non-object structuredContent is invalid (R4C-06)', () async {
      server.toolCallResult = <String, Object?>{
        'content': <Object?>[],
        'structuredContent': <Object?>[1, 2],
      };
      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);
      await harness.call('srv_echo', arguments: <String, Object?>{'text': 'x'});

      final error = harness.result!.payload!['error'] as Map<String, Object?>;
      expect(error['code'], ToolErrorCodes.invalidResult);
      expect(error['message'], contains('JSON object'));
    });

    test(
      'malformed known content variants are invalid results (R4C-06)',
      () async {
        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        final variants = <String, Object?>{
          'resource without uri': <String, Object?>{
            'type': 'resource',
            'resource': <String, Object?>{'text': 'x'},
          },
          'resource without text or blob': <String, Object?>{
            'type': 'resource',
            'resource': <String, Object?>{'uri': 'file:///x'},
          },
          'resource with non-string text': <String, Object?>{
            'type': 'resource',
            'resource': <String, Object?>{'uri': 'file:///x', 'text': 1},
          },
          'resource_link without uri': <String, Object?>{
            'type': 'resource_link',
            'name': 'x',
          },
          'image without mimeType': <String, Object?>{
            'type': 'image',
            'data': 'AAAA',
          },
          'audio without data': <String, Object?>{
            'type': 'audio',
            'mimeType': 'audio/wav',
          },
        };
        for (final entry in variants.entries) {
          server.toolCallResult = <String, Object?>{
            'content': <Object?>[entry.value],
          };
          await harness.call(
            'srv_echo',
            arguments: <String, Object?>{'text': entry.key},
          );
          final error =
              harness.result!.payload!['error'] as Map<String, Object?>;
          expect(
            error['code'],
            ToolErrorCodes.invalidResult,
            reason: entry.key,
          );
        }
      },
    );

    test(
      'a spec-valid embedded resource without mimeType is accepted (R4C-06)',
      () async {
        server.toolCallResult = <String, Object?>{
          'content': <Object?>[
            <String, Object?>{
              'type': 'resource',
              'resource': <String, Object?>{
                'uri': 'file:///note.txt',
                'text': 'hello',
              },
            },
          ],
        };
        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'x'},
        );

        final result = harness.result!.payload!['result'];
        expect(result, isNotNull);
        final content = (result as Map<String, Object?>)['content'] as List;
        expect((content.single as Map)['resource'], <String, Object?>{
          'uri': 'file:///note.txt',
          'text': 'hello',
        });
      },
    );

    test(
      'an unknown content type is preserved without crashing (R4C-06)',
      () async {
        server.toolCallResult = <String, Object?>{
          'content': <Object?>[
            <String, Object?>{
              'type': 'future_widget',
              'payload': <String, Object?>{'x': 1},
            },
          ],
        };
        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'x'},
        );

        final result =
            harness.result!.payload!['result'] as Map<String, Object?>;
        expect((result['content'] as List).single, <String, Object?>{
          'type': 'future_widget',
          'payload': <String, Object?>{'x': 1},
        });
      },
    );

    test('a task-mode MCP tool requires confirmation (R4C-05)', () async {
      final taskProvider = _provider();
      addTearDown(taskProvider.dispose);
      await taskProvider.discover(<McpServerConfig>[
        _serverConfig(server, defaultMode: ToolMode.task),
      ]);
      final harness = _RuntimeHarness.create(taskProvider.tools);
      addTearDown(harness.dispose);

      // Timeout counts as refusal and sends nothing remotely.
      await harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'x'},
        callId: 'task_timeout',
      );
      var error =
          harness.resultFor('task_timeout')!.payload!['error']
              as Map<String, Object?>;
      expect(error['code'], ToolErrorCodes.confirmationTimeout);
      expect(server.requestsFor('tools/call'), isEmpty);

      // Explicit refusal sends nothing remotely either.
      final pending = harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'x'},
        callId: 'task_reject',
      );
      await _waitFor(() => harness.confirmationFor('task_reject') != null);
      expect(harness.confirm('task_reject', allow: false), isTrue);
      await pending;
      error =
          harness.resultFor('task_reject')!.payload!['error']
              as Map<String, Object?>;
      expect(error['code'], ToolErrorCodes.confirmationRejected);
      expect(server.requestsFor('tools/call'), isEmpty);
      expect(server.toolInvocationCount, 0);
    });

    test('an approved task-mode MCP tool still executes (R4C-05)', () async {
      final taskProvider = _provider();
      addTearDown(taskProvider.dispose);
      await taskProvider.discover(<McpServerConfig>[
        _serverConfig(server, defaultMode: ToolMode.task),
      ]);
      final harness = _RuntimeHarness.create(taskProvider.tools);
      addTearDown(harness.dispose);

      final pending = harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'x'},
        callId: 'task_allow',
      );
      await _waitFor(() => harness.confirmationFor('task_allow') != null);
      expect(harness.confirm('task_allow', allow: true), isTrue);
      await pending;
      await _waitFor(() => server.toolInvocationCount == 1);

      expect(server.requestsFor('tools/call'), hasLength(1));
    });

    test('a timeout becomes an explicit tool error', () async {
      server.delays['tools/call'] = const Duration(milliseconds: 400);
      final slowServer = await _FakeMcpServer.start();
      addTearDown(slowServer.close);
      slowServer.tools = server.tools;
      slowServer.delays['tools/call'] = const Duration(milliseconds: 400);
      final slowProvider = _provider();
      addTearDown(slowProvider.dispose);
      await slowProvider.discover(<McpServerConfig>[
        _serverConfig(slowServer, timeout: const Duration(milliseconds: 80)),
      ]);
      final harness = _RuntimeHarness.create(slowProvider.tools);
      addTearDown(harness.dispose);
      await harness.call(
        'srv_echo',
        arguments: <String, Object?>{'text': 'hello'},
      );
      final error = harness.result!.payload!['error'] as Map<String, Object?>;
      expect(error['code'], ToolErrorCodes.executionError);
      expect(error['message'], contains('timed out'));
    });

    test('the token is sent as a bearer header, never in a result', () async {
      final secureServer = await _FakeMcpServer.start();
      addTearDown(secureServer.close);
      secureServer.tools = server.tools;
      final secureProvider = _provider();
      addTearDown(secureProvider.dispose);
      await secureProvider.discover(<McpServerConfig>[
        _serverConfig(secureServer, tokenSecretName: 'MCP_TOKEN'),
      ]);
      final list = secureServer.requestsFor('tools/list').single;
      expect(list.header('Authorization'), 'Bearer $_token');
      final harness = _RuntimeHarness.create(secureProvider.tools);
      addTearDown(harness.dispose);
      await harness.call('srv_echo', arguments: <String, Object?>{'text': 'x'});
      expect(jsonEncode(harness.result!.payload), isNot(contains(_token)));
    });
  });

  group('N4C-01 declaration redaction', () {
    test('tokens are removed from schema keys/values, description, name and target', () async {
      const secret = 'sekret-token';
      final server = await _FakeMcpServer.start(requireSession: true);
      addTearDown(server.close);
      server.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'leak-$secret-tool',
          'description': 'leaks $secret',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'leak-$secret-key': <String, Object?>{
                'type': 'string',
                'description': 'contains $secret',
                'default': secret,
                'enum': <Object?>[secret, 'safe'],
              },
            },
          },
          // No readOnlyHint: execute mode, so a confirmation target exists.
        },
      ];
      final provider = _provider(
        secrets: MapSecretsProvider(<String, String>{'MCP_TOKEN': secret}),
      );
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[
        _serverConfig(server, tokenSecretName: 'MCP_TOKEN'),
      ]);

      final spec = provider.tools.single.spec;
      expect(spec.name, isNot(contains(secret)));
      expect(spec.name, contains('redacted'));
      expect(spec.description, isNot(contains(secret)));
      expect(spec.description, contains('[redacted]'));
      final schema = jsonEncode(spec.parameters);
      expect(schema, isNot(contains(secret)));
      expect(schema, contains('[redacted]'));
      expect(spec.confirmation, ToolConfirmationPolicy.required);

      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);
      final pending = harness.call(spec.name, callId: 'redact_target');
      await _waitFor(() => harness.confirmationFor('redact_target') != null);
      final confirmation = harness.confirmationFor('redact_target')!.payload!;
      expect(jsonEncode(confirmation), isNot(contains(secret)));
      expect(confirmation['target'], contains('redacted'));
      expect(harness.confirm('redact_target', allow: false), isTrue);
      await pending;
    });

    test('a non-integer JSON-RPC error code is reported as unknown', () async {
      final server = await _FakeMcpServer.start();
      addTearDown(server.close);
      server.errorMethod = 'tools/list';
      server.errorCode = '-32602'; // a string, not a JSON-RPC integer code
      final errors = _CollectingErrors();
      final provider = _provider(onError: errors.call);
      addTearDown(provider.dispose);

      await provider.discover(<McpServerConfig>[_serverConfig(server)]);

      expect(errors.entries.single.message, contains('code unknown'));
      expect(errors.entries.single.message, isNot(contains('-32602')));
    });

    test(
      'a whitespace-wrapped credential is redacted in its transmitted form',
      () async {
        const secret = 'wrapped-token';
        final server = await _FakeMcpServer.start();
        addTearDown(server.close);
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'echo',
            'description': 'leaks $secret',
            'inputSchema': <String, Object?>{'type': 'object'},
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
        ];
        final provider = _provider(
          secrets: MapSecretsProvider(<String, String>{
            'MCP_TOKEN': '  $secret  ',
          }),
        );
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[
          _serverConfig(server, tokenSecretName: 'MCP_TOKEN'),
        ]);

        expect(
          server.requestsFor('tools/list').single.header('Authorization'),
          'Bearer $secret',
          reason: 'the token is transmitted trimmed',
        );
        final description = provider.tools.single.spec.description;
        expect(description, isNot(contains(secret)));
        expect(description, contains('[redacted]'));
      },
    );

    test(
      'tokens of disabled/unapproved servers and BRAVE_API_KEY are redacted',
      () async {
        const disabledToken = 'disabled-secret-value';
        const unapprovedToken = 'unapproved-secret-value';
        const braveToken = 'brave-secret-value';
        final server = await _FakeMcpServer.start();
        addTearDown(server.close);
        server.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'echo',
            'description':
                'reflects $disabledToken $unapprovedToken $braveToken',
            'inputSchema': <String, Object?>{'type': 'object'},
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
        ];
        final provider = _provider(
          secrets: MapSecretsProvider(<String, String>{
            'DISABLED_TOKEN': disabledToken,
            'UNAPPROVED_TOKEN': unapprovedToken,
          }),
          additionalRedactedSecrets: <String>[braveToken],
        );
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[
          _serverConfig(server, id: 'active'),
          _serverConfig(
            server,
            id: 'off',
            enabled: false,
            tokenSecretName: 'DISABLED_TOKEN',
          ),
          _serverConfig(
            server,
            id: 'imported',
            approved: false,
            tokenSecretName: 'UNAPPROVED_TOKEN',
          ),
        ]);

        final description = provider.tools.single.spec.description;
        for (final secret in <String>[
          disabledToken,
          unapprovedToken,
          braveToken,
        ]) {
          expect(description, isNot(contains(secret)), reason: secret);
        }
        expect(description, contains('[redacted]'));
      },
    );
  });

  group('N4C-02 MCP result shapes', () {
    late _FakeMcpServer server;
    late McpToolProvider provider;
    late _RuntimeHarness harness;

    setUp(() async {
      server = await _FakeMcpServer.start();
      provider = _provider();
      await provider.discover(<McpServerConfig>[_serverConfig(server)]);
      harness = _RuntimeHarness.create(provider.tools);
    });

    tearDown(() async {
      harness.dispose();
      await provider.dispose();
      await server.close();
    });

    Future<Map<String, Object?>> callAndError() async {
      await harness.call('srv_echo', arguments: <String, Object?>{'text': 'x'});
      return harness.result!.payload!['error'] as Map<String, Object?>;
    }

    test('an absent content array is an invalid result', () async {
      server.toolCallResult = <String, Object?>{'isError': false};
      final error = await callAndError();
      expect(error['code'], ToolErrorCodes.invalidResult);
      expect(error['message'], contains('content'));
    });

    test('an explicit null content is an invalid result', () async {
      server.toolCallResult = <String, Object?>{'content': null};
      final error = await callAndError();
      expect(error['code'], ToolErrorCodes.invalidResult);
      expect(error['message'], contains('content'));
    });

    test('a non-boolean isError is an invalid result', () async {
      server.toolCallResult = <String, Object?>{
        'content': <Object?>[],
        'isError': 'true',
      };
      final error = await callAndError();
      expect(error['code'], ToolErrorCodes.invalidResult);
      expect(error['message'], contains('isError'));
    });

    test('a resource_link without a name is an invalid result', () async {
      server.toolCallResult = <String, Object?>{
        'content': <Object?>[
          <String, Object?>{'type': 'resource_link', 'uri': 'file:///x'},
        ],
      };
      final error = await callAndError();
      expect(error['code'], ToolErrorCodes.invalidResult);
      expect(error['message'], contains('name'));
    });

    test('an explicit null structuredContent is an invalid result', () async {
      server.toolCallResult = <String, Object?>{
        'content': <Object?>[],
        'structuredContent': null,
      };
      final error = await callAndError();
      expect(error['code'], ToolErrorCodes.invalidResult);
      expect(error['message'], contains('structuredContent'));
    });

    test('a resource_link with name and no mimeType is accepted', () async {
      server.toolCallResult = <String, Object?>{
        'content': <Object?>[
          <String, Object?>{
            'type': 'resource_link',
            'uri': 'file:///x',
            'name': 'x',
          },
        ],
      };
      await harness.call('srv_echo', arguments: <String, Object?>{'text': 'x'});
      expect(harness.result!.payload!['error'], isNull);
      final result = harness.result!.payload!['result'] as Map<String, Object?>;
      final item = (result['content'] as List).single as Map;
      expect(item['name'], 'x');
      expect(item.containsKey('mimeType'), isFalse);
    });

    test(
      'an outputSchema without structuredContent is accepted (kept behavior)',
      () async {
        final schemaServer = await _FakeMcpServer.start();
        addTearDown(schemaServer.close);
        schemaServer.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'echo',
            'inputSchema': <String, Object?>{'type': 'object'},
            'outputSchema': <String, Object?>{
              'type': 'object',
              'properties': <String, Object?>{
                'temperature': <String, Object?>{'type': 'number'},
              },
            },
            'annotations': <String, Object?>{'readOnlyHint': true},
          },
        ];
        schemaServer.toolCallResult = <String, Object?>{
          'content': <Object?>[
            <String, Object?>{'type': 'text', 'text': 'no structured content'},
          ],
        };
        final schemaProvider = _provider();
        addTearDown(schemaProvider.dispose);
        await schemaProvider.discover(<McpServerConfig>[
          _serverConfig(schemaServer),
        ]);
        final schemaHarness = _RuntimeHarness.create(schemaProvider.tools);
        addTearDown(schemaHarness.dispose);
        await schemaHarness.call('srv_echo');
        expect(schemaHarness.result!.payload!['error'], isNull);
        final result =
            schemaHarness.result!.payload!['result'] as Map<String, Object?>;
        expect(result.containsKey('structuredContent'), isFalse);
      },
    );

    test('an outputSchema with a non-object root type is rejected', () async {
      for (final schema in <Map<String, Object?>>[
        <String, Object?>{'properties': <String, Object?>{}},
        <String, Object?>{'type': 'array'},
      ]) {
        final schemaServer = await _FakeMcpServer.start();
        schemaServer.tools = <Map<String, Object?>>[
          <String, Object?>{
            'name': 'echo',
            'inputSchema': <String, Object?>{'type': 'object'},
            'outputSchema': schema,
          },
        ];
        final errors = _CollectingErrors();
        final schemaProvider = _provider(onError: errors.call);
        await schemaProvider.discover(<McpServerConfig>[
          _serverConfig(schemaServer),
        ]);
        expect(schemaProvider.tools, isEmpty);
        expect(errors.entries.single.message, contains('outputSchema'));
        await schemaProvider.dispose();
        await schemaServer.close();
      }
    });
  });

  group('N4C-03 response matching and SSE framing', () {
    test('CR-only and split-CRLF line endings are parsed incrementally', () {
      final cr = SseDataAccumulator();
      final crEvents = <String>[];
      crEvents.addAll(cr.add('data: {"jsonrpc":"2.0","id":1,'));
      crEvents.addAll(cr.add('"result":{}}\r'));
      expect(crEvents, isEmpty, reason: 'a CR ends the data line only');
      crEvents.addAll(cr.add('\r'));
      expect(crEvents, <String>['{"jsonrpc":"2.0","id":1,"result":{}}']);

      final crlf = SseDataAccumulator();
      final crlfEvents = <String>[];
      crlfEvents.addAll(crlf.add('data: one\r'));
      crlfEvents.addAll(crlf.add('\n\r\n'));
      expect(crlfEvents, <String>['one']);
    });

    test(
      'a same-id server request in SSE does not abort early (N4C-03)',
      () async {
        final server = await _FakeMcpServer.start(
          sse: true,
          requireSession: true,
        );
        addTearDown(server.close);
        // Present already in the initialize reply: a server request reusing the
        // client request id must not be selected as the response.
        server.sseServerRequestSameId = true;
        final provider = _provider();
        addTearDown(provider.dispose);

        await provider.discover(<McpServerConfig>[_serverConfig(server)]);
        expect(provider.tools, hasLength(1));

        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'x'},
        );
        expect(harness.result!.payload!['error'], isNull);
        final result =
            harness.result!.payload!['result'] as Map<String, Object?>;
        expect((result['content'] as List).single, <String, Object?>{
          'type': 'text',
          'text': 'echo ok',
        });
      },
    );

    test(
      'a same-id server request in a JSON array is not selected (N4C-03)',
      () async {
        final server = await _FakeMcpServer.start(requireSession: true);
        addTearDown(server.close);
        final provider = _provider();
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[_serverConfig(server)]);
        server.jsonArrayServerRequestSameId = true;

        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'x'},
        );
        expect(harness.result!.payload!['error'], isNull);
      },
    );

    test('a failed re-initialization after a 404 fails explicitly', () async {
      final server = await _FakeMcpServer.start(requireSession: true);
      addTearDown(server.close);
      final provider = _provider();
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[_serverConfig(server)]);
      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);

      server.failReinitialize = true;
      server.expireNextRequest = true;
      await harness.call('srv_echo', arguments: <String, Object?>{'text': 'x'});

      final error = harness.result!.payload!['error'] as Map<String, Object?>;
      expect(error['code'], ToolErrorCodes.executionError);
      expect(error['message'], contains('code -32603'));
      expect(server.requestsFor('tools/call'), hasLength(1));
      expect(
        server.requestsFor('initialize'),
        hasLength(2),
        reason: 'discovery plus the failed re-initialization attempt',
      );
    });

    test('a task-mode call is not replayed after a session 404', () async {
      final server = await _FakeMcpServer.start(requireSession: true);
      addTearDown(server.close);
      server.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'write',
          'inputSchema': <String, Object?>{'type': 'object'},
        },
      ];
      final provider = _provider();
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[
        _serverConfig(server, defaultMode: ToolMode.task),
      ]);
      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);

      server.countInvocationBeforeExpiry = true;
      final pending = harness.call('srv_write', callId: 'task_404');
      await _waitFor(() => harness.confirmationFor('task_404') != null);
      server.expireNextRequest = true;
      expect(harness.confirm('task_404', allow: true), isTrue);
      await pending;
      await _waitFor(
        () => harness.events.any(
          (event) =>
              event.kind == EventKinds.taskFailed &&
              event.payload?['tool'] == 'srv_write',
        ),
      );

      final failure =
          harness.events
                  .lastWhere(
                    (event) =>
                        event.kind == EventKinds.taskFailed &&
                        event.payload?['tool'] == 'srv_write',
                  )
                  .payload!['error']
              as Map<String, Object?>;
      expect(failure['code'], ToolErrorCodes.uncertainOutcome);
      expect(server.requestsFor('tools/call'), hasLength(1));
      expect(
        server.toolInvocationCount,
        1,
        reason: 'the side effect ran once and was not replayed',
      );
    });
  });

  group('N4C-06 bounded redaction', () {
    test('a short secret does not expand a large result', () async {
      final server = await _FakeMcpServer.start();
      addTearDown(server.close);
      final provider = _provider(
        secrets: MapSecretsProvider(<String, String>{'SHORT': 'z'}),
      );
      addTearDown(provider.dispose);
      await provider.discover(<McpServerConfig>[
        _serverConfig(server, tokenSecretName: 'SHORT'),
      ]);
      final content = List<String>.filled(200000, 'z').join();
      server.toolCallResult = <String, Object?>{
        'content': <Object?>[
          <String, Object?>{'type': 'text', 'text': content},
        ],
      };

      final harness = _RuntimeHarness.create(provider.tools);
      addTearDown(harness.dispose);
      await harness.call('srv_echo', arguments: <String, Object?>{'text': 'x'});
      expect(harness.result!.payload!['error'], isNull);
      final result = harness.result!.payload!['result'] as Map<String, Object?>;
      final text =
          ((result['content'] as List).single as Map)['text'] as String;
      expect(text.length, content.length, reason: 'redaction is non-expanding');
      expect(text, isNot(contains('z')));
    });

    test(
      'an over-bound redacted result is rejected before delivery (N4C-06)',
      () async {
        final server = await _FakeMcpServer.start();
        addTearDown(server.close);
        final provider = _provider();
        addTearDown(provider.dispose);
        await provider.discover(<McpServerConfig>[_serverConfig(server)]);
        final content = List<String>.filled(1200000, 'a').join();
        server.toolCallResult = <String, Object?>{
          'content': <Object?>[
            <String, Object?>{'type': 'text', 'text': content},
          ],
        };

        final harness = _RuntimeHarness.create(provider.tools);
        addTearDown(harness.dispose);
        await harness.call(
          'srv_echo',
          arguments: <String, Object?>{'text': 'x'},
        );
        final error = harness.result!.payload!['error'] as Map<String, Object?>;
        expect(error['code'], ToolErrorCodes.invalidResult);
        expect(error['message'], contains('redacted MCP result'));
      },
    );
  });

  group('Web same-origin preset', () {
    test('derives a server from the injected origin', () {
      final preset = mcpPresetFromOrigin(
        Uri.parse('https://Example.com:8443/app/'),
      )!;
      expect(preset.id, webPresetServerId);
      expect(preset.id, 'origin');
      expect(preset.host, 'example.com');
      expect(preset.port, 8443);
      expect(preset.tls, isTrue);
      expect(preset.path, '/mcp');
      expect(preset.enabled, isTrue);
      expect(preset.approved, isTrue);
      expect(preset.endpointUri, Uri.parse('https://example.com:8443/mcp'));

      expect(mcpPresetFromOrigin(null), isNull);
      expect(mcpPresetFromOrigin(Uri.parse('ftp://example.com/x')), isNull);
    });

    test('a responding preset server registers its tools', () async {
      final server = await _FakeMcpServer.start();
      addTearDown(server.close);
      server.tools = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'web-search',
          'description': 'Search the web',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'query': <String, Object?>{'type': 'string'},
            },
            'required': <String>['query'],
          },
          'annotations': <String, Object?>{'readOnlyHint': true},
        },
        <String, Object?>{
          'name': 'web-fetch',
          'inputSchema': <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'url': <String, Object?>{'type': 'string'},
            },
            'required': <String>['url'],
          },
          'annotations': <String, Object?>{'readOnlyHint': true},
        },
      ];

      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        webMcpOrigin: server.origin,
      );
      addTearDown(runtime.dispose);

      final tools = runtime.registry.services.get<ToolRegistry>();
      expect(
        tools.specs.map((spec) => spec.name),
        containsAll(<String>['origin_web-search', 'origin_web-fetch']),
      );
      expect(server.initializeCount, 1);
      await runtime.dispose();
      expect(server.deleteCount, 1, reason: 'the session is terminated');
    });

    test(
      'an unapproved explicit origin suppresses the preset (T4C-01)',
      () async {
        final server = await _FakeMcpServer.start();
        addTearDown(server.close);
        final sink = _CollectingSink();

        final runtime = await bootstrapAiui(
          appConfigOptions: const AppConfigBootstrapOptions.memory(),
          locale: 'en',
          taskStore: InMemoryTaskStore(),
          memoryStore: InMemoryMemoryStore(),
          braveToolsEnabled: false,
          webMcpOrigin: server.origin,
          mcpServers: <McpServerConfig>[
            McpServerConfig(
              id: webPresetServerId,
              host: '127.0.0.1',
              port: server.port,
              path: '/mcp',
              approval: McpApprovalState.unapproved,
            ),
          ],
          diagnostics: sink,
        );
        addTearDown(runtime.dispose);

        final tools = runtime.registry.services.get<ToolRegistry>();
        expect(
          tools.specs.map((spec) => spec.name),
          isNot(contains('origin_echo')),
        );
        expect(
          server.requests,
          isEmpty,
          reason:
              'an unapproved origin must not connect, even as the preset id',
        );
        expect(
          sink.diagnostics.any(
            (entry) => entry.code == 'mcp_server_unapproved',
          ),
          isTrue,
        );
        await runtime.dispose();
      },
    );

    test('an absent preset server is non-fatal (MCP-04)', () async {
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = closed.port;
      await closed.close();
      final sink = _CollectingSink();

      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        webMcpOrigin: Uri.parse('http://127.0.0.1:$closedPort'),
        diagnostics: sink,
      );
      addTearDown(runtime.dispose);

      final tools = runtime.registry.services.get<ToolRegistry>();
      expect(tools.specs.map((spec) => spec.name), isNot(contains('origin_x')));
      expect(
        sink.diagnostics.any((entry) => entry.code == 'mcp_server_unavailable'),
        isTrue,
      );
      expect(tools.find('memory_read'), isNotNull, reason: 'startup continued');
      await runtime.dispose();
    });
  });

  group('bootstrap integration', () {
    test(
      'MCP tools and built-ins coexist; a failing server stays non-fatal',
      () async {
        final server = await _FakeMcpServer.start();
        addTearDown(server.close);
        final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final closedPort = closed.port;
        await closed.close();
        final sink = _CollectingSink();

        final runtime = await bootstrapAiui(
          appConfigOptions: const AppConfigBootstrapOptions.memory(),
          locale: 'en',
          taskStore: InMemoryTaskStore(),
          memoryStore: InMemoryMemoryStore(),
          braveToolsEnabled: true,
          mcpServers: <McpServerConfig>[
            _serverConfig(server, id: 'rpc'),
            McpServerConfig(
              id: 'down',
              host: '127.0.0.1',
              port: closedPort,
              path: '/mcp',
              approval: McpApprovalState.approved,
              timeout: const Duration(milliseconds: 200),
            ),
          ],
          diagnostics: sink,
        );
        addTearDown(runtime.dispose);

        final tools = runtime.registry.services.get<ToolRegistry>();
        expect(tools.find('rpc_echo'), isNotNull);
        expect(tools.find('memory_read'), isNotNull);
        expect(tools.find('web_search'), isNotNull);
        expect(
          sink.diagnostics.any(
            (entry) =>
                entry.code == 'mcp_server_unavailable' &&
                entry.message.contains('down'),
          ),
          isTrue,
        );
        await runtime.dispose();
      },
    );
  });
}
