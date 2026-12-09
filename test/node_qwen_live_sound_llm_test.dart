/// End-to-end tests of the `qwen_live_sound_llm` node against a fake Live server.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui/nodes/qwen/qwen_adapter.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/qwen/qwen_ws_transport.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'qwen_fakes.dart';

const String _key = 'node-test-key';

QwenConfig _config() => QwenConfig(workspaceId: 'ws-123', model: qwenLiveModel);

/// A Realtime configuration for the `ws-123` workspace.
QwenConfig _realtimeConfig() => QwenConfig(workspaceId: 'ws-123');

MapSecretsProvider _secrets() =>
    MapSecretsProvider(<String, String>{SecretNames.dashscopeApiKey: _key});

AudioDescriptor _micFormat({
  required String streamId,
  String codec = 'pcm_s16le',
  int sampleRate = 48000,
  int channels = 1,
}) => AudioDescriptor(
  streamId: streamId,
  role: 'mic',
  codec: codec,
  sampleRate: sampleRate,
  channels: channels,
  frameMs: 20,
  framing: 'raw',
);

AudioDescriptor _mic() => const AudioDescriptor(
  streamId: 'mic',
  role: 'mic',
  codec: 'pcm_s16le',
  sampleRate: 16000,
  channels: 1,
  frameMs: 20,
  framing: 'raw',
);

AudioPacket _audio({
  required String kind,
  String? streamId,
  Uint8List? data,
  bool? finalValue,
  AudioDescriptor? descriptor,
}) => AudioPacket(
  sid: 's1',
  ttl: 8,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'mic',
  kind: kind,
  streamId: streamId,
  frameTs: 0,
  descriptor: kind == 'start' ? (descriptor ?? _mic()) : null,
  data: data,
  finalValue: finalValue,
);

EventPacket _event(
  String kind, {
  Map<String, Object?>? payload,
  int epoch = 0,
}) => EventPacket(
  sid: 's1',
  ttl: 8,
  epoch: epoch,
  seq: 1,
  ts: 1,
  src: 'test',
  kind: kind,
  payload: payload,
);

final class _Fixture {
  _Fixture({
    required this.node,
    required this.server,
    required this.host,
    required this.session,
    required this.timers,
  });

  final NodeQwenLiveSoundLLM node;
  final FakeQwenServer server;
  final RecordingQwenHost host;
  final FakeQwenSession session;
  final ManualQwenTimerScheduler timers;

  FakeQwenTransport get transport => server.last;

  Future<void> dispose() => node.dispose();
}

Future<_Fixture> _start({
  String nodeId = 'qwen',
  QwenInitialContextSnapshot snapshot = const QwenInitialContextSnapshot(),
  List<Object> connectErrors = const <Object>[],
  QwenConfig? config,
}) async {
  final server = FakeQwenServer()..connectErrors.addAll(connectErrors);
  final host = RecordingQwenHost();
  final session = FakeQwenSession('s1');
  final timers = ManualQwenTimerScheduler();
  final node = NodeQwenLiveSoundLLM(
    id: nodeId,
    config: config ?? _config(),
    secrets: _secrets(),
    contextProvider: (_) async => snapshot,
    transportFactory: server.create,
    useWebProxy: false,
    timers: timers,
    clock: () => 1000,
    inputTranscriptFinalDelay: const Duration(milliseconds: 100),
    responseIdleTimeout: const Duration(milliseconds: 200),
    readyTimeout: const Duration(seconds: 1),
    retryDelay: Duration.zero,
  );
  node.bindHost(host);
  final init = node.onPacket(_audio(kind: 'start', streamId: 'mic'), session);
  await pumpUntil(
    () => server.transports.any(
      (transport) => transport.connected && transport.sent.isNotEmpty,
    ),
  );
  final connected = server.transports.lastWhere(
    (transport) => transport.connected && transport.sent.isNotEmpty,
  );
  connected.serverSend(<String, Object?>{
    'type': 'session.created',
    'event_id': 'evt_created',
    'session': <String, Object?>{'id': 'sess_1'},
  });
  connected.serverSend(<String, Object?>{
    'type': 'session.updated',
    'event_id': 'evt_updated',
    'session': <String, Object?>{'id': 'sess_1'},
  });
  await init;
  return _Fixture(
    node: node,
    server: server,
    host: host,
    session: session,
    timers: timers,
  );
}

List<Map<String, Object?>> _appends(FakeQwenTransport transport) => transport
    .sentJson
    .where((event) => event['type'] == 'session.input_audio.append')
    .toList();

void main() {
  test(
    'initial session.update merges context once and flattens tools',
    () async {
      final fixture = await _start(
        snapshot: const QwenInitialContextSnapshot(
          systemInstructions: 'You are aiui.',
          memoryNotes: <String>['The user likes tea.'],
          tools: <ToolSpec>[
            ToolSpec(
              name: 'web_search',
              description: 'Search the web',
              parameters: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'query': <String, Object?>{'type': 'string'},
                },
              },
            ),
            ToolSpec(
              name: 'disabled_tool',
              description: 'not offered',
              enabled: false,
            ),
          ],
          notifications: <ContextTaskNotification>[
            ContextTaskNotification(
              taskId: 't1',
              tool: 'web_search',
              state: 'complete',
              epoch: 0,
              createdAt: 1,
              updatedAt: 2,
              result: <String, Object?>{'answer': 42},
            ),
          ],
          sessionLog: <QwenSessionLogEntry>[
            QwenSessionLogEntry(
              kind: EventKinds.taskCompleted,
              taskId: 't1',
              tool: 'web_search',
              data: <String, Object?>{'answer': 42},
            ),
            QwenSessionLogEntry(
              kind: EventKinds.toolResult,
              callId: 'call_0',
              tool: 'memory_read',
              data: <String, Object?>{'note': 'tea'},
            ),
          ],
        ),
      );
      final update = fixture.transport.sentJson.single;
      final session = update['session']! as Map<String, Object?>;
      final instructions = session['instructions']! as String;

      expect(instructions, contains('You are aiui.'));
      expect(instructions, contains('Memory notes:'));
      expect(instructions, contains('The user likes tea.'));
      expect('Task "t1"'.allMatches(instructions), hasLength(1));
      expect(instructions, contains('tool "memory_read" result (call call_0)'));
      final tools = session['tools']! as List<Object?>;
      expect(tools, hasLength(1));
      final tool = tools.single! as Map<String, Object?>;
      expect(tool['name'], 'web_search');
      expect(tool.containsKey('function'), isFalse);
      expect(update.toString(), isNot(contains(_key)));

      await fixture.dispose();
    },
  );

  test('input audio is framed to 640-byte 20 ms frames', () async {
    final fixture = await _start();
    await fixture.node.onPacket(
      _audio(
        kind: 'data',
        streamId: 'mic',
        data: Uint8List.fromList(List<int>.generate(300, (index) => index)),
      ),
      fixture.session,
    );
    expect(_appends(fixture.transport), isEmpty);

    await fixture.node.onPacket(
      _audio(
        kind: 'data',
        streamId: 'mic',
        data: Uint8List.fromList(List<int>.generate(340, (index) => index)),
      ),
      fixture.session,
    );
    var appends = _appends(fixture.transport);
    expect(appends, hasLength(1));
    expect(base64Decode(appends.single['audio']! as String), hasLength(640));

    await fixture.node.onPacket(
      _audio(
        kind: 'end',
        streamId: 'mic',
        data: Uint8List.fromList(List<int>.filled(100, 9)),
        finalValue: true,
      ),
      fixture.session,
    );
    appends = _appends(fixture.transport);
    expect(appends, hasLength(2));
    final flushed = base64Decode(appends.last['audio']! as String);
    expect(flushed, hasLength(640));
    expect(flushed.sublist(0, 100), List<int>.filled(100, 9));
    expect(flushed.sublist(100), List<int>.filled(540, 0));

    await fixture.dispose();
  });

  test('output audio becomes audio packets with response boundaries', () async {
    final fixture = await _start();
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_a1',
      'delta': base64Encode(List<int>.filled(960, 3)),
      'start_ms': 0,
      'end_ms': 20,
    });
    await pumpUntil(() => fixture.host.audio.length == 2);

    expect(fixture.host.events.first.kind, EventKinds.responseStarted);
    final start = fixture.host.audio.first;
    expect(start.kind, 'start');
    expect(start.frameTs, 0);
    expect(start.descriptor!.sampleRate, 24000);
    expect(start.descriptor!.codec, 'pcm_s16le');
    expect(start.streamId, start.descriptor!.streamId);
    final data = fixture.host.audio[1];
    expect(data.kind, 'data');
    expect(data.frameTs, 0);
    expect(data.data, hasLength(960));

    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_a2',
      'delta': base64Encode(List<int>.filled(960, 4)),
      'start_ms': 20,
      'end_ms': 40,
    });
    await pumpUntil(() => fixture.host.audio.length == 3);
    expect(fixture.host.audio.last.frameTs, 20);

    fixture.timers.advance(const Duration(milliseconds: 200));
    final end = fixture.host.audio.last;
    expect(end.kind, 'end');
    expect(end.frameTs, 40);
    expect(fixture.host.lastOfKind(EventKinds.responseCompleted), isNotNull);

    await fixture.dispose();
  });

  test('transcript and text deltas synthesize documented finals', () async {
    final fixture = await _start();
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_i1',
      'delta': 'hel',
      'start_ms': 0,
      'end_ms': 10,
    });
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_i2',
      'delta': 'lo',
      'start_ms': 10,
      'end_ms': 20,
    });
    await pumpUntil(
      () => fixture.host.ofKind(EventKinds.transcriptPartial).length == 2,
    );
    final partials = fixture.host.ofKind(EventKinds.transcriptPartial);
    expect(partials.first.payload?['text'], 'hel');
    expect(partials.last.payload?['text'], 'hello');

    fixture.timers.advance(const Duration(milliseconds: 100));
    final finalTranscript = fixture.host.lastOfKind(EventKinds.transcriptFinal);
    expect(finalTranscript.payload?['text'], 'hello');
    expect(finalTranscript.finalValue, isTrue);

    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_o1',
      'delta': 'Hi',
      'start_ms': 30,
      'end_ms': 40,
    });
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_o2',
      'delta': ' there',
      'start_ms': 40,
      'end_ms': 50,
    });
    await pumpUntil(
      () => fixture.host.ofKind(EventKinds.textDelta).length == 2,
    );
    expect(
      fixture.host.ofKind(EventKinds.textDelta).map((e) => e.payload?['text']),
      <String>['Hi', ' there'],
    );

    fixture.timers.advance(const Duration(milliseconds: 200));
    expect(
      fixture.host.lastOfKind(EventKinds.textFinal).payload?['text'],
      'Hi there',
    );
    expect(
      fixture.host.lastOfKind(EventKinds.responseCompleted).payload?['reason'],
      'idle',
    );

    await fixture.dispose();
  });

  test('function call round-trips through tool.call and item.create', () async {
    final fixture = await _start();
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_a1',
      'delta': base64Encode(List<int>.filled(960, 3)),
      'start_ms': 0,
      'end_ms': 20,
    });
    await pumpUntil(() => fixture.host.audio.length == 2);

    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.event',
      'event_id': 'evt_call',
      'event': <String, Object?>{
        'type': 'response.output_item.added',
        'item': <String, Object?>{
          'type': 'function_call',
          'name': 'lookup_stock',
          'call_id': 'call_stock',
          'arguments': '{"item":"umbrella"}',
        },
      },
    });
    await pumpUntil(() => fixture.host.ofKind(EventKinds.toolCall).isNotEmpty);
    final call = fixture.host.lastOfKind(EventKinds.toolCall);
    expect(call.payload?['call_id'], 'call_stock');
    expect(call.payload?['name'], 'lookup_stock');
    expect(call.payload?['arguments'], '{"item":"umbrella"}');

    // Audio keeps streaming while the tool runs (A-13).
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_a2',
      'delta': base64Encode(List<int>.filled(960, 4)),
      'start_ms': 20,
      'end_ms': 40,
    });
    await pumpUntil(() => fixture.host.audio.length == 3);

    await fixture.node.onPacket(
      _event(
        EventKinds.toolResult,
        payload: <String, Object?>{
          'call_id': 'call_stock',
          'tool': 'lookup_stock',
          'result': <String, Object?>{'stock': 7},
        },
      ),
      fixture.session,
    );
    final resultFrame = fixture.transport.sentJson.last;
    expect(resultFrame['type'], 'session.item.create');
    final item = resultFrame['item']! as Map<String, Object?>;
    expect(item['type'], 'function_call_output');
    expect(item['call_id'], 'call_stock');
    expect(item['output'], '{"stock":7}');

    await fixture.node.onPacket(
      _event(
        EventKinds.toolResult,
        payload: <String, Object?>{
          'call_id': 'call_stock',
          'tool': 'lookup_stock',
          'error': <String, Object?>{'code': 'not_found'},
        },
      ),
      fixture.session,
    );
    final errorFrame = fixture.transport.sentJson.last;
    final errorItem = errorFrame['item']! as Map<String, Object?>;
    expect(errorItem['call_id'], 'call_stock');
    expect(errorItem['output'], '{"error":{"code":"not_found"}}');

    await fixture.dispose();
  });

  test(
    'cancel stops local output and the next turn uses a newer epoch',
    () async {
      final fixture = await _start();
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_a1',
        'delta': base64Encode(List<int>.filled(960, 3)),
        'start_ms': 0,
        'end_ms': 20,
      });
      await pumpUntil(() => fixture.host.audio.length == 2);
      final firstStarted = fixture.host.lastOfKind(EventKinds.responseStarted);
      expect(firstStarted.epoch, 1);

      // The router bumps the epoch and broadcasts response.cancelled; the node
      // stops playback locally and never asks the Live service for an ack.
      fixture.session.epoch = 2;
      await fixture.node.onPacket(
        _event(EventKinds.responseCancelled, epoch: 2),
        fixture.session,
      );
      final audioBefore = fixture.host.audio.length;
      final eventsBefore = fixture.host.events.length;

      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_a2',
        'delta': base64Encode(List<int>.filled(960, 4)),
        'start_ms': 20,
        'end_ms': 40,
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(fixture.host.audio.length, audioBefore);
      expect(fixture.host.events.length, eventsBefore);

      fixture.timers.advance(const Duration(milliseconds: 200));
      // Suppression lifts only on a confirmed new user utterance (R6C-02).
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.input_transcript.delta',
        'event_id': 'evt_in_next',
        'delta': 'next',
        'start_ms': 40,
        'end_ms': 50,
      });
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.transcriptPartial).isNotEmpty,
      );
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_a3',
        'delta': base64Encode(List<int>.filled(960, 5)),
        'start_ms': 40,
        'end_ms': 60,
      });
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.responseStarted).length == 2,
      );
      expect(fixture.host.lastOfKind(EventKinds.responseStarted).epoch, 3);

      await fixture.dispose();
    },
  );

  test('task completion and delegation use commentary.append', () async {
    final fixture = await _start();
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.delegation.created',
      'event_id': 'evt_delegation',
      'offset_ms': 10,
      'delegation_id': 'task_stock',
      'task_id': 'task_stock',
      'summary': 'Check the stock.',
    });
    await pumpUntil(() => fixture.host.ofKind(EventKinds.thinking).isNotEmpty);

    await fixture.node.onPacket(
      _event(
        EventKinds.taskCompleted,
        payload: <String, Object?>{
          'task_id': 'task_stock',
          'tool': 'lookup_stock',
          'result': 'seven umbrellas',
        },
      ),
      fixture.session,
    );
    var frame = fixture.transport.sentJson.last;
    expect(frame['type'], 'session.commentary.append');
    expect(frame['delegation_id'], 'task_stock');
    expect(frame['content'], contains('seven umbrellas'));

    await fixture.node.onPacket(
      _event(
        EventKinds.taskFailed,
        payload: <String, Object?>{
          'task_id': 'task_other',
          'tool': 'lookup_stock',
          'error': <String, Object?>{'code': 'timeout'},
        },
      ),
      fixture.session,
    );
    frame = fixture.transport.sentJson.last;
    expect(frame['type'], 'session.commentary.append');
    expect(frame.containsKey('delegation_id'), isFalse);
    expect(frame['content'], contains('failed'));

    await fixture.dispose();
  });

  test('a failed context build blocks the model connection', () async {
    final server = FakeQwenServer();
    final host = RecordingQwenHost();
    final session = FakeQwenSession('s1');
    final node = NodeQwenLiveSoundLLM(
      id: 'qwen',
      config: _config(),
      secrets: _secrets(),
      contextProvider: (_) async =>
          const QwenInitialContextSnapshot(contextError: 'StateError'),
      transportFactory: server.create,
      useWebProxy: false,
      timers: ManualQwenTimerScheduler(),
      readyTimeout: const Duration(seconds: 1),
    );
    node.bindHost(host);

    await node.onPacket(_audio(kind: 'start', streamId: 'mic'), session);

    expect(server.transports, isEmpty);
    final error = host.ofKind(EventKinds.sessionError).single;
    expect(error.payload?['code'], 'context_unavailable');
    expect(error.payload?['fatal'], isFalse);

    await node.dispose();
  });

  test('a transient connect failure is retried once', () async {
    final fixture = await _start(
      connectErrors: <Object>[
        const QwenWsTransportException('the WebSocket connection failed'),
      ],
    );
    expect(fixture.server.transports, hasLength(2));
    expect(fixture.server.transports.first.connected, isFalse);
    expect(fixture.server.last.connected, isTrue);
    await fixture.dispose();
  });

  test('server error text reaches session.error redacted', () async {
    final fixture = await _start();
    fixture.transport.serverSend(<String, Object?>{
      'type': 'error',
      'event_id': 'evt_error',
      'error': <String, Object?>{
        'type': 'invalid_request_error',
        'code': 'invalid_api_key',
        'message': 'key $_key rejected',
      },
    });
    await pumpUntil(
      () => fixture.host.ofKind(EventKinds.sessionError).isNotEmpty,
    );
    final error = fixture.host.lastOfKind(EventKinds.sessionError);
    expect(error.payload?['code'], 'invalid_api_key');
    expect(error.payload?['fatal'], isFalse);
    expect(error.payload?['message'], isNot(contains(_key)));
    expect(error.payload?['message'], contains('[redacted]'));

    await fixture.dispose();
  });

  test('48 kHz mono input is resampled into 16 kHz frames', () async {
    final fixture = await _start();
    // 100 ms at 48 kHz = 4800 samples; 16 kHz output = 1600 samples = 5 frames.
    final input = Uint8List.fromList(
      List<int>.generate(4800 * 2, (index) => index & 0xff),
    );

    await fixture.node.onPacket(
      _audio(
        kind: 'start',
        streamId: 'mic48',
        descriptor: _micFormat(streamId: 'mic48'),
      ),
      fixture.session,
    );
    await fixture.node.onPacket(
      _audio(kind: 'data', streamId: 'mic48', data: input),
      fixture.session,
    );
    await fixture.node.onPacket(
      _audio(kind: 'end', streamId: 'mic48', finalValue: true),
      fixture.session,
    );

    final appends = _appends(fixture.transport);
    expect(appends, hasLength(5));
    for (final append in appends) {
      expect(base64Decode(append['audio']! as String), hasLength(640));
    }
    expect(fixture.host.ofKind(EventKinds.sessionError), isEmpty);

    await fixture.dispose();
  });

  test('non PCM16LE input still fails explicitly', () async {
    final fixture = await _start();
    await fixture.node.onPacket(
      _audio(
        kind: 'start',
        streamId: 'mic32',
        descriptor: _micFormat(streamId: 'mic32', codec: 'pcm_f32le'),
      ),
      fixture.session,
    );
    await fixture.node.onPacket(
      _audio(
        kind: 'data',
        streamId: 'mic32',
        data: Uint8List.fromList(List<int>.filled(640, 1)),
      ),
      fixture.session,
    );

    final error = fixture.host.ofKind(EventKinds.sessionError).single;
    expect(error.payload?['code'], 'unsupported_audio_format');
    expect(_appends(fixture.transport), isEmpty);

    await fixture.dispose();
  });

  test('multi-channel input still fails explicitly', () async {
    final fixture = await _start();
    await fixture.node.onPacket(
      _audio(
        kind: 'start',
        streamId: 'mic_stereo',
        descriptor: _micFormat(streamId: 'mic_stereo', channels: 2),
      ),
      fixture.session,
    );
    await fixture.node.onPacket(
      _audio(
        kind: 'data',
        streamId: 'mic_stereo',
        data: Uint8List.fromList(List<int>.filled(640, 1)),
      ),
      fixture.session,
    );

    final error = fixture.host.ofKind(EventKinds.sessionError).single;
    expect(error.payload?['code'], 'unsupported_audio_format');
    expect(_appends(fixture.transport), isEmpty);

    await fixture.dispose();
  });

  test(
    'two idle-separated responses get fresh ids and monotonic epochs',
    () async {
      final fixture = await _start();
      Map<String, Object?> audioDelta(String eventId, int sample) =>
          <String, Object?>{
            'type': 'session.output_audio.delta',
            'event_id': eventId,
            'delta': base64Encode(List<int>.filled(960, sample)),
            'start_ms': 0,
            'end_ms': 20,
          };

      fixture.transport.serverSend(audioDelta('evt_a1', 1));
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.responseStarted).isNotEmpty,
      );
      fixture.timers.advance(const Duration(milliseconds: 200));
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.responseCompleted).isNotEmpty,
      );

      fixture.transport.serverSend(audioDelta('evt_a2', 2));
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.responseStarted).length == 2,
      );
      fixture.timers.advance(const Duration(milliseconds: 200));
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.responseCompleted).length == 2,
      );

      final started = fixture.host.ofKind(EventKinds.responseStarted);
      final completed = fixture.host.ofKind(EventKinds.responseCompleted);
      expect(started, hasLength(2));
      expect(completed, hasLength(2));
      final firstId = started.first.payload!['response_id'];
      final secondId = started.last.payload!['response_id'];
      expect(firstId, isNot(secondId));
      expect(completed.first.payload!['response_id'], firstId);
      expect(completed.last.payload!['response_id'], secondId);
      expect(started.first.epoch, 1);
      expect(started.last.epoch, 2);
      final streamIds = fixture.host.audio
          .where((packet) => packet.kind == 'start')
          .map((packet) => packet.streamId)
          .toList();
      expect(streamIds, hasLength(2));
      expect(streamIds.first, isNot(streamIds.last));

      await fixture.dispose();
    },
  );

  test(
    'a cancel suppresses all model events and cancelled function calls',
    () async {
      final fixture = await _start();
      // The response identity is deliberately unavailable on the audio delta;
      // the immediate post-cancel call must supply it via session.event.
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_a1',
        'delta': base64Encode(List<int>.filled(960, 3)),
        'start_ms': 0,
        'end_ms': 20,
      });
      await pumpUntil(() => fixture.host.audio.length == 2);

      fixture.session.epoch = 2;
      await fixture.node.onPacket(
        _event(EventKinds.responseCancelled, epoch: 2),
        fixture.session,
      );

      Map<String, Object?> functionCall(String callId, String responseId) =>
          <String, Object?>{
            'type': 'session.event',
            'event_id': 'evt_$callId',
            'event': <String, Object?>{
              'type': 'response.output_item.added',
              'response_id': responseId,
              'item': <String, Object?>{
                'type': 'function_call',
                'name': 'side_effect',
                'call_id': callId,
                'arguments': '{}',
              },
            },
          };
      // Immediate post-cancel call: suppressed, but its provider response id is
      // preserved for later matching.
      fixture.transport.serverSend(functionCall('call_now', 'resp_cancelled'));
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.delegation.created',
        'event_id': 'evt_del_now',
        'response_id': 'resp_cancelled',
        'delegation_id': 'delegation_now',
      });
      await Future<void>.delayed(const Duration(milliseconds: 10));
      expect(fixture.host.ofKind(EventKinds.toolCall), isEmpty);
      expect(fixture.host.ofKind(EventKinds.thinking), isEmpty);

      // The new user utterance clears the general suppression.
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.input_transcript.delta',
        'event_id': 'evt_in_next',
        'delta': 'next',
        'start_ms': 20,
        'end_ms': 30,
      });
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.transcriptPartial).isNotEmpty,
      );

      // A late call of the cancelled response is still rejected by identity.
      fixture.transport.serverSend(functionCall('call_late', 'resp_cancelled'));
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.delegation.created',
        'event_id': 'evt_del_late',
        'response_id': 'resp_cancelled',
        'delegation_id': 'delegation_late',
      });
      // A call of a genuinely new response is accepted.
      fixture.transport.serverSend(functionCall('call_new', 'resp_new'));
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.toolCall).isNotEmpty,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));

      final calls = fixture.host.ofKind(EventKinds.toolCall);
      expect(calls, hasLength(1));
      expect(calls.single.payload!['call_id'], 'call_new');
      expect(fixture.host.ofKind(EventKinds.thinking), isEmpty);

      await fixture.dispose();
    },
  );

  test('interleaved input streams frame and finalize independently', () async {
    final fixture = await _start();
    const first = AudioDescriptor(
      streamId: 'micA',
      role: 'mic',
      codec: 'pcm_s16le',
      sampleRate: 16000,
      channels: 1,
      frameMs: 20,
      framing: 'raw',
    );
    const second = AudioDescriptor(
      streamId: 'micB',
      role: 'mic',
      codec: 'pcm_s16le',
      sampleRate: 16000,
      channels: 1,
      frameMs: 20,
      framing: 'raw',
    );

    await fixture.node.onPacket(
      _audio(kind: 'start', streamId: 'micA', descriptor: first),
      fixture.session,
    );
    await fixture.node.onPacket(
      _audio(
        kind: 'data',
        streamId: 'micA',
        data: Uint8List.fromList(List<int>.filled(300, 1)),
      ),
      fixture.session,
    );
    await fixture.node.onPacket(
      _audio(kind: 'start', streamId: 'micB', descriptor: second),
      fixture.session,
    );
    await fixture.node.onPacket(
      _audio(
        kind: 'data',
        streamId: 'micB',
        data: Uint8List.fromList(List<int>.filled(340, 2)),
      ),
      fixture.session,
    );
    expect(_appends(fixture.transport), isEmpty);

    // Finishing A must flush A's remainder (300 + 340 = 640 bytes of 1s) and
    // leave B's partial buffer untouched.
    await fixture.node.onPacket(
      _audio(
        kind: 'end',
        streamId: 'micA',
        data: Uint8List.fromList(List<int>.filled(340, 1)),
        finalValue: true,
      ),
      fixture.session,
    );
    var appends = _appends(fixture.transport);
    expect(appends, hasLength(1));
    expect(
      base64Decode(appends.single['audio']! as String),
      List<int>.filled(640, 1),
    );

    await fixture.node.onPacket(
      _audio(
        kind: 'end',
        streamId: 'micB',
        data: Uint8List.fromList(List<int>.filled(300, 2)),
        finalValue: true,
      ),
      fixture.session,
    );
    appends = _appends(fixture.transport);
    expect(appends, hasLength(2));
    expect(
      base64Decode(appends.last['audio']! as String),
      List<int>.filled(640, 2),
    );

    await fixture.dispose();
  });

  test(
    'outbound transcript, audio and delegation packets carry event ids',
    () async {
      final fixture = await _start();
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.input_transcript.delta',
        'event_id': 'evt_in',
        'delta': 'hello',
        'start_ms': 0,
        'end_ms': 10,
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_audio',
        'response_id': 'resp_1',
        'delta': base64Encode(List<int>.filled(960, 3)),
        'start_ms': 0,
        'end_ms': 20,
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.delegation.created',
        'event_id': 'evt_del',
        'delegation_id': 'delegation_1',
        'summary': 'Check the stock.',
      });
      await pumpUntil(
        () =>
            fixture.host.ofKind(EventKinds.transcriptPartial).isNotEmpty &&
            fixture.host.audio.isNotEmpty &&
            fixture.host.ofKind(EventKinds.thinking).isNotEmpty,
      );

      final partial = fixture.host.ofKind(EventKinds.transcriptPartial).single;
      expect(partial.eventId, '4:qwen:6:evt_in');
      final thinking = fixture.host.ofKind(EventKinds.thinking).single;
      expect(thinking.eventId, '4:qwen:7:evt_del');
      final audioStart = fixture.host.audio.first;
      expect(audioStart.eventId, isNotNull);
      expect(audioStart.eventId, startsWith('4:qwen:'));
      final audioData = fixture.host.audio[1];
      expect(audioData.eventId, isNotNull);
      expect(audioData.eventId, startsWith('4:qwen:'));

      await fixture.dispose();
    },
  );

  test('duplicate provider events are not delivered twice', () async {
    final fixture = await _start();
    final transcript = <String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_dup_in',
      'delta': 'hello',
      'start_ms': 0,
      'end_ms': 10,
    };
    final delegation = <String, Object?>{
      'type': 'session.delegation.created',
      'event_id': 'evt_dup_del',
      'delegation_id': 'delegation_1',
      'summary': 'Check the stock.',
    };
    fixture.transport.serverSend(transcript);
    fixture.transport.serverSend(transcript);
    fixture.transport.serverSend(delegation);
    fixture.transport.serverSend(delegation);
    await pumpUntil(
      () =>
          fixture.host.ofKind(EventKinds.transcriptPartial).isNotEmpty &&
          fixture.host.ofKind(EventKinds.thinking).isNotEmpty,
    );
    await Future<void>.delayed(const Duration(milliseconds: 10));

    expect(fixture.host.ofKind(EventKinds.transcriptPartial), hasLength(1));
    expect(fixture.host.ofKind(EventKinds.thinking), hasLength(1));

    await fixture.dispose();
  });

  test(
    'cancelled response ids are retained for the session lifetime',
    () async {
      final fixture = await _start();
      Map<String, Object?> audioDelta(String responseId) => <String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_$responseId',
        'response_id': responseId,
        'delta': base64Encode(List<int>.filled(960, 1)),
        'start_ms': 0,
        'end_ms': 20,
      };
      Map<String, Object?> lift(int index) => <String, Object?>{
        'type': 'session.input_transcript.delta',
        'event_id': 'evt_lift_$index',
        'delta': 'again $index',
        'start_ms': 0,
        'end_ms': 10,
      };
      const cancelCount = 70;
      for (var index = 0; index < cancelCount; index++) {
        if (index > 0) {
          fixture.transport.serverSend(lift(index));
          await pumpUntil(
            () =>
                fixture.host.ofKind(EventKinds.transcriptPartial).length ==
                index,
          );
        }
        fixture.transport.serverSend(audioDelta('resp_$index'));
        await pumpUntil(
          () =>
              fixture.host.ofKind(EventKinds.responseStarted).length ==
              index + 1,
        );
        await fixture.node.onPacket(
          _event(EventKinds.responseCancelled, epoch: index + 1),
          fixture.session,
        );
      }
      // Lift the final suppression with a confirmed new user utterance.
      fixture.transport.serverSend(lift(cancelCount));
      await pumpUntil(
        () =>
            fixture.host.ofKind(EventKinds.transcriptPartial).length ==
            cancelCount,
      );

      // The first cancelled id must still be rejected after 70 cancellations.
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.event',
        'event_id': 'evt_early',
        'event': <String, Object?>{
          'type': 'response.output_item.added',
          'response_id': 'resp_0',
          'item': <String, Object?>{
            'type': 'function_call',
            'name': 'side_effect',
            'call_id': 'call_early',
            'arguments': '{}',
          },
        },
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.event',
        'event_id': 'evt_new',
        'response_id': 'resp_new',
        'event': <String, Object?>{
          'type': 'response.output_item.added',
          'item': <String, Object?>{
            'type': 'function_call',
            'name': 'side_effect',
            'call_id': 'call_new',
            'arguments': '{}',
          },
        },
      });
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.toolCall).isNotEmpty,
      );
      await Future<void>.delayed(const Duration(milliseconds: 10));
      final calls = fixture.host.ofKind(EventKinds.toolCall);
      expect(calls, hasLength(1));
      expect(calls.single.payload?['call_id'], 'call_new');

      await fixture.dispose();
    },
  );

  test('node and provider ids are combined injectively', () async {
    final first = await _start(nodeId: 'a');
    final second = await _start(nodeId: 'a:b');

    Map<String, Object?> transcript(String eventId) => <String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': eventId,
      'delta': 'hello',
      'start_ms': 0,
      'end_ms': 10,
    };
    // Under the old `node:provider` concatenation both pairs produced "a:b:c".
    first.transport.serverSend(transcript('b:c'));
    second.transport.serverSend(transcript('c'));
    await pumpUntil(
      () =>
          first.host.ofKind(EventKinds.transcriptPartial).isNotEmpty &&
          second.host.ofKind(EventKinds.transcriptPartial).isNotEmpty,
    );

    final firstId = first.host
        .ofKind(EventKinds.transcriptPartial)
        .single
        .eventId;
    final secondId = second.host
        .ofKind(EventKinds.transcriptPartial)
        .single
        .eventId;
    expect(firstId, isNotNull);
    expect(secondId, isNotNull);
    expect(firstId, '1:a:3:b:c');
    expect(secondId, '3:a:b:1:c');
    expect(firstId, isNot(secondId));

    await first.dispose();
    await second.dispose();
  });

  test(
    'connection state follows connect, hang-up and a fresh reconnect',
    () async {
      final server = FakeQwenServer();
      final host = RecordingQwenHost();
      final session = FakeQwenSession('s1');
      final node = NodeQwenLiveSoundLLM(
        id: 'qwen',
        config: _config(),
        secrets: _secrets(),
        contextProvider: (_) async => const QwenInitialContextSnapshot(),
        transportFactory: server.create,
        useWebProxy: false,
        timers: ManualQwenTimerScheduler(),
        clock: () => 1000,
        readyTimeout: const Duration(seconds: 1),
        retryDelay: Duration.zero,
      );
      node.bindHost(host);
      final states = <QwenConnectionState>[];
      final subscription = node.connectionChanges.listen(states.add);
      addTearDown(subscription.cancel);
      addTearDown(node.dispose);

      expect(node.connectionState, QwenConnectionState.disconnected);

      final init = node.onPacket(
        _audio(kind: 'start', streamId: 'mic'),
        session,
      );
      await pumpUntil(
        () => server.transports.any(
          (transport) => transport.connected && transport.sent.isNotEmpty,
        ),
      );
      expect(node.connectionState, QwenConnectionState.connecting);
      final transport = server.last;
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
      await init;
      expect(node.connectionState, QwenConnectionState.connected);
      await pumpUntil(() => states.length >= 2);
      expect(states, <QwenConnectionState>[
        QwenConnectionState.connecting,
        QwenConnectionState.connected,
      ]);

      // Hang-up really closes the provider WebSocket.
      await node.disconnect();
      expect(node.connectionState, QwenConnectionState.disconnected);
      expect(transport.closed, isTrue);
      expect(
        transport.sent.any((frame) => frame.contains('session.close')),
        isTrue,
      );
      // The close handshake is not reported as a connection error.
      expect(host.ofKind(EventKinds.sessionError), isEmpty);

      // Audio arriving while hung up must not reopen the model implicitly.
      await node.onPacket(
        _audio(kind: 'data', streamId: 'mic', data: Uint8List(640)),
        session,
      );
      await Future<void>.delayed(Duration.zero);
      expect(server.transports, hasLength(1));
      expect(node.connectionState, QwenConnectionState.disconnected);

      // Reconnect opens a fresh provider session on a new transport.
      final reconnect = node.reconnect(session);
      await pumpUntil(
        () =>
            server.transports.length == 2 &&
            server.last.connected &&
            server.last.sent.isNotEmpty,
      );
      server.last.serverSend(<String, Object?>{
        'type': 'session.created',
        'event_id': 'evt_created_2',
        'session': <String, Object?>{'id': 'sess_2'},
      });
      server.last.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated_2',
        'session': <String, Object?>{'id': 'sess_2'},
      });
      await reconnect;
      expect(node.connectionState, QwenConnectionState.connected);
      expect(server.transports, hasLength(2));
    },
  );

  test('a connect failure reports the error connection state', () async {
    final server = FakeQwenServer()
      ..connectErrors.add(
        const QwenWsTransportException('the WebSocket connection failed'),
      )
      ..connectErrors.add(
        const QwenWsTransportException('the WebSocket connection failed'),
      );
    final node = NodeQwenLiveSoundLLM(
      id: 'qwen',
      config: _config(),
      secrets: _secrets(),
      contextProvider: (_) async => const QwenInitialContextSnapshot(),
      transportFactory: server.create,
      useWebProxy: false,
      timers: ManualQwenTimerScheduler(),
      readyTimeout: const Duration(seconds: 1),
      retryDelay: Duration.zero,
    );
    final host = RecordingQwenHost();
    node.bindHost(host);
    addTearDown(node.dispose);

    await node.onPacket(
      _audio(kind: 'start', streamId: 'mic'),
      FakeQwenSession('s1'),
    );
    expect(node.connectionState, QwenConnectionState.error);
    expect(
      host.lastOfKind(EventKinds.sessionError).payload?['code'],
      'transport_error',
    );
  });

  test('server events and usage keep latest cumulative totals, then reset on '
      'reconnect', () async {
    final fixture = await _start();
    addTearDown(fixture.dispose);
    final events = <QwenServerEvent>[];
    final usage = <QwenUsageTotals>[];
    final eventSubscription = fixture.node.serverEvents.listen(events.add);
    final usageSubscription = fixture.node.usageChanges.listen(usage.add);
    addTearDown(eventSubscription.cancel);
    addTearDown(usageSubscription.cancel);

    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.output_transcript.delta',
      'event_id': 'evt_out',
      'delta': 'hi',
    });
    // The provider reports cumulative session totals: each report replaces the
    // previous value per field rather than adding to it.
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.usage.updated',
      'event_id': 'evt_u1',
      'usage': <String, Object?>{'seconds': 5, 'input_tokens': 3},
    });
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.usage.updated',
      'event_id': 'evt_u2',
      'usage': <String, Object?>{'seconds': 7, 'input_tokens': 4},
    });
    fixture.transport.serverSend(<String, Object?>{
      'type': 'session.usage.updated',
      'event_id': 'evt_u3',
      'usage': <String, Object?>{'seconds': 10},
    });
    await pumpUntil(
      () => fixture.node.usage.seconds == 10 && events.isNotEmpty,
    );

    expect(
      events.map((event) => event.type),
      contains('session.output_transcript.delta'),
    );
    expect(fixture.node.usage.seconds, 10);
    // A field absent from the latest report keeps its last reported value.
    expect(fixture.node.usage.values['input_tokens'], 4);
    expect(usage.last.seconds, 10);

    final reconnect = fixture.node.reconnect(fixture.session);
    await pumpUntil(
      () =>
          fixture.server.transports.length == 2 &&
          fixture.server.last.sent.isNotEmpty,
    );
    fixture.server.last.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated_2',
      'session': <String, Object?>{'id': 'sess_2'},
    });
    await reconnect;

    expect(fixture.node.usage.seconds, 0);
    expect(fixture.node.usage.values, isEmpty);
    expect(usage.last.seconds, 0);

    fixture.server.last.serverSend(<String, Object?>{
      'type': 'session.usage.updated',
      'event_id': 'evt_u4',
      'usage': <String, Object?>{'seconds': 3},
    });
    await pumpUntil(() => fixture.node.usage.seconds == 3);
    expect(fixture.node.usage.seconds, 3);
  });

  test('high-rate audio events are coalesced into one log entry', () async {
    final fixture = await _start();
    addTearDown(fixture.dispose);
    final events = <QwenServerEvent>[];
    final subscription = fixture.node.serverEvents.listen(events.add);
    addTearDown(subscription.cancel);

    final audio = base64Encode(List<int>.filled(960, 3));
    for (var index = 0; index < 3; index++) {
      fixture.transport.serverSend(<String, Object?>{
        'type': 'session.output_audio.delta',
        'event_id': 'evt_audio_$index',
        'delta': audio,
      });
    }
    // Three deltas became three playback frames, so all were processed.
    await pumpUntil(() => fixture.host.audio.length >= 3);

    // No per-frame log entry reached the UI before the flush deadline.
    expect(
      events.where((event) => event.type == 'session.output_audio.delta'),
      isEmpty,
    );

    fixture.timers.advance(qwenServerEventFlushInterval);
    await pumpUntil(
      () => events.any((event) => event.type == 'session.output_audio.delta'),
    );

    final coalesced = events
        .where((event) => event.type == 'session.output_audio.delta')
        .toList();
    expect(coalesced, hasLength(1));
    expect(coalesced.single.repeatCount, 3);
    expect(coalesced.single.payloadBytes, 3 * 960);
    expect(coalesced.single.eventId, 'evt_audio_2');
    expect(coalesced.single.summary, isEmpty);
  });

  group('Realtime dialect', () {
    test('response boundaries drive the answer and token usage', () async {
      final fixture = await _start(config: _realtimeConfig());
      addTearDown(fixture.dispose);

      fixture.transport.serverSend(<String, Object?>{
        'type': 'response.created',
        'event_id': 'evt_created',
        'response': <String, Object?>{'id': 'resp_1'},
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'response.audio.delta',
        'event_id': 'evt_audio',
        'response_id': 'resp_1',
        'delta': base64Encode(List<int>.filled(960, 1)),
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'response.audio_transcript.delta',
        'event_id': 'evt_text',
        'response_id': 'resp_1',
        'delta': 'Hi',
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'response.audio_transcript.done',
        'event_id': 'evt_text_done',
        'response_id': 'resp_1',
        'transcript': 'Hi there',
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'response.done',
        'event_id': 'evt_done',
        'response': <String, Object?>{
          'id': 'resp_1',
          'usage': <String, Object?>{
            'total_tokens': 12,
            'input_tokens': 7,
            'output_tokens': 5,
            'input_tokens_details': <String, Object?>{
              'text_tokens': 2,
              'audio_tokens': 5,
            },
            'output_tokens_details': <String, Object?>{
              'text_tokens': 1,
              'audio_tokens': 4,
            },
          },
        },
      });
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.responseCompleted).isNotEmpty,
      );

      expect(fixture.host.ofKind(EventKinds.responseStarted), hasLength(1));
      expect(
        fixture.host.ofKind(EventKinds.textDelta).single.payload!['text'],
        'Hi',
      );
      expect(
        fixture.host.ofKind(EventKinds.textFinal).single.payload!['text'],
        'Hi there',
      );
      final completed = fixture.host.lastOfKind(EventKinds.responseCompleted);
      expect(completed.payload!['reason'], 'response_done');
      expect(fixture.host.audio, isNotEmpty);
      expect(fixture.node.usage.values['total_tokens'], 12);
      expect(fixture.node.usage.values['input_audio_tokens'], 5);
      expect(fixture.node.usage.values['output_audio_tokens'], 4);
    });

    test('user transcription becomes transcript.partial/final', () async {
      final fixture = await _start(config: _realtimeConfig());
      addTearDown(fixture.dispose);

      fixture.transport.serverSend(<String, Object?>{
        'type': 'conversation.item.input_audio_transcription.delta',
        'event_id': 'evt_in_1',
        'item_id': 'item_1',
        'text': '',
        'stash': 'Hello',
      });
      fixture.transport.serverSend(<String, Object?>{
        'type': 'conversation.item.input_audio_transcription.delta',
        'event_id': 'evt_in_2',
        'item_id': 'item_1',
        'text': 'Hello ',
        'stash': 'world',
      });
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.transcriptPartial).isNotEmpty,
      );

      final partials = fixture.host.ofKind(EventKinds.transcriptPartial);
      expect(partials, hasLength(2));
      expect(partials.first.payload!['text'], 'Hello');
      expect(partials.last.payload!['text'], 'Hello world');

      final completed = <String, Object?>{
        'type': 'conversation.item.input_audio_transcription.completed',
        'event_id': 'evt_in_done',
        'item_id': 'item_1',
        'transcript': 'Hello world',
      };
      fixture.transport.serverSend(completed);
      fixture.transport.serverSend(completed);
      await pumpUntil(
        () => fixture.host.ofKind(EventKinds.transcriptFinal).isNotEmpty,
      );
      await Future<void>.delayed(Duration.zero);

      final finals = fixture.host.ofKind(EventKinds.transcriptFinal);
      expect(finals, hasLength(1));
      expect(finals.single.payload!['text'], 'Hello world');
    });

    test('input audio uses input_audio_buffer.append', () async {
      final fixture = await _start(config: _realtimeConfig());
      addTearDown(fixture.dispose);

      await fixture.node.onPacket(
        _audio(
          kind: 'data',
          streamId: 'mic',
          data: Uint8List.fromList(List<int>.filled(640, 4)),
        ),
        fixture.session,
      );
      await pumpUntil(
        () => fixture.transport.sentJson.any(
          (event) => event['type'] == 'input_audio_buffer.append',
        ),
      );

      final sent = fixture.transport.sentJson;
      expect(
        sent.where((event) => event['type'] == 'input_audio_buffer.append'),
        hasLength(1),
      );
      expect(
        sent.where((event) => event['type'] == 'session.input_audio.append'),
        isEmpty,
      );
    });
  });
}
