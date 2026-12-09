/// End-to-end tests of the standard node output seam with `screen_chat`.
///
/// The node emits only through the router-bound [NodeHost]; the packets must
/// reach a graph sink with the node's own `src`.
library;

import 'package:aiui/nodes/node_screen_chat.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

/// Sink node recording every event delivered to its `event_in`.
final class _SinkNode implements Node {
  final List<EventPacket> received = <EventPacket>[];

  @override
  String get id => 'sink';

  @override
  String get type => 'sink';

  @override
  List<PortSpec> get inputs => <PortSpec>[PortSpec('event_in', PortType.event)];

  @override
  List<PortSpec> get outputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => const <String>{
    EventKinds.confirmationResponse,
  };

  @override
  SettingsRef get settings => SettingsRef('nodes.sink');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (packet is EventPacket) received.add(packet);
  }
}

/// Graph with `chat.event_out -> sink.event_in`.
Graph _graph() {
  final from = GraphPortRef('chat', 'event_out');
  final to = GraphPortRef('sink', 'event_in');
  return Graph(
    nodes: const <GraphNodeSpec>[
      GraphNodeSpec(id: 'chat', type: 'screen_chat'),
      GraphNodeSpec(id: 'sink', type: 'sink'),
    ],
    connections: <GraphConnection>[
      GraphConnection(from: from, to: to, type: PortType.event),
    ],
    kinds: <String, NodeKindDescriptor>{
      'screen_chat': NodeKindDescriptor(
        type: 'screen_chat',
        inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
        outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
      ),
      'sink': NodeKindDescriptor(
        type: 'sink',
        inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
      ),
    },
    subscriptions: <String, Map<String, List<GraphPortRef>>>{
      'chat': <String, List<GraphPortRef>>{'event_in': const <GraphPortRef>[]},
      'sink': <String, List<GraphPortRef>>{
        'event_in': <GraphPortRef>[from],
      },
    },
  );
}

EventPacket _confirmationRequired() => EventPacket(
  sid: 's1',
  ttl: 8,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'model',
  kind: EventKinds.confirmationRequired,
  payload: const <String, Object?>{'call_id': 'c1', 'tool': 'memory_write'},
);

void main() {
  late NodeScreenChat chat;
  late _SinkNode sink;
  late Router router;
  late SessionHandle session;

  setUp(() {
    chat = NodeScreenChat(id: 'chat');
    sink = _SinkNode();
    router = Router(
      graph: _graph(),
      nodeProvider: (id) => id == 'chat' ? chat : sink,
    );
    session = router.openSession('s1');
    chat.bindSession(session);
  });

  tearDown(() {
    chat.dispose();
    router.closeSession('s1');
  });

  test('text.input reaches the router through the standard seam', () async {
    expect(chat.sendText('hello'), isTrue);
    await router.flush();

    final event = sink.received.single;
    expect(event.kind, EventKinds.textInput);
    expect(event.src, 'chat');
    expect(event.sid, 's1');
    expect(event.payload?['text'], 'hello');
  });

  test('confirmation.response reaches the router through the seam', () async {
    await chat.onPacket(_confirmationRequired(), session);
    expect(chat.respondConfirmation('c1', allow: true), isTrue);
    await router.flush();

    final event = sink.received.single;
    expect(event.kind, EventKinds.confirmationResponse);
    expect(event.src, 'chat');
    expect(event.payload?['call_id'], 'c1');
    expect(event.payload?['decision'], 'allow');
  });
}
