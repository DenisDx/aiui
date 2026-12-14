/// Tests of the aiui graph WebSocket transport (`/ws/v1/graph`).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:aiui/nodes/aiui/aiui_wire.dart';
import 'package:aiui/nodes/aiui/aiui_ws_backend.dart';
import 'package:aiui/nodes/aiui/aiui_ws_transport.dart';
import 'package:aiui/nodes/node_aiui_live_sound_llm.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBackend implements AiuisrvWsBackend {
  final StreamController<Object> _inbound = StreamController<Object>();
  final List<Object> sent = <Object>[];
  Uri? url;
  List<String>? subprotocols;
  bool closed = false;
  @override
  int? closeCode;
  @override
  String? closeReason;

  @override
  Stream<Object> get messages => _inbound.stream;

  @override
  Future<void> connect(
    Uri url,
    List<String> subprotocols, {
    required Duration timeout,
  }) async {
    this.url = url;
    this.subprotocols = subprotocols;
  }

  @override
  void sendText(String text) => sent.add(text);

  @override
  void sendBytes(Uint8List bytes) => sent.add(bytes);

  @override
  Future<void> close() async {
    if (closed) {
      return;
    }
    closed = true;
    await _inbound.close();
  }

  void serverSend(Object message) {
    if (!_inbound.isClosed) {
      _inbound.add(message);
    }
  }

  /// Reports the peer close and its stable code/reason.
  Future<void> serverClose({int code = 1008, String? reason}) async {
    closeCode = code;
    closeReason = reason;
    if (!closed) {
      closed = true;
      await _inbound.close();
    }
  }
}

Future<void> _pump() => Future<void>.delayed(Duration.zero);

AudioDescriptor _mic() => const AudioDescriptor(
  streamId: 'mic',
  role: 'mic',
  codec: 'pcm_s16le',
  sampleRate: 16000,
  channels: 1,
  frameMs: 20,
  framing: 'raw',
);

AudioDescriptor _tts() => const AudioDescriptor(
  streamId: 'server-tts',
  role: 'tts',
  codec: 'pcm_s16le',
  sampleRate: 24000,
  channels: 1,
  frameMs: 20,
  framing: 'raw',
);

EventPacket _serverEvent(String kind, {Map<String, Object?>? payload}) =>
    EventPacket(
      sid: 'server-sid',
      ttl: 8,
      epoch: 0,
      seq: 1,
      ts: 10,
      src: 'server',
      kind: kind,
      payload: payload,
    );

AudioPacket _clientAudio(String kind, {Uint8List? data, bool? finalValue}) =>
    AudioPacket(
      sid: 'client-1',
      ttl: 8,
      epoch: 0,
      seq: 3,
      ts: 20,
      src: 'graph',
      kind: kind,
      streamId: 'mic',
      frameTs: 0,
      finalValue: finalValue,
      data: data,
      descriptor: kind == 'start' ? _mic() : null,
    );

void main() {
  test('connects to /ws/v1/graph with aiui.v1 and the auth token', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
    );

    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );

    expect(backend.url, Uri.parse('wss://aiui.test/ws/v1/graph'));
    // Exact literal tokens, independent of the production helper.
    expect(backend.subprotocols, <String>[
      'aiui.v1',
      'aiui.auth.c2VjcmV0LXRva2Vu',
    ]);
    await session.close();
    expect(backend.closed, isTrue);
  });

  test('sends the selected codex id as a percent-encoded query', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
    );

    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1', codexId: 'x y/中文'),
    );

    expect(backend.url!.path, '/ws/v1/graph');
    expect(backend.url!.queryParameters, <String, String>{
      'codex_id': 'x y/中文',
    });
    expect(backend.url!.query, contains('%2F%E4%B8%AD%E6%96%87'));
    await session.close();
  });

  test('refuses to connect without an API token', () async {
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => null,
      backendFactory: _FakeBackend.new,
    );

    await expectLater(
      transport.connect(const AiuisrvConnectRequest(sid: 'client-1')),
      throwsA(isA<AiuisrvUnavailableException>()),
    );
  });

  test('sends events, mapped audio frames and cancel', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
    );
    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );

    await session.sendAudio(_clientAudio('start'));
    final start = decodeEvent(backend.sent[0] as String);
    expect(start.kind, aiuiAudioStartKind);
    final wireId = start.payload!['stream_id']! as int;

    await session.sendAudio(
      _clientAudio('data', data: Uint8List.fromList(<int>[1, 2, 3, 4])),
    );
    final frame = backend.sent[1] as Uint8List;
    final header = ByteData.sublistView(frame);
    expect(frame[0], 0x41);
    expect(frame[1], 0x55);
    expect(header.getUint32(8, Endian.big), wireId);
    expect(frame.sublist(aiuiAudioHeaderSize), <int>[1, 2, 3, 4]);

    await session.sendAudio(_clientAudio('end'));
    final end = decodeEvent(backend.sent[2] as String);
    expect(end.kind, aiuiAudioEndKind);
    expect(end.payload!['stream_id'], wireId);

    await session.sendEvent(
      EventPacket(
        sid: 'client-1',
        ttl: 8,
        epoch: 0,
        seq: 4,
        ts: 30,
        src: 'screen',
        kind: EventKinds.textInput,
        payload: const <String, Object?>{'text': 'hello'},
      ),
    );
    final text = decodeEvent(backend.sent[3] as String);
    expect(text.kind, EventKinds.textInput);
    expect(text.payload, const <String, Object?>{'text': 'hello'});

    await session.cancel();
    final cancel = decodeEvent(backend.sent[4] as String);
    expect(cancel.kind, EventKinds.cancel);
    expect(cancel.sid, 'client-1');

    await session.close();
  });

  test('rewrites inbound sid and rebuilds the client audio stream', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
    );
    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );
    final received = <Packet>[];
    final subscription = session.events.listen(received.add);
    await _pump();

    backend.serverSend(
      encodeEvent(
        _serverEvent(
          EventKinds.sessionStarted,
          payload: const <String, Object?>{'sid': 'server-sid'},
        ),
      ),
    );
    await _pump();
    final started = received.single as EventPacket;
    expect(started.kind, EventKinds.sessionStarted);
    expect(started.sid, 'client-1');

    final serverMapper = StreamIdMapper();
    final wireId = serverMapper.toWire('server-tts');
    backend.serverSend(
      encodeEvent(
        _serverEvent(
          aiuiAudioStartKind,
          payload: audioDescriptorPayload(_tts(), wireId),
        ),
      ),
    );
    await _pump();
    final start = received.last as AudioPacket;
    expect(start.kind, 'start');
    expect(start.sid, 'client-1');
    expect(start.streamId, 'wire-$wireId');
    expect(start.descriptor!.role, 'tts');
    expect(start.descriptor!.sampleRate, 24000);

    backend.serverSend(
      encodeAudio(
        AudioPacket(
          sid: '',
          ttl: 8,
          epoch: 0,
          seq: 2,
          ts: 11,
          src: '',
          kind: 'data',
          streamId: 'server-tts',
          frameTs: 0,
          data: Uint8List.fromList(<int>[9, 8]),
        ),
        serverMapper,
      ),
    );
    await _pump();
    final data = received.last as AudioPacket;
    expect(data.kind, 'data');
    expect(data.sid, 'client-1');
    expect(data.streamId, 'wire-$wireId');
    expect(data.data, <int>[9, 8]);

    backend.serverSend(
      encodeAudio(
        AudioPacket(
          sid: '',
          ttl: 8,
          epoch: 0,
          seq: 3,
          ts: 12,
          src: '',
          kind: 'data',
          streamId: 'server-tts',
          frameTs: 0,
          finalValue: true,
        ),
        serverMapper,
      ),
    );
    await _pump();
    final end = received.last as AudioPacket;
    expect(end.kind, 'end');
    expect(end.finalValue, isTrue);
    expect(end.streamId, 'wire-$wireId');

    await subscription.cancel();
    await session.close();
  });

  test('surfaces a server refusal as a structured session.error', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
    );
    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );
    final received = <Packet>[];
    final subscription = session.events.listen(received.add);
    await _pump();

    backend.serverSend(
      '{"ok":false,"error":{"code":"INSUFFICIENT_BALANCE",'
      '"message":"The account balance must be positive to use the graph."}}',
    );
    await _pump();
    await backend.serverClose(code: 1008, reason: 'INSUFFICIENT_BALANCE');
    await _pump();

    final error = received.whereType<EventPacket>().single;
    expect(error.kind, EventKinds.sessionError);
    expect(error.sid, 'client-1');
    expect(error.payload?['code'], 'INSUFFICIENT_BALANCE');
    expect(
      error.payload?['message'],
      'The account balance must be positive to use the graph.',
    );
    expect(error.payload?['fatal'], isTrue);
    // The follow-up close must not add a second, generic error.
    expect(received.whereType<EventPacket>(), hasLength(1));

    await subscription.cancel();
    await session.close();
  });

  test(
    'reports the close code when the peer closes without a refusal',
    () async {
      final backend = _FakeBackend();
      final transport = AiuisrvWsTransport(
        origin: Uri.parse('https://aiui.test'),
        tokenProvider: () => 'secret-token',
        backendFactory: () => backend,
      );
      final session = await transport.connect(
        const AiuisrvConnectRequest(sid: 'client-1'),
      );
      final received = <Packet>[];
      final subscription = session.events.listen(received.add);
      await _pump();

      await backend.serverClose(code: 1008, reason: 'UNAUTHORIZED');
      await _pump();

      final error = received.whereType<EventPacket>().single;
      expect(error.kind, EventKinds.sessionError);
      expect(error.payload?['code'], 'aiui_graph_closed');
      expect(error.payload?['message'], contains('1008'));
      expect(error.payload?['message'], contains('UNAUTHORIZED'));
      expect(error.payload?['fatal'], isTrue);

      await subscription.cancel();
      await session.close();
    },
  );

  test('replays binary frames that arrive before their descriptor', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
    );
    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );
    final received = <Packet>[];
    final subscription = session.events.listen(received.add);
    await _pump();

    final serverMapper = StreamIdMapper();
    final wireId = serverMapper.toWire('server-tts');
    // The server's audio queue overtakes its event queue: the first frame
    // arrives before `audio.start`.
    backend.serverSend(
      encodeAudio(
        AudioPacket(
          sid: '',
          ttl: 8,
          epoch: 0,
          seq: 1,
          ts: 10,
          src: '',
          kind: 'data',
          streamId: 'server-tts',
          frameTs: 0,
          data: Uint8List.fromList(<int>[1, 2, 3, 4]),
        ),
        serverMapper,
      ),
    );
    await _pump();
    expect(received, isEmpty);

    backend.serverSend(
      encodeEvent(
        _serverEvent(
          aiuiAudioStartKind,
          payload: audioDescriptorPayload(_tts(), wireId),
        ).copyWith(turnId: 'turn-9'),
      ),
    );
    await _pump();

    final packets = received.whereType<AudioPacket>().toList();
    expect(packets.map((packet) => packet.kind), <String>['start', 'data']);
    expect(packets.first.descriptor, isNotNull);
    expect(packets.first.turnId, 'turn-9');
    expect(packets.first.turnIdPresent, isTrue);
    expect(packets.last.descriptor, isNotNull);
    expect(packets.last.descriptor!.sampleRate, 24000);
    expect(packets.last.data, <int>[1, 2, 3, 4]);
    expect(packets.last.frameTs, 0);

    await subscription.cancel();
    await session.close();
  });

  test(
    'reconstructs frameTs from the PCM byte count and ends at the total',
    () async {
      final backend = _FakeBackend();
      final transport = AiuisrvWsTransport(
        origin: Uri.parse('https://aiui.test'),
        tokenProvider: () => 'secret-token',
        backendFactory: () => backend,
      );
      final session = await transport.connect(
        const AiuisrvConnectRequest(sid: 'client-1'),
      );
      final received = <Packet>[];
      final subscription = session.events.listen(received.add);
      await _pump();

      const descriptor = AudioDescriptor(
        streamId: 'tts',
        role: 'tts',
        codec: 'pcm_s16le',
        sampleRate: 16000,
        channels: 1,
        frameMs: 20,
        framing: 'raw',
      );
      final serverMapper = StreamIdMapper();
      final wireId = serverMapper.toWire('tts');
      backend.serverSend(
        encodeEvent(
          _serverEvent(
            aiuiAudioStartKind,
            payload: audioDescriptorPayload(descriptor, wireId),
          ),
        ),
      );
      await _pump();

      // 640 bytes at 16 kHz mono s16le is 20 ms.
      for (var index = 0; index < 3; index++) {
        backend.serverSend(
          encodeAudio(
            AudioPacket(
              sid: '',
              ttl: 8,
              epoch: 0,
              seq: index + 1,
              ts: 10 + index,
              src: '',
              kind: 'data',
              streamId: 'tts',
              frameTs: 0,
              data: Uint8List(640),
            ),
            serverMapper,
          ),
        );
      }
      await _pump();

      final data = received
          .whereType<AudioPacket>()
          .where((packet) => packet.kind == 'data')
          .toList();
      expect(data.map((packet) => packet.frameTs), <int>[0, 20, 40]);

      backend.serverSend(
        encodeAudio(
          AudioPacket(
            sid: '',
            ttl: 8,
            epoch: 0,
            seq: 4,
            ts: 20,
            src: '',
            kind: 'data',
            streamId: 'tts',
            frameTs: 0,
            finalValue: true,
          ),
          serverMapper,
        ),
      );
      await _pump();
      final end = received.whereType<AudioPacket>().last;
      expect(end.kind, 'end');
      expect(end.frameTs, 60);

      await subscription.cancel();
      await session.close();
    },
  );

  test('sends a data-bearing end as an end-flagged binary frame', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
    );
    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );

    await session.sendAudio(_clientAudio('start'));
    await session.sendAudio(
      _clientAudio(
        'end',
        data: Uint8List.fromList(<int>[5, 6]),
        finalValue: true,
      ),
    );
    await _pump();

    expect(backend.sent, hasLength(2));
    final frame = backend.sent[1] as Uint8List;
    expect(frame[3], aiuiAudioFlagFinal | aiuiAudioFlagEnd);
    expect(frame.sublist(aiuiAudioHeaderSize), <int>[5, 6]);
    // No `audio.end` event when the tail is carried by the binary frame.
    expect(
      backend.sent.whereType<String>(),
      isNot(contains(contains(aiuiAudioEndKind))),
    );

    await session.close();
  });

  test('bounds a burst of outbound audio and reports one audio.gap', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
      maxOutboundFrames: 4,
      maxOutboundBytes: 1024,
    );
    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );
    final received = <Packet>[];
    final subscription = session.events.listen(received.add);

    await session.sendAudio(_clientAudio('start'));
    final sends = <Future<void>>[
      for (var index = 0; index < 20; index++)
        session.sendAudio(
          _clientAudio('data', data: Uint8List.fromList(<int>[index])),
        ),
    ];
    await Future.wait(sends);
    await _pump();

    final binary = backend.sent.whereType<Uint8List>().length;
    expect(binary, lessThanOrEqualTo(4));
    final gap = received
        .whereType<EventPacket>()
        .where((event) => event.kind == EventKinds.audioGap)
        .toList();
    expect(gap, hasLength(1));
    expect(gap.single.payload?['source'], 'client_outbound');
    expect(gap.single.payload?['dropped_frames'], 16);

    await subscription.cancel();
    await session.close();
  });

  test(
    'cancel discards queued audio and carries the current server epoch',
    () async {
      final backend = _FakeBackend();
      final transport = AiuisrvWsTransport(
        origin: Uri.parse('https://aiui.test'),
        tokenProvider: () => 'secret-token',
        backendFactory: () => backend,
        maxOutboundFrames: 16,
        maxOutboundBytes: 4096,
      );
      final session = await transport.connect(
        const AiuisrvConnectRequest(sid: 'client-1'),
      );
      await session.sendAudio(_clientAudio('start'));
      await _pump();

      // A server binary frame advances the epoch without any text event.
      final serverMapper = StreamIdMapper();
      backend.serverSend(
        encodeAudio(
          AudioPacket(
            sid: '',
            ttl: 8,
            epoch: 3,
            seq: 1,
            ts: 10,
            src: '',
            kind: 'data',
            streamId: 'server-tts',
            frameTs: 0,
            data: Uint8List.fromList(<int>[1, 2]),
          ),
          serverMapper,
        ),
      );
      await _pump();

      final sends = <Future<void>>[
        for (var index = 0; index < 16; index++)
          session.sendAudio(
            _clientAudio('data', data: Uint8List.fromList(<int>[index])),
          ),
      ];
      await session.cancel();
      await Future.wait(sends);
      await _pump();

      final cancelIndex = backend.sent.indexWhere(
        (frame) => frame is String && frame.contains('"cancel"'),
      );
      expect(cancelIndex, isNonNegative);
      final cancel = decodeEvent(backend.sent[cancelIndex] as String);
      expect(cancel.epoch, 3);
      // Cancel jumped the queued audio: nothing was written between the start
      // descriptor and the cancel.
      expect(cancelIndex, 1);
      expect(backend.sent.whereType<Uint8List>(), isEmpty);

      await session.close();
    },
  );

  test('bounds inbound packets while the consumer is paused', () async {
    final backend = _FakeBackend();
    final transport = AiuisrvWsTransport(
      origin: Uri.parse('https://aiui.test'),
      tokenProvider: () => 'secret-token',
      backendFactory: () => backend,
      maxPausedInboundPackets: 4,
      maxPausedInboundBytes: 2048,
    );
    final session = await transport.connect(
      const AiuisrvConnectRequest(sid: 'client-1'),
    );
    final received = <Packet>[];
    final subscription = session.events.listen(received.add);
    await _pump();

    final serverMapper = StreamIdMapper();
    final wireId = serverMapper.toWire('server-tts');
    backend.serverSend(
      encodeEvent(
        _serverEvent(
          aiuiAudioStartKind,
          payload: audioDescriptorPayload(_tts(), wireId),
        ),
      ),
    );
    await _pump();
    received.clear();

    subscription.pause();
    for (var index = 0; index < 40; index++) {
      backend.serverSend(
        encodeAudio(
          AudioPacket(
            sid: '',
            ttl: 8,
            epoch: 0,
            seq: index + 1,
            ts: 10,
            src: '',
            kind: 'data',
            streamId: 'server-tts',
            frameTs: 0,
            data: Uint8List(100),
          ),
          serverMapper,
        ),
      );
    }
    await _pump();
    subscription.resume();
    await _pump();

    final data = received
        .whereType<AudioPacket>()
        .where((packet) => packet.kind == 'data')
        .toList();
    expect(data.length, lessThanOrEqualTo(4));
    final gap = received
        .whereType<EventPacket>()
        .where((event) => event.kind == EventKinds.audioGap)
        .toList();
    expect(gap, hasLength(1));
    expect(gap.single.payload?['source'], 'server_inbound');
    expect(gap.single.payload?['dropped_frames'], greaterThan(0));

    await subscription.cancel();
    await session.close();
  });
}
