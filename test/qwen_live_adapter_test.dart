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
const String _serverToken = 'test-server-token';

String _encoded(String value) =>
    base64UrlEncode(utf8.encode(value)).replaceAll('=', '');

/// The Web provider-proxy URL for a `ws-123` Singapore workspace (Live).
String _liveProxyUrl(String authority, {String scheme = 'wss'}) =>
    '$scheme://$authority/ws/v1/proxy/dashscope/api-ws/v1/live'
    '?aiui_base=wss%3A%2F%2Fws-123.ap-southeast-1.maas.aliyuncs.com'
    '&model=qwen-audio-3.1-live';

/// The Web provider-proxy URL for the default Singapore Realtime endpoint of
/// the `ws-123` workspace.
String _realtimeProxyUrl(String authority, {String scheme = 'wss'}) =>
    '$scheme://$authority/ws/v1/proxy/dashscope/api-ws/v1/realtime'
    '?aiui_base=wss%3A%2F%2Fws-123.ap-southeast-1.maas.aliyuncs.com'
    '&model=qwen3.8-omni-flash-realtime';

QwenConfig _config({Uri? proxyOrigin}) => QwenConfig(
  // A Live-dialect configuration for the Live wire tests.
  workspaceId: 'ws-123',
  model: qwenLiveModel,
  proxyOrigin: proxyOrigin ?? Uri.parse('https://app.example.test'),
);

/// A Realtime configuration for the `ws-123` workspace.
QwenConfig _realtimeConfig({Uri? proxyOrigin}) => QwenConfig(
  workspaceId: 'ws-123',
  proxyOrigin: proxyOrigin ?? Uri.parse('https://app.example.test'),
);

MapSecretsProvider _secrets() => MapSecretsProvider(<String, String>{
  SecretNames.dashscopeApiKey: _key,
  SecretNames.serverApiToken: _serverToken,
});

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

QwenSessionConfig _realtimeSessionConfig() => const QwenSessionConfig(
  model: qwenDefaultModel,
  instructions: 'You are aiui.',
  tools: <QwenToolDefinition>[
    QwenToolDefinition(name: 'web_search', description: 'Search the web'),
  ],
);

void main() {
  test('region defaults to Singapore and Beijing is selectable', () {
    final realtime = QwenConfig(workspaceId: 'ws-1');
    expect(realtime.region, 'ap-southeast-1');
    expect(realtime.dialect, QwenDialect.realtime);
    expect(realtime.upstreamUri.host, 'ws-1.ap-southeast-1.maas.aliyuncs.com');
    final live = QwenConfig(workspaceId: 'ws-1', model: qwenLiveModel);
    expect(live.dialect, QwenDialect.live);
    expect(live.upstreamUri.host, 'ws-1.ap-southeast-1.maas.aliyuncs.com');
    final beijing = QwenConfig(
      workspaceId: 'ws-1',
      region: 'cn-beijing',
      model: qwenLiveModel,
    );
    expect(beijing.upstreamUri.host, 'ws-1.cn-beijing.maas.aliyuncs.com');
    final beijingRealtime = QwenConfig(
      workspaceId: 'ws-1',
      region: 'cn-beijing',
    );
    expect(beijingRealtime.upstreamUri.host, 'ws-1.cn-beijing.maas.aliyuncs.com');
    // Both dialects embed the workspace in the host, so an empty workspace is
    // rejected for either model.
    expect(() => QwenConfig(workspaceId: ''), throwsArgumentError);
    expect(
      () => QwenConfig(workspaceId: '', model: qwenLiveModel),
      throwsArgumentError,
    );
    expect(() => QwenConfig(workspaceId: 'bad workspace'), throwsArgumentError);
    expect(
      () => QwenConfig(workspaceId: 'ws-1', region: 'bad region'),
      throwsArgumentError,
    );
  });

  test('the frontend model selects the dialect and its endpoints', () {
    final realtime = QwenConfig(
      workspaceId: 'ws-123',
      proxyOrigin: Uri.parse('https://app.example.test'),
    );
    expect(realtime.dialect, QwenDialect.realtime);
    expect(realtime.serviceModel, qwenDefaultModel);
    expect(
      realtime.upstreamUri.toString(),
      'wss://ws-123.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/realtime'
      '?model=qwen3.8-omni-flash-realtime',
    );
    expect(realtime.proxyUri.toString(), _realtimeProxyUrl('app.example.test'));

    final live = QwenConfig(
      workspaceId: 'ws-123',
      model: qwenLiveModel,
      proxyOrigin: Uri.parse('https://app.example.test'),
    );
    expect(live.dialect, QwenDialect.live);
    expect(live.serviceModel, qwenLiveServiceModel);
    expect(
      live.upstreamUri.toString(),
      'wss://ws-123.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/live'
      '?model=qwen-audio-3.1-live',
    );
    expect(live.proxyUri.toString(), _liveProxyUrl('app.example.test'));
  });

  test('an explicit base URL replaces the dialect host', () {
    final bare = QwenConfig(
      workspaceId: 'ws-1',
      model: qwenLiveModel,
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
      model: qwenLiveModel,
      baseUrl: 'wss://proxy.example.test',
    );
    expect(prefixed.baseUrl, 'proxy.example.test');
    expect(prefixed.upstreamUri.scheme, 'wss');
    expect(prefixed.upstreamUri.host, 'proxy.example.test');
    expect(prefixed.upstreamUri.path, qwenLivePath);
    expect(prefixed.upstreamUri.queryParameters['model'], qwenLiveServiceModel);

    // https is normalized to its authority; the extra path is ignored.
    final https = QwenConfig(
      workspaceId: 'ws-1',
      model: qwenLiveModel,
      baseUrl: 'https://proxy.example.test:8443/ignored',
    );
    expect(https.baseUrl, 'proxy.example.test:8443');
    expect(https.upstreamUri.host, 'proxy.example.test');
    expect(https.upstreamUri.port, 8443);
    expect(https.upstreamUri.path, qwenLivePath);

    // The Web proxy forwards the explicit upstream origin (with its port) in
    // aiui_base, and never a path or query.
    final proxied = https.copyWith(
      proxyOrigin: Uri.parse('https://app.example.test'),
    );
    expect(
      proxied.proxyUri.queryParameters['aiui_base'],
      'wss://proxy.example.test:8443',
    );

    // The same override applies to the Realtime dialect.
    final realtime = QwenConfig(
      workspaceId: 'ws-1',
      baseUrl: 'wss://proxy.example.test',
      proxyOrigin: Uri.parse('https://app.example.test'),
    );
    expect(
      realtime.upstreamUri.toString(),
      'wss://proxy.example.test/api-ws/v1/realtime'
      '?model=qwen3.8-omni-flash-realtime',
    );
    expect(
      realtime.proxyUri.queryParameters['aiui_base'],
      'wss://proxy.example.test',
    );
    expect(realtime.proxyUri.queryParameters['model'], qwenDefaultModel);

    // Empty means "use the workspace/region construction".
    final empty = QwenConfig(workspaceId: 'ws-1', baseUrl: '');
    expect(empty.baseUrl, isNull);
    expect(empty.upstreamUri.host, 'ws-1.ap-southeast-1.maas.aliyuncs.com');

    expect(
      () => QwenConfig(workspaceId: 'ws-1', baseUrl: 'ws://proxy.test'),
      throwsArgumentError,
    );
  });

  test('known models are verified; other ids are accepted unverified', () {
    final defaultConfig = QwenConfig(workspaceId: 'ws-1');
    expect(defaultConfig.model, qwenDefaultModel);
    expect(defaultConfig.modelIsVerified, isTrue);
    expect(defaultConfig.dialect, QwenDialect.realtime);

    final live = QwenConfig(workspaceId: 'ws-1', model: qwenLiveModel);
    expect(live.model, qwenLiveModel);
    expect(live.modelIsVerified, isTrue);
    expect(live.dialect, QwenDialect.live);

    // The retired Live-family flash id is accepted but unverified, and falls
    // back to the primary Realtime dialect.
    final retired = QwenConfig(
      workspaceId: 'ws-1',
      model: 'qwen-audio-3.1-realtime-flash',
    );
    expect(retired.modelIsVerified, isFalse);
    expect(retired.dialect, QwenDialect.realtime);

    // An id outside the documented set is accepted but flagged unverified.
    final unknown = QwenConfig(
      workspaceId: 'ws-1',
      model: 'qwen-audio-9.9-unknown',
    );
    expect(unknown.model, 'qwen-audio-9.9-unknown');
    expect(unknown.modelIsVerified, isFalse);

    // The id FORMAT is still validated.
    expect(
      () => QwenConfig(workspaceId: 'ws-1', model: 'bad model'),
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
      expect(transport.request!.subprotocols, isEmpty);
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

  test('every inbound server event is surfaced for the debug log', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    final events = <QwenServerEvent>[];
    final session = await adapter.connect(
      _sessionConfig(),
      QwenRealtimeCallbacks(onServerEvent: events.add),
    );
    final transport = server.last;
    final audio = base64Encode(List<int>.filled(960, 1));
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
    transport.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_audio',
      'delta': audio,
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_in',
      'delta': 'hello',
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_out',
      'delta': 'hi',
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.usage.updated',
      'event_id': 'evt_usage',
      'usage': <String, Object?>{'seconds': 5},
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.event',
      'event_id': 'evt_inner',
      'event': <String, Object?>{
        'type': 'response.output_item.added',
        'item': <String, Object?>{'type': 'message'},
      },
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.delegation.created',
      'event_id': 'evt_delegation',
      'delegation_id': 'd1',
    });
    transport.serverSend(<String, Object?>{
      'type': 'future.unknown.event',
      'event_id': 'evt_unknown',
    });
    await pumpUntil(() => events.length >= 9);

    expect(
      events.map((event) => event.type),
      containsAll(<String>[
        'session.created',
        'session.updated',
        'session.output_audio.delta',
        'session.input_transcript.delta',
        'session.output_transcript.delta',
        'session.usage.updated',
        'session.event',
        'session.delegation.created',
        'future.unknown.event',
      ]),
    );
    final audioEvent = events.firstWhere(
      (event) => event.type == 'session.output_audio.delta',
    );
    expect(audioEvent.summary, isNot(contains(audio)));
    expect(audioEvent.summary, contains('base64 chars'));
    expect(audioEvent.eventId, 'evt_audio');
    // The decoded size is exposed for coalescing; the body itself is not.
    expect(audioEvent.payloadBytes, 960);
    // Audio is elided in the "full" variant too: it never carries a body.
    expect(audioEvent.fullSummary, isEmpty);
    final transcriptEvent = events.firstWhere(
      (event) => event.type == 'session.output_transcript.delta',
    );
    expect(transcriptEvent.summary, contains('"hi"'));
    // An untruncated summary needs no second copy.
    expect(transcriptEvent.fullSummary, isEmpty);

    await session.close();
  });

  test('full summaries keep long text while audio stays elided', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    final events = <QwenServerEvent>[];
    final session = await adapter.connect(
      _sessionConfig(),
      QwenRealtimeCallbacks(onServerEvent: events.add),
    );
    final transport = server.last;
    transport.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await session.ready;
    final longText = 'x' * (maxServerEventStringLength + 50);
    transport.serverSend(<String, Object?>{
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_long',
      'delta': longText,
    });
    final audio = base64Encode(List<int>.filled(960, 2));
    transport.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_audio',
      'delta': audio,
    });
    await pumpUntil(
      () => events.any(
        (event) => event.type == 'session.output_transcript.delta',
      ),
    );

    final transcript = events.firstWhere(
      (event) => event.type == 'session.output_transcript.delta',
    );
    expect(transcript.summary, contains('…('));
    expect(transcript.summary.length, lessThan(transcript.fullSummary.length));
    expect(transcript.fullSummary, contains(longText.substring(0, 300)));

    final audioEvent = events.firstWhere(
      (event) => event.type == 'session.output_audio.delta',
    );
    expect(audioEvent.fullSummary, isEmpty);
    expect(audioEvent.summary, isNot(contains(audio)));

    await session.close();
  });

  test('usage fields are parsed from session.usage.updated', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );
    final usage = <QwenUsageUpdate>[];
    final session = await adapter.connect(
      _sessionConfig(),
      QwenRealtimeCallbacks(onUsage: usage.add),
    );
    final transport = server.last;
    transport.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await session.ready;
    transport.serverSend(<String, Object?>{
      'type': 'session.usage.updated',
      'event_id': 'evt_u1',
      'usage': <String, Object?>{'seconds': 5, 'input_tokens': 3},
    });
    transport.serverSend(<String, Object?>{
      'type': 'session.usage.updated',
      'event_id': 'evt_u2',
      'usage': <String, Object?>{'seconds': 2.5},
    });
    await pumpUntil(() => usage.length >= 2);

    expect(usage.first.values, <String, num>{'seconds': 5, 'input_tokens': 3});
    expect(usage.last.values['seconds'], 2.5);
    expect(usage.last.values.containsKey('input_tokens'), isFalse);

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

  test(
    'Web transport uses the proxy pipe and subprotocols, never a URL key',
    () async {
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
        _liveProxyUrl('app.example.test'),
      );
      expect(transport.request!.headers, isEmpty);
      expect(transport.request!.subprotocols, <String>[
        'aiui.v1',
        'aiui.auth.${_encoded(_serverToken)}',
        'aiui.key.${_encoded(_key)}',
      ]);
      final url = transport.request!.url.toString();
      expect(url, isNot(contains(_key)));
      expect(url, isNot(contains(_serverToken)));
      expect(url, isNot(contains('aiui.auth.')));
      expect(url, isNot(contains('aiui.key.')));
      // `=` is not a valid WebSocket subprotocol token, so base64url values
      // must be unpadded. `_serverToken` needs padding in canonical base64url.
      expect(
        transport.request!.subprotocols.every((value) => !value.contains('=')),
        isTrue,
      );
      // The proxy is a transparent pipe: the first frame is session.update, not
      // an auth frame.
      expect(transport.sent, hasLength(1));
      final update = Map<String, Object?>.from(
        jsonDecode(transport.sent.single) as Map,
      );
      expect(update['type'], 'session.update');
      expect(
        transport.sent.every(
          (frame) => !frame.contains(_key) && !frame.contains(_serverToken),
        ),
        isTrue,
      );

      await session.close();
    },
  );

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

  test('the native transport offers subprotocols when provided', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final offered = Completer<String?>();
    server.listen((request) async {
      if (!offered.isCompleted) {
        offered.complete(request.headers.value('sec-websocket-protocol'));
      }
      final socket = await WebSocketTransformer.upgrade(
        request,
        protocolSelector: (protocols) =>
            protocols.contains('aiui.v1') ? 'aiui.v1' : null,
      );
      await socket.close();
    });
    final transport = IoQwenWsTransport();
    try {
      await transport.connect(
        QwenWsConnectRequest(
          url: Uri.parse('ws://127.0.0.1:${server.port}/live'),
          subprotocols: const <String>['aiui.v1', 'aiui.key.ZHVtbXk'],
        ),
        timeout: const Duration(seconds: 2),
      );
      final header = await offered.future;
      expect(header, isNotNull);
      expect(header, contains('aiui.v1'));
      expect(header, contains('aiui.key.ZHVtbXk'));
    } finally {
      await transport.close();
      await server.close(force: true);
    }
  });

  test('the native transport records the peer close code and reason', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      final socket = await WebSocketTransformer.upgrade(request);
      await socket.close(1008, 'PROXY_KEY_MISSING');
    });
    final transport = IoQwenWsTransport();
    try {
      await transport.connect(
        QwenWsConnectRequest(
          url: Uri.parse('ws://127.0.0.1:${server.port}/live'),
        ),
        timeout: const Duration(seconds: 2),
      );
      await transport.messages.drain<void>();
      expect(transport.closeCode, 1008);
      expect(transport.closeReason, 'PROXY_KEY_MISSING');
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
        isA<QwenAdapterException>()
            .having((error) => error.code, 'code', 'missing_api_key')
            .having(
              (error) => error.message,
              'message',
              allOf(
                contains('debug_secrets.DASHSCOPE_API_KEY'),
                contains('providers.qwen.credential_ref'),
              ),
            ),
      ),
    );
    expect(server.transports, isEmpty);
  });

  test('a Web connection without a server token fails explicitly', () async {
    final server = FakeQwenServer();
    final adapter = QwenLiveAdapter(
      config: _config(),
      secrets: MapSecretsProvider(<String, String>{
        SecretNames.dashscopeApiKey: _key,
      }),
      transportFactory: server.create,
      useWebProxy: true,
    );
    await expectLater(
      adapter.connect(_sessionConfig(), const QwenRealtimeCallbacks()),
      throwsA(
        isA<QwenAdapterException>()
            .having((error) => error.code, 'code', 'missing_server_token')
            .having(
              (error) => error.message,
              'message',
              allOf(
                contains('debug_secrets.AIUI_SERVER_API_TOKEN'),
                contains('debug.server_api_token_ref'),
                isNot(contains(_serverToken)),
              ),
            ),
      ),
    );
    expect(server.transports, isEmpty);
  });

  group('connection diagnostics name the cause', () {
    QwenLiveAdapter adapter(FakeQwenServer server) => QwenLiveAdapter(
      config: _config(),
      secrets: _secrets(),
      transportFactory: server.create,
      useWebProxy: false,
    );

    test('a proxy refusal names its code and message', () async {
      final server = FakeQwenServer();
      final errors = <QwenAdapterError>[];
      final session = await adapter(
        server,
      ).connect(_sessionConfig(), QwenRealtimeCallbacks(onError: errors.add));
      final transport = server.last;
      transport.serverSendRaw(
        jsonEncode(<String, Object?>{
          'ok': false,
          'error': <String, Object?>{
            'code': 'PROXY_KEY_MISSING',
            'message': 'the upstream key is missing',
            'details': 'X-Aiui-Upstream-Key',
          },
        }),
      );
      transport.closeCode = 1008;
      transport.closeReason = 'PROXY_KEY_MISSING';
      transport.serverDone();

      await expectLater(
        session.ready,
        throwsA(
          isA<QwenAdapterException>()
              .having((error) => error.code, 'code', 'connection_lost')
              .having(
                (error) => error.message,
                'message',
                contains(
                  'the WebSocket connection closed before the session was '
                  'ready (proxy error PROXY_KEY_MISSING: the upstream key is '
                  'missing; details: X-Aiui-Upstream-Key)',
                ),
              ),
        ),
      );
      await pumpUntil(() => transport.closed);
      expect(
        errors,
        isEmpty,
        reason: 'the ready error already carries the refusal',
      );
      await session.close();
    });

    test('a close without a refusal names the close code and reason', () async {
      final server = FakeQwenServer();
      final session = await adapter(server)
          .connect(_sessionConfig(), const QwenRealtimeCallbacks());
      final transport = server.last;
      transport.closeCode = 1008;
      transport.closeReason = 'UNAUTHORIZED';
      transport.serverDone();

      await expectLater(
        session.ready,
        throwsA(
          isA<QwenAdapterException>()
              .having((error) => error.code, 'code', 'connection_lost')
              .having(
                (error) => error.message,
                'message',
                contains(
                  'the WebSocket connection closed before the session was '
                  'ready (close 1008 UNAUTHORIZED)',
                ),
              ),
        ),
      );
      await pumpUntil(() => transport.closed);
      await session.close();
    });

    test('a close without details keeps the generic message', () async {
      final server = FakeQwenServer();
      final session = await adapter(server)
          .connect(_sessionConfig(), const QwenRealtimeCallbacks());
      final transport = server.last;
      transport.serverDone();

      await expectLater(
        session.ready,
        throwsA(
          isA<QwenAdapterException>()
              .having((error) => error.code, 'code', 'connection_lost')
              .having(
                (error) => error.message,
                'message',
                'the WebSocket connection closed before the session was ready',
              ),
        ),
      );
      await pumpUntil(() => transport.closed);
      await session.close();
    });

    test('a refusal after readiness is a non-fatal error', () async {
      final server = FakeQwenServer();
      final errors = <QwenAdapterError>[];
      final session = await adapter(
        server,
      ).connect(_sessionConfig(), QwenRealtimeCallbacks(onError: errors.add));
      final transport = server.last;
      transport.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
        'session': <String, Object?>{'id': 'sess_1'},
      });
      await session.ready;
      transport.serverSendRaw(
        jsonEncode(<String, Object?>{
          'ok': false,
          'error': <String, Object?>{
            'code': 'RATE_LIMITED',
            'message': 'too many connections',
          },
        }),
      );
      await pumpUntil(() => errors.isNotEmpty);

      expect(errors.single.code, 'RATE_LIMITED');
      expect(errors.single.message, contains('too many connections'));
      await session.close();
    });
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
      expect(config.proxyUri.toString(), _realtimeProxyUrl('app.example.test'));
      expect(config.proxyUsesInsecureTransport, isFalse);
    });

    test('the loopback development exception is localhost/127.0.0.1 only', () {
      final localhost = QwenConfig(
        workspaceId: 'ws-123',
        proxyOrigin: Uri.parse('http://localhost:8080'),
      );
      expect(
        localhost.proxyUri.toString(),
        _realtimeProxyUrl('localhost:8080', scheme: 'ws'),
      );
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

    test('a debug local server may use an RFC1918 plaintext origin', () {
      final lan = QwenConfig(
        workspaceId: 'ws-123',
        proxyOrigin: Uri.parse('http://192.168.1.5:8081'),
        debugLocalServer: true,
      );
      expect(
        lan.proxyUri.toString(),
        _realtimeProxyUrl('192.168.1.5:8081', scheme: 'ws'),
      );
      expect(lan.proxyUsesInsecureTransport, isTrue);
      // The wider loopback range is debug-only as well.
      final loopbackRange = QwenConfig(
        workspaceId: 'ws-123',
        proxyOrigin: Uri.parse('http://127.0.0.2:8081'),
        debugLocalServer: true,
      );
      expect(loopbackRange.proxyUsesInsecureTransport, isTrue);
      // Without the debug switch the established release rule still applies.
      expect(
        () => QwenConfig(
          workspaceId: 'ws-123',
          proxyOrigin: Uri.parse('http://192.168.1.5:8081'),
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

  group('Realtime dialect', () {
    test('session.update is OpenAI-Realtime shaped', () async {
      final server = FakeQwenServer();
      final adapter = QwenLiveAdapter(
        config: _realtimeConfig(),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: false,
      );
      final session = await adapter.connect(
        _realtimeSessionConfig(),
        const QwenRealtimeCallbacks(),
      );
      final transport = server.last;

      expect(
        transport.request!.url.toString(),
        'wss://ws-123.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/realtime'
        '?model=qwen3.8-omni-flash-realtime',
      );
      expect(transport.request!.headers['Authorization'], 'Bearer $_key');

      final update = transport.sentJson.single;
      expect(update['type'], 'session.update');
      final sessionJson = update['session']! as Map<String, Object?>;
      expect(sessionJson.containsKey('model'), isFalse);
      expect(sessionJson['instructions'], 'You are aiui.');
      expect(sessionJson['modalities'], <String>['text', 'audio']);
      expect(sessionJson['voice'], 'Tina');
      expect(sessionJson['turn_detection'], <String, Object?>{
        'type': 'server_vad',
        'silence_duration_ms': 800,
        'interrupt_response': true,
        'create_response': true,
      });
      expect(sessionJson['input_audio_format'], 'pcm');
      expect(sessionJson['output_audio_format'], 'pcm');
      expect(sessionJson['input_audio_transcription'], <String, Object?>{
        'model': 'qwen3-asr-flash-realtime',
      });
      final tools = sessionJson['tools']! as List<Object?>;
      expect(tools, hasLength(1));
      expect((tools.single! as Map<String, Object?>)['name'], 'web_search');
      expect(sessionJson.containsKey('delegation'), isFalse);
      expect(transport.sent, isNot(contains(contains(_key))));

      await session.close();
    });

    test('audio uses input_audio_buffer.append after readiness', () async {
      final server = FakeQwenServer();
      final adapter = QwenLiveAdapter(
        config: _realtimeConfig(),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: false,
      );
      final session = await adapter.connect(
        _realtimeSessionConfig(),
        const QwenRealtimeCallbacks(),
      );
      final transport = server.last;

      session.sendAudio(List<int>.filled(640, 7));
      expect(
        transport.sentJson.where(
          (event) => event['type'] == 'input_audio_buffer.append',
        ),
        isEmpty,
        reason: 'audio must wait for session.updated',
      );

      transport.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
      });
      await session.ready;

      final appended = transport.sentJson
          .where((event) => event['type'] == 'input_audio_buffer.append')
          .toList();
      expect(appended, hasLength(1));
      expect(appended.single['audio'], base64Encode(List<int>.filled(640, 7)));
      expect(
        transport.sentJson.where(
          (event) => event['type'] == 'session.input_audio.append',
        ),
        isEmpty,
      );

      await session.close();
    });

    test('reply, boundaries and usage are mapped', () async {
      final server = FakeQwenServer();
      final audio = <QwenAudioChunk>[];
      final text = <QwenTranscriptDelta>[];
      final doneText = <String>[];
      final started = <String?>[];
      final done = <String?>[];
      final usage = <QwenUsageUpdate>[];
      final adapter = QwenLiveAdapter(
        config: _realtimeConfig(),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: false,
      );
      final session = await adapter.connect(
        _realtimeSessionConfig(),
        QwenRealtimeCallbacks(
          onAudio: audio.add,
          onOutputText: text.add,
          onOutputTextDone: doneText.add,
          onResponseStarted: started.add,
          onResponseDone: done.add,
          onUsage: usage.add,
        ),
      );
      final transport = server.last;
      transport.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
      });
      await session.ready;

      transport.serverSend(<String, Object?>{
        'type': 'response.created',
        'event_id': 'evt_created',
        'response': <String, Object?>{'id': 'resp_1'},
      });
      transport.serverSend(<String, Object?>{
        'type': 'response.audio.delta',
        'event_id': 'evt_audio',
        'response_id': 'resp_1',
        'delta': base64Encode(List<int>.filled(960, 3)),
      });
      transport.serverSend(<String, Object?>{
        'type': 'response.audio_transcript.delta',
        'event_id': 'evt_t1',
        'response_id': 'resp_1',
        'delta': 'Hel',
      });
      transport.serverSend(<String, Object?>{
        'type': 'response.audio_transcript.delta',
        'event_id': 'evt_t2',
        'response_id': 'resp_1',
        'delta': 'lo',
      });
      transport.serverSend(<String, Object?>{
        'type': 'response.audio_transcript.done',
        'event_id': 'evt_tdone',
        'response_id': 'resp_1',
        'transcript': 'Hello',
      });
      transport.serverSend(<String, Object?>{
        'type': 'response.done',
        'event_id': 'evt_done',
        'response': <String, Object?>{
          'id': 'resp_1',
          'usage': <String, Object?>{
            'total_tokens': 30,
            'input_tokens': 20,
            'output_tokens': 10,
            'input_tokens_details': <String, Object?>{
              'text_tokens': 5,
              'audio_tokens': 15,
            },
            'output_tokens_details': <String, Object?>{
              'text_tokens': 4,
              'audio_tokens': 6,
            },
          },
        },
      });
      await pumpUntil(
        () => done.isNotEmpty && usage.isNotEmpty && audio.isNotEmpty,
      );

      expect(started, <String?>['resp_1']);
      expect(audio.single.pcm16le, hasLength(960));
      expect(audio.single.responseId, 'resp_1');
      expect(text.map((delta) => delta.delta), <String>['Hel', 'lo']);
      expect(doneText, <String>['Hello']);
      expect(done, <String?>['resp_1']);
      expect(usage.single.totalTokens, 30);
      expect(usage.single.inputTokens, 20);
      expect(usage.single.outputTokens, 10);
      expect(usage.single.values['input_text_tokens'], 5);
      expect(usage.single.values['input_audio_tokens'], 15);
      expect(usage.single.values['output_text_tokens'], 4);
      expect(usage.single.values['output_audio_tokens'], 6);

      await session.close();
    });

    test('token usage accumulates across responses', () async {
      final server = FakeQwenServer();
      final usage = <QwenUsageUpdate>[];
      final adapter = QwenLiveAdapter(
        config: _realtimeConfig(),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: false,
      );
      final session = await adapter.connect(
        _realtimeSessionConfig(),
        QwenRealtimeCallbacks(onUsage: usage.add),
      );
      final transport = server.last;
      transport.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
      });
      await session.ready;
      for (final (index, tokens) in <int>[10, 15].indexed) {
        transport.serverSend(<String, Object?>{
          'type': 'response.done',
          'event_id': 'evt_done_$index',
          'response': <String, Object?>{
            'id': 'resp_$index',
            'usage': <String, Object?>{
              'total_tokens': tokens,
              'input_tokens': tokens - 4,
              'output_tokens': 4,
            },
          },
        });
      }
      await pumpUntil(() => usage.length >= 2);

      expect(usage.last.values['total_tokens'], 25);
      expect(usage.last.values['input_tokens'], 17);
      expect(usage.last.values['output_tokens'], 8);

      await session.close();
    });

    test(
      'user transcription uses snapshots and the completed transcript',
      () async {
        final server = FakeQwenServer();
        final partials = <QwenTranscriptDelta>[];
        final finals = <QwenInputTranscriptFinal>[];
        final adapter = QwenLiveAdapter(
          config: _realtimeConfig(),
          secrets: _secrets(),
          transportFactory: server.create,
          useWebProxy: false,
        );
        final session = await adapter.connect(
          _realtimeSessionConfig(),
          QwenRealtimeCallbacks(
            onInputTranscript: partials.add,
            onInputTranscriptDone: finals.add,
          ),
        );
        final transport = server.last;
        transport.serverSend(<String, Object?>{
          'type': 'session.updated',
          'event_id': 'evt_updated',
        });
        await session.ready;

        transport.serverSend(<String, Object?>{
          'type': 'conversation.item.input_audio_transcription.delta',
          'event_id': 'evt_in_1',
          'item_id': 'item_1',
          'text': '',
          'stash': 'How is the',
        });
        transport.serverSend(<String, Object?>{
          'type': 'conversation.item.input_audio_transcription.delta',
          'event_id': 'evt_in_2',
          'item_id': 'item_1',
          'text': 'How is ',
          'stash': 'the weather?',
        });
        transport.serverSend(<String, Object?>{
          'type': 'conversation.item.input_audio_transcription.completed',
          'event_id': 'evt_in_done',
          'item_id': 'item_1',
          'transcript': 'How is the weather?',
        });
        await pumpUntil(() => finals.isNotEmpty);

        expect(partials, hasLength(2));
        expect(partials.first.delta, 'How is the');
        expect(partials.first.snapshot, isTrue);
        expect(partials.first.itemId, 'item_1');
        expect(partials.last.delta, 'How is the weather?');
        expect(finals.single.transcript, 'How is the weather?');
        expect(finals.single.itemId, 'item_1');

        await session.close();
      },
    );

    test('close does not send the Live session.close event', () async {
      final server = FakeQwenServer();
      final adapter = QwenLiveAdapter(
        config: _realtimeConfig(),
        secrets: _secrets(),
        transportFactory: server.create,
        useWebProxy: false,
      );
      final session = await adapter.connect(
        _realtimeSessionConfig(),
        const QwenRealtimeCallbacks(),
      );
      final transport = server.last;
      transport.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
      });
      await session.ready;
      await session.close();

      expect(
        transport.sentJson.where((event) => event['type'] == 'session.close'),
        isEmpty,
      );
      expect(transport.closed, isTrue);
    });

    test(
      'function results use conversation.item.create + response.create',
      () async {
        final server = FakeQwenServer();
        final adapter = QwenLiveAdapter(
          config: _realtimeConfig(),
          secrets: _secrets(),
          transportFactory: server.create,
          useWebProxy: false,
        );
        final session = await adapter.connect(
          _realtimeSessionConfig(),
          const QwenRealtimeCallbacks(),
        );
        final transport = server.last;
        transport.serverSend(<String, Object?>{
          'type': 'session.updated',
          'event_id': 'evt_updated',
        });
        await session.ready;
        session.sendText('hello');
        session.sendFunctionResult(callId: 'call_1', output: '{"ok":true}');

        final frames = transport.sentJson;
        expect(
          frames.where((event) => event['type'] == 'conversation.item.create'),
          hasLength(2),
        );
        expect(
          frames.where((event) => event['type'] == 'response.create'),
          hasLength(2),
        );
        expect(
          frames.where((event) => event['type'] == 'session.item.create'),
          isEmpty,
        );

        await session.close();
      },
    );
  });
}
