import 'dart:typed_data';

import 'package:aiui/nodes/node_screen_chat.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

/// Minimal session handle for node tests.
final class _Session implements SessionHandle {
  _Session(this.sid, this.epoch);

  @override
  final String sid;

  @override
  final int epoch;
}

/// Captures packets emitted through the standard node host seam.
final class _CaptureHost implements NodeHost {
  _CaptureHost(this.packets);

  final List<EventPacket> packets;

  @override
  void emit(Packet packet, {String? fromPort}) {
    expect(fromPort, 'event_out');
    packets.add(packet as EventPacket);
  }
}

EventPacket _event({
  required String kind,
  String src = 'model',
  int epoch = 0,
  Map<String, Object?>? payload,
  List<Attachment>? attachments,
}) => EventPacket(
  sid: 's1',
  ttl: 16,
  epoch: epoch,
  seq: 1,
  ts: 1,
  src: src,
  kind: kind,
  payload: payload,
  attachments: attachments,
);

void main() {
  late List<EventPacket> emitted;
  late NodeScreenChat node;
  late _Session session;

  NodeScreenChat buildNode() {
    final node = NodeScreenChat(id: 'chat', clock: () => 1000);
    node.bindHost(_CaptureHost(emitted));
    return node;
  }

  setUp(() {
    emitted = <EventPacket>[];
    node = buildNode();
    session = _Session('s1', 3);
    node.bindSession(session);
  });

  tearDown(() => node.dispose());

  test('declares the SPEC §9.2 ports, type and events', () {
    expect(node.type, 'screen_chat');
    expect(node.inputs.single.name, 'event_in');
    expect(node.inputs.single.type, PortType.event);
    expect(node.outputs.single.name, 'event_out');
    expect(node.outputs.single.type, PortType.event);
    expect(
      node.supportedEvents,
      containsAll(<String>{
        EventKinds.textDelta,
        EventKinds.textFinal,
        EventKinds.transcriptPartial,
        EventKinds.transcriptFinal,
        EventKinds.toolStatus,
        EventKinds.toolResult,
        EventKinds.taskStarted,
        EventKinds.taskCompleted,
        EventKinds.taskFailed,
        EventKinds.confirmationRequired,
        EventKinds.confirmationResponse,
        EventKinds.sessionError,
      }),
    );
  });

  test('sendText stamps its own src and the bound session', () {
    final attachments = <Attachment>[
      Attachment(
        id: 'a1',
        mime: 'text/plain',
        size: 2,
        data: Uint8List.fromList(<int>[1, 2]),
      ),
    ];

    expect(node.sendText('  hello  ', attachments: attachments), isTrue);

    final event = emitted.single;
    expect(event.kind, EventKinds.textInput);
    expect(event.src, 'chat');
    expect(event.sid, 's1');
    expect(event.epoch, 3);
    expect(event.payload?['text'], 'hello');
    expect(event.attachments, attachments);
  });

  test('model-supplied sources are never forwarded or reused', () async {
    await node.onPacket(
      _event(
        kind: EventKinds.textDelta,
        src: 'untrusted-model',
        payload: const <String, Object?>{'text': 'hi'},
      ),
      session,
    );

    expect(emitted, isEmpty);
    node.sendText('answer');
    expect(emitted.single.src, 'chat');
    expect(emitted.any((event) => event.src == 'untrusted-model'), isFalse);
  });

  test('attachment.added and cancel carry the node source', () {
    final attachment = Attachment(
      id: 'a1',
      mime: 'text/plain',
      size: 1,
      data: Uint8List.fromList(<int>[7]),
    );

    expect(node.attach(attachment), isTrue);
    expect(node.cancel(), isTrue);

    expect(emitted.map((e) => e.kind), <String>[
      EventKinds.attachmentAdded,
      EventKinds.cancel,
    ]);
    expect(emitted.every((event) => event.src == 'chat'), isTrue);
    expect(emitted.first.attachments, <Attachment>[attachment]);
  });

  test('answers only a confirmation it owns, correlated by call_id', () async {
    await node.onPacket(
      _event(
        kind: EventKinds.confirmationRequired,
        payload: const <String, Object?>{
          'call_id': 'c1',
          'tool': 'memory_write',
        },
      ),
      session,
    );

    expect(node.ownsConfirmation('c1'), isTrue);
    expect(node.respondConfirmation('other', allow: true), isFalse);
    expect(emitted, isEmpty);

    expect(node.respondConfirmation('c1', allow: true), isTrue);
    final response = emitted.single;
    expect(response.kind, EventKinds.confirmationResponse);
    expect(response.src, 'chat');
    expect(response.payload?['call_id'], 'c1');
    expect(response.payload?['decision'], 'allow');
    expect(response.correlationId, 'c1');

    expect(node.ownsConfirmation('c1'), isFalse);
    expect(node.respondConfirmation('c1', allow: false), isFalse);
    expect(emitted, hasLength(1));
  });

  test('a confirmation without call_id is displayed but not owned', () async {
    await node.onPacket(
      _event(
        kind: EventKinds.confirmationRequired,
        payload: const <String, Object?>{'tool': 'memory_write'},
      ),
      session,
    );

    expect(node.respondConfirmation('', allow: true), isFalse);
    expect(emitted, isEmpty);
  });

  test('reject sends decision=reject', () async {
    await node.onPacket(
      _event(
        kind: EventKinds.confirmationRequired,
        payload: const <String, Object?>{'call_id': 'c2'},
      ),
      session,
    );

    expect(node.respondConfirmation('c2', allow: false), isTrue);
    expect(emitted.single.payload?['decision'], 'reject');
  });

  test('commands before a session is bound fail explicitly', () {
    final unbound = buildNode();
    addTearDown(unbound.dispose);

    expect(() => unbound.sendText('x'), throwsStateError);
    expect(() => unbound.cancel(), throwsStateError);
    expect(
      () => unbound.respondConfirmation('c', allow: true),
      throwsStateError,
    );
  });

  test('commands before a host is bound fail explicitly', () {
    final unbound = NodeScreenChat(id: 'chat', clock: () => 1000);
    addTearDown(unbound.dispose);
    unbound.bindSession(session);

    expect(() => unbound.sendText('x'), throwsStateError);
  });

  test('display events are published for the presentation model', () async {
    final events = <EventPacket>[];
    final subscription = node.displayEvents.listen(events.add);
    addTearDown(subscription.cancel);

    await node.onPacket(
      _event(
        kind: EventKinds.textFinal,
        payload: const <String, Object?>{'text': 'ready'},
      ),
      session,
    );

    await Future<void>.delayed(Duration.zero);
    expect(events.single.kind, EventKinds.textFinal);
  });
}
