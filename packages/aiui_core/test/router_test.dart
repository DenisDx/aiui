import 'dart:async';
import 'dart:typed_data';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// One graph link in the tests.
final class _Link {
  const _Link(this.fromNode, this.fromPort, this.toNode, this.toPort);

  final String fromNode;
  final String fromPort;
  final String toNode;
  final String toPort;
}

/// Fake node: records deliveries, optional async handler, configurable branch.
final class _FakeNode implements Node {
  _FakeNode({
    required this.id,
    required List<PortSpec> inputs,
    required List<PortSpec> outputs,
    this.supportedEvents = const <String>{},
    NodeExecution? execution,
    this.handler,
  }) : kind = 'kind_$id',
       inputs = List<PortSpec>.unmodifiable(inputs),
       outputs = List<PortSpec>.unmodifiable(outputs),
       execution = execution ?? NodeExecution();

  @override
  final String id;

  @override
  final String kind;

  @override
  final List<PortSpec> inputs;

  @override
  final List<PortSpec> outputs;

  @override
  final Set<String> supportedEvents;

  @override
  final NodeExecution execution;

  final Future<void> Function(Packet packet, SessionHandle session)? handler;

  final List<Packet> received = <Packet>[];
  final List<SessionHandle> sessions = <SessionHandle>[];

  @override
  SettingsRef get settings => SettingsRef('nodes.$id');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    received.add(packet);
    sessions.add(session);
    await handler?.call(packet, session);
  }
}

/// Fake clock for router-generated event timestamps.
final class _FakeClock {
  int now = 1000;

  int call() => now;
}

/// Diagnostic sink collecting every record for assertions.
final class _CollectingSink implements RouterDiagnosticSink {
  final List<RouterDiagnostic> diagnostics = <RouterDiagnostic>[];

  @override
  void onDiagnostic(RouterDiagnostic diagnostic) {
    diagnostics.add(diagnostic);
  }

  bool hasCode(String code) => diagnostics.any((item) => item.code == code);

  int countCode(String code) =>
      diagnostics.where((item) => item.code == code).length;
}

/// Router plus the fakes of one test graph.
final class _Harness {
  _Harness._(this.nodes, this.router, this.sink, this.clock);

  factory _Harness.create({
    required List<_FakeNode> nodes,
    List<_Link> links = const <_Link>[],
    RouterConfig? config,
  }) {
    final sink = _CollectingSink();
    final clock = _FakeClock();
    final router = Router(
      graph: _buildGraph(nodes, links),
      nodeProvider: (id) => nodes.firstWhere((node) => node.id == id),
      clock: clock.call,
      diagnostics: sink,
      config: config,
    );
    return _Harness._(nodes, router, sink, clock);
  }

  final List<_FakeNode> nodes;
  final Router router;
  final _CollectingSink sink;
  final _FakeClock clock;

  _FakeNode node(String id) => nodes.firstWhere((node) => node.id == id);
}

Graph _buildGraph(List<_FakeNode> nodes, List<_Link> links) {
  final byId = <String, _FakeNode>{for (final node in nodes) node.id: node};
  final kinds = <String, NodeKindDescriptor>{
    for (final node in nodes)
      node.kind: NodeKindDescriptor(
        kind: node.kind,
        inputs: node.inputs,
        outputs: node.outputs,
        supportedEvents: node.supportedEvents,
      ),
  };
  final connections = <GraphConnection>[];
  final subscriptions = <String, Map<String, List<GraphPortRef>>>{
    for (final node in nodes)
      node.id: <String, List<GraphPortRef>>{
        for (final port in node.inputs) port.name: <GraphPortRef>[],
      },
  };
  for (final link in links) {
    final source = byId[link.fromNode]!;
    final port = source.outputs.firstWhere(
      (candidate) => candidate.name == link.fromPort,
    );
    final from = GraphPortRef(link.fromNode, link.fromPort);
    final to = GraphPortRef(link.toNode, link.toPort);
    connections.add(GraphConnection(from: from, to: to, type: port.type));
    subscriptions[link.toNode]![link.toPort]!.add(from);
  }
  return Graph(
    nodes: <GraphNodeSpec>[
      for (final node in nodes) GraphNodeSpec(id: node.id, kind: node.kind),
    ],
    connections: connections,
    kinds: kinds,
    subscriptions: subscriptions,
  );
}

/// A source with one event output.
_FakeNode _source(
  String id, {
  String port = 'event_out',
  Future<void> Function(Packet, SessionHandle)? handler,
}) => _FakeNode(
  id: id,
  inputs: const <PortSpec>[],
  outputs: <PortSpec>[PortSpec(port, PortType.event)],
  handler: handler,
);

/// A sink with one event input.
_FakeNode _sink(
  String id, {
  String port = 'event_in',
  Set<String> supportedEvents = const <String>{},
  NodeExecution? execution,
  Future<void> Function(Packet, SessionHandle)? handler,
}) => _FakeNode(
  id: id,
  inputs: <PortSpec>[PortSpec(port, PortType.event)],
  outputs: const <PortSpec>[],
  supportedEvents: supportedEvents,
  execution: execution,
  handler: handler,
);

EventPacket _event({
  String sid = 's1',
  String src = 'a',
  String kind = 'text.delta',
  int ttl = 5,
  int epoch = 0,
  int seq = 1,
  String? eventId,
  Map<String, Object?>? payload,
  List<Attachment>? attachments,
  String? responseId,
}) => EventPacket(
  sid: sid,
  ttl: ttl,
  epoch: epoch,
  seq: seq,
  ts: 1000,
  src: src,
  kind: kind,
  eventId: eventId,
  payload: payload,
  attachments: attachments,
  responseId: responseId,
);

AudioPacket _audioStart({
  String sid = 's1',
  String src = 'a',
  int ttl = 5,
  int epoch = 0,
  int seq = 1,
  AudioDescriptor? descriptor,
}) => AudioPacket(
  sid: sid,
  ttl: ttl,
  epoch: epoch,
  seq: seq,
  ts: 1000,
  src: src,
  kind: 'start',
  frameTs: 0,
  descriptor: descriptor,
);

AudioDescriptor _descriptor() => const AudioDescriptor(
  streamId: 'mic',
  role: 'mic',
  codec: 'pcm_s16le',
  sampleRate: 16000,
  channels: 1,
  frameMs: 20,
  framing: 'raw',
);

/// Waits until [predicate] holds, yielding between checks.
Future<void> _waitFor(bool Function() predicate) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (predicate()) return;
    await Future<void>.delayed(Duration.zero);
  }
  fail('condition was not met');
}

void main() {
  group('router queue', () {
    test(
      'packets are delivered in FIFO order with one ttl hop deducted',
      () async {
        final harness = _Harness.create(
          nodes: [_source('a'), _sink('b')],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        expect(
          harness.router.receive(_event(seq: 1)).status,
          RouterIngressStatus.accepted,
        );
        expect(
          harness.router.receive(_event(seq: 2)).status,
          RouterIngressStatus.accepted,
        );
        expect(
          harness.router.receive(_event(seq: 3)).status,
          RouterIngressStatus.accepted,
        );
        expect(harness.router.metrics.queueDepth, 3);

        await harness.router.flush();

        final received = harness.node('b').received.cast<EventPacket>();
        expect(received.map((packet) => packet.seq), <int>[1, 2, 3]);
        expect(received.map((packet) => packet.ttl), <int>[4, 4, 4]);
        expect(harness.router.metrics.handled, 3);
      },
    );

    test('the primary check rejects invalid packets before queueing', () {
      final harness = _Harness.create(
        nodes: [
          _source('a', port: 'audio_out'),
          _sink('b'),
        ],
      );
      harness.router.openSession('s1');

      final startWithoutDescriptor = _audioStart(src: 'a');
      final result = harness.router.receive(startWithoutDescriptor);
      expect(result.status, RouterIngressStatus.rejected);
      expect(result.reason, RouterDiagnosticCodes.invalidPacket);
      expect(harness.router.metrics.queueDepth, 0);
      expect(harness.router.metrics.rejectedInvalid, 1);

      final negativeTtl = _event(ttl: -1);
      expect(
        harness.router.receive(negativeTtl).reason,
        RouterDiagnosticCodes.invalidPacket,
      );

      // A packet object whose `type` is not a base type is rejected early.
      final forged = AudioPacket(
        sid: 's1',
        ttl: 1,
        epoch: 0,
        seq: 1,
        ts: 1,
        src: 'a',
        kind: 'start',
        frameTs: 0,
        descriptor: _descriptor(),
        type: 'video',
      );
      expect(
        harness.router.receive(forged).reason,
        RouterDiagnosticCodes.unknownType,
      );
      expect(harness.router.metrics.queueDepth, 0);
    });

    test('unknown session ids are dropped with a warning, never a crash', () {
      final harness = _Harness.create(nodes: [_source('a')]);
      final result = harness.router.receive(_event(sid: 'missing'));

      expect(result.status, RouterIngressStatus.dropped);
      expect(result.reason, RouterDiagnosticCodes.unknownSid);
      expect(harness.sink.hasCode(RouterDiagnosticCodes.unknownSid), isTrue);
      expect(
        harness.sink.diagnostics
            .where((item) => item.code == RouterDiagnosticCodes.unknownSid)
            .single
            .level,
        RouterDiagnosticLevel.warning,
      );
      expect(harness.router.metrics.queueDepth, 0);
    });

    test('closing a session purges its queues and rejects later packets', () {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');
      harness.router.receive(_event(seq: 1));
      harness.router.receive(_event(seq: 2));
      expect(harness.router.metrics.queueDepth, 2);

      expect(harness.router.closeSession('s1'), isTrue);
      expect(harness.router.metrics.queueDepth, 0);
      expect(harness.router.metrics.purgedOnSessionClose, 2);
      expect(harness.router.session('s1'), isNull);
      expect(harness.router.closeSession('s1'), isFalse);

      final later = harness.router.receive(_event(seq: 3));
      expect(later.status, RouterIngressStatus.dropped);
      expect(later.reason, RouterDiagnosticCodes.unknownSid);
    });

    test('a packet from a node outside the graph is rejected', () {
      final harness = _Harness.create(nodes: [_source('a')]);
      harness.router.openSession('s1');

      final result = harness.router.receive(_event(src: 'ghost'));
      expect(result.status, RouterIngressStatus.rejected);
      expect(result.reason, RouterDiagnosticCodes.unknownSource);
      expect(harness.router.metrics.queueDepth, 0);
    });

    test('a node error is reported and the session continues', () async {
      var calls = 0;
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            handler: (packet, session) async {
              calls++;
              if (calls == 1) throw StateError('fake failure');
            },
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      harness.router.receive(_event(seq: 2));
      await harness.router.flush();

      expect(harness.router.metrics.nodeErrors, 1);
      expect(harness.router.metrics.handled, 1);
      expect(harness.node('b').received, hasLength(2));
      expect(
        harness.sink.diagnostics
            .where((item) => item.code == RouterDiagnosticCodes.nodeError)
            .single
            .level,
        RouterDiagnosticLevel.error,
      );
    });
  });

  group('graph routing', () {
    test('audio packets follow audio subscriptions', () async {
      final harness = _Harness.create(
        nodes: [
          _FakeNode(
            id: 'snd',
            inputs: const <PortSpec>[],
            outputs: <PortSpec>[PortSpec('audio_out', PortType.audio)],
          ),
          _FakeNode(
            id: 'qwen',
            inputs: <PortSpec>[PortSpec('audio_in', PortType.audio)],
            outputs: const <PortSpec>[],
          ),
        ],
        links: const [_Link('snd', 'audio_out', 'qwen', 'audio_in')],
      );
      harness.router.openSession('s1');

      final start = _audioStart(src: 'snd', descriptor: _descriptor());
      expect(
        harness.router.receive(start).status,
        RouterIngressStatus.accepted,
      );
      await harness.router.flush();

      final received = harness.node('qwen').received.cast<AudioPacket>();
      expect(received.single.kind, 'start');
      expect(received.single.ttl, 4);
      expect(received.single.descriptor?.streamId, 'mic');
    });

    test(
      'one node output type is routed to the matching input type only',
      () async {
        final harness = _Harness.create(
          nodes: [
            _FakeNode(
              id: 'mixed',
              inputs: const <PortSpec>[],
              outputs: <PortSpec>[
                PortSpec('audio_out', PortType.audio),
                PortSpec('event_out', PortType.event),
              ],
            ),
            _FakeNode(
              id: 'audio_sink',
              inputs: <PortSpec>[PortSpec('audio_in', PortType.audio)],
              outputs: const <PortSpec>[],
            ),
            _FakeNode(
              id: 'event_sink',
              inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
              outputs: const <PortSpec>[],
            ),
          ],
          links: const [
            _Link('mixed', 'audio_out', 'audio_sink', 'audio_in'),
            _Link('mixed', 'event_out', 'event_sink', 'event_in'),
          ],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(src: 'mixed', kind: 'text.delta'));
        harness.router.receive(
          _audioStart(src: 'mixed', descriptor: _descriptor()),
        );
        await harness.router.flush();

        expect(harness.node('audio_sink').received, hasLength(1));
        expect(harness.node('audio_sink').received.single, isA<AudioPacket>());
        expect(harness.node('event_sink').received, hasLength(1));
        expect(harness.node('event_sink').received.single, isA<EventPacket>());
      },
    );

    test('an explicit source port restricts routing', () async {
      final harness = _Harness.create(
        nodes: [
          _FakeNode(
            id: 'a',
            inputs: const <PortSpec>[],
            outputs: <PortSpec>[
              PortSpec('one', PortType.event),
              PortSpec('two', PortType.event),
            ],
          ),
          _FakeNode(
            id: 'b',
            inputs: <PortSpec>[
              PortSpec('one_in', PortType.event),
              PortSpec('two_in', PortType.event),
            ],
            outputs: const <PortSpec>[],
          ),
        ],
        links: const [
          _Link('a', 'one', 'b', 'one_in'),
          _Link('a', 'two', 'b', 'two_in'),
        ],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(src: 'a'), fromPort: 'one');
      await harness.router.flush();

      expect(harness.node('b').received, hasLength(1));
      expect(
        harness.router.receive(_event(src: 'a'), fromPort: 'missing').reason,
        RouterDiagnosticCodes.invalidSourcePort,
      );
    });
  });

  group('cancel and epoch', () {
    test(
      'cancel is immediate with a non-empty queue and purges old packets',
      () async {
        final harness = _Harness.create(
          nodes: [_source('a'), _sink('b')],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        final session = harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1, epoch: 0));
        harness.router.receive(_event(seq: 2, epoch: 0));
        expect(harness.router.metrics.queueDepth, 2);

        final result = harness.router.receive(
          _event(
            kind: EventKinds.cancel,
            seq: 3,
            epoch: 0,
            payload: <String, Object?>{'reason': 'barge-in'},
          ),
        );

        // The cancel is executed in place, before any queued packet runs.
        expect(result.status, RouterIngressStatus.cancelled);
        expect(session.epoch, 1);
        expect(harness.router.metrics.queueDepth, 0);
        expect(harness.router.metrics.purgedOnCancel, 2);

        await harness.router.flush();

        final received = harness.node('b').received.cast<EventPacket>();
        expect(received, hasLength(1));
        expect(received.single.kind, EventKinds.responseCancelled);
        expect(received.single.epoch, 1);
        expect(received.single.payload?['reason'], 'barge-in');
        expect(received.single.payload?['cancelled_epoch'], 0);
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.cancelAccepted),
          isTrue,
        );
      },
    );

    test('packets of the new epoch after cancel are not dropped', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      final session = harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1, epoch: 0));
      harness.router.receive(_event(kind: EventKinds.cancel, seq: 2, epoch: 0));
      expect(session.epoch, 1);

      final fresh = harness.router.receive(
        _event(kind: 'text.input', seq: 3, epoch: session.epoch),
      );
      expect(fresh.status, RouterIngressStatus.accepted);

      await harness.router.flush();

      final received = harness.node('b').received.cast<EventPacket>();
      expect(received.map((packet) => packet.kind), <String>[
        EventKinds.responseCancelled,
        'text.input',
      ]);
      expect(received.last.epoch, 1);
    });

    test('response.started adopts a newer epoch monotonically', () async {
      final harness = _Harness.create(nodes: [_source('a')]);
      final session = harness.router.openSession('s1');

      harness.router.receive(
        _event(kind: EventKinds.responseStarted, epoch: 4, seq: 1),
      );
      expect(session.epoch, 4);

      harness.router.receive(
        _event(kind: EventKinds.responseStarted, epoch: 2, seq: 2),
      );
      expect(session.epoch, 4, reason: 'adoption is monotonic');
      await harness.router.flush();
    });

    test(
      'queued packets of an adopted older epoch are dropped at dispatch',
      () async {
        final harness = _Harness.create(
          nodes: [_source('a'), _sink('b')],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1, epoch: 0));
        harness.router.receive(
          _event(kind: EventKinds.responseStarted, epoch: 2, seq: 2),
        );

        await harness.router.flush();

        final received = harness.node('b').received.cast<EventPacket>();
        expect(received.single.kind, EventKinds.responseStarted);
        expect(harness.router.metrics.droppedStale, 1);
      },
    );

    test('stale epochs are dropped from node input queues too', () async {
      final gate = Completer<void>();
      final started = Completer<void>();
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            handler: (packet, session) async {
              if (!started.isCompleted) started.complete();
              if (!gate.isCompleted) await gate.future;
            },
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      final session = harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1, epoch: 0));
      harness.router.receive(_event(seq: 2, epoch: 0));
      await started.future;
      expect(harness.router.metrics.inputQueueDepth, 1);

      harness.router.receive(
        _event(kind: EventKinds.responseStarted, epoch: 1, seq: 3),
      );
      expect(session.epoch, 1);
      await _waitFor(() => harness.router.metrics.queueDepth == 0);

      gate.complete();
      await harness.router.flush();

      final received = harness.node('b').received.cast<EventPacket>();
      expect(received.map((packet) => packet.seq), <int>[1, 3]);
      expect(harness.router.metrics.droppedStale, 1);
    });

    test('a duplicate cancel event id is ignored', () async {
      final harness = _Harness.create(nodes: [_source('a')]);
      final session = harness.router.openSession('s1');

      final first = harness.router.receive(
        _event(kind: EventKinds.cancel, epoch: 0, eventId: 'c1'),
      );
      expect(first.status, RouterIngressStatus.cancelled);

      final second = harness.router.receive(
        _event(kind: EventKinds.cancel, epoch: 0, eventId: 'c1'),
      );
      expect(second.status, RouterIngressStatus.duplicate);
      expect(
        session.epoch,
        1,
        reason: 'a duplicate cancel does not advance again',
      );
      await harness.router.flush();
    });
  });

  group('ttl loop protection (A-12)', () {
    test('a looping packet loses one ttl per hop and dies at zero', () async {
      late Router router;
      final relays = <_FakeNode>[];
      _FakeNode relay(String id) {
        final node = _FakeNode(
          id: id,
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          supportedEvents: const <String>{'text.delta'},
          handler: (packet, session) async {
            if (packet is EventPacket) {
              router.receive(packet.copyWith(src: id));
            }
          },
        );
        relays.add(node);
        return node;
      }

      final harness = _Harness.create(
        nodes: [relay('a'), relay('b')],
        links: const [
          _Link('a', 'event_out', 'b', 'event_in'),
          _Link('b', 'event_out', 'a', 'event_in'),
        ],
      );
      router = harness.router;
      harness.router.openSession('s1');

      final result = harness.router.receive(_event(src: 'a', ttl: 2, seq: 1));
      expect(result.status, RouterIngressStatus.accepted);

      await harness.router.flush();

      expect(harness.node('b').received.single.ttl, 1);
      expect(harness.node('a').received.single.ttl, 0);
      expect(harness.router.metrics.droppedTtl, 1);
      expect(harness.router.metrics.handled, 2);
      expect(harness.sink.countCode(RouterDiagnosticCodes.ttlExhausted), 1);
    });

    test('a packet with ttl 0 is dropped on arrival with a warning', () {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      final result = harness.router.receive(_event(ttl: 0));
      expect(result.status, RouterIngressStatus.dropped);
      expect(result.reason, RouterDiagnosticCodes.ttlExhausted);
      expect(harness.router.metrics.queueDepth, 0);
      expect(harness.sink.hasCode(RouterDiagnosticCodes.ttlExhausted), isTrue);
    });
  });

  group('event handling', () {
    test('unknown event kinds are tolerated and routed', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      final result = harness.router.receive(_event(kind: 'plugin.custom'));
      expect(result.status, RouterIngressStatus.accepted);

      await harness.router.flush();

      final received = harness.node('b').received.cast<EventPacket>();
      expect(received.single.kind, 'plugin.custom');
      expect(harness.router.metrics.nodeErrors, 0);
    });

    test('an event without subscribers is ignored with a diagnostic', () async {
      final harness = _Harness.create(nodes: [_source('a')]);
      harness.router.openSession('s1');

      expect(
        harness.router.receive(_event(kind: 'plugin.custom')).status,
        RouterIngressStatus.accepted,
      );
      await harness.router.flush();

      expect(harness.router.metrics.droppedUnrouted, 1);
      expect(harness.sink.hasCode(RouterDiagnosticCodes.unroutedEvent), isTrue);
    });

    test(
      'event ids are deduplicated per session with a bounded cache',
      () async {
        final harness = _Harness.create(
          nodes: [_source('a'), _sink('b')],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
          config: RouterConfig(dedupCacheSize: 2),
        );
        harness.router.openSession('s1');

        for (final id in <String>['e1', 'e2', 'e3']) {
          expect(
            harness.router
                .receive(_event(seq: id.codeUnitAt(1), eventId: id))
                .status,
            RouterIngressStatus.accepted,
          );
        }
        // e1 was evicted (FIFO): a re-delivery is accepted again.
        expect(
          harness.router.receive(_event(seq: 10, eventId: 'e1')).status,
          RouterIngressStatus.accepted,
        );
        // e3 is still inside the cache.
        final duplicate = harness.router.receive(
          _event(seq: 11, eventId: 'e3'),
        );
        expect(duplicate.status, RouterIngressStatus.duplicate);
        expect(duplicate.reason, RouterDiagnosticCodes.duplicateEvent);
        expect(harness.router.metrics.droppedDuplicate, 1);

        await harness.router.flush();
        final ids = harness
            .node('b')
            .received
            .cast<EventPacket>()
            .map((packet) => packet.eventId)
            .toList();
        expect(ids, <String>['e1', 'e2', 'e3', 'e1']);
      },
    );
  });

  group('bounded per-input delivery', () {
    test('dropOldest keeps the newest packet', () async {
      await _runOverflowScenario(
        QueueOverflowPolicy.dropOldest,
        expectedSeqs: <int>[1, 3],
        expectedDropped: 1,
        expectedRejected: 0,
      );
    });

    test('dropNewest keeps the queued packet', () async {
      await _runOverflowScenario(
        QueueOverflowPolicy.dropNewest,
        expectedSeqs: <int>[1, 2],
        expectedDropped: 1,
        expectedRejected: 0,
      );
    });

    test('reject refuses the packet that does not fit', () async {
      await _runOverflowScenario(
        QueueOverflowPolicy.reject,
        expectedSeqs: <int>[1, 2],
        expectedDropped: 0,
        expectedRejected: 1,
      );
    });

    test('an overloaded branch does not delay another branch', () async {
      final gate = Completer<void>();
      final started = Completer<void>();
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'slow',
            handler: (packet, session) async {
              if (!started.isCompleted) started.complete();
              if (!gate.isCompleted) await gate.future;
            },
          ),
          _sink('fast'),
        ],
        links: const [
          _Link('a', 'event_out', 'slow', 'event_in'),
          _Link('a', 'event_out', 'fast', 'event_in'),
        ],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      await started.future;
      harness.router.receive(_event(seq: 2));

      await _waitFor(() => harness.node('fast').received.length == 2);
      expect(gate.isCompleted, isFalse);

      gate.complete();
      await harness.router.flush();
      expect(harness.node('slow').received, hasLength(2));
    });
  });

  group('validation on the programmatic path', () {
    test('audio cross-field rules are enforced before queueing', () {
      final harness = _Harness.create(
        nodes: [
          _FakeNode(
            id: 'a',
            inputs: const <PortSpec>[],
            outputs: <PortSpec>[PortSpec('audio_out', PortType.audio)],
          ),
        ],
      );
      harness.router.openSession('s1');

      final startWithoutDescriptor = _audioStart();
      expect(
        harness.router.receive(startWithoutDescriptor).reason,
        RouterDiagnosticCodes.invalidPacket,
      );

      final startWithoutFrameZero = AudioPacket(
        sid: 's1',
        ttl: 5,
        epoch: 0,
        seq: 1,
        ts: 1000,
        src: 'a',
        kind: 'start',
        frameTs: 20,
        descriptor: _descriptor(),
      );
      expect(
        harness.router.receive(startWithoutFrameZero).reason,
        RouterDiagnosticCodes.invalidPacket,
      );

      final continuationWithoutStream = AudioPacket(
        sid: 's1',
        ttl: 5,
        epoch: 0,
        seq: 2,
        ts: 1000,
        src: 'a',
        kind: 'data',
        frameTs: 20,
        data: Uint8List.fromList(<int>[1, 2]),
      );
      expect(
        harness.router.receive(continuationWithoutStream).reason,
        RouterDiagnosticCodes.invalidPacket,
      );
      expect(harness.router.metrics.queueDepth, 0);
    });

    test('attachment exactly-one is rejected for constructed packets', () {
      final harness = _Harness.create(nodes: [_source('a'), _sink('b')]);
      harness.router.openSession('s1');

      final neither = _event(
        kind: 'text.input',
        attachments: <Attachment>[
          const Attachment(id: 'a1', mime: 'text/plain', size: 1),
        ],
      );
      final both = _event(
        kind: 'text.input',
        attachments: <Attachment>[
          Attachment(
            id: 'a1',
            mime: 'text/plain',
            size: 1,
            uri: 'file:///tmp/a',
            data: Uint8List.fromList(<int>[1]),
          ),
        ],
      );
      for (final packet in <EventPacket>[neither, both]) {
        final result = harness.router.receive(packet);
        expect(result.status, RouterIngressStatus.rejected);
        expect(result.reason, RouterDiagnosticCodes.invalidPacket);
      }
      expect(harness.router.metrics.queueDepth, 0);
    });

    test('a valid attachment passes both paths', () {
      final harness = _Harness.create(nodes: [_source('a'), _sink('b')]);
      harness.router.openSession('s1');

      final packet = _event(
        kind: 'text.input',
        attachments: <Attachment>[
          const Attachment(
            id: 'a1',
            mime: 'text/plain',
            size: 1,
            uri: 'file:///tmp/a',
          ),
        ],
      );
      expect(
        harness.router.receive(packet).status,
        RouterIngressStatus.accepted,
      );
    });
  });
}

Future<void> _runOverflowScenario(
  QueueOverflowPolicy policy, {
  required List<int> expectedSeqs,
  required int expectedDropped,
  required int expectedRejected,
}) async {
  final gate = Completer<void>();
  final started = Completer<void>();
  final harness = _Harness.create(
    nodes: [
      _source('a'),
      _sink(
        'b',
        execution: NodeExecution(queueSize: 1, overflowPolicy: policy),
        handler: (packet, session) async {
          if (!started.isCompleted) started.complete();
          if (!gate.isCompleted) await gate.future;
        },
      ),
    ],
    links: const [_Link('a', 'event_out', 'b', 'event_in')],
  );
  harness.router.openSession('s1');

  harness.router.receive(_event(seq: 1));
  await started.future;
  harness.router.receive(_event(seq: 2));
  harness.router.receive(_event(seq: 3));

  gate.complete();
  await harness.router.flush();

  final seqs = harness
      .node('b')
      .received
      .cast<EventPacket>()
      .map((packet) => packet.seq)
      .toList();
  expect(seqs, expectedSeqs);
  expect(harness.router.metrics.overflowDropped, expectedDropped);
  expect(harness.router.metrics.overflowRejected, expectedRejected);
  expect(
    harness.sink.hasCode(RouterDiagnosticCodes.inputQueueOverflow) ||
        harness.sink.hasCode(RouterDiagnosticCodes.inputQueueRejected),
    isTrue,
  );
}
