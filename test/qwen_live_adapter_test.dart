/// Tests of the Qwen Audio Live dialect against a fake WebSocket server.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:aiui/nodes/qwen/qwen_adapter.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_live_adapter.dart';
import 'package:aiui/nodes/qwen/qwen_ws_transport.dart';
import 'package:aiui/nodes/qwen/qwen_ws_transport_io.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:flutter_test/flutter_test.dart';

import 'qwen_fakes.dart';

const String _key = 'test-dashscope-key';

QwenConfig _config({Uri? proxyOrigin}) => QwenConfig(
  workspaceId: 'ws-123',
  proxyOrigin: proxyOrigin ?? Uri.parse('https://app.example.test'),
);

MapSecretsProvider _secrets() =>
    MapSecretsProvider(<String, String>{SecretNames.dashscopeApiKey: _key});

QwenSessionConfig _sessionConfig() => const QwenSessionConfig(
  model: 'qwen-audio-4.0-realtime-preview',
  instructions: 'You are aiui.',
  voice: 'yunshu',
  tools: <QwenToolDefinition>[
    QwenToolDefinition(
      name: 'web_search',
      description: 'Search the web',
      parameters: <String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'query': <String, Object?>{'type': 'string'},
        },
      },
    ),
  ],
);

void main() {
  test('region defaults to Singapore and Beijing is selectable', () {
    final singapore = QwenConfig(workspaceId: 'ws-1');
    expect(singapore.region, 'ap-southeast-1');
    expect(singapore.upstreamUri.host, 'ws-1.ap-southeast-1.maas.aliyuncs.com');
    final beijing = QwenConfig(workspaceId: 'ws-1', region: 'cn-beijing');
    expect(beijing.upstreamUri.host, 'ws-1.cn-beijing.maas.aliyuncs.com');
    expect(() => QwenConfig(workspaceId: ''), throwsArgumentError);
    expect(
      () => QwenConfig(workspaceId: 'ws-1', region: 'bad region'),
      throwsArgumentError,
    );
  });

  test('an explicit base URL replaces the workspace/region host', () {
    final bare = QwenConfig(
      workspaceId: 'ws-1',
      baseUrl: 'ws-xxx.ap-southeast-1.maas.aliyuncs.com',
    );
    expect(bare.baseUrl, 'ws-xxx.ap-southeast-1.maas.aliyuncs.com');
    expect(
      bare.upstreamUri.toString(),
      'wss://ws-xxx.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/live'
      '?model=qwen-audio-3.1-live',
    );

    final prefixed = QwenConfig(
      workspaceId: 'ws-1',
      baseUrl: 'wss://proxy.example.test',
    );
    expect(prefixed.baseUrl, 'proxy.example.test');
    expect(prefixed.upstreamUri.scheme, 'wss');
    expect(prefixed.upstreamUri.host, 'proxy.example.test');
    expect(prefixed.upstreamUri.path, qwenLivePath);
    expect(
      prefixed.upstreamUri.queryParameters['model'],
      qwenLiveServiceModel,
    );

    // https is normalized to its authority; the extra path is ignored.
    final https = QwenConfig(
      workspaceId: 'ws-1',
      baseUrl: 'https://proxy.example.test:8443/ignored',
    );
    expect(https.baseUrl, 'proxy.example.test:8443');
    expect(https.upstreamUri.host, 'proxy.example.test');
    expect(https.upstreamUri.port, 8443);
    expect(https.upstreamUri.path, qwenLivePath);

    // Empty means "use the workspace/region construction".
    final empty = QwenConfig(workspaceId: 'ws-1', baseUrl: '');
    expect(empty.baseUrl, isNull);
    expect(empty.upstreamUri.host, 'ws-1.ap-southeast-1.maas.aliyuncs.com');

    expect(
      () => QwenConfig(workspaceId: 'ws-1', baseUrl: 'ws://proxy.test'),
      throwsArgumentError,
    );
  });

  test('only the live-verified frontend model is accepted (H6C-01)', () {
    expect(QwenConfig(workspaceId: 'ws-1').model, qwenDefaultModel);
    // The research listed a second candidate, but it is not validated live yet.
    expect(
      () => QwenConfig(
        workspaceId: 'ws-1',
        model: 'qwen-audio-3.1-realtime-flash',
      ),
      throwsArgumentError,
    );
  });

  test(
    'native session.update carries codex, flat tools and duplex config',
    () async {
      final server = FakeQwenServer();
      final adapter = QwenLiveAdapter(
        config: _config(),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: false,
      );
      final session = await adapter.connect(
        _sessionConfig(),
        const QwenRealtimeCallbacks(),
      );
      final transport = server.last;

      expect(transport.request, isNotNull);
      expect(
        transport.request!.url.toString(),
        'wss://ws-123.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/live'
        '?model=qwen-audio-3.1-live',
      );
      expect(transport.request!.headers['Authorization'], 'Bearer $_key');
      expect(transport.request!.firstMessage, isNull);
      expect(transport.request!.url.toString(), isNot(contains(_key)));

      final update = transport.sentJson.single;
      expect(update['type'], 'session.update');
      expect(update['event_id'], isA<String>());
      final sessionJson = update['session']! as Map<String, Object?>;
      expect(sessionJson['model'], 'qwen-audio-4.0-realtime-preview');
      expect(sessionJson['instructions'], 'You are aiui.');
      expect(sessionJson['voice'], 'yunshu');
      expect(sessionJson['modalities'], <String>['text', 'audio']);
      expect(sessionJson['turn_detection'], <String, Object?>{
        'type': 'duplex',
      });
      expect(sessionJson['input_audio_format'], 'pcm');
      expect(sessionJson['output_audio_format'], 'pcm');
      expect(sessionJson['delegation'], <String, Object?>{'type': 'client'});
      final tools = sessionJson['tools']! as List<Object?>;
      expect(tools, hasLength(1));
      final tool = tools.single! as Map<String, Object?>;
      expect(tool['type'], 'function');
      expect(tool['name'], 'web_search');
      expect(tool['description'], 'Search the web');
      expect(tool['parameters'], isA<Map<String, Object?>>());
      expect(tool.containsKey('function'), isFalse);
      expect(update.toString(), isNot(contains(_key)));

      await session.close();
    },
  );

  test('audio is buffered until session.updated and then appended', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    final session = await adapter.connect(
      _sessionConfig(),
      const QwenRealtimeCallbacks(),
    );
    final transport = server.last;

    session.sendAudio(List<int>.filled(640, 7));
    expect(
      transport.sentJson.where(
        (event) => event['type'] == 'session.input_audio.append',
      ),
      isEmpty,
    );

    transport.serverSend(<String, Object?>{
      'type': 'session.created',
      'event_id': 'evt_created',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await session.ready;

    final appended = transport.sentJson
        .where((event) => event['type'] == 'session.input_audio.append')
        .toList();
    expect(appended, hasLength(1));
    expect(base64Decode(appended.single['audio']! as String), hasLength(640));
    expect(appended.single['audio'], base64Encode(List<int>.filled(640, 7)));

    await session.close();
  });

  test('server deltas become adapter callbacks', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    final audio = <QwenAudioChunk>[];
    final input = <QwenTranscriptDelta>[];
    final output = <QwenTranscriptDelta>[];
    final session = await adapter.connect(
      _sessionConfig(),
      QwenRealtimeCallbacks(
        onAudio: audio.add,
        onInputTranscript: input.add,
        onOutputText: output.add,
      ),
    );
    final transport = server.last;
    transport.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await session.ready;

    transport.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_audio',
      'delta': base64Encode(List<int>.filled(960, 1)),
      'start_ms': 100,
      'end_ms': 120,
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_in',
      'delta': 'hello',
      'start_ms': 10,
      'end_ms': 20,
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_out',
      'delta': 'hi',
      'start_ms': 100,
      'end_ms': 120,
    });
    await pumpUntil(
      () => audio.isNotEmpty && input.isNotEmpty && output.isNotEmpty,
    );

    expect(audio.single.pcm16le, hasLength(960));
    expect(audio.single.startMs, 100);
    expect(audio.single.endMs, 120);
    expect(input.single.delta, 'hello');
    expect(output.single.delta, 'hi');

    await session.close();
  });

  test('a frontend function call is delivered once', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    final calls = <QwenFunctionCall>[];
    final session = await adapter.connect(
      _sessionConfig(),
      QwenRealtimeCallbacks(onFunctionCall: calls.add),
    );
    final transport = server.last;
    transport.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await session.ready;

    Map<String, Object?> call(String inner) => <String, Object?>{
      'type': 'session.event',
      'event_id': 'evt_call_$inner',
      'event': <String, Object?>{
        'type': inner,
        'item': <String, Object?>{
          'type': 'function_call',
          'name': 'lookup_stock',
          'call_id': 'call_1',
          'arguments': '{"item":"umbrella"}',
          'status': 'completed',
        },
      },
    };
    transport.serverSend(call('response.output_item.added'));
    transport.serverSend(call('response.output_item.done'));
    await pumpUntil(() => calls.isNotEmpty);

    expect(calls, hasLength(1));
    expect(calls.single.name, 'lookup_stock');
    expect(calls.single.callId, 'call_1');
    expect(calls.single.arguments, '{"item":"umbrella"}');

    await session.close();
  });

  test('server error text never echoes the key', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    final errors = <QwenAdapterError>[];
    final session = await adapter.connect(
      _sessionConfig(),
      QwenRealtimeCallbacks(onError: errors.add),
    );
    final transport = server.last;
    transport.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await session.ready;
    transport.serverSend(<String, Object?>{
      'type': 'error',
      'event_id': 'evt_error',
      'error': <String, Object?>{
        'type': 'invalid_request_error',
        'code': 'invalid_api_key',
        'message': 'key $_key is invalid',
      },
    });
    await pumpUntil(() => errors.isNotEmpty);

    expect(errors.single.code, 'invalid_api_key');
    expect(errors.single.message, isNot(contains(_key)));
    expect(errors.single.message, contains('[redacted]'));

    await session.close();
  });

  test('Web transport sends the auth first message, never the URL', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: true,
    );
    final session = await adapter.connect(
      _sessionConfig(),
      const QwenRealtimeCallbacks(),
    );
    final transport = server.last;

    expect(
      transport.request!.url.toString(),
      'wss://app.example.test/proxy/live',
    );
    expect(transport.request!.headers, isEmpty);
    expect(transport.request!.url.toString(), isNot(contains(_key)));
    expect(transport.sent, hasLength(2));
    final auth = Map<String, Object?>.from(
      jsonDecode(transport.sent.first) as Map,
    );
    expect(auth['type'], 'auth');
    expect(
      auth['target'],
      'wss://ws-123.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/live'
      '?model=qwen-audio-3.1-live',
    );
    expect(auth['token'], _key);
    final update = Map<String, Object?>.from(
      jsonDecode(transport.sent[1]) as Map,
    );
    expect(update['type'], 'session.update');
    expect(update.toString(), isNot(contains(_key)));

    await session.close();
  });

  test('the native transport sends the Bearer handshake header', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final header = Completer<String?>();
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      if (!header.isCompleted) {
        header.complete(request.headers.value('authorization'));
      }
      await socket.close();
    });
    final transport = IoQwenWsTransport();
    try {
      await transport.connect(
        QwenWsConnectRequest(
          url: Uri.parse('ws://127.0.0.1:${server.port}/live'),
          headers: const <String, String>{'Authorization': 'Bearer local-key'},
        ),
        timeout: const Duration(seconds: 2),
      );
      expect(await header.future, 'Bearer local-key');
    } finally {
      await transport.close();
      await server.close(force: true);
    }
  });

  test('missing key fails explicitly without a connection', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: const EmptySecretsProvider(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    await expectLater(
      adapter.connect(_sessionConfig(), const QwenRealtimeCallbacks()),
      throwsA(
        isA<QwenAdapterException>().having(
          (error) => error.code,
          'code',
          'missing_api_key',
        ),
      ),
    );
    expect(server.transports, isEmpty);
  });

  group('R6C-03 Web proxy origin must be TLS', () {
    test('a non-loopback http origin is rejected', () {
      expect(
        () => QwenConfig(
          workspaceId: 'ws-123',
          proxyOrigin: Uri.parse('http://app.example.test'),
        ),
        throwsArgumentError,
      );
      expect(
        () => QwenConfig(
          workspaceId: 'ws-123',
          proxyOrigin: Uri.parse('http://192.0.2.10:8080'),
        ),
        throwsArgumentError,
      );
      // A non-http(s) scheme is not a proxy origin either.
      expect(
        () => QwenConfig(
          workspaceId: 'ws-123',
          proxyOrigin: Uri.parse('ws://app.example.test'),
        ),
        throwsArgumentError,
      );
    });

    test('https yields wss and never uses plaintext', () {
      final config = QwenConfig(
        workspaceId: 'ws-123',
        proxyOrigin: Uri.parse('https://app.example.test'),
      );
      expect(config.proxyUri.toString(), 'wss://app.example.test/proxy/live');
      expect(config.proxyUsesInsecureTransport, isFalse);
    });

    test('the loopback development exception is localhost/127.0.0.1 only', () {
      final localhost = QwenConfig(
        workspaceId: 'ws-123',
        proxyOrigin: Uri.parse('http://localhost:8080'),
      );
      expect(localhost.proxyUri.toString(), 'ws://localhost:8080/proxy/live');
      expect(localhost.proxyUsesInsecureTransport, isTrue);
      final loopback = QwenConfig(
        workspaceId: 'ws-123',
        proxyOrigin: Uri.parse('http://127.0.0.1:8080'),
      );
      expect(loopback.proxyUsesInsecureTransport, isTrue);
      // Any other loopback-looking host is not the documented exception.
      expect(
        () => QwenConfig(
          workspaceId: 'ws-123',
          proxyOrigin: Uri.parse('http://127.0.0.2:8080'),
        ),
        throwsArgumentError,
      );
    });

    test('the loopback exception emits a loud non-fatal warning', () async {
      final server = FakeQwenServer();
      final errors = <QwenAdapterError>[];
      final adapter = QwenLiveAdapter(
        config: QwenConfig(
          workspaceId: 'ws-123',
          proxyOrigin: Uri.parse('http://localhost:8080'),
        ),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: true,
      );
      final session = await adapter.connect(
        _sessionConfig(),
        QwenRealtimeCallbacks(onError: errors.add),
      );
      expect(errors.single.code, 'insecure_loopback_proxy');
      expect(errors.single.message, contains('plaintext'));
      await session.close();
    });

    test('an https proxy emits no insecure warning', () async {
      final server = FakeQwenServer();
      final errors = <QwenAdapterError>[];
      final adapter = QwenLiveAdapter(
        config: QwenConfig(
          workspaceId: 'ws-123',
          proxyOrigin: Uri.parse('https://app.example.test'),
        ),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: true,
      );
      final session = await adapter.connect(
        _sessionConfig(),
        QwenRealtimeCallbacks(onError: errors.add),
      );
      expect(errors, isEmpty);
      await session.close();
    });
  });

  group('R6C-04 terminal cleanup', () {
    QwenLiveAdapter adapter(
      FakeQwenServer server, {
      Duration closeHandshakeTimeout = qwenCloseHandshakeTimeout,
    }) => QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
      closeHandshakeTimeout: closeHandshakeTimeout,
    );

    test(
      'a pre-ready transport error completes ready and closes the socket',
      () async {
        final server = FakeQwenServer();
        final ended = <QwenSessionEnd>[];
        final session = await adapter(server).connect(
          _sessionConfig(),
          QwenRealtimeCallbacks(onSessionEnded: ended.add),
        );
        final transport = server.last;
        transport.serverError(
          const QwenWsTransportException('the WebSocket connection failed'),
        );
        await expectLater(
          session.ready,
          throwsA(
            isA<QwenAdapterException>().having(
              (error) => error.code,
              'code',
              'transport_error',
            ),
          ),
        );
        await pumpUntil(() => transport.closed);
        expect(session.isClosed, isTrue);
        expect(ended, isEmpty);
        await session.close();
      },
    );

    test('a post-ready transport error reports once and tears down', () async {
      final server = FakeQwenServer();
      final errors = <QwenAdapterError>[];
      final ended = <QwenSessionEnd>[];
      final session = await adapter(server).connect(
        _sessionConfig(),
        QwenRealtimeCallbacks(onError: errors.add, onSessionEnded: ended.add),
      );
      final transport = server.last;
      transport.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
        'session': <String, Object?>{'id': 'sess_1'},
      });
      await session.ready;

      transport.serverError(
        const QwenWsTransportException('the WebSocket connection failed'),
      );
      await pumpUntil(() => transport.closed);
      expect(errors, hasLength(1));
      expect(errors.single.code, 'transport_error');
      expect(ended, hasLength(1));
      expect(ended.single.reason, 'connection_lost');
      await session.close();
      expect(ended, hasLength(1), reason: 'closure is reported once');
    });

    test(
      'an early session.closed completes ready and closes the socket',
      () async {
        final server = FakeQwenServer();
        final ended = <QwenSessionEnd>[];
        final session = await adapter(server).connect(
          _sessionConfig(),
          QwenRealtimeCallbacks(onSessionEnded: ended.add),
        );
        final transport = server.last;
        transport.serverSend(<String, Object?>{
          'type': 'session.closed',
          'reason': 'expired',
          'event_id': 'evt_closed_early',
        });
        await expectLater(
          session.ready,
          throwsA(
            isA<QwenAdapterException>().having(
              (error) => error.code,
              'code',
              'session_closed',
            ),
          ),
        );
        await pumpUntil(() => transport.closed);
        expect(ended.single.reason, 'expired');
        await session.close();
      },
    );

    test(
      'close after an error is idempotent and leaves nothing dangling',
      () async {
        final server = FakeQwenServer();
        final session = await adapter(server)
            .connect(_sessionConfig(), const QwenRealtimeCallbacks());
        final transport = server.last;
        transport.serverError(
          const QwenWsTransportException('the WebSocket connection failed'),
        );
        await expectLater(session.ready, throwsA(isA<QwenAdapterException>()));
        await session.close();
        await session.close();
        expect(transport.closed, isTrue);
      },
    );

    test(
      'close sends session.close and waits for the bounded acknowledgement',
      () async {
        final server = FakeQwenServer();
        final session = await adapter(server)
            .connect(_sessionConfig(), const QwenRealtimeCallbacks());
        final transport = server.last;
        transport.serverSend(<String, Object?>{
          'type': 'session.updated',
          'event_id': 'evt_updated',
          'session': <String, Object?>{'id': 'sess_1'},
        });
        await session.ready;
        transport.autoAckClose = false;

        final closing = session.close();
        await pumpUntil(
          () => transport.sentJson.any(
            (event) => event['type'] == 'session.close',
          ),
        );
        expect(
          transport.closed,
          isFalse,
          reason: 'the socket must not close before the bounded wait',
        );
        transport.serverSend(<String, Object?>{
          'type': 'session.closed',
          'reason': 'close_requested',
          'event_id': 'evt_close_ack',
        });
        await closing;
        expect(transport.closed, isTrue);
      },
    );

    test(
      'close without an acknowledgement still tears down after the bound',
      () async {
        final server = FakeQwenServer();
        final session = await adapter(
          server,
          closeHandshakeTimeout: const Duration(milliseconds: 10),
        ).connect(_sessionConfig(), const QwenRealtimeCallbacks());
        final transport = server.last;
        transport.serverSend(<String, Object?>{
          'type': 'session.updated',
          'event_id': 'evt_updated',
          'session': <String, Object?>{'id': 'sess_1'},
        });
        await session.ready;
        transport.autoAckClose = false;

        await session.close().timeout(const Duration(seconds: 1));
        expect(transport.closed, isTrue);
      },
    );
  });

  group('R6C-07 provider event ids', () {
    test('provider event_id and response_id reach the callbacks', () async {
      final server = FakeQwenServer();
      final audio = <QwenAudioChunk>[];
      final input = <QwenTranscriptDelta>[];
      final session =
          await QwenLiveAdapter(
            config: _config(),
            secrets: _secrets(),
            transportFactory: server.create,
            useWebProxy: false,
          ).connect(
            _sessionConfig(),
            QwenRealtimeCallbacks(
              onAudio: audio.add,
              onInputTranscript: input.add,
            ),
          );
      final transport = server.last;
      transport.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
        'session': <String, Object?>{'id': 'sess_1'},
      });
      await session.ready;
      transport.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_audio',
        'response_id': 'resp_1',
        'delta': base64Encode(List<int>.filled(960, 1)),
        'start_ms': 0,
        'end_ms': 20,
      });
      transport.serverSend(<String, Object?>{
        'type': 'session.input_transcript.delta',
        'event_id': 'evt_in',
        'delta': 'hello',
        'start_ms': 0,
        'end_ms': 20,
      });
      await pumpUntil(() => audio.isNotEmpty && input.isNotEmpty);

      expect(audio.single.eventId, 'evt_audio');
      expect(audio.single.responseId, 'resp_1');
      expect(input.single.eventId, 'evt_in');
      await session.close();
    });

    test(
      'a re-delivered transcript or delegation event is dropped once',
      () async {
        final server = FakeQwenServer();
        final input = <QwenTranscriptDelta>[];
        final delegations = <QwenDelegation>[];
        final session =
            await QwenLiveAdapter(
              config: _config(),
              secrets: _secrets(),
              transportFactory: server.create,
              useWebProxy: false,
            ).connect(
              _sessionConfig(),
              QwenRealtimeCallbacks(
                onInputTranscript: input.add,
                onDelegation: delegations.add,
              ),
            );
        final transport = server.last;
        transport.serverSend(<String, Object?>{
          'type': 'session.updated',
          'event_id': 'evt_updated',
          'session': <String, Object?>{'id': 'sess_1'},
        });
        await session.ready;

        final transcript = <String, Object?>{
          'type': 'session.input_transcript.delta',
          'event_id': 'evt_dup_transcript',
          'delta': 'hello',
          'start_ms': 0,
          'end_ms': 20,
        };
        transport.serverSend(transcript);
        transport.serverSend(transcript);
        final delegation = <String, Object?>{
          'type': 'session.delegation.created',
          'event_id': 'evt_dup_delegation',
          'delegation_id': 'delegation_1',
          'task_id': 'task_1',
          'summary': 'Check the stock.',
        };
        transport.serverSend(delegation);
        transport.serverSend(delegation);
        await pumpUntil(() => input.isNotEmpty && delegations.isNotEmpty);
        await Future<void>.delayed(const Duration(milliseconds: 10));

        expect(input, hasLength(1));
        expect(delegations, hasLength(1));
        expect(input.single.eventId, 'evt_dup_transcript');
        expect(delegations.single.eventId, 'evt_dup_delegation');
        await session.close();
      },
    );
  });
}
