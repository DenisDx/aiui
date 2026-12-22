import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aiui/tools/builtin_tools.dart';
import 'package:aiui/tools/http_client_io.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

const String _fakeKey = 'test-brave-key-not-a-real-secret';

final class _RecordedRequest {
  _RecordedRequest(this.method, this.uri, this.headers, this.body);

  final String method;
  final Uri uri;
  final HttpHeaders headers;
  final String body;

  String? header(String name) => headers.value(name);
}

final class _ServerReply {
  const _ServerReply(this.status, this.body);

  final int status;
  final String body;
}

typedef _Handler = FutureOr<_ServerReply> Function(_RecordedRequest request);

final class _FakeBraveServer {
  _FakeBraveServer._(this._server) {
    _server.listen(_dispatch);
  }

  final HttpServer _server;
  final List<_RecordedRequest> requests = <_RecordedRequest>[];
  _Handler? handler;

  static Future<_FakeBraveServer> start() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    return _FakeBraveServer._(server);
  }

  Uri get baseUri => Uri.parse('http://127.0.0.1:${_server.port}');

  Future<void> _dispatch(HttpRequest request) async {
    final body = await utf8.decoder.bind(request).join();
    final recorded = _RecordedRequest(
      request.method,
      request.uri,
      request.headers,
      body,
    );
    requests.add(recorded);
    try {
      final handler = this.handler;
      final reply = handler == null
          ? const _ServerReply(500, '{"error":{"code":"NO_HANDLER"}}')
          : await handler(recorded);
      request.response.statusCode = reply.status;
      request.response.write(reply.body);
    } catch (_) {
      request.response.statusCode = 500;
      request.response.write('{"error":{"code":"TEST_FAILURE"}}');
    } finally {
      await request.response.close();
    }
  }

  Future<void> close() => _server.close(force: true);
}

final class _CollectingSink implements RouterDiagnosticSink {
  final List<RouterDiagnostic> diagnostics = <RouterDiagnostic>[];

  @override
  void onDiagnostic(RouterDiagnostic diagnostic) {
    diagnostics.add(diagnostic);
  }
}

final class _Harness {
  _Harness._({
    required this.runtime,
    required this.session,
    required this.events,
    required this.sink,
  });

  final ToolRuntime runtime;
  final RouterSession session;
  final List<EventPacket> events;
  final _CollectingSink sink;

  static _Harness create({
    required List<ToolRegistration> tools,
    ToolRuntimeConfig? config,
    ToolEnabledState? enabled,
  }) {
    final registry = AiuiRegistryImpl(logChains: false);
    for (final tool in tools) {
      registry.registerTool(tool.spec, tool.handler);
    }
    registry.freeze();
    final toolRegistry = ToolRegistryImpl(catalog: registry, enabled: enabled);
    final events = <EventPacket>[];
    final sink = _CollectingSink();
    final session = RouterSession(sid: 's1', dedupCacheSize: 32);
    final runtime = ToolRuntime(
      registry: toolRegistry,
      taskStore: InMemoryTaskStore(),
      hooks: registry,
      diagnostics: sink,
      clock: () => 1000,
      config:
          config ??
          ToolRuntimeConfig(
            callTimeout: const Duration(seconds: 2),
            confirmationTimeout: const Duration(milliseconds: 100),
          ),
      confirmationTrust: const ToolConfirmationTrust(
        trustedNodeIds: <String>{'screen_chat'},
      ),
    );
    runtime.attachEventSink((session, event) => events.add(event));
    return _Harness._(
      runtime: runtime,
      session: session,
      events: events,
      sink: sink,
    );
  }

  Future<void> call(
    String name, {
    Map<String, Object?> arguments = const <String, Object?>{},
    String callId = 'call_1',
    int epoch = 0,
  }) {
    return runtime.handleToolCall(
      session,
      _event(
        EventKinds.toolCall,
        src: 'model',
        epoch: epoch,
        payload: <String, Object?>{
          'name': name,
          'arguments': arguments,
          'call_id': callId,
        },
      ),
    );
  }

  bool confirm(String callId, {required bool allow}) {
    return runtime.handleConfirmationResponse(
      session,
      _event(
        EventKinds.confirmationResponse,
        src: 'screen_chat',
        payload: <String, Object?>{
          'call_id': callId,
          'decision': allow ? 'allow' : 'reject',
        },
      ),
    );
  }

  EventPacket? result(String callId) {
    for (final event in events.reversed) {
      if (event.kind == EventKinds.toolResult &&
          event.payload?['call_id'] == callId) {
        return event;
      }
    }
    return null;
  }

  EventPacket? confirmation(String callId) {
    for (final event in events.reversed) {
      if (event.kind == EventKinds.confirmationRequired &&
          event.payload?['call_id'] == callId) {
        return event;
      }
    }
    return null;
  }

  String get allDiagnostics =>
      sink.diagnostics.map((item) => item.message).join('\n');

  String get allEvents => events
      .map((event) => jsonEncode(event.payload ?? const <String, Object?>{}))
      .join('\n');

  void dispose() => runtime.dispose();
}

EventPacket _event(
  String kind, {
  required String src,
  int epoch = 0,
  int seq = 1,
  String sid = 's1',
  int ttl = 5,
  Map<String, Object?>? payload,
}) => EventPacket(
  sid: sid,
  ttl: ttl,
  epoch: epoch,
  seq: seq,
  ts: 1000,
  src: src,
  kind: kind,
  payload: payload,
);

Map<String, Object?> _error(EventPacket? result) =>
    result?.payload?['error'] as Map<String, Object?>? ?? <String, Object?>{};

String? _errorCode(EventPacket? result) => _error(result)['code'] as String?;

String? _errorMessage(EventPacket? result) =>
    _error(result)['message'] as String?;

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

BuiltinTools _tools({
  _FakeBraveServer? server,
  SecretsProvider? secrets,
  MemoryStore? memoryStore,
  BuiltinToolsConfig? config,
  int Function()? clock,
  bool? webToolsEnabled,
}) => BuiltinTools(
  httpClient: const IoHttpClient(),
  secrets:
      secrets ??
      MapSecretsProvider(<String, String>{SecretNames.braveApiKey: _fakeKey}),
  memoryStore: () => memoryStore ?? InMemoryMemoryStore(),
  config: config,
  clock: clock ?? () => 1000,
  braveBaseUri: server?.baseUri,
  webToolsEnabled: webToolsEnabled,
);

void main() {
  group('web_search', () {
    late _FakeBraveServer server;

    setUp(() async {
      server = await _FakeBraveServer.start();
    });

    tearDown(() async {
      await server.close();
    });

    test('maps a Brave response and sends the researched parameters', () async {
      server.handler = (request) {
        expect(request.method, 'GET');
        expect(request.uri.path, '/res/v1/web/search');
        expect(request.uri.queryParameters['q'], 'flutter testing');
        expect(request.uri.queryParameters['count'], '3');
        expect(request.uri.queryParameters['country'], 'DE');
        expect(request.uri.queryParameters['search_lang'], 'de');
        expect(request.uri.queryParameters['result_filter'], 'web');
        expect(request.uri.queryParameters['text_decorations'], 'false');
        expect(request.uri.queryParameters['extra_snippets'], 'true');
        expect(request.header('X-Subscription-Token'), _fakeKey);
        return const _ServerReply(200, '''
{
  "query": {"original": "flutter testing", "altered": "flutter tests",
            "more_results_available": true},
  "web": {"results": [
    {"title": "Flutter", "url": "https://flutter.dev", "description": "UI toolkit",
     "age": "1 day ago", "extra_snippets": ["excerpt one", "excerpt two"]},
    {"title": "Docs", "url": "https://docs.flutter.dev", "description": "docs"}
  ]}
}
''');
      };

      final tools = _tools(server: server);
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_search',
        arguments: <String, Object?>{
          'query': 'flutter testing',
          'count': 3,
          'country': 'DE',
          'search_lang': 'de',
        },
      );

      final result = harness.result('call_1');
      expect(result, isNotNull, reason: harness.allEvents);
      final payload = result!.payload!['result'] as Map<String, Object?>;
      expect(payload['query'], 'flutter tests');
      expect(payload['more_results_available'], isTrue);
      final results = payload['results'] as List<Object?>;
      expect(results, hasLength(2));
      final first = results.first as Map<String, Object?>;
      expect(first['title'], 'Flutter');
      expect(first['url'], 'https://flutter.dev');
      expect(first['description'], 'UI toolkit');
      expect(first['extra_snippets'], <String>['excerpt one', 'excerpt two']);
      expect(harness.allDiagnostics, isNot(contains(_fakeKey)));
      expect(harness.allEvents, isNot(contains(_fakeKey)));
    });

    test('the configured result limit bounds the request', () async {
      server.handler = (request) {
        expect(request.uri.queryParameters['count'], '2');
        return const _ServerReply(200, '{"web":{"results":[]}}');
      };
      final tools = _tools(
        server: server,
        config: BuiltinToolsConfig(maxSearchResults: 2),
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_search',
        arguments: <String, Object?>{'query': 'x', 'count': 20},
      );

      expect(harness.result('call_1'), isNotNull);
      expect(_errorCode(harness.result('call_1')), isNull);
    });

    test('an oversized provider response is capped locally', () async {
      server.handler = (request) => const _ServerReply(200, '''
{
  "web": {"results": [
    {"title": "one", "url": "https://example.com/1"},
    {"title": "two", "url": "https://example.com/2"},
    {"title": "three", "url": "https://example.com/3"},
    {"title": "four", "url": "https://example.com/4"},
    {"title": "five", "url": "https://example.com/5"}
  ]}
}
''');
      final tools = _tools(server: server);
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_search',
        arguments: <String, Object?>{'query': 'x', 'count': 2},
      );

      final payload =
          harness.result('call_1')!.payload!['result'] as Map<String, Object?>;
      final results = payload['results'] as List<Object?>;
      expect(results, hasLength(2));
      expect((results.first as Map<String, Object?>)['title'], 'one');
      expect((results.last as Map<String, Object?>)['title'], 'two');
    });

    test('a request timeout is an explicit tool error', () async {
      server.handler = (request) async {
        await Future<void>.delayed(const Duration(milliseconds: 200));
        return const _ServerReply(200, '{"web":{"results":[]}}');
      };
      final tools = _tools(
        server: server,
        config: BuiltinToolsConfig(
          httpTimeout: const Duration(milliseconds: 20),
        ),
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_search',
        arguments: <String, Object?>{'query': 'x'},
      );

      final result = harness.result('call_1');
      expect(_errorCode(result), ToolErrorCodes.executionError);
      expect(_errorMessage(result), contains('timed out'));
      expect(harness.allDiagnostics, isNot(contains(_fakeKey)));
    });

    test(
      'an HTTP error keeps the Brave code and never leaks the key',
      () async {
        server.handler = (request) => const _ServerReply(
          429,
          '{"error":{"code":"RATE_LIMITED","detail":"too many"}}',
        );
        final tools = _tools(server: server);
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        await harness.call(
          'web_search',
          arguments: <String, Object?>{'query': 'x'},
        );

        final result = harness.result('call_1');
        expect(_errorCode(result), ToolErrorCodes.executionError);
        expect(_errorMessage(result), contains('RATE_LIMITED'));
        expect(_errorMessage(result), isNot(contains(_fakeKey)));
      },
    );

    test('a malformed Brave response is rejected', () async {
      server.handler = (request) => const _ServerReply(200, 'not json');
      final tools = _tools(server: server);
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_search',
        arguments: <String, Object?>{'query': 'x'},
      );

      expect(
        _errorCode(harness.result('call_1')),
        ToolErrorCodes.executionError,
      );
      expect(_errorMessage(harness.result('call_1')), contains('invalid JSON'));
    });

    for (final entry in <(int, String)>[
      (404, 'NOT_FOUND'),
      (422, 'UNPROCESSABLE_ENTITY'),
    ]) {
      test('HTTP ${entry.$1} maps to an explicit execution error', () async {
        server.handler = (request) =>
            _ServerReply(entry.$1, '{"error":{"code":"${entry.$2}"}}');
        final tools = _tools(server: server);
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        await harness.call(
          'web_search',
          arguments: <String, Object?>{'query': 'x'},
        );

        final result = harness.result('call_1');
        expect(_errorCode(result), ToolErrorCodes.executionError);
        expect(_errorMessage(result), contains('HTTP ${entry.$1}'));
        expect(_errorMessage(result), contains(entry.$2));
        expect(_errorMessage(result), isNot(contains(_fakeKey)));
      });
    }

    test(
      'a missing key is a clear tool error, not a crash or startup failure',
      () async {
        final tools = _tools(
          server: server,
          secrets: const EmptySecretsProvider(),
        );
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        await harness.call(
          'web_search',
          arguments: <String, Object?>{'query': 'x'},
        );

        final result = harness.result('call_1');
        expect(_errorCode(result), ToolErrorCodes.executionError);
        expect(_errorMessage(result), contains('BRAVE_API_KEY'));
        expect(server.requests, isEmpty);
      },
    );
  });

  group('web_fetch', () {
    late _FakeBraveServer server;

    setUp(() async {
      server = await _FakeBraveServer.start();
    });

    tearDown(() async {
      await server.close();
    });

    test('formulates a site-restricted query and extracts chunks', () async {
      server.handler = (request) {
        expect(request.uri.path, '/res/v1/llm/context');
        final query = request.uri.queryParameters['q']!;
        expect(query, contains('site:example.com'));
        expect(query, contains('docs guide'));
        expect(request.uri.queryParameters['operators_fallback'], 'false');
        expect(request.uri.queryParameters['maximum_number_of_urls'], '3');
        expect(request.uri.queryParameters['maximum_number_of_tokens'], '4096');
        expect(
          request.uri.queryParameters['maximum_number_of_tokens_per_url'],
          '1024',
        );
        return const _ServerReply(200, '''
{
  "grounding": {"generic": [
    {"url": "https://other.example.net/page", "title": "Other",
     "snippets": ["other chunk"]},
    {"url": "https://example.com/docs/guide", "title": "Guide",
     "snippets": ["first chunk", "second chunk", "third chunk"]}
  ]},
  "sources": {}
}
''');
      };

      final tools = _tools(
        server: server,
        config: BuiltinToolsConfig(
          maxFetchUrls: 3,
          maxFetchTokens: 4096,
          maxFetchTokensPerUrl: 1024,
          maxFetchSnippets: 4,
        ),
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_fetch',
        arguments: <String, Object?>{'url': 'https://example.com/docs/guide'},
      );

      final payload =
          harness.result('call_1')!.payload!['result'] as Map<String, Object?>;
      expect(payload['query'], contains('site:example.com'));
      expect(payload['truncated'], isFalse);
      final results = payload['results'] as List<Object?>;
      // The unrelated host is filtered out even if the provider returned it.
      expect(results, hasLength(1));
      final first = results.first as Map<String, Object?>;
      expect(first['url'], 'https://example.com/docs/guide');
      expect(first['snippets'], <String>[
        'first chunk',
        'second chunk',
        'third chunk',
      ]);
      expect(harness.allDiagnostics, isNot(contains(_fakeKey)));
    });

    test(
      'a provider no-site-match fallback is not presented as fetched content',
      () async {
        server.handler = (request) => const _ServerReply(200, '''
{
  "grounding": {"generic": [
    {"url": "https://unrelated.example.net/a", "title": "A",
     "snippets": ["unrelated chunk"]},
    {"url": "https://unrelated.example.net/b", "title": "B",
     "snippets": ["another unrelated chunk"]}
  ]}
}
''');
        final tools = _tools(server: server);
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        await harness.call(
          'web_fetch',
          arguments: <String, Object?>{'url': 'https://example.com/missing'},
        );

        final payload =
            harness.result('call_1')!.payload!['result']
                as Map<String, Object?>;
        expect(payload['results'], isEmpty);
        expect(payload['note'], contains('No indexed content'));
        expect(_errorCode(harness.result('call_1')), isNull);
      },
    );

    test('the local snippet cap is enforced and reported', () async {
      server.handler = (request) => const _ServerReply(200, '''
{
  "grounding": {"generic": [
    {"url": "https://example.com/a", "title": "A",
     "snippets": ["one", "two"]},
    {"url": "https://example.com/b", "title": "B",
     "snippets": ["three"]}
  ]}
}
''');
      final tools = _tools(
        server: server,
        config: BuiltinToolsConfig(maxFetchSnippets: 1),
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_fetch',
        arguments: <String, Object?>{'url': 'https://example.com/a'},
      );

      final payload =
          harness.result('call_1')!.payload!['result'] as Map<String, Object?>;
      expect(payload['truncated'], isTrue);
      final results = payload['results'] as List<Object?>;
      expect(results, hasLength(1));
      expect((results.single as Map<String, Object?>)['snippets'], <String>[
        'one',
      ]);
    });

    test('an HTTP error is an explicit tool error', () async {
      server.handler = (request) =>
          const _ServerReply(429, '{"error":{"code":"RATE_LIMITED"}}');
      final tools = _tools(server: server);
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_fetch',
        arguments: <String, Object?>{'url': 'https://example.com/a'},
      );

      expect(
        _errorCode(harness.result('call_1')),
        ToolErrorCodes.executionError,
      );
      expect(_errorMessage(harness.result('call_1')), contains('RATE_LIMITED'));
    });

    test('the tool description states the index-coverage caveat', () {
      final spec = _tools().registrations
          .firstWhere((registration) => registration.spec.name == 'web_fetch')
          .spec;
      expect(spec.description, contains('not in Brave\'s index'));
      expect(spec.description, contains('query-based'));
    });

    test(
      'no indexed content is a successful empty result with a note',
      () async {
        server.handler = (request) => const _ServerReply(
          200,
          '{"grounding":{"generic":[]},"sources":{}}',
        );
        final tools = _tools(server: server);
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        await harness.call(
          'web_fetch',
          arguments: <String, Object?>{'url': 'https://example.com/none'},
        );

        final payload =
            harness.result('call_1')!.payload!['result']
                as Map<String, Object?>;
        expect(payload['results'], isEmpty);
        expect(payload['note'], contains('No indexed content'));
        expect(_errorCode(harness.result('call_1')), isNull);
      },
    );

    test('a URL without a host is rejected explicitly', () async {
      final tools = _tools(server: server);
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_fetch',
        arguments: <String, Object?>{'url': 'http://'},
      );

      expect(
        _errorCode(harness.result('call_1')),
        ToolErrorCodes.executionError,
      );
      expect(_errorMessage(harness.result('call_1')), contains('http(s) URL'));
      expect(server.requests, isEmpty);
    });

    test(
      'same-origin filtering is strict on scheme, host and effective port',
      () async {
        server.handler = (request) => const _ServerReply(200, '''
{
  "grounding": {"generic": [
    {"url": "https://example.com:443/docs", "title": "explicit default port",
     "snippets": ["a"]},
    {"url": "https://user:pass@example.com/docs", "title": "userinfo",
     "snippets": ["b"]},
    {"url": "https://EXAMPLE.com/docs", "title": "case", "snippets": ["c"]},
    {"url": "http://example.com/docs", "title": "cross scheme",
     "snippets": ["d"]},
    {"url": "https://example.com:8443/docs", "title": "non-default port",
     "snippets": ["e"]},
    {"url": "https://example.com@evil.test/docs", "title": "lookalike",
     "snippets": ["f"]}
  ]}
}
''');
        final tools = _tools(
          server: server,
          config: BuiltinToolsConfig(maxFetchSnippets: 20),
        );
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        await harness.call(
          'web_fetch',
          arguments: <String, Object?>{'url': 'https://example.com/docs'},
        );

        final payload =
            harness.result('call_1')!.payload!['result']
                as Map<String, Object?>;
        expect(payload['query'], 'site:example.com docs');
        final results = (payload['results'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(
          results.map((result) => result['url']).toSet(),
          <String>{
            'https://example.com:443/docs',
            'https://user:pass@example.com/docs',
            'https://EXAMPLE.com/docs',
          },
          reason:
              'cross-scheme, non-default-port and userinfo-lookalike pages '
              'must be filtered out',
        );
      },
    );

    test(
      'a non-default target port is not satisfied by a default-port page',
      () async {
        server.handler = (request) => const _ServerReply(200, '''
{
  "grounding": {"generic": [
    {"url": "https://example.com/a", "title": "default port",
     "snippets": ["wrong"]},
    {"url": "http://example.com:8443/a", "title": "wrong scheme",
     "snippets": ["wrong"]},
    {"url": "https://example.com:8443/a", "title": "right", "snippets": ["ok"]}
  ]}
}
''');
        final tools = _tools(server: server);
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        await harness.call(
          'web_fetch',
          arguments: <String, Object?>{'url': 'https://example.com:8443/a'},
        );

        final payload =
            harness.result('call_1')!.payload!['result']
                as Map<String, Object?>;
        final results = (payload['results'] as List<Object?>)
            .cast<Map<String, Object?>>();
        expect(results, hasLength(1));
        expect(results.single['url'], 'https://example.com:8443/a');
      },
    );

    test('IDN hosts are compared case-insensitively', () async {
      server.handler = (request) {
        expect(
          request.uri.queryParameters['q'],
          contains('site:bücher.example'),
        );
        return const _ServerReply(200, '''
{
  "grounding": {"generic": [
    {"url": "https://BÜCHER.example/guide", "title": "same IDN",
     "snippets": ["ok"]},
    {"url": "https://other.example/guide", "title": "other",
     "snippets": ["no"]}
  ]}
}
''');
      };
      final tools = _tools(server: server);
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'web_fetch',
        arguments: <String, Object?>{'url': 'https://bücher.example/guide'},
      );

      final payload =
          harness.result('call_1')!.payload!['result'] as Map<String, Object?>;
      final results = (payload['results'] as List<Object?>)
          .cast<Map<String, Object?>>();
      expect(results, hasLength(1));
      expect(results.single['url'], 'https://BÜCHER.example/guide');
    });
  });

  group('memory tools', () {
    test('the read and write halves map to request and execute modes', () {
      final tools = _tools();
      final specs = <String, ToolSpec>{
        for (final registration in tools.registrations)
          registration.spec.name: registration.spec,
      };
      expect(specs['memory_read']!.mode, ToolMode.request);
      expect(specs['memory_write']!.mode, ToolMode.execute);
      expect(
        specs['memory_write']!.confirmation,
        ToolConfirmationPolicy.required,
      );
      expect(specs['memory_read']!.confirmation, ToolConfirmationPolicy.none);
    });

    test('write then read round-trip through the runtime', () async {
      final store = InMemoryMemoryStore();
      final tools = _tools(
        memoryStore: store,
        config: BuiltinToolsConfig(memoryWriteConfirmation: false),
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'memory_write',
        arguments: <String, Object?>{'text': 'buy milk'},
      );
      final write = harness.result('call_1')!.payload!['result'] as Map;
      final record = write['record'] as Map<String, Object?>;
      expect(record['text'], 'buy milk');
      expect(record['time'], 1000);

      await harness.call('memory_read', callId: 'call_2');
      final read = harness.result('call_2')!.payload!['result'] as Map;
      final records = read['records'] as List<Object?>;
      expect(records, hasLength(1));
      expect((records.single as Map)['text'], 'buy milk');
    });

    test(
      'write preserves the exact confirmed text including whitespace',
      () async {
        final store = InMemoryMemoryStore();
        final tools = _tools(
          memoryStore: store,
          config: BuiltinToolsConfig(memoryWriteConfirmation: false),
        );
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        const text = '  padded note \n with trailing spaces  ';
        await harness.call(
          'memory_write',
          arguments: <String, Object?>{'text': text},
        );

        final payload =
            harness.result('call_1')!.payload!['result']
                as Map<String, Object?>;
        final record = payload['record'] as Map<String, Object?>;
        expect(record['text'], text);
        expect((await store.records()).single.text, text);
      },
    );

    test('whitespace-only text is still rejected', () async {
      final store = InMemoryMemoryStore();
      final tools = _tools(
        memoryStore: store,
        config: BuiltinToolsConfig(memoryWriteConfirmation: false),
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'memory_write',
        arguments: <String, Object?>{'text': '   \n\t  '},
      );

      expect(
        _errorCode(harness.result('call_1')),
        ToolErrorCodes.executionError,
      );
      expect(await store.records(), isEmpty);
    });

    test('the memory store is resolved at call time', () async {
      final first = InMemoryMemoryStore();
      final second = InMemoryMemoryStore();
      var current = first;
      final tools = BuiltinTools(
        httpClient: const IoHttpClient(),
        secrets: MapSecretsProvider(<String, String>{
          SecretNames.braveApiKey: _fakeKey,
        }),
        memoryStore: () => current,
        config: BuiltinToolsConfig(memoryWriteConfirmation: false),
        clock: () => 1000,
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'memory_write',
        arguments: <String, Object?>{'text': 'first store'},
        callId: 'call_1',
      );
      current = second;
      await harness.call(
        'memory_write',
        arguments: <String, Object?>{'text': 'second store'},
        callId: 'call_2',
      );

      expect((await first.records()).single.text, 'first store');
      expect((await second.records()).single.text, 'second store');
    });

    test('a file store survives a reopen', () async {
      final directory = await Directory.systemTemp.createTemp('aiui_memory_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final first = FileMemoryStore(directory);
      final tools = _tools(
        memoryStore: first,
        config: BuiltinToolsConfig(memoryWriteConfirmation: false),
      );
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      await harness.call(
        'memory_write',
        arguments: <String, Object?>{'text': 'persisted note'},
      );
      expect(_errorCode(harness.result('call_1')), isNull);
      await first.flush();

      final reopened = FileMemoryStore(directory);
      await reopened.init();
      final records = await reopened.records();
      expect(records.single.text, 'persisted note');
    });

    test(
      'an execute write is not cancelled by barge-in (A-06 mechanics)',
      () async {
        final store = _SlowMemoryStore();
        final tools = _tools(
          memoryStore: store,
          config: BuiltinToolsConfig(memoryWriteConfirmation: false),
        );
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        final pending = harness.call(
          'memory_write',
          arguments: <String, Object?>{'text': 'survives barge-in'},
        );
        await _waitFor(
          () => store.saveStarted,
          reason: 'the write never started',
        );
        harness.runtime.onCancel(harness.session, cancelledEpoch: 0);
        await pending;

        expect(_errorCode(harness.result('call_1')), isNull);
        expect(store.saved.single.text, 'survives barge-in');
      },
    );

    test(
      'confirmation is required by default and allow executes the write',
      () async {
        final store = InMemoryMemoryStore();
        final tools = _tools(memoryStore: store);
        final harness = _Harness.create(tools: tools.registrations);
        addTearDown(harness.dispose);

        final pending = harness.call(
          'memory_write',
          arguments: <String, Object?>{'text': 'confirmed note'},
        );
        await _waitFor(() => harness.confirmation('call_1') != null);
        final confirmation = harness.confirmation('call_1')!;
        expect(confirmation.payload!['target'], contains('confirmed note'));
        expect(harness.confirm('call_1', allow: true), isTrue);
        await pending;

        expect(_errorCode(harness.result('call_1')), isNull);
        expect((await store.records()).single.text, 'confirmed note');
      },
    );

    test('rejecting the confirmation does not execute the write', () async {
      final store = InMemoryMemoryStore();
      final tools = _tools(memoryStore: store);
      final harness = _Harness.create(tools: tools.registrations);
      addTearDown(harness.dispose);

      final pending = harness.call(
        'memory_write',
        arguments: <String, Object?>{'text': 'rejected note'},
      );
      await _waitFor(() => harness.confirmation('call_1') != null);
      expect(harness.confirm('call_1', allow: false), isTrue);
      await pending;

      expect(
        _errorCode(harness.result('call_1')),
        ToolErrorCodes.confirmationRejected,
      );
      expect(await store.records(), isEmpty);
    });

    test('a confirmation timeout does not execute the write', () async {
      final store = InMemoryMemoryStore();
      final tools = _tools(memoryStore: store);
      final harness = _Harness.create(
        tools: tools.registrations,
        config: ToolRuntimeConfig(
          callTimeout: const Duration(seconds: 2),
          confirmationTimeout: const Duration(milliseconds: 20),
        ),
      );
      addTearDown(harness.dispose);

      await harness.call(
        'memory_write',
        arguments: <String, Object?>{'text': 'timed out note'},
      );

      expect(
        _errorCode(harness.result('call_1')),
        ToolErrorCodes.confirmationTimeout,
      );
      expect(await store.records(), isEmpty);
    });

    test('export/import round-trip and malformed import rejection', () async {
      final store = InMemoryMemoryStore();
      await store.save(const MemoryRecord(id: 'a', text: 'one', time: 10));
      await store.save(const MemoryRecord(id: 'b', text: 'two', time: 20));
      final exported = MemoryJson5Codec.export(await store.records());
      final imported = MemoryJson5Codec.import(exported);
      expect(imported.map((record) => record.text), <String>['one', 'two']);

      expect(
        () => MemoryJson5Codec.import('{"schema":"aiui.memory"}'),
        throwsA(isA<MemoryStoreFormatException>()),
      );
    });
  });

  group('end_call tool', () {
    test(
      'is registered on all platforms with an optional seconds argument',
      () {
        for (final webEnabled in <bool>[true, false]) {
          final tools = _tools(webToolsEnabled: webEnabled);
          final spec = tools.registrations
              .singleWhere((entry) => entry.spec.name == 'end_call')
              .spec;
          expect(spec.mode, ToolMode.request);
          expect(spec.confirmation, ToolConfirmationPolicy.none);
          expect(spec.parameters['type'], 'object');
          expect(spec.parameters['additionalProperties'], isFalse);
          expect(spec.parameters.containsKey('required'), isFalse);
          final properties =
              spec.parameters['properties']! as Map<String, Object?>;
          expect(properties.keys, <String>['seconds']);
          final seconds = properties['seconds']! as Map<String, Object?>;
          expect(seconds['type'], 'number');
          expect(seconds['minimum'], 0);
        }
      },
    );

    test('returns ended and echoes a valid seconds override', () async {
      final harness = _Harness.create(tools: _tools().registrations);
      addTearDown(harness.dispose);

      await harness.call('end_call');
      expect(harness.result('call_1')!.payload!['result'], <String, Object?>{
        'ended': true,
      });

      await harness.call(
        'end_call',
        callId: 'call_2',
        arguments: <String, Object?>{'seconds': 2.5},
      );
      expect(harness.result('call_2')!.payload!['result'], <String, Object?>{
        'ended': true,
        'seconds': 2.5,
      });

      final endCall = _tools().registrations.singleWhere(
        (entry) => entry.spec.name == 'end_call',
      );
      expect(
        await endCall.handler(
          const ToolCall(
            name: 'end_call',
            arguments: <String, Object?>{'seconds': -1},
          ),
        ),
        <String, Object?>{'ended': true},
      );
      expect(
        await endCall.handler(
          const ToolCall(
            name: 'end_call',
            arguments: <String, Object?>{'seconds': 'five'},
          ),
        ),
        <String, Object?>{'ended': true},
      );
    });
  });

  group('TOOL-01 enable flags', () {
    test('built-ins are enabled by default and absent when disabled', () {
      final tools = _tools();
      final registry = AiuiRegistryImpl(logChains: false);
      for (final registration in tools.registrations) {
        registry.registerTool(registration.spec, registration.handler);
      }
      registry.freeze();

      final enabled = ToolRegistryImpl(catalog: registry);
      expect(enabled.specs.map((spec) => spec.name), <String>[
        'web_search',
        'web_fetch',
        'memory_read',
        'memory_write',
        'end_call',
      ]);

      final disabled = ToolRegistryImpl(
        catalog: registry,
        enabled: MapToolEnabledState(<String, bool>{
          'web_search': false,
          'memory_write': false,
        }),
      );
      expect(disabled.specs.map((spec) => spec.name), <String>[
        'web_fetch',
        'memory_read',
        'end_call',
      ]);
      expect(disabled.find('web_search'), isNull);
      expect(disabled.isKnown('web_search'), isTrue);
    });
  });

  group('platform policy (SPEC_.md)', () {
    List<String> names(BuiltinTools tools) => tools.registrations
        .map((registration) => registration.spec.name)
        .toList();

    test('native registration includes the Brave and memory tools', () {
      expect(names(_tools(webToolsEnabled: true)), <String>[
        'web_search',
        'web_fetch',
        'memory_read',
        'memory_write',
        'end_call',
      ]);
    });

    test('Web registration excludes Brave tools and keeps memory', () {
      final tools = _tools(webToolsEnabled: false);
      expect(names(tools), <String>['memory_read', 'memory_write', 'end_call']);
      expect(
        tools.registrations.any(
          (registration) => registration.spec.name == 'web_search',
        ),
        isFalse,
      );
    });
  });

  test('BuiltinToolsConfig rejects out-of-range limits', () {
    expect(() => BuiltinToolsConfig(maxSearchResults: 21), throwsArgumentError);
    expect(() => BuiltinToolsConfig(maxFetchUrls: 0), throwsArgumentError);
    expect(() => BuiltinToolsConfig(maxFetchTokens: 1000), throwsArgumentError);
    expect(
      () => BuiltinToolsConfig(maxFetchTokensPerUrl: 100),
      throwsArgumentError,
    );
    expect(
      () => BuiltinToolsConfig(httpTimeout: Duration.zero),
      throwsArgumentError,
    );
  });
}

final class _SlowMemoryStore implements MemoryStore {
  final InMemoryMemoryStore _inner = InMemoryMemoryStore();
  bool saveStarted = false;

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(MemoryRecord record) async {
    saveStarted = true;
    await Future<void>.delayed(const Duration(milliseconds: 30));
    await _inner.save(record);
    _saved.add(record);
  }

  @override
  Future<MemoryRecord?> find(String id) => _inner.find(id);

  @override
  Future<List<MemoryRecord>> records() => _inner.records();

  @override
  Future<void> clear() => _inner.clear();

  @override
  Future<void> flush() => _inner.flush();

  List<MemoryRecord> get saved => _saved;
  final List<MemoryRecord> _saved = <MemoryRecord>[];
}
