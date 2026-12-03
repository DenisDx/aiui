/// The aiui router: packet queue, session registry, primary checks, cancel,
/// epoch handling and bounded per-input delivery (SPEC 6.3, SPEC 15 step 2).
library;

import 'dart:async';
import 'dart:collection';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../graph/graph.dart';
import 'diagnostics.dart';
import 'session.dart';

/// Source id of packets the router produces itself.
const String routerSourceId = 'router';

/// Returns the current time in milliseconds.
typedef RouterClock = int Function();

int _systemClock() => DateTime.now().millisecondsSinceEpoch;

/// Router configuration.
///
/// Every queue is bounded (SPEC 13). The router queue bounds the arrival
/// stage; node input queues use each node's [NodeExecution].
final class RouterConfig {
  const RouterConfig._({
    required this.queueSize,
    required this.queueOverflowPolicy,
    required this.dedupCacheSize,
    required this.defaultTtl,
  });

  /// Creates a router configuration.
  ///
  /// Throws [ArgumentError] when a bound is not positive.
  factory RouterConfig({
    int queueSize = 1024,
    QueueOverflowPolicy queueOverflowPolicy = QueueOverflowPolicy.dropOldest,
    int dedupCacheSize = 256,
    int defaultTtl = 16,
  }) {
    if (queueSize <= 0) {
      throw ArgumentError.value(
        queueSize,
        'queueSize',
        'unbounded queues are forbidden (SPEC 6.1)',
      );
    }
    if (dedupCacheSize <= 0) {
      throw ArgumentError.value(
        dedupCacheSize,
        'dedupCacheSize',
        'the deduplication cache must be bounded and non-empty',
      );
    }
    if (defaultTtl <= 0) {
      throw ArgumentError.value(
        defaultTtl,
        'defaultTtl',
        'router-generated packets need at least one hop',
      );
    }
    return RouterConfig._(
      queueSize: queueSize,
      queueOverflowPolicy: queueOverflowPolicy,
      dedupCacheSize: dedupCacheSize,
      defaultTtl: defaultTtl,
    );
  }

  /// Bound of the router arrival queue.
  final int queueSize;

  /// What happens when the router arrival queue is full.
  final QueueOverflowPolicy queueOverflowPolicy;

  /// Bound of the per-session event-id deduplication cache.
  final int dedupCacheSize;

  /// TTL of packets the router produces itself (`response.cancelled`).
  final int defaultTtl;
}

/// Outcome of handing one packet to the router.
enum RouterIngressStatus {
  /// Accepted into the router queue.
  accepted,

  /// A `cancel` command was executed immediately (SPEC 6.3.3).
  cancelled,

  /// A duplicate event id (or a repeated cancel) was ignored.
  duplicate,

  /// The packet was valid but dropped (unknown session, stale epoch, ttl
  /// exhausted, queue overflow).
  dropped,

  /// The packet violated a rule and was rejected before queueing.
  rejected,
}

/// Result of [Router.receive].
final class RouterIngressResult {
  /// Creates an ingress result.
  const RouterIngressResult(this.status, this.reason);

  /// What happened to the packet.
  final RouterIngressStatus status;

  /// Stable diagnostic code of the decision, or `null` when accepted.
  final String? reason;

  @override
  String toString() => '${status.name}${reason == null ? '' : ': $reason'}';
}

/// Immutable snapshot of router counters (SPEC 13).
final class RouterMetrics {
  /// Creates a metrics snapshot.
  const RouterMetrics({
    required this.received,
    required this.accepted,
    required this.cancelled,
    required this.delivered,
    required this.handled,
    required this.droppedUnknownSid,
    required this.droppedStale,
    required this.droppedTtl,
    required this.droppedDuplicate,
    required this.droppedUnrouted,
    required this.rejectedInvalid,
    required this.rejectedUnknownType,
    required this.rejectedUnknownSource,
    required this.rejectedUnknownPort,
    required this.overflowDropped,
    required this.overflowRejected,
    required this.routerQueueDropped,
    required this.purgedOnCancel,
    required this.purgedOnSessionClose,
    required this.nodeErrors,
    required this.queueDepth,
    required this.inputQueueDepth,
  });

  /// Packets presented to [Router.receive].
  final int received;

  /// Packets accepted into the router queue.
  final int accepted;

  /// Cancel commands executed.
  final int cancelled;

  /// Packets enqueued into at least one node input.
  final int delivered;

  /// Node handlers that completed (including handlers that ignored a packet).
  final int handled;

  /// Packets dropped because the session is unknown or closed.
  final int droppedUnknownSid;

  /// Packets dropped because their epoch is stale.
  final int droppedStale;

  /// Packets dropped because `ttl` reached zero.
  final int droppedTtl;

  /// Events dropped as duplicate event ids.
  final int droppedDuplicate;

  /// Packets with no subscribed destination.
  final int droppedUnrouted;

  /// Packets rejected by the generated schema validator.
  final int rejectedInvalid;

  /// Packets rejected because the type is not `audio` or `event`.
  final int rejectedUnknownType;

  /// Packets rejected because `src` is not a graph node.
  final int rejectedUnknownSource;

  /// Packets rejected because the source output does not exist or its type
  /// does not match.
  final int rejectedUnknownPort;

  /// Packets dropped from a node input by `dropOldest`/`dropNewest`.
  final int overflowDropped;

  /// Packets rejected from a node input by [QueueOverflowPolicy.reject].
  final int overflowRejected;

  /// Packets dropped by the router arrival queue.
  final int routerQueueDropped;

  /// Packets purged from queues by `cancel`.
  final int purgedOnCancel;

  /// Packets purged from queues by closing a session.
  final int purgedOnSessionClose;

  /// Node handler failures.
  final int nodeErrors;

  /// Current router arrival queue depth.
  final int queueDepth;

  /// Current total depth of node input queues.
  final int inputQueueDepth;
}

/// State of one node in the running graph.
final class _NodeRuntime {
  _NodeRuntime(this.node);

  final Node node;
  final Map<String, _InputChannel> inputs = <String, _InputChannel>{};

  int get inputDepth {
    var depth = 0;
    for (final channel in inputs.values) {
      depth += channel.depth;
    }
    return depth;
  }
}

/// One packet queued at the router arrival stage.
final class _QueuedIngress {
  const _QueuedIngress(this.packet, this.fromPort);

  final Packet packet;
  final String? fromPort;
}

/// One packet queued for a node input.
final class _Delivery {
  const _Delivery(this.session, this.packet);

  final RouterSession session;
  final Packet packet;
}

/// Result of offering a value to a bounded queue.
enum _OfferOutcome { accepted, replacedOldest, droppedNewest, rejected }

/// A bounded FIFO queue with an overflow policy.
final class _BoundedQueue<T> {
  _BoundedQueue({required this.capacity, required this.policy})
    : assert(capacity > 0);

  final int capacity;
  final QueueOverflowPolicy policy;
  final ListQueue<T> _items = ListQueue<T>();

  int get length => _items.length;
  bool get isEmpty => _items.isEmpty;
  bool get isNotEmpty => _items.isNotEmpty;

  /// Adds [item]; returns what happened at the bound.
  _OfferOutcome offer(T item) {
    if (_items.length < capacity) {
      _items.add(item);
      return _OfferOutcome.accepted;
    }
    switch (policy) {
      case QueueOverflowPolicy.dropOldest:
        _items.removeFirst();
        _items.add(item);
        return _OfferOutcome.replacedOldest;
      case QueueOverflowPolicy.dropNewest:
        return _OfferOutcome.droppedNewest;
      case QueueOverflowPolicy.reject:
        return _OfferOutcome.rejected;
    }
  }

  T removeFirst() => _items.removeFirst();

  /// Removes matching items and returns how many were removed.
  int removeWhere(bool Function(T item) test) {
    final before = _items.length;
    _items.removeWhere(test);
    return before - _items.length;
  }
}

/// One node input branch: its own bounded queue and its own sequential pump.
final class _InputChannel {
  _InputChannel({
    required this.router,
    required this.node,
    required this.port,
    required this.queue,
  });

  final Router router;
  final Node node;
  final PortSpec port;
  final _BoundedQueue<_Delivery> queue;
  bool _pumping = false;

  int get depth => queue.length;

  /// Offers [delivery] and starts the pump when it was enqueued.
  _OfferOutcome offer(_Delivery delivery) {
    final outcome = queue.offer(delivery);
    if (outcome == _OfferOutcome.accepted ||
        outcome == _OfferOutcome.replacedOldest) {
      startIfNeeded();
    }
    return outcome;
  }

  int removeWhere(bool Function(_Delivery delivery) test) =>
      queue.removeWhere(test);

  /// Starts the branch pump when work is waiting.
  void startIfNeeded() {
    if (_pumping || queue.isEmpty) return;
    _pumping = true;
    router._beginWork();
    unawaited(_pump());
  }

  Future<void> _pump() async {
    try {
      while (queue.isNotEmpty) {
        final delivery = queue.removeFirst();
        final session = delivery.session;
        if (!session.isOpen) continue;
        if (delivery.packet.epoch < session.epoch) {
          router._recordStaleAtNode(this, delivery);
          continue;
        }
        try {
          await node.onPacket(delivery.packet, session);
          router._recordHandled();
        } catch (error) {
          router._recordNodeError(this, delivery, error);
        }
      }
    } finally {
      _pumping = false;
      router._endWork();
    }
  }
}

/// The aiui router runtime.
///
/// The router owns the session registry, the arrival queue, the primary check
/// (before queueing), immediate `cancel` handling, epoch adoption and stale
/// drops, `ttl` decrement per forwarding hop, event-id deduplication and the
/// bounded per-input delivery queues of the graph nodes.
///
/// The router loop does not await node handlers: delivery only enqueues into
/// a node input branch, and each branch is processed by its own sequential
/// pump, so a slow branch never blocks the router or another branch
/// (SPEC 3, SPEC 6.1, SPEC 6.3.6). A node with several inputs can therefore
/// receive concurrent `onPacket` calls; a node that needs strict ordering
/// provides that serialization itself.
///
/// Decisions made here:
///
/// * an unknown or closed `sid` is dropped with a warning, never thrown: a
///   stale or foreign packet must not take the runtime down;
/// * `response.started` is the only packet that adopts a newer epoch, and
///   adoption is monotonic (a late older event never moves it back);
/// * `cancel` increments the epoch, purges old-epoch packets from the router
///   queue and from node input queues, then broadcasts `response.cancelled`
///   in the new epoch with the cancel payload reason; the cancel event itself
///   is a command and is not delivered to ordinary nodes;
/// * `ttl` is decremented when the router forwards a packet from its queue to
///   destination inputs, so a looping packet loses one per hop (A-12);
/// * event ids are recorded when an event is accepted, in a FIFO-bounded
///   per-session cache; an event dropped as stale or invalid is not recorded;
/// * an unknown event kind is never an error: it is routed to subscribers or
///   ignored with a debug diagnostic (SPEC 5).
final class Router {
  /// Creates a router over [graph].
  ///
  /// [nodeProvider] is called once per graph node and must return an instance
  /// whose id matches the graph node and whose ports cover the ports of the
  /// node kind descriptor. A registry-backed provider replaces the test/fake
  /// provider at SDK step 3 without changing the router shape.
  ///
  /// Throws [ArgumentError] or [StateError] when the graph, a node instance or
  /// a node kind descriptor is inconsistent: the router never silently drops
  /// an invalid wiring.
  factory Router({
    required Graph graph,
    required Node Function(String nodeId) nodeProvider,
    RouterClock? clock,
    RouterDiagnosticSink? diagnostics,
    RouterConfig? config,
  }) => Router._(
    graph: graph,
    nodeProvider: nodeProvider,
    clock: clock ?? _systemClock,
    diagnostics: diagnostics ?? const NullRouterDiagnosticSink(),
    config: config ?? RouterConfig(),
  );

  Router._({
    required Graph graph,
    required Node Function(String nodeId) nodeProvider,
    required this._clock,
    required this._diagnostics,
    required RouterConfig config,
  }) : _graph = graph,
       _config = config,
       _queue = _BoundedQueue<_QueuedIngress>(
         capacity: config.queueSize,
         policy: config.queueOverflowPolicy,
       ) {
    for (final spec in graph.nodes) {
      final descriptor = graph.kinds[spec.kind];
      if (descriptor == null) {
        throw StateError(
          'Node "${spec.id}" has kind "${spec.kind}" without a descriptor',
        );
      }
      final node = nodeProvider(spec.id);
      if (node.id != spec.id) {
        throw ArgumentError(
          'Node provider returned "${node.id}" for graph node "${spec.id}"',
        );
      }
      _checkPorts(spec.id, node.inputs, descriptor.inputs, 'input');
      _checkPorts(spec.id, node.outputs, descriptor.outputs, 'output');
      final runtime = _NodeRuntime(node);
      for (final port in node.inputs) {
        runtime.inputs[port.name] = _InputChannel(
          router: this,
          node: node,
          port: port,
          queue: _BoundedQueue<_Delivery>(
            capacity: node.execution.queueSize,
            policy: node.execution.overflowPolicy,
          ),
        );
      }
      _nodes[spec.id] = runtime;
    }
    for (final connection in graph.connections) {
      (_outputSubscribers[connection.from] ??= <GraphPortRef>[]).add(
        connection.to,
      );
    }
  }

  final Graph _graph;
  final RouterClock _clock;
  final RouterDiagnosticSink _diagnostics;
  final RouterConfig _config;
  final _BoundedQueue<_QueuedIngress> _queue;
  final Map<String, _NodeRuntime> _nodes = <String, _NodeRuntime>{};
  final Map<String, RouterSession> _sessions = <String, RouterSession>{};
  final Map<GraphPortRef, List<GraphPortRef>> _outputSubscribers =
      <GraphPortRef, List<GraphPortRef>>{};
  final _Counters _counters = _Counters();

  int _activeWork = 0;
  bool _pumpScheduled = false;
  final List<Completer<void>> _idleWaiters = <Completer<void>>[];

  static const Set<String> _internalEventKinds = <String>{
    EventKinds.toolCall,
    EventKinds.toolResult,
    EventKinds.confirmationRequired,
    EventKinds.confirmationResponse,
    EventKinds.taskStarted,
    EventKinds.taskProgress,
    EventKinds.taskCompleted,
    EventKinds.taskFailed,
  };

  /// Current counters snapshot.
  RouterMetrics get metrics => RouterMetrics(
    received: _counters.received,
    accepted: _counters.accepted,
    cancelled: _counters.cancelled,
    delivered: _counters.delivered,
    handled: _counters.handled,
    droppedUnknownSid: _counters.droppedUnknownSid,
    droppedStale: _counters.droppedStale,
    droppedTtl: _counters.droppedTtl,
    droppedDuplicate: _counters.droppedDuplicate,
    droppedUnrouted: _counters.droppedUnrouted,
    rejectedInvalid: _counters.rejectedInvalid,
    rejectedUnknownType: _counters.rejectedUnknownType,
    rejectedUnknownSource: _counters.rejectedUnknownSource,
    rejectedUnknownPort: _counters.rejectedUnknownPort,
    overflowDropped: _counters.overflowDropped,
    overflowRejected: _counters.overflowRejected,
    routerQueueDropped: _counters.routerQueueDropped,
    purgedOnCancel: _counters.purgedOnCancel,
    purgedOnSessionClose: _counters.purgedOnSessionClose,
    nodeErrors: _counters.nodeErrors,
    queueDepth: _queue.length,
    inputQueueDepth: _nodes.values.fold<int>(
      0,
      (depth, runtime) => depth + runtime.inputDepth,
    ),
  );

  /// Whether the router has no queued or running work.
  bool get isIdle => _isIdle;

  /// Opens (or reopens) a session and returns its handle.
  ///
  /// Opening an open sid returns the existing session and adopts [epoch] when
  /// it is newer. A previously closed sid starts a fresh session.
  RouterSession openSession(String sid, {int epoch = 0}) {
    final existing = _sessions[sid];
    if (existing != null && existing.isOpen) {
      existing.adoptEpoch(epoch);
      return existing;
    }
    final session = RouterSession(
      sid: sid,
      epoch: epoch,
      dedupCacheSize: _config.dedupCacheSize,
    );
    _sessions[sid] = session;
    _emit(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.sessionOpened,
      'session opened with epoch ${session.epoch}',
      session: session,
    );
    return session;
  }

  /// Returns the open session with [sid], or `null`.
  RouterSession? session(String sid) {
    final session = _sessions[sid];
    if (session == null || !session.isOpen) return null;
    return session;
  }

  /// Snapshots of the currently open sessions.
  List<RouterSession> get sessions =>
      List<RouterSession>.unmodifiable(_sessions.values);

  /// Closes [sid] and purges its queued packets.
  ///
  /// A node handler that is already running is not cancelled; it observes a
  /// closed session and must discard its result. Queued packets of the
  /// session are removed from the router queue and from node input queues.
  ///
  /// Returns `false` when no open session has this id.
  bool closeSession(String sid) {
    final session = _sessions.remove(sid);
    if (session == null) return false;
    session.markClosed();
    var purged = 0;
    final before = _queue.length;
    _queue.removeWhere((entry) => entry.packet.sid == sid);
    purged += before - _queue.length;
    for (final runtime in _nodes.values) {
      for (final channel in runtime.inputs.values) {
        purged += channel.removeWhere(
          (delivery) => delivery.session.sid == sid,
        );
      }
    }
    _counters.purgedOnSessionClose += purged;
    _emit(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.sessionClosed,
      'session closed',
      session: session,
    );
    _maybeCompleteIdle();
    return true;
  }

  /// Performs the primary check on arrival and queues or executes [packet].
  ///
  /// This method never awaits: validity, the session, `ttl`, deduplication,
  /// `cancel` and epoch adoption happen synchronously here, before the packet
  /// enters the queue (SPEC 6.3.2). Delivery runs asynchronously; use [flush]
  /// to await it in tests and in shutdown paths.
  ///
  /// [fromPort] names the source output. When omitted, the packet is routed
  /// along every output of `packet.src` whose base type equals `packet.type`
  /// (the Stage 1 nodes declare one output per type).
  RouterIngressResult receive(Packet packet, {String? fromPort}) {
    _counters.received++;

    final type = packet.type;
    if (type != 'audio' && type != 'event') {
      _counters.rejectedUnknownType++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.unknownType,
        'packet type "${type.isEmpty ? '<empty>' : type}" is not audio or event',
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.rejected,
        RouterDiagnosticCodes.unknownType,
      );
    }
    final matchesType =
        (type == 'audio' && packet is AudioPacket) ||
        (type == 'event' && packet is EventPacket);
    if (!matchesType) {
      _counters.rejectedUnknownType++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.unknownType,
        'packet type "$type" does not match the packet object',
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.rejected,
        RouterDiagnosticCodes.unknownType,
      );
    }

    if (packet.sid.isEmpty) {
      _counters.rejectedInvalid++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.invalidPacket,
        'session id must not be empty',
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.rejected,
        RouterDiagnosticCodes.invalidPacket,
      );
    }

    final session = _sessions[packet.sid];
    if (session == null || !session.isOpen) {
      _counters.droppedUnknownSid++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.unknownSid,
        'unknown or closed session',
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.dropped,
        RouterDiagnosticCodes.unknownSid,
      );
    }

    try {
      packet.validate();
    } on FormatException catch (error) {
      _counters.rejectedInvalid++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.invalidPacket,
        'packet rejected: ${error.message}',
        session: session,
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.rejected,
        RouterDiagnosticCodes.invalidPacket,
      );
    }

    if (packet.ttl == 0) {
      _counters.droppedTtl++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.ttlExhausted,
        'packet dropped: ttl reached 0 (A-12 loop protection)',
        session: session,
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.dropped,
        RouterDiagnosticCodes.ttlExhausted,
      );
    }

    final descriptor = _graph.descriptorOf(packet.src);
    if (descriptor == null) {
      _counters.rejectedUnknownSource++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.unknownSource,
        'source "${packet.src}" is not a graph node',
        session: session,
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.rejected,
        RouterDiagnosticCodes.unknownSource,
      );
    }
    if (fromPort != null && !_isValidSourcePort(descriptor, packet, fromPort)) {
      _counters.rejectedUnknownPort++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.invalidSourcePort,
        'source output "${packet.src}.$fromPort" is missing or has a '
        'different type',
        session: session,
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.rejected,
        RouterDiagnosticCodes.invalidSourcePort,
      );
    }

    if (packet is EventPacket && packet.kind == EventKinds.responseStarted) {
      session.adoptEpoch(packet.epoch);
    }

    final eventId = packet is EventPacket ? packet.eventId : null;
    final isCancel = packet is EventPacket && packet.kind == EventKinds.cancel;
    if (isCancel) {
      if (eventId != null && session.isDuplicateEvent(eventId)) {
        _counters.droppedDuplicate++;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.duplicateEvent,
          'duplicate cancel event "$eventId" ignored',
          session: session,
          packet: packet,
        );
        return const RouterIngressResult(
          RouterIngressStatus.duplicate,
          RouterDiagnosticCodes.duplicateEvent,
        );
      }
      _handleCancel(session, packet);
      return const RouterIngressResult(RouterIngressStatus.cancelled, null);
    }

    if (packet.epoch < session.epoch) {
      _counters.droppedStale++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.staleEpoch,
        'packet epoch ${packet.epoch} is older than session epoch '
        '${session.epoch}',
        session: session,
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.dropped,
        RouterDiagnosticCodes.staleEpoch,
      );
    }

    if (eventId != null && session.isDuplicateEvent(eventId)) {
      _counters.droppedDuplicate++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.duplicateEvent,
        'duplicate event "$eventId" ignored',
        session: session,
        packet: packet,
      );
      return const RouterIngressResult(
        RouterIngressStatus.duplicate,
        RouterDiagnosticCodes.duplicateEvent,
      );
    }

    final outcome = _queue.offer(_QueuedIngress(packet, fromPort));
    switch (outcome) {
      case _OfferOutcome.accepted:
        _counters.accepted++;
        _schedulePump();
        return const RouterIngressResult(RouterIngressStatus.accepted, null);
      case _OfferOutcome.replacedOldest:
        _counters.accepted++;
        _counters.routerQueueDropped++;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.routerQueueOverflow,
          'router queue full (depth ${_queue.length}): the oldest packet was dropped',
          session: session,
          packet: packet,
        );
        _schedulePump();
        return const RouterIngressResult(RouterIngressStatus.accepted, null);
      case _OfferOutcome.droppedNewest:
        _counters.routerQueueDropped++;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.routerQueueOverflow,
          'router queue full (depth ${_queue.length}): the new packet was dropped',
          session: session,
          packet: packet,
        );
        return const RouterIngressResult(
          RouterIngressStatus.dropped,
          RouterDiagnosticCodes.routerQueueOverflow,
        );
      case _OfferOutcome.rejected:
        _counters.routerQueueDropped++;
        _emit(
          RouterDiagnosticLevel.error,
          RouterDiagnosticCodes.routerQueueOverflow,
          'router queue full (depth ${_queue.length}): the new packet was rejected',
          session: session,
          packet: packet,
        );
        return const RouterIngressResult(
          RouterIngressStatus.rejected,
          RouterDiagnosticCodes.routerQueueOverflow,
        );
    }
  }

  /// Waits until the arrival queue is empty and every node branch is idle.
  Future<void> flush() {
    if (_isIdle) return Future<void>.value();
    final completer = Completer<void>();
    _idleWaiters.add(completer);
    _schedulePump();
    for (final runtime in _nodes.values) {
      for (final channel in runtime.inputs.values) {
        channel.startIfNeeded();
      }
    }
    _maybeCompleteIdle();
    return completer.future;
  }

  bool _isValidSourcePort(
    NodeKindDescriptor descriptor,
    Packet packet,
    String fromPort,
  ) {
    final output = descriptor.output(fromPort);
    return output != null && output.type.wireName == packet.type;
  }

  /// Executes a cancel command in place: increments the epoch, purges stale
  /// queued packets from the router queue and node input queues, and emits
  /// `response.cancelled` in the new epoch (SPEC 6.3.3).
  void _handleCancel(RouterSession session, EventPacket cancel) {
    final oldEpoch = session.epoch;
    session.advanceEpoch();
    final purged = _purgeStale(session);
    _counters.purgedOnCancel += purged;
    _counters.cancelled++;

    final reason = cancel.payload?['reason'];
    final payload = <String, Object?>{'cancelled_epoch': oldEpoch};
    if (reason is String && reason.isNotEmpty) {
      payload['reason'] = reason;
    }
    final cancelled = EventPacket(
      sid: session.sid,
      ttl: _config.defaultTtl,
      epoch: session.epoch,
      seq: session.nextOutboundSeq(),
      ts: _clock(),
      src: routerSourceId,
      kind: EventKinds.responseCancelled,
      responseId: cancel.responseId,
      turnId: cancel.turnId,
      turnIdPresent: cancel.turnIdPresent,
      payload: payload,
    );
    _emit(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.cancelAccepted,
      'cancel: epoch $oldEpoch -> ${session.epoch}, $purged queued '
      'packet(s) purged',
      session: session,
      packet: cancel,
    );
    _dispatchRouterEvent(session, cancelled);
  }

  /// Removes packets older than the current session epoch from both queues.
  int _purgeStale(RouterSession session) {
    var purged = 0;
    final before = _queue.length;
    _queue.removeWhere(
      (entry) =>
          entry.packet.sid == session.sid && entry.packet.epoch < session.epoch,
    );
    purged += before - _queue.length;
    for (final runtime in _nodes.values) {
      for (final channel in runtime.inputs.values) {
        purged += channel.removeWhere(
          (delivery) =>
              delivery.session.sid == session.sid &&
              delivery.packet.epoch < session.epoch,
        );
      }
    }
    return purged;
  }

  void _schedulePump() {
    if (_pumpScheduled || _queue.isEmpty) return;
    _pumpScheduled = true;
    _beginWork();
    scheduleMicrotask(_runPump);
  }

  void _runPump() {
    _pumpScheduled = false;
    try {
      while (_queue.isNotEmpty) {
        final entry = _queue.removeFirst();
        try {
          _dispatch(entry);
        } catch (error) {
          _emit(
            RouterDiagnosticLevel.error,
            RouterDiagnosticCodes.internalError,
            'router dispatch failed (${error.runtimeType})',
            packet: entry.packet,
          );
        }
      }
    } finally {
      _endWork();
    }
  }

  /// Routes one packet along the graph subscriptions (SPEC 6.1: an input
  /// holds the list of outputs it listens to).
  void _dispatch(_QueuedIngress entry) {
    final packet = entry.packet;
    final session = _sessions[packet.sid];
    if (session == null || !session.isOpen) return;

    if (packet.epoch < session.epoch) {
      _counters.droppedStale++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.staleEpoch,
        'queued packet epoch ${packet.epoch} is older than session epoch '
        '${session.epoch}',
        session: session,
        packet: packet,
      );
      return;
    }
    if (packet.ttl <= 0) {
      _counters.droppedTtl++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.ttlExhausted,
        'queued packet dropped: ttl reached 0',
        session: session,
        packet: packet,
      );
      return;
    }

    final outputs = <GraphPortRef>[];
    if (entry.fromPort != null) {
      outputs.add(GraphPortRef(packet.src, entry.fromPort!));
    } else {
      final descriptor = _graph.descriptorOf(packet.src);
      if (descriptor == null) {
        _counters.rejectedUnknownSource++;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.unknownSource,
          'source "${packet.src}" disappeared from the graph',
          session: session,
          packet: packet,
        );
        return;
      }
      for (final port in descriptor.outputs) {
        if (port.type.wireName == packet.type) {
          outputs.add(GraphPortRef(packet.src, port.name));
        }
      }
    }

    final forwarded = _decrementTtl(packet);
    var hasSubscriber = false;
    for (final output in outputs) {
      final subscribers = _outputSubscribers[output];
      if (subscribers == null) continue;
      for (final input in subscribers) {
        hasSubscriber = true;
        _deliverToInput(session, input, forwarded);
      }
    }
    if (!hasSubscriber) {
      _counters.droppedUnrouted++;
      _emit(
        RouterDiagnosticLevel.debug,
        RouterDiagnosticCodes.unroutedEvent,
        '${packet.type} "${packet.kind}" from "${packet.src}" has no '
        'subscribed input; ignored',
        session: session,
        packet: packet,
      );
    }
  }

  /// Decrements the packet TTL by one forwarding hop (A-12).
  ///
  /// The decrement happens when the router forwards a packet from its queue
  /// to destination node inputs. A looping packet therefore loses one TTL per
  /// trip through the router and is dropped at zero on arrival.
  Packet _decrementTtl(Packet packet) {
    if (packet is AudioPacket) return packet.copyWith(ttl: packet.ttl - 1);
    if (packet is EventPacket) return packet.copyWith(ttl: packet.ttl - 1);
    return packet;
  }

  void _deliverToInput(
    RouterSession session,
    GraphPortRef input,
    Packet packet,
  ) {
    final runtime = _nodes[input.nodeId];
    final channel = runtime?.inputs[input.port];
    if (channel == null) {
      _counters.rejectedUnknownPort++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.invalidSourcePort,
        'node "${input.nodeId}" has no input "${input.port}"',
        session: session,
        packet: packet,
        nodeId: input.nodeId,
        port: input.port,
      );
      return;
    }
    _offerToChannel(channel, _Delivery(session, packet));
  }

  bool _offerToChannel(_InputChannel channel, _Delivery delivery) {
    final outcome = channel.offer(delivery);
    switch (outcome) {
      case _OfferOutcome.accepted:
        _counters.delivered++;
        return true;
      case _OfferOutcome.replacedOldest:
        _counters.delivered++;
        _counters.overflowDropped++;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.inputQueueOverflow,
          'input queue full (depth ${channel.depth}): the oldest packet was dropped',
          session: delivery.session,
          packet: delivery.packet,
          nodeId: channel.node.id,
          port: channel.port.name,
        );
        return true;
      case _OfferOutcome.droppedNewest:
        _counters.overflowDropped++;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.inputQueueOverflow,
          'input queue full (depth ${channel.depth}): the new packet was dropped',
          session: delivery.session,
          packet: delivery.packet,
          nodeId: channel.node.id,
          port: channel.port.name,
        );
        return false;
      case _OfferOutcome.rejected:
        _counters.overflowRejected++;
        _emit(
          RouterDiagnosticLevel.error,
          RouterDiagnosticCodes.inputQueueRejected,
          'input queue full (depth ${channel.depth}): the new packet was rejected',
          session: delivery.session,
          packet: delivery.packet,
          nodeId: channel.node.id,
          port: channel.port.name,
        );
        return false;
    }
  }

  /// Broadcasts a router-produced event.
  ///
  /// Router events are not graph traffic: they have no source output. An
  /// internal event (`tool.*`, `confirmation.*`, `task.*`) reaches only nodes
  /// that declare it (SPEC 5); other router events reach every event input.
  void _dispatchRouterEvent(RouterSession session, EventPacket event) {
    final internal = _internalEventKinds.contains(event.kind);
    var delivered = false;
    for (final runtime in _nodes.values) {
      if (internal && !runtime.node.supportedEvents.contains(event.kind)) {
        continue;
      }
      for (final entry in runtime.inputs.entries) {
        if (entry.value.port.type != PortType.event) continue;
        if (_offerToChannel(entry.value, _Delivery(session, event))) {
          delivered = true;
        }
      }
    }
    if (!delivered) {
      _counters.droppedUnrouted++;
      _emit(
        RouterDiagnosticLevel.debug,
        RouterDiagnosticCodes.unroutedEvent,
        'router event "${event.kind}" has no event input; ignored',
        session: session,
        packet: event,
      );
    }
  }

  void _recordStaleAtNode(_InputChannel channel, _Delivery delivery) {
    _counters.droppedStale++;
    _emit(
      RouterDiagnosticLevel.warning,
      RouterDiagnosticCodes.staleEpoch,
      'node input dropped a packet of epoch ${delivery.packet.epoch}; '
      'session epoch is ${delivery.session.epoch}',
      session: delivery.session,
      packet: delivery.packet,
      nodeId: channel.node.id,
      port: channel.port.name,
    );
  }

  void _recordHandled() {
    _counters.handled++;
  }

  void _recordNodeError(
    _InputChannel channel,
    _Delivery delivery,
    Object error,
  ) {
    _counters.nodeErrors++;
    _emit(
      RouterDiagnosticLevel.error,
      RouterDiagnosticCodes.nodeError,
      'node handler failed (${error.runtimeType})',
      session: delivery.session,
      packet: delivery.packet,
      nodeId: channel.node.id,
      port: channel.port.name,
    );
  }

  void _beginWork() {
    _activeWork++;
  }

  void _endWork() {
    _activeWork--;
    _maybeCompleteIdle();
  }

  void _maybeCompleteIdle() {
    if (!_isIdle) return;
    if (_idleWaiters.isEmpty) return;
    final waiters = List<Completer<void>>.of(_idleWaiters);
    _idleWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  bool get _isIdle => _queue.isEmpty && !_pumpScheduled && _activeWork == 0;

  void _emit(
    RouterDiagnosticLevel level,
    String code,
    String message, {
    Packet? packet,
    RouterSession? session,
    String? nodeId,
    String? port,
  }) {
    _diagnostics.onDiagnostic(
      RouterDiagnostic(
        level: level,
        code: code,
        message: message,
        sid: session?.sid ?? packet?.sid,
        epoch: session?.epoch ?? packet?.epoch,
        seq: packet?.seq,
        nodeId: nodeId,
        port: port,
      ),
    );
  }

  static void _checkPorts(
    String nodeId,
    List<PortSpec> actual,
    List<PortSpec> expected,
    String direction,
  ) {
    for (final port in expected) {
      final found = actual.any(
        (candidate) =>
            candidate.name == port.name && candidate.type == port.type,
      );
      if (!found) {
        throw ArgumentError(
          'Node "$nodeId" does not declare the $direction port '
          '"${port.name}" (${port.type.wireName}) of its graph kind',
        );
      }
    }
  }
}

/// Mutable router counters; exposed only as [RouterMetrics] snapshots.
final class _Counters {
  int received = 0;
  int accepted = 0;
  int cancelled = 0;
  int delivered = 0;
  int handled = 0;
  int droppedUnknownSid = 0;
  int droppedStale = 0;
  int droppedTtl = 0;
  int droppedDuplicate = 0;
  int droppedUnrouted = 0;
  int rejectedInvalid = 0;
  int rejectedUnknownType = 0;
  int rejectedUnknownSource = 0;
  int rejectedUnknownPort = 0;
  int overflowDropped = 0;
  int overflowRejected = 0;
  int routerQueueDropped = 0;
  int purgedOnCancel = 0;
  int purgedOnSessionClose = 0;
  int nodeErrors = 0;
}
