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
  }) : type = 'kind_$id',
       inputs = List<PortSpec>.unmodifiable(inputs),
       outputs = List<PortSpec>.unmodifiable(outputs),
       execution = execution ?? NodeExecution();

  @override
  final String id;

  @override
  final String type;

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

/// Fake node that declares the standard output seam ([HostedNode]).
final class _HostedNode implements Node, HostedNode {
  _HostedNode({required this.id, required List<PortSpec> outputs})
    : type = 'kind_$id',
      outputs = List<PortSpec>.unmodifiable(outputs);

  @override
  final String id;

  @override
  final String type;

  @override
  final List<PortSpec> outputs;

  @override
  List<PortSpec> get inputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => const <String>{};

  @override
  SettingsRef get settings => SettingsRef('nodes.$id');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  int bindCount = 0;
  NodeHost? host;

  @override
  void bindHost(NodeHost host) {
    bindCount++;
    this.host = host;
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {}
}

/// Context builder whose disposer always throws (R5-04).
final class _ThrowingDisposeBuilder implements ContextBuilder {
  _ThrowingDisposeBuilder(this.sid);

  final String sid;
  ContextResult? _current;

  @override
  ContextMode get mode => ContextMode.continuousSession;

  @override
  ContextResult? get current => _current;

  @override
  bool get isInitialized => _current != null;

  @override
  Future<ContextResult> buildInitial({int epoch = 0}) async {
    final result = ContextResult(system: 'context for $sid', mode: mode);
    _current = result;
    return result;
  }

  @override
  Future<ContextResult> update(ContextResult context, EventPacket event) =>
      throw UnsupportedError('reserved');

  @override
  Future<ContextResult> compress(ContextResult context) =>
      throw UnsupportedError('reserved');

  @override
  void dispose() => throw StateError('session service dispose boom');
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
    AiuiServices? services,
    ToolRuntime? toolRuntime,
  }) {
    final sink = _CollectingSink();
    final clock = _FakeClock();
    final router = Router(
      graph: _buildGraph(nodes, links),
      nodeProvider: (id) => nodes.firstWhere((node) => node.id == id),
      clock: clock.call,
      diagnostics: sink,
      config: config,
      services: services,
      toolRuntime: toolRuntime,
    );
    return _Harness._(nodes, router, sink, clock);
  }

  final List<_FakeNode> nodes;
  final Router router;
  final _CollectingSink sink;
  final _FakeClock clock;

  _FakeNode node(String id) => nodes.firstWhere((node) => node.id == id);

  /// Packets delivered to [nodeId] whose kind is not [filter].
  List<Packet> received(String nodeId, {String? filter}) =>
      node(nodeId).received.where((packet) => packet.kind != filter).toList();

  /// `session.error` packets delivered to [nodeId].
  List<EventPacket> errorsFor(String nodeId) =>
      node(nodeId).received
          .whereType<EventPacket>()
          .where((packet) => packet.kind == EventKinds.sessionError)
          .toList();

  /// Distinct `session.error` reports the router published.
  ///
  /// A router event reaches every event input, so the deliveries are
  /// collapsed by their stamped sequence number: one entry per
  /// publication.
  List<EventPacket> publishedErrors() {
    final bySeq = <int, EventPacket>{};
    for (final entry in nodes) {
      for (final packet in entry.received.whereType<EventPacket>()) {
        if (packet.kind != EventKinds.sessionError) continue;
        if (packet.src != routerSourceId) continue;
        bySeq[packet.seq] = packet;
      }
    }
    return bySeq.values.toList();
  }

  /// Payload of [packet]; fails when it carries none.
  static Map<String, Object?> payload(Packet packet) {
    final payload = (packet as EventPacket).payload;
    expect(payload, isNotNull, reason: 'session.error must carry a payload');
    return payload!;
  }
}

Graph _buildGraph(List<Node> nodes, List<_Link> links) {
  final byId = <String, Node>{for (final node in nodes) node.id: node};
  final kinds = <String, NodeKindDescriptor>{
    for (final node in nodes)
      node.type: NodeKindDescriptor(
        type: node.type,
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
      for (final node in nodes) GraphNodeSpec(id: node.id, type: node.type),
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
  String? turnId,
  String? responseId,
  int? configRevision,
  Map<String, Object?>? payload,
  List<Attachment>? attachments,
}) => EventPacket(
  sid: sid,
  ttl: ttl,
  epoch: epoch,
  seq: seq,
  ts: 1000,
  src: src,
  kind: kind,
  eventId: eventId,
  turnId: turnId,
  responseId: responseId,
  configRevision: configRevision,
  payload: payload,
  attachments: attachments,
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
///
/// [step] is the pause between checks: [Duration.zero] drains microtasks,
/// a positive duration also lets real timers (a node timeout) elapse.
Future<void> _waitFor(
  bool Function() predicate, {
  Duration step = Duration.zero,
}) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (predicate()) return;
    await Future<void>.delayed(step);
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

    test(
      'closing a session purges its queues and rejects later packets',
      () async {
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
        await harness.router.flush();
      },
    );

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
              if (packet.kind == EventKinds.sessionError) return;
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
      expect(harness.router.metrics.handled, 2);
      // The third delivery is the non-fatal `session.error` the
      // router published for the failure (SPEC 5, 13).
      expect(harness.node('b').received, hasLength(3));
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

    test('a valid attachment passes both paths', () async {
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
      await harness.router.flush();
    });
  });

  group('internal event filtering (SPEC 5)', () {
    const internalKinds = <String>[
      EventKinds.toolCall,
      EventKinds.toolStatus,
      EventKinds.toolResult,
      EventKinds.confirmationRequired,
      EventKinds.confirmationResponse,
      EventKinds.taskStarted,
      EventKinds.taskProgress,
      EventKinds.taskCompleted,
      EventKinds.taskFailed,
    ];

    for (final kind in internalKinds) {
      test('$kind reaches a declaring destination only', () async {
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink('plain'),
            _sink('declared', supportedEvents: <String>{kind}),
          ],
          links: const [
            _Link('a', 'event_out', 'plain', 'event_in'),
            _Link('a', 'event_out', 'declared', 'event_in'),
          ],
        );
        harness.router.openSession('s1');

        expect(
          harness.router.receive(_event(kind: kind)).status,
          RouterIngressStatus.accepted,
        );
        await harness.router.flush();

        expect(
          harness.node('plain').received,
          isEmpty,
          reason: 'an undeclared internal event must be skipped',
        );
        expect(harness.node('declared').received.single.kind, kind);
      });
    }

    test(
      'an unsupported non-internal event is still delivered (warning only)',
      () async {
        final harness = _Harness.create(
          nodes: [_source('a'), _sink('plain')],
          links: const [_Link('a', 'event_out', 'plain', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(kind: 'plugin.custom'));
        await harness.router.flush();

        expect(harness.node('plain').received.single.kind, 'plugin.custom');
        expect(harness.router.metrics.droppedUnrouted, 0);
      },
    );
  });

  group('session incarnation isolation (R2)', () {
    test(
      'a replacement session cannot be created while an old handler runs',
      () async {
        final gate = Completer<void>();
        final started = Completer<void>();
        late Router router;
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              handler: (packet, session) async {
                if (!started.isCompleted) started.complete();
                await gate.future;
                // Produced by the closed incarnation of s1.
                router.receive(_event(seq: 99));
              },
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        router = harness.router;
        final old = router.openSession('s1');
        router.receive(_event(seq: 1));
        await started.future;

        expect(router.closeSession('s1'), isTrue);
        expect(
          () => router.openSession('s1'),
          throwsStateError,
          reason: 'the old handler is still in flight',
        );
        expect(
          router.session('s1'),
          isNull,
          reason: 'the refused reopen must not create a session',
        );

        gate.complete();
        await router.waitForSessionDrain('s1');
        await router.flush();

        expect(
          harness.router.metrics.droppedUnknownSid,
          1,
          reason: 'output of the closed incarnation is dropped while closed',
        );

        final replacement = router.openSession('s1');
        expect(replacement, isNot(same(old)));
        await router.flush();

        final seqs = harness
            .node('b')
            .received
            .cast<EventPacket>()
            .map((packet) => packet.seq)
            .toList();
        expect(seqs, <int>[
          1,
        ], reason: 'the old output must not enter the replacement session');
      },
    );

    test('a closed idle session can be reopened immediately', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      final first = harness.router.openSession('s1');
      harness.router.receive(_event(seq: 1));
      await harness.router.flush();
      expect(harness.router.closeSession('s1'), isTrue);

      final second = harness.router.openSession('s1');
      expect(second, isNot(same(first)));
      harness.router.receive(_event(seq: 2));
      await harness.router.flush();
      expect(
        harness.node('b').received.cast<EventPacket>().map((p) => p.seq),
        <int>[1, 2],
      );
    });
  });

  group('async pump boundary and quantum (R3, H1)', () {
    test('no node code runs before receive(cancel) returns', () async {
      var receiveReturned = false;
      final ranBeforeReturn = <bool>[];
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            handler: (packet, session) async {
              ranBeforeReturn.add(!receiveReturned);
            },
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      final result = harness.router.receive(
        _event(kind: EventKinds.cancel, seq: 1),
      );
      receiveReturned = true;

      expect(result.status, RouterIngressStatus.cancelled);
      expect(
        ranBeforeReturn,
        isEmpty,
        reason: 'the input pump must be scheduled, not run inline',
      );

      await harness.router.flush();
      expect(ranBeforeReturn, <bool>[false]);
      expect(
        harness.node('b').received.single.kind,
        EventKinds.responseCancelled,
      );
    });

    test(
      'a scheduled cancel is not starved by a re-entrant producer',
      () async {
        late Router router;
        const budget = 400;
        var produced = 0;
        int? producedWhenCancelRan;
        final cancelRan = Completer<void>();
        late _FakeNode relay;
        relay = _FakeNode(
          id: 'r',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          handler: (packet, session) async {
            if (produced >= budget) return;
            produced++;
            // Fresh ttl on every hop: no A-12 loop termination.
            router.receive(
              EventPacket(
                sid: 's1',
                ttl: 5,
                epoch: 0,
                seq: produced,
                ts: 1000,
                src: 'r',
                kind: 'text.delta',
              ),
            );
          },
        );
        final harness = _Harness.create(
          nodes: [relay],
          links: const [_Link('r', 'event_out', 'r', 'event_in')],
        );
        router = harness.router;
        final session = router.openSession('s1');

        Timer.run(() {
          producedWhenCancelRan = produced;
          router.receive(
            _event(
              src: 'r',
              kind: EventKinds.cancel,
              epoch: session.epoch,
              seq: 999999,
            ),
          );
          if (!cancelRan.isCompleted) cancelRan.complete();
        });

        router.receive(_event(src: 'r', seq: 0, epoch: 0));

        await cancelRan.future.timeout(const Duration(seconds: 10));
        expect(producedWhenCancelRan, isNotNull);
        expect(
          producedWhenCancelRan,
          lessThan(budget),
          reason:
              'the cancel timer must run before the microtask producer '
              'exhausts its budget',
        );

        await harness.router.flush();
        expect(produced, lessThan(budget));
      },
    );

    test('flush drains a producer chain spanning several quanta', () async {
      late Router router;
      const total = 200;
      var handled = 0;
      late _FakeNode relay;
      relay = _FakeNode(
        id: 'r',
        inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
        outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
        handler: (packet, session) async {
          handled++;
          final event = packet as EventPacket;
          if (event.seq < total) {
            router.receive(
              _event(src: 'r', seq: event.seq + 1, ttl: 5, epoch: 0),
            );
          }
        },
      );
      final harness = _Harness.create(
        nodes: [relay],
        links: const [_Link('r', 'event_out', 'r', 'event_in')],
      );
      router = harness.router;
      harness.router.openSession('s1');

      harness.router.receive(_event(src: 'r', seq: 1));
      await harness.router.flush();

      expect(handled, total);
      expect(harness.router.isIdle, isTrue);
    });
  });

  group('diagnostic correlation (R4)', () {
    test(
      'turn, response and config revision are copied from the packet',
      () async {
        final harness = _Harness.create(nodes: [_source('a')]);
        harness.router.openSession('s1');

        harness.router.receive(
          _event(
            kind: 'plugin.custom',
            seq: 5,
            turnId: 'turn-1',
            responseId: 'resp-1',
            configRevision: 7,
            payload: <String, Object?>{'secret': 'super-secret-payload-value'},
          ),
        );
        await harness.router.flush();

        final diagnostic = harness.sink.diagnostics.singleWhere(
          (item) => item.code == RouterDiagnosticCodes.unroutedEvent,
        );
        expect(diagnostic.sid, 's1');
        expect(diagnostic.seq, 5);
        expect(diagnostic.turnId, 'turn-1');
        expect(diagnostic.responseId, 'resp-1');
        expect(diagnostic.configRevision, 7);
        expect(
          diagnostic.toString(),
          isNot(contains('super-secret-payload-value')),
          reason: 'diagnostics must never copy payload data',
        );
      },
    );

    test('correlation fields are absent when the packet has none', () async {
      final harness = _Harness.create(nodes: [_source('a')]);
      harness.router.openSession('s1');

      harness.router.receive(_event(kind: 'plugin.custom', seq: 6));
      await harness.router.flush();

      final diagnostic = harness.sink.diagnostics.singleWhere(
        (item) => item.code == RouterDiagnosticCodes.unroutedEvent,
      );
      expect(diagnostic.turnId, isNull);
      expect(diagnostic.responseId, isNull);
      expect(diagnostic.configRevision, isNull);
    });
  });

  group('overflow attribution (R5)', () {
    test('input overflow names the evicted packet, not the arrival', () async {
      final gate = Completer<void>();
      final started = Completer<void>();
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            execution: NodeExecution(
              queueSize: 1,
              overflowPolicy: QueueOverflowPolicy.dropOldest,
            ),
            handler: (packet, session) async {
              if (!started.isCompleted) started.complete();
              if (!gate.isCompleted) await gate.future;
            },
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');
      harness.router.openSession('s2');

      harness.router.receive(_event(sid: 's1', seq: 11));
      await started.future;
      harness.router.receive(_event(sid: 's1', seq: 12));
      // The s2 arrival overflows the single slot and evicts s1/12.
      harness.router.receive(_event(sid: 's2', seq: 21));

      gate.complete();
      await harness.router.flush();

      final overflow = harness.sink.diagnostics.singleWhere(
        (item) =>
            item.code == RouterDiagnosticCodes.inputQueueOverflow &&
            item.nodeId == 'b',
      );
      expect(overflow.sid, 's1');
      expect(overflow.seq, 12);
      expect(overflow.epoch, 0);

      final delivered = harness
          .node('b')
          .received
          .cast<EventPacket>()
          .map((packet) => '${packet.sid}:${packet.seq}')
          .toList();
      expect(delivered, <String>['s1:11', 's2:21']);
    });

    test(
      'input overflow derives sid, epoch and seq from the evicted packet',
      () async {
        final gate = Completer<void>();
        final started = Completer<void>();
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              execution: NodeExecution(
                queueSize: 1,
                overflowPolicy: QueueOverflowPolicy.dropOldest,
              ),
              handler: (packet, session) async {
                if (!started.isCompleted) started.complete();
                if (!gate.isCompleted) await gate.future;
              },
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        final session = harness.router.openSession('s1');

        harness.router.receive(_event(seq: 11, epoch: 0));
        await started.future;
        harness.router.receive(_event(seq: 12, epoch: 0));
        // Let the router dispatch seq 12 into the blocked input queue.
        await Future<void>.delayed(Duration.zero);
        // The session moves to a newer epoch while the epoch-0 packet is still
        // waiting in the input queue.
        session.adoptEpoch(1);
        harness.router.receive(_event(seq: 21, epoch: 1));

        gate.complete();
        await harness.router.flush();

        final overflow = harness.sink.diagnostics.singleWhere(
          (item) =>
              item.code == RouterDiagnosticCodes.inputQueueOverflow &&
              item.nodeId == 'b',
        );
        expect(overflow.sid, 's1');
        expect(
          overflow.epoch,
          0,
          reason:
              'the diagnostic must describe the evicted packet, whose '
              'epoch is older than the session epoch',
        );
        expect(overflow.seq, 12);
      },
    );

    test('router queue overflow names the evicted packet', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
        config: RouterConfig(
          queueSize: 1,
          queueOverflowPolicy: QueueOverflowPolicy.dropOldest,
        ),
      );
      harness.router.openSession('s1');
      harness.router.openSession('s2');

      harness.router.receive(_event(sid: 's1', seq: 11));
      harness.router.receive(_event(sid: 's2', seq: 21));

      final overflow = harness.sink.diagnostics.singleWhere(
        (item) => item.code == RouterDiagnosticCodes.routerQueueOverflow,
      );
      expect(overflow.sid, 's1');
      expect(overflow.seq, 11);

      await harness.router.flush();
      final delivered = harness
          .node('b')
          .received
          .cast<EventPacket>()
          .map((packet) => '${packet.sid}:${packet.seq}')
          .toList();
      expect(delivered, <String>['s2:21']);
    });
  });

  group('router arrival queue policies (T1)', () {
    test('dropOldest accepts the arrival and drops the oldest', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
        config: RouterConfig(
          queueSize: 1,
          queueOverflowPolicy: QueueOverflowPolicy.dropOldest,
        ),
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
      expect(harness.router.metrics.routerQueueDropped, 1);

      await harness.router.flush();
      expect(
        harness.node('b').received.cast<EventPacket>().map((p) => p.seq),
        <int>[2],
      );
    });

    test('dropNewest keeps the queued packet', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
        config: RouterConfig(
          queueSize: 1,
          queueOverflowPolicy: QueueOverflowPolicy.dropNewest,
        ),
      );
      harness.router.openSession('s1');

      expect(
        harness.router.receive(_event(seq: 1)).status,
        RouterIngressStatus.accepted,
      );
      final second = harness.router.receive(_event(seq: 2));
      expect(second.status, RouterIngressStatus.dropped);
      expect(second.reason, RouterDiagnosticCodes.routerQueueOverflow);
      expect(harness.router.metrics.routerQueueDropped, 1);

      await harness.router.flush();
      expect(
        harness.node('b').received.cast<EventPacket>().map((p) => p.seq),
        <int>[1],
      );
    });

    test('reject refuses the packet that does not fit', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
        config: RouterConfig(
          queueSize: 1,
          queueOverflowPolicy: QueueOverflowPolicy.reject,
        ),
      );
      harness.router.openSession('s1');

      expect(
        harness.router.receive(_event(seq: 1)).status,
        RouterIngressStatus.accepted,
      );
      final second = harness.router.receive(_event(seq: 2));
      expect(second.status, RouterIngressStatus.rejected);
      expect(second.reason, RouterDiagnosticCodes.routerQueueOverflow);
      expect(harness.router.metrics.routerQueueDropped, 1);

      await harness.router.flush();
      expect(
        harness.node('b').received.cast<EventPacket>().map((p) => p.seq),
        <int>[1],
      );
    });

    test('an evicted old event id stays deduplicated', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
        config: RouterConfig(
          queueSize: 1,
          queueOverflowPolicy: QueueOverflowPolicy.dropOldest,
        ),
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1, eventId: 'e1'));
      harness.router.receive(_event(seq: 2, eventId: 'e2'));
      await harness.router.flush();

      final retry = harness.router.receive(_event(seq: 3, eventId: 'e1'));
      expect(retry.status, RouterIngressStatus.duplicate);
      expect(retry.reason, RouterDiagnosticCodes.duplicateEvent);
      expect(harness.router.metrics.droppedDuplicate, 1);
    });

    test('a dropped new event id stays deduplicated', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
        config: RouterConfig(
          queueSize: 1,
          queueOverflowPolicy: QueueOverflowPolicy.dropNewest,
        ),
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1, eventId: 'e1'));
      final dropped = harness.router.receive(_event(seq: 2, eventId: 'e2'));
      expect(dropped.reason, RouterDiagnosticCodes.routerQueueOverflow);
      await harness.router.flush();

      final retry = harness.router.receive(_event(seq: 3, eventId: 'e2'));
      expect(retry.status, RouterIngressStatus.duplicate);
      expect(harness.router.metrics.droppedDuplicate, 1);
    });

    test('event id deduplication is isolated between sessions', () async {
      final harness = _Harness.create(
        nodes: [_source('a'), _sink('b')],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');
      harness.router.openSession('s2');

      expect(
        harness.router
            .receive(_event(sid: 's1', seq: 1, eventId: 'shared'))
            .status,
        RouterIngressStatus.accepted,
      );
      expect(
        harness.router
            .receive(_event(sid: 's2', seq: 1, eventId: 'shared'))
            .status,
        RouterIngressStatus.accepted,
      );

      await harness.router.flush();
      final delivered = harness
          .node('b')
          .received
          .cast<EventPacket>()
          .map((packet) => '${packet.sid}:${packet.seq}')
          .toList();
      expect(delivered, <String>['s1:1', 's2:1']);
    });
  });

  group('R4-07 publishEvent', () {
    test('stamps the core source, epoch, sequence and TTL', () async {
      final harness = _Harness.create(
        nodes: [
          _sink('ui', supportedEvents: <String>{EventKinds.toolStatus}),
        ],
      );
      harness.router.openSession('s1');

      final published = harness.router.publishEvent(
        _event(
          sid: 's1',
          src: 'forged',
          kind: EventKinds.toolStatus,
          epoch: 7,
          seq: 0,
          ttl: 0,
          payload: const <String, Object?>{'state': 'running'},
        ),
      );

      expect(published, isTrue);
      await harness.router.flush();
      final received = harness.node('ui').received.single as EventPacket;
      expect(received.src, routerSourceId);
      expect(received.epoch, 0);
      expect(received.seq, 1);
      expect(received.ttl, 16);
    });

    test('returns false when no input accepts the event', () async {
      final harness = _Harness.create(nodes: [_source('a')]);
      harness.router.openSession('s1');

      expect(
        harness.router.publishEvent(
          _event(
            sid: 's1',
            kind: EventKinds.toolStatus,
            payload: const <String, Object?>{'state': 'running'},
          ),
        ),
        isFalse,
      );
      expect(harness.router.metrics.droppedUnrouted, 1);
    });

    test('rejects an invalid packet instead of throwing', () async {
      final harness = _Harness.create(
        nodes: [
          _sink('ui', supportedEvents: <String>{EventKinds.toolStatus}),
        ],
      );
      harness.router.openSession('s1');

      final invalid = EventPacket(
        sid: 's1',
        ttl: 5,
        epoch: 0,
        seq: 1,
        ts: -1,
        src: 'x',
        kind: EventKinds.toolStatus,
      );

      expect(harness.router.publishEvent(invalid), isFalse);
      expect(harness.sink.hasCode(RouterDiagnosticCodes.invalidPacket), isTrue);
      expect(harness.node('ui').received, isEmpty);
    });

    test('returns false when the only input queue overflows', () async {
      final gate = Completer<void>();
      final harness = _Harness.create(
        nodes: [
          _sink(
            'ui',
            supportedEvents: <String>{EventKinds.toolStatus},
            execution: NodeExecution(
              queueSize: 1,
              overflowPolicy: QueueOverflowPolicy.dropNewest,
            ),
            handler: (packet, session) => gate.future,
          ),
        ],
      );
      harness.router.openSession('s1');

      EventPacket status(int n) => _event(
        sid: 's1',
        kind: EventKinds.toolStatus,
        payload: <String, Object?>{'state': 'running', 'n': n},
      );

      expect(harness.router.publishEvent(status(1)), isTrue);
      expect(harness.router.publishEvent(status(2)), isFalse);

      gate.complete();
      await harness.router.flush();
      expect(harness.node('ui').received, hasLength(1));
    });

    test('re-entrant publication is queued and does not deadlock', () async {
      late Router router;
      var republished = false;
      final node = _sink(
        'ui',
        supportedEvents: <String>{EventKinds.toolStatus},
        handler: (packet, session) async {
          if (republished) return;
          republished = true;
          expect(
            router.publishEvent(
              _event(
                sid: 's1',
                kind: EventKinds.toolStatus,
                payload: const <String, Object?>{'state': 'again'},
              ),
            ),
            isTrue,
          );
        },
      );
      final harness = _Harness.create(nodes: [node]);
      router = harness.router;
      router.openSession('s1');

      expect(
        router.publishEvent(
          _event(
            sid: 's1',
            kind: EventKinds.toolStatus,
            payload: const <String, Object?>{'state': 'first'},
          ),
        ),
        isTrue,
      );
      await router.flush();

      expect(node.received, hasLength(2));
    });
  });

  group('exception-safe session cleanup (R5-04)', () {
    test(
      'a throwing session disposer still cancels, purges and gates reopen',
      () async {
        final gate = Completer<void>();
        final started = Completer<void>();
        final registry = AiuiRegistryImpl(logChains: false);
        registry.registerStandardSessionService<ContextBuilder>(
          (session) => _ThrowingDisposeBuilder(session.sid),
        );
        registry.registerStandardService<TaskStore>(() => InMemoryTaskStore());
        registry.freeze();
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              handler: (packet, session) async {
                if (!started.isCompleted) started.complete();
                await gate.future;
              },
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
          services: registry.services,
        );
        final router = harness.router;
        router.openSession('s1');
        router.receive(_event(seq: 1));
        await started.future;

        await expectLater(
          () async => router.closeSession('s1'),
          throwsA(isA<AiuiLifecycleException>()),
        );

        expect(
          () => router.openSession('s1'),
          throwsStateError,
          reason:
              'the draining gate must be entered despite the dispose failure',
        );
        expect(router.session('s1'), isNull);
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.sessionCloseFailed),
          isTrue,
        );

        gate.complete();
        await router.waitForSessionDrain('s1');
        final replacement = router.openSession('s1');
        expect(replacement, isNotNull);
        await expectLater(
          () async => router.closeSession('s1'),
          throwsA(isA<AiuiLifecycleException>()),
        );
      },
    );

    test(
      'a failed open leaves no partial session and preserves the error',
      () async {
        final registry = AiuiRegistryImpl(logChains: false);
        registry.registerStandardSessionService<ContextBuilder>(
          (session) => throw StateError('factory boom'),
        );
        registry.registerStandardService<TaskStore>(() => InMemoryTaskStore());
        registry.freeze();
        final harness = _Harness.create(
          nodes: [_source('a'), _sink('b')],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
          services: registry.services,
        );
        final router = harness.router;

        await expectLater(
          () async => router.openSession('s1'),
          throwsA(
            isA<StateError>().having(
              (error) => error.message,
              'message',
              'factory boom',
            ),
          ),
        );
        expect(router.session('s1'), isNull);
        await expectLater(
          () async => router.openSession('s1'),
          throwsA(isA<StateError>()),
          reason: 'the rollback must not leave a partial/cached session',
        );
      },
    );
  });

  group('node execution semantics (SPEC 6.1, 13)', () {
    test('an optional node failure is a non-fatal session.error and other '
        'deliveries continue', () async {
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink('b', handler: _throwing()),
          _sink('c'),
        ],
        links: const [
          _Link('a', 'event_out', 'b', 'event_in'),
          _Link('a', 'event_out', 'c', 'event_in'),
        ],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1, turnId: 't1', responseId: 'r1'));
      await harness.router.flush();

      final error = harness.publishedErrors().single;
      final payload = _Harness.payload(error);
      expect(error.src, routerSourceId);
      expect(payload['fatal'], isFalse);
      expect(payload['code'], RouterDiagnosticCodes.nodeError);
      expect(payload['node_id'], 'b');
      expect(payload['node_kind'], 'kind_b');
      expect(payload['port'], 'event_in');
      expect(payload['attempts'], 1);
      // Only the failure type is exposed: exception text can carry user
      // content or secrets (SPEC 13).
      expect(payload['text'], contains('StateError'));
      expect(payload['text'], isNot(contains('fake failure')));
      // The report keeps the correlation of the packet that failed: the
      // dialogue identifiers in the envelope, the cause in the
      // payload (SPEC 5).
      expect(error.turnId, 't1');
      expect(error.responseId, 'r1');
      expect(payload['seq'], 1);

      // The router survives and every other branch keeps working.
      expect(harness.router.metrics.nodeErrors, 1);
      expect(harness.router.metrics.nodeOperationFailures, 1);
      expect(harness.router.isIdle, isTrue);
      expect(
        harness
            .received('b', filter: EventKinds.sessionError)
            .map((packet) => packet.seq)
            .toList(),
        <int>[1],
      );
      expect(
        harness
            .received('c', filter: EventKinds.sessionError)
            .map((packet) => packet.seq)
            .toList(),
        <int>[1],
      );
      // The published report also reaches the other declared inputs.
      expect(harness.errorsFor('c'), hasLength(1));
    });

    test('a required node failure is a fatal session.error', () async {
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            execution: NodeExecution(required: true),
            handler: _throwing(),
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      await harness.router.flush();

      final payload = _Harness.payload(harness.publishedErrors().single);
      expect(payload['fatal'], isTrue);
      expect(payload['code'], RouterDiagnosticCodes.nodeError);
      expect(payload['node_id'], 'b');
      // A required failure never takes the router or the session down
      // (SPEC 13): the session stays open and the next packet is
      // still delivered and handled without another report.
      expect(harness.router.session('s1'), isNotNull);
      harness.router.receive(_event(seq: 2));
      await harness.router.flush();
      expect(
        harness
            .received('b', filter: EventKinds.sessionError)
            .map((packet) => packet.seq)
            .toList(),
        <int>[1, 2],
      );
      expect(harness.publishedErrors(), hasLength(1));
    });

    test('a timeout bounds one operation, the pump continues, and the late '
        'outcome of the abandoned operation is ignored', () async {
      final release = Completer<void>();
      var invocations = 0;
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            execution: NodeExecution(timeout: const Duration(milliseconds: 5)),
            handler: (packet, session) async {
              if (packet.kind == EventKinds.sessionError) return;
              if (invocations++ == 0) {
                await release.future;
                // The abandoned operation fails late: the router must not
                // let that outcome reach the session (SPEC 6.1).
                throw StateError('late failure of abandoned work');
              }
            },
          ),
          _sink('c'),
        ],
        links: const [
          _Link('a', 'event_out', 'b', 'event_in'),
          _Link('a', 'event_out', 'c', 'event_in'),
        ],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      await _waitFor(
        () => harness.router.metrics.nodeTimeouts == 1,
        step: _tick,
      );

      // The branch pump was not left stuck: the same input handles the
      // next packet while the abandoned operation still runs,
      // and another branch is unaffected.
      harness.router.receive(_event(seq: 2));
      await harness.router.flush();

      expect(harness.router.metrics.nodeTimeouts, 1);
      expect(harness.router.metrics.nodeOperationFailures, 1);
      expect(
        harness
            .received('b', filter: EventKinds.sessionError)
            .map((packet) => packet.seq)
            .toList(),
        <int>[1, 2],
      );
      expect(
        harness
            .received('c', filter: EventKinds.sessionError)
            .map((packet) => packet.seq)
            .toList(),
        <int>[1, 2],
      );
      expect(harness.sink.hasCode(RouterDiagnosticCodes.nodeTimeout), isTrue);
      expect(harness.router.isIdle, isTrue);

      // One report for the one failed operation, naming the timeout cause.
      final errors = harness.publishedErrors();
      expect(errors, hasLength(1));
      expect(
        _Harness.payload(errors.single)['code'],
        RouterDiagnosticCodes.nodeTimeout,
      );
      expect(_Harness.payload(errors.single)['fatal'], isFalse);

      // Letting the abandoned work fail adds no further report: its late
      // outcome is ignored (SPEC 6.1).
      release.complete();
      await harness.router.flush();
      expect(harness.publishedErrors(), hasLength(1));
      expect(harness.router.metrics.nodeErrors, 0);
    });

    test(
      'retry succeeds on the second attempt and reports no failure',
      () async {
        var calls = 0;
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              execution: NodeExecution(
                retry: RetryPolicy(
                  maxAttempts: 3,
                  initialDelay: const Duration(milliseconds: 2),
                  backoffFactor: 2.0,
                ),
              ),
              handler: (packet, session) async {
                calls++;
                if (calls == 1) throw StateError('transient');
              },
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1));
        await harness.router.flush();

        expect(calls, 2);
        expect(harness.router.metrics.nodeRetries, 1);
        expect(harness.router.metrics.nodeOperationFailures, 0);
        // A retry re-invokes the handler with the SAME packet; the input
        // queue is never fed a second copy of it (SPEC 6.1).
        expect(harness.router.metrics.delivered, 1);
        expect(harness.router.metrics.handled, 1);
        expect(harness.node('b').received, hasLength(2));
        expect(
          identical(
            harness.node('b').received[0],
            harness.node('b').received[1],
          ),
          isTrue,
        );
        expect(harness.publishedErrors(), isEmpty);
        expect(
          harness.sink.diagnostics
              .where((item) => item.code == RouterDiagnosticCodes.nodeRetry)
              .single
              .message,
          contains('attempt 2 of 3'),
        );
      },
    );

    test('an exhausted retry policy ends in the failure path', () async {
      var calls = 0;
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            execution: NodeExecution(
              required: true,
              retry: RetryPolicy(maxAttempts: 3),
            ),
            handler: (packet, session) async {
              if (packet.kind == EventKinds.sessionError) return;
              calls++;
              throw StateError('persistent');
            },
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      await harness.router.flush();

      expect(calls, 3);
      expect(harness.router.metrics.nodeRetries, 2);
      expect(harness.router.metrics.nodeErrors, 3);
      expect(harness.router.metrics.nodeOperationFailures, 1);
      final payload = _Harness.payload(harness.publishedErrors().single);
      expect(payload['fatal'], isTrue);
      expect(payload['attempts'], 3);
    });

    test('the default policy never retries a failed operation', () async {
      var calls = 0;
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            handler: (packet, session) async {
              if (packet.kind == EventKinds.sessionError) return;
              calls++;
              throw StateError('boom');
            },
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      await harness.router.flush();

      expect(calls, 1);
      expect(harness.router.metrics.nodeRetries, 0);
      expect(harness.sink.hasCode(RouterDiagnosticCodes.nodeRetry), isFalse);
    });

    test('a failed operation hands the packet to its fallback input', () async {
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            execution: NodeExecution(fallbackNodeId: 'fb'),
            handler: _throwing(),
          ),
          _sink('fb'),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 7, eventId: 'e1'));
      await harness.router.flush();

      // One hop: the fallback receives the packet, with one additional ttl
      // deduction for that hop (A-12) and its correlation intact.
      final handed =
          harness.received('fb', filter: EventKinds.sessionError).single
              as EventPacket;
      expect(handed.kind, 'text.delta');
      expect(handed.seq, 7);
      expect(handed.eventId, 'e1');
      expect(handed.src, 'a');
      expect(handed.ttl, 3);
      expect(harness.router.metrics.nodeFallbacks, 1);
      expect(harness.router.metrics.nodeOperationFailures, 1);
      // The route survived, so the session is not errored.
      expect(harness.publishedErrors(), isEmpty);
      expect(
        harness.sink.diagnostics
            .where((item) => item.code == RouterDiagnosticCodes.nodeFallback)
            .single
            .message,
        contains('fb.event_in'),
      );
    });

    test(
      'a fallback that fails too is reported once, without looping',
      () async {
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              execution: NodeExecution(fallbackNodeId: 'fb'),
              handler: _throwing(),
            ),
            _sink(
              'fb',
              // The fallback points back at the failing node: the visited set
              // must stop the chain.
              execution: NodeExecution(fallbackNodeId: 'b'),
              handler: _throwing(),
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1));
        await harness.router.flush();

        expect(
          harness.received('fb', filter: EventKinds.sessionError),
          hasLength(1),
        );
        expect(harness.router.metrics.nodeFallbacks, 1);
        expect(
          harness.router.metrics.nodeOperationFailures,
          2,
          reason: 'the primary failure and the fallback failure are counted',
        );
        expect(
          harness.sink.diagnostics
              .where(
                (item) =>
                    item.code == RouterDiagnosticCodes.nodeFallbackUnavailable,
              )
              .single
              .message,
          contains('fallback loop'),
        );
        // The report names the node that finally failed, once.
        final payload = _Harness.payload(harness.publishedErrors().single);
        expect(payload['node_id'], 'fb');
      },
    );

    test('an unknown fallback node is reported as a failure', () async {
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            execution: NodeExecution(fallbackNodeId: 'ghost'),
            handler: _throwing(),
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      await harness.router.flush();

      expect(
        harness.sink.diagnostics
            .where(
              (item) =>
                  item.code == RouterDiagnosticCodes.nodeFallbackUnavailable,
            )
            .single
            .message,
        contains('not a node of the graph'),
      );
      expect(harness.router.metrics.nodeFallbacks, 0);
      final payload = _Harness.payload(harness.publishedErrors().single);
      expect(payload['fatal'], isFalse);
      expect(payload['node_id'], 'b');
    });

    test(
      'a fallback without an input of the packet type reports the failure',
      () async {
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              execution: NodeExecution(fallbackNodeId: 'audio'),
              handler: _throwing(),
            ),
            _FakeNode(
              id: 'audio',
              inputs: <PortSpec>[PortSpec('audio_in', PortType.audio)],
              outputs: const <PortSpec>[],
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1));
        await harness.router.flush();

        expect(
          harness.sink.diagnostics
              .where(
                (item) =>
                    item.code == RouterDiagnosticCodes.nodeFallbackUnavailable,
              )
              .single
              .message,
          contains('no "event" input'),
        );
        final payload = _Harness.payload(harness.publishedErrors().single);
        expect(payload['node_id'], 'b');
      },
    );

    test('an internal event kind is not handed to a fallback that '
        'does not declare it', () async {
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            supportedEvents: <String>{EventKinds.toolResult},
            execution: NodeExecution(fallbackNodeId: 'fb'),
            handler: _throwing(),
          ),
          _sink('fb'),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1, kind: EventKinds.toolResult));
      await harness.router.flush();

      expect(harness.received('fb', filter: EventKinds.sessionError), isEmpty);
      expect(
        harness.sink.diagnostics
            .where(
              (item) =>
                  item.code == RouterDiagnosticCodes.nodeFallbackUnavailable,
            )
            .single
            .message,
        contains('does not declare the internal kind'),
      );
      final payload = _Harness.payload(harness.publishedErrors().single);
      expect(payload['node_id'], 'b');
    });

    test(
      'a fallback with two matching inputs receives the packet once',
      () async {
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              execution: NodeExecution(fallbackNodeId: 'fb'),
              handler: _throwing(),
            ),
            _FakeNode(
              id: 'fb',
              inputs: <PortSpec>[
                PortSpec('event_a', PortType.event),
                PortSpec('event_b', PortType.event),
              ],
              outputs: const <PortSpec>[],
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1));
        await harness.router.flush();

        // One fallback hop means one delivery into the first matching input,
        // not a copy per input of the same type (SPEC 6.1).
        expect(
          harness.received('fb', filter: EventKinds.sessionError),
          hasLength(1),
        );
        expect(harness.router.metrics.nodeFallbacks, 1);
        expect(harness.publishedErrors(), isEmpty);
      },
    );

    test(
      'a node that also fails on session.error is not fed another report',
      () async {
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink('b', handler: _alwaysFails),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1));
        await harness.router.flush();

        // One report is delivered; the failure while handling it must not
        // amplify into a second one (SPEC 13).
        expect(harness.errorsFor('b'), hasLength(1));
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.sessionErrorSuppressed),
          isTrue,
        );
        expect(harness.router.metrics.nodeOperationFailures, 2);
        expect(harness.router.isIdle, isTrue);
      },
    );

    test(
      'a failure report that no input can take is recorded as lost',
      () async {
        final release = Completer<void>();
        var blocked = false;
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            // One slot, strict rejection, and the handler is busy with the
            // first packet: nothing can accept a report for the second.
            _sink(
              'b',
              execution: NodeExecution(
                queueSize: 1,
                overflowPolicy: QueueOverflowPolicy.reject,
              ),
              handler: (packet, session) async {
                if (packet.kind == EventKinds.sessionError) return;
                if (!blocked) {
                  blocked = true;
                  await release.future;
                  throw StateError('no room to report me');
                }
              },
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1, eventId: 'e1'));
        await _waitFor(() => blocked);
        harness.router.receive(_event(seq: 2, eventId: 'e2'));
        release.complete();
        await harness.router.flush();

        expect(harness.router.metrics.nodeOperationFailures, 1);
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.sessionErrorUndelivered),
          isTrue,
          reason: 'the report was lost, and that must be stated',
        );
        expect(harness.errorsFor('b'), isEmpty);
      },
    );

    test('a failure of a superseded epoch is dropped, not reported', () async {
      final release = Completer<void>();
      var started = false;
      final harness = _Harness.create(
        nodes: [
          _source('a'),
          _sink(
            'b',
            handler: (packet, session) async {
              if (!started) {
                started = true;
                await release.future;
                throw StateError('interrupted work');
              }
            },
          ),
        ],
        links: const [_Link('a', 'event_out', 'b', 'event_in')],
      );
      final session = harness.router.openSession('s1');

      harness.router.receive(_event(seq: 1));
      await _waitFor(() => started);
      // Barge-in supersedes the epoch while the operation runs.
      harness.router.receive(
        _event(seq: 2, kind: EventKinds.cancel, eventId: 'c1'),
      );
      release.complete();
      await harness.router.flush();

      expect(session.epoch, 1);
      expect(harness.router.metrics.nodeOperationFailures, 1);
      expect(harness.sink.hasCode(RouterDiagnosticCodes.staleEpoch), isTrue);
      expect(harness.publishedErrors(), isEmpty);
    });

    test(
      'a failure whose session closed during the operation stays a diagnostic',
      () async {
        final release = Completer<void>();
        var started = false;
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              handler: (packet, session) async {
                if (!started) {
                  started = true;
                  await release.future;
                  throw StateError('failed after close');
                }
              },
            ),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        final router = harness.router;
        router.openSession('s1');

        router.receive(_event(seq: 1));
        await _waitFor(() => started);
        expect(router.closeSession('s1'), isTrue);
        release.complete();
        await router.flush();

        expect(router.metrics.nodeOperationFailures, 1);
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.sessionErrorSuppressed),
          isTrue,
        );
        // The abandoned operation stopped being counted as a handler, so the
        // reopen gate is released (step2-review R2).
        await router.waitForSessionDrain('s1');
        expect(router.openSession('s1'), isNotNull);
      },
    );

    test(
      'an audio operation is bounded by the timeout and failed like an event',
      () async {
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
              execution: NodeExecution(
                timeout: const Duration(milliseconds: 5),
                required: true,
              ),
              handler: (packet, session) => Completer<void>().future,
            ),
            // A UI node receives the report: an audio-only graph has
            // no event input to deliver it to.
            _sink('ui'),
          ],
          links: const [_Link('snd', 'audio_out', 'qwen', 'audio_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(
          _audioStart(src: 'snd', descriptor: _descriptor()),
        );
        await _waitFor(
          () => harness.router.metrics.nodeTimeouts == 1,
          step: _tick,
        );

        final errors = harness.publishedErrors();
        expect(errors, hasLength(1));
        final payload = _Harness.payload(errors.single);
        expect(payload['fatal'], isTrue);
        expect(payload['code'], RouterDiagnosticCodes.nodeTimeout);
        expect(payload['node_id'], 'qwen');
        expect(payload['text'], contains('timeout'));
      },
    );

    test(
      'a non-positive timeout abandons the operation instead of ignoring it',
      () async {
        final harness = _Harness.create(
          nodes: [
            _source('a'),
            _sink(
              'b',
              execution: NodeExecution(timeout: Duration.zero),
              handler: (packet, session) {
                // The handler never completes: a limit of zero
                // can never be met, and the report itself must not
                // hang the branch again.
                if (packet.kind == EventKinds.sessionError) {
                  return Future<void>.value();
                }
                return Completer<void>().future;
              },
            ),
            _sink('ui'),
          ],
          links: const [_Link('a', 'event_out', 'b', 'event_in')],
        );
        harness.router.openSession('s1');

        harness.router.receive(_event(seq: 1));
        await harness.router.flush();

        // A limit of zero can never be met: the operation is abandoned and
        // reported, never treated as silently unbounded (SPEC 6.1).
        expect(harness.router.metrics.nodeTimeouts, 1);
        expect(harness.router.metrics.nodeOperationFailures, 1);
        final payload = _Harness.payload(harness.publishedErrors().single);
        expect(payload['code'], RouterDiagnosticCodes.nodeTimeout);
      },
    );
  });

  group('standard node output seam (HostedNode)', () {
    test(
      'emission reaches the router with the node id and output port',
      () async {
        final hosted = _HostedNode(
          id: 'chat',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
        );
        final sink = _sink('sink');
        final router = Router(
          graph: _buildGraph(
            <Node>[hosted, sink],
            const <_Link>[_Link('chat', 'event_out', 'sink', 'event_in')],
          ),
          nodeProvider: (id) => id == 'chat' ? hosted : sink,
        );
        router.openSession('s1');

        expect(hosted.bindCount, 1, reason: 'the router binds the host once');
        hosted.host!.emit(_event(src: 'forged'), fromPort: 'event_out');
        await router.flush();

        final delivered = sink.received.whereType<EventPacket>().single;
        expect(delivered.src, 'chat', reason: 'the host stamps the node id');
        expect(delivered.kind, EventKinds.textDelta);
        expect(router.metrics.accepted, 1);

        hosted.host!.emit(_event(), fromPort: 'missing');
        await router.flush();
        expect(router.metrics.rejectedUnknownPort, 1);
        expect(sink.received, hasLength(1));

        router.closeSession('s1');
      },
    );

    test('emitted packets pass through the regular ingress checks', () async {
      final hosted = _HostedNode(
        id: 'chat',
        outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
      );
      final sink = _sink('sink');
      final router = Router(
        graph: _buildGraph(
          <Node>[hosted, sink],
          const <_Link>[_Link('chat', 'event_out', 'sink', 'event_in')],
        ),
        nodeProvider: (id) => id == 'chat' ? hosted : sink,
      );
      router.openSession('s1');

      hosted.host!.emit(_event(ttl: 0), fromPort: 'event_out');
      await router.flush();

      expect(sink.received, isEmpty);
      expect(router.metrics.droppedTtl, 1);

      router.closeSession('s1');
    });

    test('a node without the capability is unaffected', () async {
      final source = _source('plain');
      final sink = _sink('sink');
      final router = Router(
        graph: _buildGraph(
          <Node>[source, sink],
          const <_Link>[_Link('plain', 'event_out', 'sink', 'event_in')],
        ),
        nodeProvider: (id) => id == 'plain' ? source : sink,
      );
      router.openSession('s1');

      expect(source, isNot(isA<HostedNode>()));
      router.receive(_event(src: 'plain'));
      await router.flush();

      expect(sink.received.single.src, 'plain');
      router.closeSession('s1');
    });
  });
}

/// Handler factory: throws once for the first packet that is not a
/// `session.error` report, then succeeds.
Future<void> Function(Packet, SessionHandle) _throwing() {
  var failed = false;
  return (packet, session) async {
    if (packet.kind == EventKinds.sessionError) return;
    if (!failed) {
      failed = true;
      throw StateError('fake failure');
    }
  };
}

/// Handler that fails for every packet it receives, reports included.
Future<void> Function(Packet, SessionHandle) get _alwaysFails =>
    (packet, session) async {
      throw StateError('always failing');
    };

/// Shortest pause that lets a real timer (a node timeout) elapse.
const Duration _tick = Duration(milliseconds: 2);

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
