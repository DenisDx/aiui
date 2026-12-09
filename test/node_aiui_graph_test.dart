/// Tests of the `aiui_graph` stub node (spec_graph §NodeAIUIGraph).
library;

import 'dart:async';

import 'package:aiui/nodes/node_aiui_live_sound_llm.dart';
import 'package:aiui/nodes/node_aiui_graph.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Session implements SessionHandle {
  _Session(this.sid);

  @override
  final String sid;

  @override
  int epoch = 0;
}

final class _RecordingHost implements NodeHost {
  final List<Packet> emitted = <Packet>[];
  final List<String?> ports = <String?>[];

  @override
  void emit(Packet packet, {String? fromPort}) {
    emitted.add(packet);
    ports.add(fromPort);
  }

  List<EventPacket> get events => emitted.whereType<EventPacket>().toList();

  List<AudioPacket> get audio => emitted.whereType<AudioPacket>().toList();
}

final class _FakeSession implements AiuisrvSession {
  final StreamController<Packet> _events = StreamController<Packet>();
  final List<AudioPacket> audio = <AudioPacket>[];
  final List<EventPacket> sentEvents = <EventPacket>[];
  int cancels = 0;
  bool closed = false;

  @override
  Stream<Packet> get events => _events.stream;

  @override
  Future<void> sendAudio(AudioPacket packet) async => audio.add(packet);

  @override
  Future<void> sendEvent(EventPacket packet) async => sentEvents.add(packet);

  @override
  Future<void> cancel() async => cancels++;

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _events.close();
  }

  void serverSend(Packet packet) {
    if (!_events.isClosed) _events.add(packet);
  }
}

final class _FakeTransport implements AiuisrvTransport {
  _FakeTransport(this.session);

  final _FakeSession session;
  int connects = 0;

  @override
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request) async {
    connects++;
    return session;
  }
}

final AudioDescriptor _mic = AudioDescriptor(
  streamId: 'mic',
  role: 'mic',
  codec: 'pcm_s16le',
  sampleRate: 16000,
  channels: 1,
  frameMs: 20,
  framing: 'raw',
);

AudioPacket _audioStart() => AudioPacket(
  sid: 's1',
  ttl: 8,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'mic',
  kind: 'start',
  streamId: _mic.streamId,
  frameTs: 0,
  descriptor: _mic,
);

EventPacket _event(String kind, {Map<String, Object?>? payload}) => EventPacket(
  sid: 's1',
  ttl: 8,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'test',
  kind: kind,
  payload: payload,
);

void main() {
  test('exposes the thin-pipe ports without client tools or context', () {
    final node = NodeAIUIGraph(id: 'graph');

    expect(node.type, 'aiui_graph');
    expect(node.inputs.map((port) => port.name), <String>[
      'audio_in',
      'event_in',
    ]);
    expect(node.inputs.map((port) => port.type), <PortType>[
      PortType.audio,
      PortType.event,
    ]);
    expect(node.outputs.map((port) => port.name), <String>[
      'audio_out',
      'event_out',
    ]);
    expect(node.outputs.map((port) => port.type), <PortType>[
      PortType.audio,
      PortType.event,
    ]);
    expect(
      node.supportedEvents,
      containsAll(<String>[
        EventKinds.textInput,
        EventKinds.cancel,
        EventKinds.responseCancelled,
      ]),
    );
    expect(node.supportedEvents, isNot(contains(EventKinds.toolResult)));
    expect(node.supportedEvents, isNot(contains(EventKinds.taskCompleted)));
    expect(node.supportedEvents, isNot(contains(EventKinds.taskFailed)));
    expect(node.capabilities.resultTypes, isNot(contains(EventKinds.toolCall)));
    expect(node.capabilities.promptSupport, isFalse);
    expect(node.capabilities.location, ExecutionLocation.remote);
    expect(node.settings.path, 'nodes.aiui_graph');
  });

  test('the default transport reports an explicit unavailable error', () async {
    final host = _RecordingHost();
    final node = NodeAIUIGraph(id: 'graph', clock: () => 7)..bindHost(host);
    final session = _Session('s1');

    await node.onPacket(
      _event(
        EventKinds.textInput,
        payload: const <String, Object?>{'text': 'hello'},
      ),
      session,
    );

    expect(host.events, hasLength(1));
    final error = host.events.single;
    expect(error.kind, EventKinds.sessionError);
    expect(error.payload!['code'], 'aiui_graph_unavailable');
    expect(error.payload!['fatal'], isFalse);
    expect(error.payload!['source'], 'aiui_graph');
    expect(error.payload!['message'], aiuiGraphUnavailableMessage);
    expect(error.sid, 's1');
    expect(host.audio, isEmpty);
    expect(host.ports, <String?>['event_out']);

    // Later input must not fabricate a response or crash, and the explicit
    // error is not repeated on every packet.
    await node.onPacket(_audioStart(), session);
    expect(host.audio, isEmpty);
    expect(host.events, hasLength(1));

    await node.dispose();
  });

  test('reuses the aiuisrv transport seam as a thin pipe', () async {
    final fake = _FakeSession();
    final transport = _FakeTransport(fake);
    final host = _RecordingHost();
    final node = NodeAIUIGraph(id: 'graph', transport: transport, clock: () => 7)
      ..bindHost(host);
    final session = _Session('s1');

    final audio = _audioStart();
    await node.onPacket(audio, session);
    expect(transport.connects, 1);
    expect(fake.audio.single, same(audio));

    fake.serverSend(
      _event(
        EventKinds.textDelta,
        payload: const <String, Object?>{'text': 'hi'},
      ),
    );
    await Future<void>.delayed(Duration.zero);
    expect(
      host.events.where((event) => event.kind == EventKinds.textDelta),
      hasLength(1),
    );

    await node.dispose();
    expect(fake.closed, isTrue);
  });
}
