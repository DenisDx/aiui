/// Router integration tests for the `aiui_graph` node.
///
/// The node is placed in a real router graph with a fake `/ws/v1/graph`
/// backend. A router `cancel` advances the local epoch and broadcasts
/// `response.cancelled`; the node must forward that cancel to the server with
/// the epoch the transport last saw (including epochs that arrived only on
/// binary audio frames).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:aiui/nodes/aiui/aiui_wire.dart';
import 'package:aiui/nodes/aiui/aiui_ws_backend.dart';
import 'package:aiui/nodes/aiui/aiui_ws_transport.dart';
import 'package:aiui/nodes/node_aiui_graph.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBackend implements AiuisrvWsBackend {
  final StreamController<Object> _inbound = StreamController<Object>();
  final List<Object> sent = <Object>[];
  bool closed = false;

  @override
  Stream<Object> get messages => _inbound.stream;

  @override
  int? closeCode;

  @override
  String? closeReason;

  @override
  Future<void> connect(
    Uri url,
    List<String> subprotocols, {
    required Duration timeout,
  }) async {}

  @override
  void sendText(String text) => sent.add(text);

  @override
  void sendBytes(Uint8List bytes) => sent.add(bytes);

  @override
  Future<void> close() async {
    if (closed) return;
    closed = true;
    await _inbound.close();
  }

  void serverSend(Object message) {
    if (!_inbound.isClosed) _inbound.add(message);
  }
}

final class _SourceNode implements Node {
  @override
  String get id => 'src';

  @override
  String get type => 'test_src';

  @override
  List<PortSpec> get inputs => const <PortSpec>[];

  @override
  List<PortSpec> get outputs => <PortSpec>[
    PortSpec('event_out', PortType.event),
  ];

  @override
  Set<String> get supportedEvents => const <String>{};

  @override
  SettingsRef get settings => SettingsRef('nodes.src');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {}
}

final class _SinkNode implements Node {
  final List<AudioPacket> audio = <AudioPacket>[];
  final List<EventPacket> events = <EventPacket>[];

  @override
  String get id => 'sink';

  @override
  String get type => 'test_sink';

  @override
  List<PortSpec> get inputs => <PortSpec>[
    PortSpec('audio_in', PortType.audio),
    PortSpec('event_in', PortType.event),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => const <String>{EventKinds.toolStatus};

  @override
  SettingsRef get settings => SettingsRef('nodes.sink');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (packet is AudioPacket) audio.add(packet);
    if (packet is EventPacket) events.add(packet);
  }

  List<EventPacket> ofKind(String kind) =>
      events.where((event) => event.kind == kind).toList();
}

Graph _graph(NodeAIUIGraph graphNode) {
  final srcEvent = GraphPortRef('src', 'event_out');
  final graphEvent = GraphPortRef('graph', 'event_out');
  final graphAudio = GraphPortRef('graph', 'audio_out');
  return Graph(
    nodes: const <GraphNodeSpec>[
      GraphNodeSpec(id: 'src', type: 'test_src'),
      GraphNodeSpec(id: 'graph', type: 'aiui_graph'),
      GraphNodeSpec(id: 'sink', type: 'test_sink'),
    ],
    connections: <GraphConnection>[
      GraphConnection(
        from: srcEvent,
        to: GraphPortRef('graph', 'event_in'),
        type: PortType.event,
      ),
      GraphConnection(
        from: graphEvent,
        to: GraphPortRef('sink', 'event_in'),
        type: PortType.event,
      ),
      GraphConnection(
        from: graphAudio,
        to: GraphPortRef('sink', 'audio_in'),
        type: PortType.audio,
      ),
    ],
    kinds: <String, NodeKindDescriptor>{
      'test_src': NodeKindDescriptor(
        type: 'test_src',
        outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
      ),
      'aiui_graph': NodeKindDescriptor(
        type: 'aiui_graph',
        inputs: graphNode.inputs,
        outputs: graphNode.outputs,
      ),
      'test_sink': NodeKindDescriptor(
        type: 'test_sink',
        inputs: <PortSpec>[
          PortSpec('audio_in', PortType.audio),
          PortSpec('event_in', PortType.event),
        ],
      ),
    },
    subscriptions: <String, Map<String, List<GraphPortRef>>>{
      'src': <String, List<GraphPortRef>>{'event_out': const <GraphPortRef>[]},
      'graph': <String, List<GraphPortRef>>{
        'event_in': <GraphPortRef>[srcEvent],
      },
      'sink': <String, List<GraphPortRef>>{
        'audio_in': <GraphPortRef>[graphAudio],
        'event_in': <GraphPortRef>[graphEvent],
      },
    },
  );
}

EventPacket _event(String kind, {int epoch = 0}) => EventPacket(
  sid: 's1',
  ttl: 8,
  epoch: epoch,
  seq: 1,
  ts: 1,
  src: 'src',
  kind: kind,
  payload: kind == EventKinds.textInput
      ? const <String, Object?>{'text': 'hello'}
      : const <String, Object?>{'reason': 'user_stop'},
);

Future<void> _pumpUntil(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 5));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      fail('the condition was not reached before the deadline');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}

void main() {
  test(
    'a router cancel sends the server cancel with the latest epoch',
    () async {
      final backend = _FakeBackend();
      final sink = _SinkNode();
      final node = NodeAIUIGraph(
        id: 'graph',
        transport: AiuisrvWsTransport(
          origin: Uri.parse('https://aiui.test'),
          tokenProvider: () => 'test-token',
          backendFactory: () => backend,
        ),
        clock: () => 7,
      );
      final router = Router(
        graph: _graph(node),
        nodeProvider: (id) => switch (id) {
          'graph' => node,
          'src' => _SourceNode(),
          _ => sink,
        },
      );
      addTearDown(() async {
        await node.dispose();
        router.closeSession('s1');
      });
      final session = router.openSession('s1');

      // A text input opens the server session.
      router.receive(_event(EventKinds.textInput));
      await _pumpUntil(() => backend.sent.isNotEmpty);

      // The server epoch advances only on a binary audio frame: the transport
      // must adopt it, or the synthesized cancel would be stale.
      backend.serverSend(
        encodeAudio(
          AudioPacket(
            sid: '',
            ttl: 8,
            epoch: 1,
            seq: 1,
            ts: 10,
            src: '',
            kind: 'data',
            streamId: 'server-tts',
            frameTs: 0,
            data: Uint8List.fromList(<int>[1, 2]),
          ),
          StreamIdMapper(),
        ),
      );
      // The transport adopts the binary frame's epoch without any text event.
      await Future<void>.delayed(const Duration(milliseconds: 20));

      final epochBefore = session.epoch;
      router.receive(_event(EventKinds.cancel));
      expect(session.epoch, greaterThan(epochBefore));

      await _pumpUntil(
        () => backend.sent.any(
          (frame) => frame is String && frame.contains('"cancel"'),
        ),
      );
      final cancelFrame = backend.sent.firstWhere(
        (frame) => frame is String && frame.contains('"cancel"'),
      );
      final cancel = decodeEvent(cancelFrame as String);
      expect(cancel.kind, EventKinds.cancel);
      expect(cancel.epoch, 1);
      expect(sink.ofKind(EventKinds.responseCancelled), hasLength(1));
    },
  );

  test(
    'inbound server packets are restamped with the client session epoch',
    () async {
      final backend = _FakeBackend();
      final sink = _SinkNode();
      final node = NodeAIUIGraph(
        id: 'graph',
        transport: AiuisrvWsTransport(
          origin: Uri.parse('https://aiui.test'),
          tokenProvider: () => 'test-token',
          backendFactory: () => backend,
        ),
        clock: () => 7,
      );
      final router = Router(
        graph: _graph(node),
        nodeProvider: (id) => switch (id) {
          'graph' => node,
          'src' => _SourceNode(),
          _ => sink,
        },
      );
      addTearDown(() async {
        await node.dispose();
        router.closeSession('s1');
      });
      final session = router.openSession('s1');

      router.receive(_event(EventKinds.textInput));
      await _pumpUntil(() => backend.sent.isNotEmpty);

      // A barge-in advances the client session epoch. A reconnected server
      // session restarts at epoch 0, so its packets would be dropped as stale
      // unless the node restamps them with the client epoch.
      router.receive(_event(EventKinds.cancel));
      await _pumpUntil(() => session.epoch > 0);
      await _pumpUntil(
        () => backend.sent.any(
          (frame) => frame is String && frame.contains('"cancel"'),
        ),
      );
      final clientEpoch = session.epoch;

      EventPacket serverEvent(String kind) => EventPacket(
        sid: 'server',
        ttl: 8,
        epoch: 0,
        seq: 1,
        ts: 1,
        src: 'server',
        kind: kind,
        payload: const <String, Object?>{'name': 'memory_write'},
      );

      backend.serverSend(encodeEvent(serverEvent(EventKinds.toolStatus)));
      await _pumpUntil(() => sink.ofKind(EventKinds.toolStatus).isNotEmpty);
      expect(sink.ofKind(EventKinds.toolStatus).single.epoch, clientEpoch);

      final streams = StreamIdMapper();
      final descriptor = AudioDescriptor(
        streamId: 'server-tts',
        role: 'tts',
        codec: 'pcm_s16le',
        sampleRate: 24000,
        channels: 1,
        frameMs: 20,
        framing: 'raw',
      );
      backend.serverSend(
        encodeEvent(
          audioStartEvent(
            AudioPacket(
              sid: '',
              ttl: 8,
              epoch: 0,
              seq: 1,
              ts: 10,
              src: '',
              kind: 'start',
              streamId: descriptor.streamId,
              frameTs: 0,
              descriptor: descriptor,
            ),
            streams,
          ),
        ),
      );
      backend.serverSend(
        encodeAudio(
          AudioPacket(
            sid: '',
            ttl: 8,
            epoch: 0,
            seq: 2,
            ts: 20,
            src: '',
            kind: 'data',
            streamId: descriptor.streamId,
            frameTs: 0,
            data: Uint8List.fromList(<int>[1, 2]),
          ),
          streams,
        ),
      );
      await _pumpUntil(() => sink.audio.any((frame) => frame.kind == 'data'));
      expect(sink.audio, isNotEmpty);
      expect(
        sink.audio.map((frame) => frame.epoch),
        everyElement(clientEpoch),
      );
    },
  );

  test(
    'tool.status is forwarded and tool.call/tool.result are refused',
    () async {
      final backend = _FakeBackend();
      final sink = _SinkNode();
      final node = NodeAIUIGraph(
        id: 'graph',
        transport: AiuisrvWsTransport(
          origin: Uri.parse('https://aiui.test'),
          tokenProvider: () => 'test-token',
          backendFactory: () => backend,
        ),
        clock: () => 7,
      );
      final router = Router(
        graph: _graph(node),
        nodeProvider: (id) => switch (id) {
          'graph' => node,
          'src' => _SourceNode(),
          _ => sink,
        },
      );
      addTearDown(() async {
        await node.dispose();
        router.closeSession('s1');
      });
      router.openSession('s1');

      router.receive(_event(EventKinds.textInput));
      await _pumpUntil(() => backend.sent.isNotEmpty);

      EventPacket serverEvent(String kind) => EventPacket(
        sid: 'server',
        ttl: 8,
        epoch: 0,
        seq: 1,
        ts: 1,
        src: 'server',
        kind: kind,
        payload: const <String, Object?>{'name': 'memory_write'},
      );

      backend.serverSend(encodeEvent(serverEvent(EventKinds.toolStatus)));
      await _pumpUntil(() => sink.ofKind(EventKinds.toolStatus).isNotEmpty);

      backend.serverSend(encodeEvent(serverEvent(EventKinds.toolCall)));
      backend.serverSend(encodeEvent(serverEvent(EventKinds.toolResult)));
      await _pumpUntil(() => sink.ofKind(EventKinds.sessionError).length >= 2);

      expect(sink.ofKind(EventKinds.toolStatus), hasLength(1));
      expect(sink.ofKind(EventKinds.toolCall), isEmpty);
      expect(sink.ofKind(EventKinds.toolResult), isEmpty);
      final errors = sink
          .ofKind(EventKinds.sessionError)
          .map((event) => event.payload?['code'])
          .toList();
      expect(errors, everyElement('aiui_graph_unsupported_event'));
    },
  );
}
