/// The aiui router: packet queue, session registry, primary checks, cancel,
/// epoch handling and bounded per-input delivery (SPEC 6.3, SPEC 15 step 2).
library;

import 'dart:async';
import 'dart:collection';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../context/context_builder.dart';
import '../graph/graph.dart';
import '../tools/task_store.dart';
import '../tools/tool_runtime.dart';
import 'diagnostics.dart';
import 'identifiers.dart';
import 'session.dart';

export 'identifiers.dart' show routerSourceId;

/// Node type of the graph tool executor (spec_graph §4.4).
const String toolCallerNodeType = 'tool_caller';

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
    required this.nodeOperationFailures,
    required this.nodeRetries,
    required this.nodeTimeouts,
    required this.nodeFallbacks,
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

  /// Node operations that failed after the last allowed attempt: a thrown
  /// handler or an exceeded timeout (SPEC 6.1).
  final int nodeOperationFailures;

  /// Extra node operation attempts started under a node's retry policy.
  final int nodeRetries;

  /// Node operations that exceeded their declared timeout.
  final int nodeTimeouts;

  /// Packets handed to a fallback node after a failed operation.
  final int nodeFallbacks;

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
  const _Delivery(
    this.session,
    this.packet, {
    this.fallbackTrail = const <String>{},
  });

  final RouterSession session;
  final Packet packet;

  /// Nodes this packet already reached through a fallback hop.
  ///
  /// A fallback is one hop away, so the trail makes a
  /// fallback chain that returns to an already served node fail
  /// explicitly instead of looping (SPEC 6.1). Graph traffic starts with
  /// an empty trail; `ttl` still bounds the total trip (A-12).
  final Set<String> fallbackTrail;
}

/// Routes a hosted node's outbound packets through the standard ingress path.
///
/// The host forces the bound node's id as `src`, so a node cannot emit under
/// another node's identity, then calls [RouterImpl.receive] with the declared
/// output port. Validation, session/epoch checks, deduplication, `ttl` and the
/// bounded per-input queues are therefore the same as for an external packet.
final class _RouterNodeHost implements NodeHost {
  const _RouterNodeHost(this._router, this._nodeId);

  final RouterImpl _router;
  final String _nodeId;

  @override
  void emit(Packet packet, {String? fromPort}) {
    final Packet sourced;
    if (packet is EventPacket) {
      sourced = packet.copyWith(src: _nodeId);
    } else if (packet is AudioPacket) {
      sourced = packet.copyWith(src: _nodeId);
    } else {
      // Only the SDK packet types can be re-stamped; emitting an unknown
      // implementation would bypass the source guarantee.
      throw ArgumentError.value(
        packet,
        'packet',
        'node output packets must be EventPacket or AudioPacket',
      );
    }
    _router.receive(sourced, fromPort: fromPort);
  }
}

/// Result of offering a value to a bounded queue.
enum _OfferOutcome { accepted, replacedOldest, droppedNewest, rejected }

/// Outcome of one `_BoundedQueue.offer`, including the evicted item.
final class _OfferResult<T> {
  const _OfferResult(this.outcome, [this.evicted]);

  /// What happened at the bound.
  final _OfferOutcome outcome;

  /// Item removed from the queue by `dropOldest`, or `null`.
  final T? evicted;
}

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
  ///
  /// For `dropOldest` the result carries the evicted item so callers can
  /// attribute the loss to the packet that was actually dropped.
  _OfferResult<T> offer(T item) {
    if (_items.length < capacity) {
      _items.add(item);
      return _OfferResult<T>(_OfferOutcome.accepted);
    }
    switch (policy) {
      case QueueOverflowPolicy.dropOldest:
        final evicted = _items.removeFirst();
        _items.add(item);
        return _OfferResult<T>(_OfferOutcome.replacedOldest, evicted);
      case QueueOverflowPolicy.dropNewest:
        return _OfferResult<T>(_OfferOutcome.droppedNewest);
      case QueueOverflowPolicy.reject:
        return _OfferResult<T>(_OfferOutcome.rejected);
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

  final RouterImpl router;
  final Node node;
  final PortSpec port;
  final _BoundedQueue<_Delivery> queue;
  bool _pumping = false;

  int get depth => queue.length;

  /// Offers [delivery] and starts the pump when it was enqueued.
  _OfferResult<_Delivery> offer(_Delivery delivery) {
    final result = queue.offer(delivery);
    if (result.outcome == _OfferOutcome.accepted ||
        result.outcome == _OfferOutcome.replacedOldest) {
      startIfNeeded();
    }
    return result;
  }

  int removeWhere(bool Function(_Delivery delivery) test) =>
      queue.removeWhere(test);

  /// Starts the branch pump when work is waiting.
  ///
  /// The pump is always scheduled asynchronously: `receive` (including a
  /// synchronous `cancel`) never runs node code before it returns
  /// (step2-review R3).
  void startIfNeeded() {
    if (_pumping || queue.isEmpty) return;
    _pumping = true;
    router._beginWork();
    router._scheduleInputTurn(this);
  }

  /// Processes one bounded pump turn, then yields to the event loop before
  /// continuing with the rest of the queue (step2-review H1).
  Future<void> pump() async {
    try {
      var processed = 0;
      while (queue.isNotEmpty && processed < RouterImpl._pumpQuantum) {
        final delivery = queue.removeFirst();
        processed++;
        router._noteWork();
        final session = delivery.session;
        if (!session.isOpen) continue;
        if (delivery.packet.epoch < session.epoch) {
          router._recordStaleAtNode(this, delivery);
          continue;
        }
        final failure = await _invoke(delivery);
        if (failure == null) {
          router._recordHandled();
          continue;
        }
        router._counters.nodeOperationFailures++;
        if (!session.isOpen) {
          // The session closed while the operation ran: publishing into
          // a closed incarnation would race the reopen gate, so the failure
          // stays a diagnostic (step2-review R2).
          router._emit(
            RouterDiagnosticLevel.warning,
            RouterDiagnosticCodes.sessionErrorSuppressed,
            'node "${node.id}" failure is not reported: its session closed '
            'during the operation',
            packet: delivery.packet,
            nodeId: node.id,
            port: port.name,
          );
          continue;
        }
        if (delivery.packet.epoch < session.epoch) {
          // A barge-in interrupted this operation's generation while it ran:
          // the failure belongs to a superseded epoch, so it is neither handed
          // to a fallback nor reported as a session error. The drop is
          // recorded, never silent (SPEC 6.3.4, step4a-review C4-01).
          router._recordStaleAtNode(this, delivery);
          continue;
        }
        final packet = delivery.packet;
        if (packet is EventPacket && packet.kind == EventKinds.sessionError) {
          // A node that fails on an error report must not be
          // fed another one, and it must not forward the
          // error to its fallback either: both would amplify a single
          // failure into a loop. The failure stays a diagnostic (SPEC 13).
          router._emit(
            RouterDiagnosticLevel.warning,
            RouterDiagnosticCodes.sessionErrorSuppressed,
            'node "${node.id}" failed while handling session.error; the '
            'failure is recorded without publishing another error',
            session: session,
            packet: packet,
            nodeId: node.id,
            port: port.name,
          );
          continue;
        }
        // A declared fallback keeps the route alive, so the failure is
        // reported to the session only when nothing else can take the packet.
        if (router._tryFallback(this, delivery, failure)) continue;
        router._publishNodeError(this, delivery, failure);
      }
    } finally {
      if (queue.isNotEmpty) {
        router._scheduleInputTurn(this);
      } else {
        _pumping = false;
        router._endWork();
      }
    }
  }

  /// Runs the node operation for [delivery] under the node's execution
  /// properties and returns the failure that ended it, or `null` when the
  /// operation completed (SPEC 6.1).
  ///
  /// One invocation is one operation: it is bounded by
  /// [NodeExecution.timeout] and repeated under [NodeExecution.retry], where
  /// [RetryPolicy.maxAttempts] counts the first attempt ([RetryPolicy.none],
  /// the default, never repeats it).
  ///
  /// A timeout abandons the operation: the pump takes the next packet and the
  /// late outcome of the handler is ignored, so a slow or hung node can never
  /// block its own branch or the router (SPEC 13). This is why a node with
  /// side effects must keep [RetryPolicy.none]: the router never repeats an
  /// operation whose outcome is unknown (SPEC 7.10).
  ///
  /// Limitation of Stage 1: an abandoned handler cannot be recalled, because
  /// [Node] declares no cancellation seam. The router stops waiting for it and
  /// stops counting it as an in-flight handler, so the packets such work still
  /// sends are subject only to the generic checks (open session, epoch,
  /// `ttl`). Node kinds that must not emit after being
  /// abandoned declare [NodeExecution.timeout] `null` and cancel their own
  /// work inside the handler.
  Future<_NodeFailure?> _invoke(_Delivery delivery) async {
    final execution = node.execution;
    // A declared timeout always bounds the operation: a zero or negative limit
    // can never be met, so the operation fails explicitly instead of being
    // treated as unbounded (SPEC 6.1).
    final limit = execution.timeout;
    final maxAttempts = execution.retry.maxAttempts < 1
        ? 1
        : execution.retry.maxAttempts;
    var delay = execution.retry.initialDelay;
    Object? lastError;
    var timedOut = false;

    // The whole operation, its backoff pauses included, counts as one
    // in-flight handler of the session incarnation, so the close/drain gate
    // cannot let a new incarnation start while a retry is still due.
    router._beginHandler(delivery.session);
    try {
      for (var attempt = 1; attempt <= maxAttempts; attempt++) {
        if (attempt > 1) {
          router._counters.nodeRetries++;
          _emit(
            RouterDiagnosticLevel.warning,
            RouterDiagnosticCodes.nodeRetry,
            'node operation retried (attempt $attempt of $maxAttempts)',
            delivery: delivery,
          );
          if (delay > Duration.zero) {
            await Future<void>.delayed(delay);
            delay = _scaledDelay(delay, execution.retry.backoffFactor);
          }
        }
        final failure = await _attempt(delivery, limit: limit);
        if (failure == null) return null;
        lastError = failure.error;
        timedOut = failure.timedOut;
      }
      return _NodeFailure(
        error: lastError,
        timedOut: timedOut,
        attempts: maxAttempts,
      );
    } finally {
      // A timed-out attempt may still be running, but the router stops
      // counting it as a handler of this session: late work of an abandoned
      // operation must not keep a closed session in the drain gate forever.
      router._endHandler(delivery.session);
    }
  }

  /// Runs one attempt of the node operation, bounded by [limit] when set.
  ///
  /// Returns `null` when the handler completed, otherwise the failure and
  /// whether it was a timeout. It never rethrows: a handler error and an
  /// exceeded timeout are both reported so that the pump can continue
  /// (SPEC 13). Handler accounting belongs to [_invoke], which owns the whole
  /// operation including its backoff pauses.
  Future<_NodeFailure?> _attempt(
    _Delivery delivery, {
    required Duration? limit,
  }) async {
    try {
      final operation = node.onPacket(delivery.packet, delivery.session);
      if (limit == null) {
        await operation;
        return null;
      }
      try {
        await operation.timeout(limit);
        return null;
      } on TimeoutException {
        // The handler is still running: its late result or error is
        // deliberately ignored and must never surface as an uncaught
        // asynchronous error (SPEC 6.1).
        unawaited(operation.catchError((Object _) {}));
        router._counters.nodeTimeouts++;
        _emit(
          RouterDiagnosticLevel.error,
          RouterDiagnosticCodes.nodeTimeout,
          'node operation exceeded its ${limit.inMilliseconds} ms timeout; '
          'its late outcome is ignored',
          delivery: delivery,
        );
        return const _NodeFailure(timedOut: true);
      }
    } catch (error) {
      router._recordNodeError(this, delivery, error);
      return _NodeFailure(error: error);
    }
  }

  void _emit(
    RouterDiagnosticLevel level,
    String code,
    String message, {
    required _Delivery delivery,
  }) {
    router._emit(
      level,
      code,
      message,
      session: delivery.session,
      packet: delivery.packet,
      nodeId: node.id,
      port: port.name,
    );
  }
}

/// Multiply a retry delay by its backoff factor as whole microseconds.
Duration _scaledDelay(Duration delay, double factor) {
  if (!(factor > 1.0)) return delay;
  return Duration(microseconds: (delay.inMicroseconds * factor).round());
}

/// One node operation failure after the last allowed attempt (SPEC 6.1).
final class _NodeFailure {
  const _NodeFailure({this.error, this.timedOut = false, this.attempts = 1});

  /// Failure reported by the node handler, when it threw.
  final Object? error;

  /// Whether the last attempt ended by exceeding the timeout.
  final bool timedOut;

  /// Attempts made before the failure was accepted.
  final int attempts;

  /// Stable, secret-free code of the failure for `session.error` (SPEC 5).
  String get code => timedOut
      ? RouterDiagnosticCodes.nodeTimeout
      : RouterDiagnosticCodes.nodeError;

  /// Compact failure text for `session.error`: the exceeded limit for a
  /// timeout, otherwise only the failure's runtime type. Exception messages
  /// stay out, because a node error can carry user text or secrets (SPEC 13).
  String get text => timedOut
      ? 'operation exceeded its timeout'
      : 'node handler failed (${error.runtimeType})';
}

/// Late composition-root wiring accepted by the standard router.
///
/// `Router` stays a minimal exchange contract, so adding a member to it would
/// break external implementations (P3-01). Bootstrap resolves the FINAL
/// registry `Router` service after freeze and wires the frozen application
/// services and the tool runtime through this separate interface.
///
/// **Replacement contract.** A `Router` replacement must implement
/// `ComposableRouter` itself or forward both methods to the wrapped `base`.
/// Bootstrap fails explicitly when the final router does not support
/// composition: it never silently leaves session contexts or tool execution
/// unwired (R5-03).
abstract interface class ComposableRouter {
  /// Provides the frozen application services used to create session-scoped
  /// services (the ContextBuilder, SPEC 8, 11.7).
  void attachServices(AiuiServices services);

  /// Attaches the tool runtime and its event sink (SPEC 7.1).
  void attachToolRuntime(ToolRuntime runtime);
}

/// The router runtime contract (SPEC 6.3, SPEC 17.2).
///
/// [Router] is a replaceable application-scope service (SPEC 11.6–11.7): the
/// core obtains it from the registry and a plugin may wrap or replace it with
/// `overrideService<Router>`. The production implementation is [RouterImpl];
/// the redirecting factory keeps `Router(...)` source-compatible for callers
/// that build the standard runtime directly.
abstract interface class Router {
  /// Creates the standard [RouterImpl] (source-compatible shortcut).
  factory Router({
    required Graph graph,
    required Node Function(String nodeId) nodeProvider,
    RouterClock? clock,
    RouterDiagnosticSink? diagnostics,
    RouterConfig? config,
    ToolRuntime? toolRuntime,
    AiuiServices? services,
  }) = RouterImpl;

  /// Current counters snapshot.
  RouterMetrics get metrics;

  /// Whether the router has no queued or running work.
  bool get isIdle;

  /// Publishes an event produced by core code (not a graph node).
  ///
  /// The router stamps the current session epoch and the next outbound
  /// sequence number, then delivers the event to nodes that declare its kind
  /// (internal kinds) or to every event input (other kinds). Returns `false`
  /// when the session is unknown or closed, when the event id is a duplicate,
  /// or when the event cannot be delivered.
  bool publishEvent(EventPacket event);

  /// Opens (or reopens) a session and returns its handle.
  RouterSession openSession(String sid, {int epoch = 0});

  /// Waits until every node handler started for a closed [sid] has finished.
  Future<void> waitForSessionDrain(String sid);

  /// Returns the open session with [sid], or `null`.
  RouterSession? session(String sid);

  /// Snapshots of the currently open sessions.
  List<RouterSession> get sessions;

  /// Closes [sid] and purges its queued packets.
  bool closeSession(String sid);

  /// Performs the primary check on arrival and queues or executes [packet].
  RouterIngressResult receive(Packet packet, {String? fromPort});

  /// Waits until the arrival queue is empty and every node branch is idle.
  Future<void> flush();
}

/// The aiui router runtime implementation (SPEC 6.3).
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
/// Pumps are always scheduled asynchronously: [receive] (including the
/// synchronous `cancel` path) never executes node code before it returns.
/// Each pump turn processes a bounded number of work units and then yields to
/// the event loop before continuing, so a re-entrant producer cannot starve
/// timers or other microtasks (step2-review R3, H1).
///
/// Decisions made here:
///
/// * an unknown or closed `sid` is dropped with a warning, never thrown: a
///   stale or foreign packet must not take the runtime down;
/// * a closed session incarnation with an in-flight handler is tracked as
///   draining; [openSession] throws for that sid until [waitForSessionDrain]
///   completes, so output of the old incarnation cannot enter a replacement
///   session with the same sid (step2-review R2). The gate counts a handler as
///   in flight from before `Node.onPacket` is called until its future
///   completes; a node must not report completion before its work for the
///   packet is finished;
/// * a node that implements [HostedNode] receives a [NodeHost] at construction;
///   its emissions re-enter through [receive] with the node's own id as `src`,
///   so a node cannot emit under another source and its output is validated,
///   deduplicated and queued exactly like incoming traffic;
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
/// * an unknown event kind is never an error: it is routed to subscribers
///   or ignored with a debug diagnostic (SPEC 5);
/// * one `Node.onPacket` call is one operation, run under the node's
///   [NodeExecution]: bounded by [NodeExecution.timeout] (a late
///   outcome of an abandoned handler is ignored) and repeated under
///   [NodeExecution.retry] ([RetryPolicy.maxAttempts] counts the first
///   attempt, so the default [RetryPolicy.none] never repeats);
/// * an operation that fails for good is handed to
///   [NodeExecution.fallbackNodeId] when that node exists, has an input of the
///   packet type and accepts the packet; the hand-over is one hop with the
///   packet's visited-node trail, so a fallback chain cannot loop;
/// * a failure that no fallback absorbed is published as `session.error`:
///   `fatal` equals the node's [NodeExecution.required], and the router and
///   the other branches continue in both cases (SPEC 13). Failures of a
///   superseded epoch or of a closed session, and a failure while
///   handling a `session.error`, are never reported that way,
///   because each would either blame the new generation or loop.
final class RouterImpl implements Router, ComposableRouter {
  /// Creates a router over [graph].
  ///
  /// [nodeProvider] is called once per graph node and must return an instance
  /// whose id matches the graph node and whose ports cover the ports of the
  /// node kind descriptor. A registry-backed provider replaces the test/fake
  /// provider through the plugin registry without changing the router shape.
  ///
  /// Throws [ArgumentError] or [StateError] when the graph, a node instance or
  /// a node kind descriptor is inconsistent: the router never silently drops
  /// an invalid wiring.
  factory RouterImpl({
    required Graph graph,
    required Node Function(String nodeId) nodeProvider,
    RouterClock? clock,
    RouterDiagnosticSink? diagnostics,
    RouterConfig? config,
    ToolRuntime? toolRuntime,
    AiuiServices? services,
  }) => RouterImpl._(
    graph: graph,
    nodeProvider: nodeProvider,
    clock: clock ?? _systemClock,
    diagnostics: diagnostics ?? const NullRouterDiagnosticSink(),
    config: config ?? RouterConfig(),
    toolRuntime: toolRuntime,
    services: services,
  );

  RouterImpl._({
    required Graph graph,
    required Node Function(String nodeId) nodeProvider,
    required this._clock,
    required this._diagnostics,
    required RouterConfig config,
    required ToolRuntime? toolRuntime,
    required this._services,
  }) : _graph = graph,
       _config = config,
       _toolRuntime = toolRuntime,
       _queue = _BoundedQueue<_QueuedIngress>(
         capacity: config.queueSize,
         policy: config.queueOverflowPolicy,
       ) {
    toolRuntime?.attachEventSink(_dispatchRouterEvent);
    toolRuntime?.attachNodeKindResolver(
      (nodeId) => _graph.descriptorOf(nodeId)?.type,
    );
    _hasToolCallerNode = graph.nodes.any(
      (spec) => spec.type == toolCallerNodeType,
    );
    for (final spec in graph.nodes) {
      final descriptor = graph.kinds[spec.type];
      if (descriptor == null) {
        throw StateError(
          'Node "${spec.id}" has type "${spec.type}" without a descriptor',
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
    // Bind hosts only after the whole graph is wired: a hosted node may emit
    // as soon as it has a host, and its output must already be routable.
    for (final runtime in _nodes.values) {
      final node = runtime.node;
      if (node is HostedNode) {
        node.bindHost(_RouterNodeHost(this, node.id));
      }
    }
  }

  final Graph _graph;
  final RouterClock _clock;
  final RouterDiagnosticSink _diagnostics;
  final RouterConfig _config;
  ToolRuntime? _toolRuntime;
  AiuiServices? _services;
  TaskStore? _taskStore;

  /// Whether the graph wires a `tool_caller` node.
  ///
  /// When it does, `tool.call` and `confirmation.response` are routed to that
  /// node (spec_graph §4.4) and the runtime's direct interception is disabled.
  /// A graph without the node keeps the Stage-1 router-side interception as a
  /// fallback, so existing graphs and tests are unchanged.
  bool _hasToolCallerNode = false;
  final _BoundedQueue<_QueuedIngress> _queue;
  final Map<String, _NodeRuntime> _nodes = <String, _NodeRuntime>{};
  final Map<String, RouterSession> _sessions = <String, RouterSession>{};
  final Map<GraphPortRef, List<GraphPortRef>> _outputSubscribers =
      <GraphPortRef, List<GraphPortRef>>{};
  final _Counters _counters = _Counters();

  int _activeWork = 0;
  bool _pumpScheduled = false;
  final List<Completer<void>> _idleWaiters = <Completer<void>>[];

  /// Maximum work units processed before a pump yields to the event loop.
  static const int _pumpQuantum = 16;

  /// Work units processed since the last event-loop yield.
  int _workUnits = 0;

  /// Whether the next scheduled pump turn must use a macrotask.
  bool _yieldBeforeNextTurn = false;

  /// In-flight node handlers per session incarnation.
  final Map<RouterSession, int> _sessionHandlers = <RouterSession, int>{};

  /// Closed sessions that still have in-flight node handlers, by sid.
  final Map<String, RouterSession> _drainingSessions =
      <String, RouterSession>{};

  /// Callers waiting for a closed session's handlers to finish, by sid.
  final Map<String, List<Completer<void>>> _drainWaiters =
      <String, List<Completer<void>>>{};

  static const Set<String> _internalEventKinds = <String>{
    EventKinds.toolCall,
    EventKinds.toolStatus,
    EventKinds.toolResult,
    EventKinds.confirmationRequired,
    EventKinds.confirmationResponse,
    EventKinds.taskStarted,
    EventKinds.taskProgress,
    EventKinds.taskCompleted,
    EventKinds.taskFailed,
  };

  /// Current counters snapshot.
  @override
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
    nodeOperationFailures: _counters.nodeOperationFailures,
    nodeRetries: _counters.nodeRetries,
    nodeTimeouts: _counters.nodeTimeouts,
    nodeFallbacks: _counters.nodeFallbacks,
    queueDepth: _queue.length,
    inputQueueDepth: _nodes.values.fold<int>(
      0,
      (depth, runtime) => depth + runtime.inputDepth,
    ),
  );

  /// Whether the router has no queued or running work.
  @override
  bool get isIdle => _isIdle;

  /// Provides the frozen application services (composition root only).
  @override
  void attachServices(AiuiServices services) {
    if (identical(_services, services)) return;
    if (_services != null) {
      throw StateError('the router already has application services');
    }
    _services = services;
  }

  /// Attaches [runtime] and wires its event sink and node-kind resolver.
  @override
  void attachToolRuntime(ToolRuntime runtime) {
    if (identical(_toolRuntime, runtime)) return;
    if (_toolRuntime != null) {
      throw StateError('the router already has a tool runtime');
    }
    _toolRuntime = runtime;
    runtime.attachEventSink(_dispatchRouterEvent);
    runtime.attachNodeKindResolver(
      (nodeId) => _graph.descriptorOf(nodeId)?.type,
    );
  }

  /// Opens (or reopens) a session and returns its handle.
  ///
  /// Opening an open sid returns the existing session and adopts [epoch] when
  /// it is newer. A previously closed sid starts a fresh session.
  ///
  /// A closed session may still have a node handler in flight that was started
  /// before it closed. Its output can never enter a replacement session: while
  /// any such handler is active the router refuses to create the replacement
  /// and throws [StateError]. Use [waitForSessionDrain] and reopen after it
  /// completes (step2-review R2).
  ///
  /// Throws [StateError] when the same sid is still draining in-flight
  /// handlers.
  @override
  RouterSession openSession(String sid, {int epoch = 0}) {
    final existing = _sessions[sid];
    if (existing != null && existing.isOpen) {
      existing.adoptEpoch(epoch);
      return existing;
    }
    final draining = _drainingSessions[sid];
    if (draining != null) {
      throw StateError(
        'session "$sid" still has ${_sessionHandlers[draining] ?? 0} '
        'in-flight node handler(s); await waitForSessionDrain("$sid") before '
        'reopening it',
      );
    }
    final session = RouterSession(
      sid: sid,
      epoch: epoch,
      dedupCacheSize: _config.dedupCacheSize,
    );
    _sessions[sid] = session;
    final services = _services;
    if (services != null) {
      final scope = AiuiSessionScope(sid);
      try {
        final builder = services.get<ContextBuilder>(session: scope);
        final ready = _buildInitialContext(session, builder);
        session.bindContext(scope: scope, builder: builder, ready: ready);
      } catch (error, stackTrace) {
        // Rollback must not mask the original failure: drop the partial
        // session first, then dispose whatever the scope created. A disposal
        // error is reported, not substituted for the open failure (R5-04).
        session.markClosed();
        _sessions.remove(sid);
        try {
          scope.dispose();
        } catch (disposeError) {
          _emit(
            RouterDiagnosticLevel.error,
            RouterDiagnosticCodes.sessionCloseFailed,
            'rollback of session "$sid" could not dispose its scope '
            '(${disposeError.runtimeType})',
          );
        }
        Error.throwWithStackTrace(error, stackTrace);
      }
    }
    _emit(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.sessionOpened,
      'session opened with epoch ${session.epoch}',
      session: session,
    );
    return session;
  }

  /// Builds the initial context once and finalizes its task notifications.
  ///
  /// The initial part is never rebuilt afterwards (cache preservation,
  /// SPEC 7.4/§8). A build failure is reported as a diagnostic and recorded on
  /// the session; it does not close the session. If the session closed while
  /// the build was running, its result is discarded and its session-scoped
  /// services are already disposed.
  ///
  /// Task notifications are deduplicated by task id across the initial build
  /// and live completion, and their durable records are archived only after the
  /// session log was finalized, with one atomic update per record (R5-01,
  /// R5-02). A notification dropped by a hook stays pending; an acknowledgement
  /// failure is reported and also leaves the record pending for the next
  /// session (at-least-once, never lost).
  Future<ContextResult?> _buildInitialContext(
    RouterSession session,
    ContextBuilder builder,
  ) async {
    try {
      final context = await builder.buildInitial(epoch: session.epoch);
      if (!session.isOpen) return null;
      final delivered = <String>{};
      for (final notification in context.notifications) {
        if (!delivered.add(notification.taskId)) continue;
        if (!session.claimTaskNotification(notification.taskId)) continue;
        session.appendContextEntry(_notificationEntry(notification));
      }
      await _archiveTaskNotifications(session, delivered);
      return context;
    } catch (error) {
      if (!session.isOpen) return null;
      _emit(
        RouterDiagnosticLevel.error,
        RouterDiagnosticCodes.contextBuildFailed,
        'initial context build failed (${error.runtimeType})',
        session: session,
      );
      rethrow;
    }
  }

  SessionContextEntry _notificationEntry(
    ContextTaskNotification notification,
  ) => SessionContextEntry(
    kind: notification.isError
        ? SessionContextKinds.taskFailed
        : SessionContextKinds.taskCompleted,
    epoch: notification.epoch,
    seq: 0,
    ts: notification.updatedAt,
    taskId: notification.taskId,
    tool: notification.tool,
    data: notification.isError ? notification.error : notification.result,
    isError: notification.isError,
  );

  /// Archives delivered task notifications after the session log is final.
  ///
  /// [markArchived] clears both `archived` and `notificationPending` in one
  /// durable update, so there is no intermediate state that could hide a
  /// completion (R5-01). Each record is independent: a failure leaves that
  /// record (and only that record) pending for the next session.
  Future<void> _archiveTaskNotifications(
    RouterSession session,
    Iterable<String> taskIds,
  ) async {
    if (taskIds.isEmpty) return;
    final TaskStore? store;
    try {
      store = _taskStore ??= _services?.get<TaskStore>();
    } on StateError {
      return;
    }
    if (store == null) return;
    for (final taskId in taskIds) {
      try {
        await store.markArchived(taskId);
      } catch (error) {
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.taskStoreError,
          'task notification "$taskId" could not be acknowledged '
          '(${error.runtimeType}); it stays pending for the next session',
          session: session,
        );
      }
    }
  }

  /// Waits until every node handler started for a closed [sid] has finished.
  ///
  /// Returns an already completed future when the session is open or no
  /// handler of the closed incarnation is in flight. The router-side reopen
  /// gate uses the same condition, so awaiting this future makes
  /// [openSession] safe for the sid (step2-review R2).
  ///
  /// Do not await the drain of your own session from one of its handlers: the
  /// handler is itself part of what the drain waits for, so the future never
  /// completes and the session deadlocks. The lifecycle order for a caller
  /// outside the handlers is close → await drain → reopen.
  @override
  Future<void> waitForSessionDrain(String sid) {
    if (!_drainingSessions.containsKey(sid)) return Future<void>.value();
    final completer = Completer<void>();
    (_drainWaiters[sid] ??= <Completer<void>>[]).add(completer);
    return completer.future;
  }

  /// Returns the open session with [sid], or `null`.
  @override
  RouterSession? session(String sid) {
    final session = _sessions[sid];
    if (session == null || !session.isOpen) return null;
    return session;
  }

  /// Snapshots of the currently open sessions.
  @override
  List<RouterSession> get sessions =>
      List<RouterSession>.unmodifiable(_sessions.values);

  /// Closes [sid] and purges its queued packets.
  ///
  /// A node handler that is already running is not cancelled; the session is
  /// marked closed and its queued packets are removed from the router queue
  /// and from node input queues. Output produced by such a handler while the
  /// sid is closed is dropped as an unknown session. The closed incarnation is
  /// tracked as draining until its last handler finishes, so [openSession]
  /// cannot replace it with a contaminated session (step2-review R2).
  ///
  /// Returns `false` when no open session has this id.
  @override
  bool closeSession(String sid) {
    final session = _sessions.remove(sid);
    if (session == null) return false;
    // Cleanup is exception-safe (R5-04): cancellation, queue purging and the
    // draining/reopen gate must run even when scope disposal or a tool-runtime
    // callback throws. Failures are collected and reported after all cleanup.
    final errors = <Object>[];
    var purged = 0;
    session.markClosed();
    try {
      session.disposeContext();
    } catch (error) {
      errors.add(error);
    }
    try {
      _toolRuntime?.onSessionClosed(session);
    } catch (error) {
      errors.add(error);
    }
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
    if ((_sessionHandlers[session] ?? 0) > 0) {
      _drainingSessions[sid] = session;
    }
    _emit(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.sessionClosed,
      'session closed',
      session: session,
    );
    _maybeCompleteIdle();
    if (errors.isNotEmpty) {
      _emit(
        RouterDiagnosticLevel.error,
        RouterDiagnosticCodes.sessionCloseFailed,
        'session "$sid" cleanup reported ${errors.length} error(s); '
        'cancellation, purging and the reopen gate still ran',
        session: session,
      );
      throw AiuiLifecycleException(
        'closing session "$sid" reported cleanup errors',
        disposalErrors: errors,
      );
    }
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
  @override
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

    if (packet is EventPacket &&
        packet.kind == EventKinds.confirmationResponse &&
        _toolRuntime != null &&
        !_hasToolCallerNode) {
      final confirmationEventId = packet.eventId;
      if (confirmationEventId != null &&
          session.isDuplicateEvent(confirmationEventId)) {
        _counters.droppedDuplicate++;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.duplicateEvent,
          'duplicate confirmation response "$confirmationEventId" ignored',
          session: session,
          packet: packet,
        );
        return const RouterIngressResult(
          RouterIngressStatus.duplicate,
          RouterDiagnosticCodes.duplicateEvent,
        );
      }
      _toolRuntime?.handleConfirmationResponse(session, packet);
      return const RouterIngressResult(RouterIngressStatus.accepted, null);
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

    final queued = _queue.offer(_QueuedIngress(packet, fromPort));
    switch (queued.outcome) {
      case _OfferOutcome.accepted:
        _counters.accepted++;
        _schedulePump();
        return const RouterIngressResult(RouterIngressStatus.accepted, null);
      case _OfferOutcome.replacedOldest:
        _counters.accepted++;
        _counters.routerQueueDropped++;
        final evicted = queued.evicted!;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.routerQueueOverflow,
          'router queue full (depth ${_queue.length}): evicted the oldest '
          'packet sid="${evicted.packet.sid}" epoch=${evicted.packet.epoch} '
          'seq=${evicted.packet.seq}',
          packet: evicted.packet,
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
  @override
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

  /// Delivers an event produced by core code (SPEC 11.5, F-01).
  ///
  /// The router stamps [routerSourceId] as `src`, the current epoch and the
  /// next outbound sequence number, fills an absent TTL and validates the
  /// normalized packet. Duplicate event ids are ignored. The return value is
  /// the actual dispatch outcome: `false` when the session is unknown or
  /// closed, when the packet is invalid or duplicate, or when no event input
  /// accepted the event (delivery overflow included). The caller must not
  /// treat `false` as a fatal error (step4a-review R4-07).
  @override
  bool publishEvent(EventPacket event) {
    final session = _sessions[event.sid];
    if (session == null || !session.isOpen) {
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.unknownSid,
        'core event "${event.kind}" for an unknown or closed session',
        packet: event,
      );
      return false;
    }
    final normalized = event.copyWith(
      src: routerSourceId,
      epoch: session.epoch,
      seq: session.nextOutboundSeq(),
      ttl: event.ttl <= 0 ? _config.defaultTtl : event.ttl,
    );
    try {
      normalized.validate();
    } on FormatException catch (error) {
      _counters.rejectedInvalid++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.invalidPacket,
        'core event rejected: ${error.message}',
        session: session,
        packet: normalized,
      );
      return false;
    }
    final eventId = normalized.eventId;
    if (eventId != null && session.isDuplicateEvent(eventId)) {
      _counters.droppedDuplicate++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.duplicateEvent,
        'duplicate core event "$eventId" ignored',
        session: session,
        packet: normalized,
      );
      return false;
    }
    return _dispatchRouterEvent(session, normalized);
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
    _toolRuntime?.onCancel(session, cancelledEpoch: oldEpoch);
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
    _scheduleWork(_runPump);
  }

  void _runPump() {
    try {
      var processed = 0;
      while (_queue.isNotEmpty && processed < _pumpQuantum) {
        final entry = _queue.removeFirst();
        processed++;
        _noteWork();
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
      if (_queue.isEmpty) {
        _pumpScheduled = false;
        _endWork();
      } else {
        _scheduleWork(_runPump);
      }
    }
  }

  /// Schedules one pump turn.
  ///
  /// Turns run as microtasks while the work budget lasts; after
  /// [_pumpQuantum] work units the next turn is a macrotask (a timer), so a
  /// re-entrant producer cannot starve timers such as a scheduled `cancel`
  /// (step2-review H1).
  void _scheduleWork(void Function() callback) {
    if (_yieldBeforeNextTurn) {
      _yieldBeforeNextTurn = false;
      Timer.run(callback);
    } else {
      scheduleMicrotask(callback);
    }
  }

  void _scheduleInputTurn(_InputChannel channel) {
    _scheduleWork(() => unawaited(channel.pump()));
  }

  /// Counts one unit of router work toward the pump quantum.
  void _noteWork() {
    _workUnits++;
    if (_workUnits >= _pumpQuantum) {
      _workUnits = 0;
      _yieldBeforeNextTurn = true;
    }
  }

  void _beginHandler(RouterSession session) {
    _sessionHandlers.update(session, (count) => count + 1, ifAbsent: () => 1);
  }

  void _endHandler(RouterSession session) {
    final remaining = (_sessionHandlers[session] ?? 0) - 1;
    if (remaining > 0) {
      _sessionHandlers[session] = remaining;
      return;
    }
    _sessionHandlers.remove(session);
    if (_drainingSessions[session.sid] != session) return;
    _drainingSessions.remove(session.sid);
    final waiters = _drainWaiters.remove(session.sid);
    if (waiters == null) return;
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  /// Routes one packet along the graph subscriptions (SPEC 6.1: an input
  /// holds the list of outputs it listens to).
  ///
  /// Internal event kinds (`tool.*`, `confirmation.*`, `task.*`) are offered
  /// only to destination nodes that declare the kind in `supportedEvents`
  /// (SPEC 5). Other unsupported kinds are still delivered: a mismatch is a
  /// warning at connection time, not a prohibition.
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

    final toolRuntime = _toolRuntime;
    if (packet is EventPacket &&
        packet.kind == EventKinds.toolCall &&
        toolRuntime != null &&
        !_hasToolCallerNode) {
      _noteWork();
      _beginWork();
      unawaited(
        toolRuntime.handleToolCall(session, packet).whenComplete(_endWork),
      );
      return;
    }

    // The confirmation response is a user command without a model producer, so
    // the default graph has no explicit edge for it. Deliver it to every
    // non-origin node that declares the kind (the `tool_caller`), exactly like
    // an internal command (spec_graph §4.4).
    if (_hasToolCallerNode &&
        packet is EventPacket &&
        packet.kind == EventKinds.confirmationResponse) {
      _deliverInternalCommand(session, packet);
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
    final internalKind =
        packet is EventPacket && _internalEventKinds.contains(packet.kind)
        ? packet.kind
        : null;
    var hasSubscriber = false;
    for (final output in outputs) {
      final subscribers = _outputSubscribers[output];
      if (subscribers == null) continue;
      for (final input in subscribers) {
        hasSubscriber = true;
        if (internalKind != null) {
          final runtime = _nodes[input.nodeId];
          if (runtime != null &&
              !runtime.node.supportedEvents.contains(internalKind)) {
            // Internal router events reach only nodes that declare them
            // (SPEC 5); other events stay warning-only.
            continue;
          }
        }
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
    final result = channel.offer(delivery);
    switch (result.outcome) {
      case _OfferOutcome.accepted:
        _counters.delivered++;
        return true;
      case _OfferOutcome.replacedOldest:
        _counters.delivered++;
        _counters.overflowDropped++;
        final evicted = result.evicted!;
        _emit(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.inputQueueOverflow,
          'input queue full (depth ${channel.depth}): evicted the oldest '
          'packet sid="${evicted.packet.sid}" epoch=${evicted.packet.epoch} '
          'seq=${evicted.packet.seq}',
          // The evicted packet, not the session, is the subject of this
          // record: its epoch may be older than the session's current epoch
          // (step2-refix-review F2-01).
          packet: evicted.packet,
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

  /// Delivers an internal command event to every non-origin node that declares
  /// its kind, bypassing graph subscriptions.
  ///
  /// Used for `confirmation.response`: it is produced by the UI node, has no
  /// model producer and therefore no explicit producer-declared edge, but must
  /// reach the `tool_caller` node (spec_graph §4.4). Delivery uses the normal
  /// bounded input queues, so ordering and overflow behave like graph traffic.
  void _deliverInternalCommand(RouterSession session, EventPacket event) {
    final deliveredTo = <String>{};
    final forwarded = _decrementTtl(event);
    for (final runtime in _nodes.values) {
      if (runtime.node.id == event.src) continue;
      if (!runtime.node.supportedEvents.contains(event.kind)) continue;
      for (final entry in runtime.inputs.entries) {
        if (entry.value.port.type != PortType.event) continue;
        if (_offerToChannel(entry.value, _Delivery(session, forwarded))) {
          deliveredTo.add(runtime.node.id);
        }
      }
    }
    if (deliveredTo.isEmpty) {
      _counters.droppedUnrouted++;
      _emit(
        RouterDiagnosticLevel.debug,
        RouterDiagnosticCodes.unroutedEvent,
        'internal command "${event.kind}" from "${event.src}" has no '
        'declaring node; ignored',
        session: session,
        packet: event,
      );
    }
  }

  /// Broadcasts a router-produced event and reports whether any input
  /// accepted it.
  ///
  /// Router events are not graph traffic: they have no source output. An
  /// internal event (`tool.*`, `confirmation.*`, `task.*`) reaches only nodes
  /// that declare it (SPEC 5); other router events reach every event input.
  /// An event whose epoch is older than the session epoch is dropped by the
  /// generic stale-epoch check: late `execute`/`task` results and errors are
  /// recorded in the context/store but never delivered or used for generation
  /// (step4a-review C4-01).
  bool _dispatchRouterEvent(RouterSession session, EventPacket event) {
    if (!session.isOpen) return false;
    if (event.epoch < session.epoch) {
      _counters.droppedStale++;
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.staleEpoch,
        'router event "${event.kind}" of epoch ${event.epoch} is older than '
        'session epoch ${session.epoch}; not delivered',
        session: session,
        packet: event,
      );
      return false;
    }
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
    return delivered;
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

  /// Offers [delivery]'s packet to the fallback input declared
  /// by the failed node; reports whether it was accepted (SPEC 6.1).
  ///
  /// A fallback is ONE hop away: the packet goes to the first input of
  /// [NodeExecution.fallbackNodeId] whose type matches the packet, exactly as
  /// a graph link would deliver it. Loop protection is a visited set carried
  /// on the delivery, so a fallback chain can never re-enter a node that
  /// already handled this packet; `ttl` still bounds the total trip
  /// (A-12).
  ///
  /// Every rejection is explicit and diagnosed: an unknown node, no
  /// input of the packet type, an internal event kind the fallback does not
  /// declare (SPEC 5), an exhausted `ttl`, or an overflow at the fallback
  /// queue. In each case the caller reports the failure to the
  /// session instead of losing the packet in silence.
  bool _tryFallback(
    _InputChannel source,
    _Delivery delivery,
    _NodeFailure failure,
  ) {
    final fallbackId = source.node.execution.fallbackNodeId;
    if (fallbackId == null) return false;
    final packet = delivery.packet;

    bool unavailable(String reason) {
      _emit(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.nodeFallbackUnavailable,
        'fallback "$fallbackId" of node "${source.node.id}" cannot take the '
        'packet: $reason; the node failure is reported instead',
        session: delivery.session,
        packet: packet,
        nodeId: source.node.id,
        port: source.port.name,
      );
      return false;
    }

    final runtime = _nodes[fallbackId];
    if (runtime == null) {
      return unavailable('it is not a node of the graph');
    }
    if (delivery.fallbackTrail.contains(fallbackId)) {
      return unavailable('it already received this packet (fallback loop)');
    }
    if (packet.ttl <= 0) {
      _counters.droppedTtl++;
      return unavailable('its ttl reached 0');
    }
    final internalKind =
        packet is EventPacket && _internalEventKinds.contains(packet.kind)
        ? packet.kind
        : null;
    if (internalKind != null &&
        !runtime.node.supportedEvents.contains(internalKind)) {
      // Internal router events reach only nodes that declare them, and
      // a fallback is not an exception (SPEC 5).
      return unavailable(
        'it does not declare the internal kind "$internalKind"',
      );
    }
    _InputChannel? target;
    for (final port in runtime.node.inputs) {
      if (port.type.wireName != packet.type) continue;
      final channel = runtime.inputs[port.name];
      if (channel != null) {
        target = channel;
        break;
      }
    }
    if (target == null) {
      return unavailable('it has no "${packet.type}" input');
    }
    final forwarded = _decrementTtl(packet);
    final handedOver = _offerToChannel(
      target,
      _Delivery(
        delivery.session,
        forwarded,
        fallbackTrail: <String>{
          ...delivery.fallbackTrail,
          source.node.id,
          fallbackId,
        },
      ),
    );
    if (!handedOver) {
      // `_offerToChannel` diagnosed the overflow; the packet
      // is still lost, so the failure must reach the session.
      return false;
    }
    _counters.nodeFallbacks++;
    _emit(
      RouterDiagnosticLevel.warning,
      RouterDiagnosticCodes.nodeFallback,
      'packet handed from "${source.node.id}" to its fallback '
      '"$fallbackId.${target.port.name}" after ${failure.code}',
      session: delivery.session,
      packet: packet,
      nodeId: source.node.id,
      port: source.port.name,
    );
    return true;
  }

  /// Publishes the `session.error` of an unrecovered node failure (SPEC 5, 13).
  ///
  /// A required node's failure is fatal, an optional node's is not, and
  /// in both cases the router and the other nodes keep
  /// working: the failure never propagates out of the pump. Restarting
  /// the node by policy is not possible yet — node factories
  /// arrive with the real nodes — so the event is the actionable report.
  ///
  /// The payload carries identifiers only (code, compact text, failing node
  /// and its kind, attempt count, correlation of the packet), never
  /// an exception message or a payload (SPEC 13).
  void _publishNodeError(
    _InputChannel channel,
    _Delivery delivery,
    _NodeFailure failure,
  ) {
    final session = delivery.session;
    if (!session.isOpen) return;
    final packet = delivery.packet;
    final node = channel.node;
    final reported = publishEvent(
      EventPacket(
        sid: session.sid,
        ttl: _config.defaultTtl,
        epoch: session.epoch,
        seq: 0,
        ts: _clock(),
        src: routerSourceId,
        kind: EventKinds.sessionError,
        turnId: packet.turnId,
        responseId: packet.responseId,
        correlationId: packet.eventId,
        payload: <String, Object?>{
          'code': failure.code,
          'text': failure.text,
          'fatal': node.execution.required,
          'node_id': node.id,
          'node_kind': _graph.descriptorOf(node.id)?.type ?? node.type,
          'port': channel.port.name,
          'attempts': failure.attempts,
          'epoch': packet.epoch,
          'seq': packet.seq,
        },
      ),
    );
    if (!reported) {
      // Nothing accepted the report: the failure is
      // lost to the nodes and must be recorded as lost, never
      // presented as reported (SPEC 13).
      _emit(
        RouterDiagnosticLevel.error,
        RouterDiagnosticCodes.sessionErrorUndelivered,
        'node "${node.id}" failure could not be reported: '
        'session.error was not accepted by any input',
        session: session,
        packet: packet,
        nodeId: node.id,
        port: channel.port.name,
      );
      return;
    }
    _emit(
      RouterDiagnosticLevel.error,
      RouterDiagnosticCodes.sessionErrorPublished,
      'node "${node.id}" failure reported to the session as session.error '
      '(cause ${failure.code}, required ${node.execution.required})',
      session: session,
      packet: packet,
      nodeId: node.id,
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
        turnId: packet?.turnId,
        responseId: packet?.responseId,
        configRevision: packet?.configRevision,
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
  int nodeOperationFailures = 0;
  int nodeRetries = 0;
  int nodeTimeouts = 0;
  int nodeFallbacks = 0;
}
