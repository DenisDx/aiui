/// Tests of the standard node output seam (SPEC 6.1, SPEC 17.2).
library;

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// Captures packets a hosted node emits.
final class _CaptureHost implements NodeHost {
  final List<Packet> packets = <Packet>[];
  final List<String?> ports = <String?>[];

  @override
  void emit(Packet packet, {String? fromPort}) {
    packets.add(packet);
    ports.add(fromPort);
  }
}

/// A node without the emission capability.
class _PlainNode implements Node {
  _PlainNode(this.id);

  @override
  final String id;

  @override
  String get kind => 'fake';

  @override
  List<PortSpec> get inputs => const <PortSpec>[];

  @override
  List<PortSpec> get outputs => <PortSpec>[
    PortSpec('event_out', PortType.event),
  ];

  @override
  Set<String> get supportedEvents => const <String>{};

  @override
  SettingsRef get settings => SettingsRef('nodes.$id');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {}
}

/// A node that declares the emission capability.
final class _HostedNode extends _PlainNode implements HostedNode {
  _HostedNode(super.id);

  NodeHost? host;

  @override
  void bindHost(NodeHost host) => this.host = host;
}

EventPacket _event() => EventPacket(
  sid: 's1',
  ttl: 4,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'chat',
  kind: EventKinds.textInput,
);

void main() {
  test('a hosted node emits through the bound host with its output port', () {
    final host = _CaptureHost();
    final node = _HostedNode('chat')..bindHost(host);

    node.host!.emit(_event(), fromPort: 'event_out');

    expect(host.ports, <String?>['event_out']);
    expect(host.packets.single, isA<EventPacket>());
  });

  test('a plain node is not a hosted node and stays valid', () {
    final node = _PlainNode('chat');

    expect(node, isNot(isA<HostedNode>()));
    expect(node.outputs.single.name, 'event_out');
  });
}
