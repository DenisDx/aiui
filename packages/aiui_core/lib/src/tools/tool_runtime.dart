/// Tool execution behind the router (SPEC 7.1–7.3, 7.7–7.10).
///
/// The router intercepts `tool.call` and hands it to [ToolRuntime]. The runtime
/// owns the execution pipeline:
///
/// 1. resolve the tool in the enabled [ToolRegistry] (unknown or disabled →
///    `tool.result` error, never an exception);
/// 2. validate arguments against the tool JSON Schema (SPEC 7.10);
/// 3. run the `tool.beforeCall` hook (allow/modify/refuse, SPEC 11.8);
/// 4. request confirmation for dangerous tools and await
///    `confirmation.response` (timeout counts as refusal, SPEC 7.8);
/// 5. execute with the mode-specific cancellation rule (SPEC 7.3);
/// 6. run the `tool.afterCall` hook, validate the result and deliver it;
/// 7. append the result or task notification to the session context log.
///
/// **Budgets.** When a [ToolBudgetResolver] is supplied, the effective
/// per-tool budget is enforced around the same pipeline: rate and
/// session/duration/volume caps at execution start, per-tool concurrency for
/// the call's lifetime, and the configured per-call timeout and result-size
/// cap. A violation becomes a secret-free correlated `tool.result` error plus
/// a diagnostic; the runtime never retries. See [ToolBudgetLimiter].
///
/// **Cancellation.** The runtime passes a [ToolCall] with [ToolCall.epoch] and,
/// for `request` calls only, a [ToolCall.cancellation] future. Barge-in and
/// session close complete that future; cancellation is cooperative. The
/// handler invocation races that future, so an uncooperative handler cannot
/// retain the call (or a timeout timer) after cancellation.
///
/// **Started boundary.** An `execute` or `task` call is protected from
/// barge-in from the moment [ToolRuntime] accepts it, before hooks and
/// confirmation (SPEC 7.3, 7.9). A `cancel` that arrives while the call waits
/// for confirmation does not cancel it; it continues after approval.
///
/// **Stale results (binding contract, step4a-review C4-01).** A late
/// `execute`/`task` result or error is written to the session context log and
/// the task store, and its event envelope keeps the ORIGINAL (stale) epoch.
/// The router's generic stale-epoch check then prevents node delivery and
/// generation; `payload.stale` remains for diagnostics. The runtime never
/// rewrites a late result into the current epoch.
///
/// **Arguments.** Arguments are deep-copied and frozen when the call is
/// accepted; hooks may replace them, but the replacement is frozen and
/// validated again before the confirmation snapshot and handler execution use
/// the same immutable object (step4a-review C4-03).
///
/// **Enable revocation.** The enabled state is resolved when the call arrives
/// and re-checked immediately before handler execution: a tool disabled while
/// the call waited for confirmation is not executed.
///
/// **Results are untrusted.** They are only checked for JSON compatibility and
/// size; they never change a policy or a permission decision.
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../router/diagnostics.dart';
import '../router/identifiers.dart';
import '../router/session.dart';
import 'json_schema_validator.dart';
import 'json_value.dart';
import 'task_store.dart';
import 'tool_budget.dart';
import 'tool_registry.dart';

/// Receives router-produced tool events for delivery by the router.
typedef ToolEventSink = void Function(RouterSession session, EventPacket event);

/// Returns the current time in milliseconds.
typedef ToolClock = int Function();

/// Error codes a tool handler may select through [ToolExecutionException].
///
/// Every other code describes a runtime-pipeline decision (disabled tool,
/// duplicate call, retargeting, task-store failure, limits). Those codes are
/// framework-reserved and are never taken from an untrusted handler; an unknown
/// or reserved value falls back to [ToolErrorCodes.executionError] (N4C-04).
const Set<String> _handlerSelectableErrorCodes = <String>{
  ToolErrorCodes.executionError,
  ToolErrorCodes.invalidResult,
  ToolErrorCodes.uncertainOutcome,
};

/// A handler-reported failure whose message is safe to show to the model.
///
/// Built-in tools use this for expected failures such as a missing secret or a
/// provider error. The runtime copies [message] into the `tool.result` error
/// instead of the generic runtime-type text. The message MUST NOT contain
/// secrets, credentials or sensitive payloads (SPEC 13); it is untrusted tool
/// output like any other tool text.
///
/// [code] may select only [ToolErrorCodes.executionError],
/// [ToolErrorCodes.invalidResult] or [ToolErrorCodes.uncertainOutcome]. Any
/// other value, including a framework-reserved code, is replaced by
/// [ToolErrorCodes.executionError] (N4C-04).
final class ToolExecutionException implements Exception {
  /// Creates a failure with a model-visible [message].
  ///
  /// [code] must be one of the stable [ToolErrorCodes] values. It defaults to
  /// [ToolErrorCodes.executionError]; a trusted provider may select a more
  /// precise code such as [ToolErrorCodes.invalidResult] or
  /// [ToolErrorCodes.uncertainOutcome]. The message MUST NOT contain secrets,
  /// credentials or sensitive payloads (SPEC 13); it is untrusted tool output
  /// like any other tool text.
  const ToolExecutionException(
    this.message, {
    this.code = ToolErrorCodes.executionError,
  });

  /// Human-readable, secret-free failure description.
  final String message;

  /// Stable error code placed in the correlated `tool.result`.
  final String code;

  @override
  String toString() => 'tool execution error: $message';
}

/// Stable error codes placed in the `error` object of `tool.result`.
abstract final class ToolErrorCodes {
  /// The `tool.call` payload has no usable tool name or arguments.
  static const String invalidCall = 'invalid_call';

  /// The tool is not registered.
  static const String unknownTool = 'unknown_tool';

  /// The tool exists but is disabled (SPEC 7.7, TOOL-01).
  static const String toolDisabled = 'tool_disabled';

  /// Arguments violate the tool JSON Schema (SPEC 7.10).
  static const String invalidArguments = 'invalid_arguments';

  /// The tool schema is outside the supported validator subset; the call is
  /// refused instead of executing without validation.
  static const String unsupportedSchema = 'unsupported_schema';

  /// A `tool.beforeCall` hook refused the call.
  static const String refused = 'refused';

  /// The user rejected the confirmation.
  static const String confirmationRejected = 'confirmation_rejected';

  /// The confirmation timed out; it counts as a refusal (SPEC 7.8).
  static const String confirmationTimeout = 'confirmation_timeout';

  /// The tool handler failed.
  static const String executionError = 'execution_error';

  /// The tool handler exceeded its time limit (SPEC 7.10).
  static const String timeout = 'timeout';

  /// A side-effecting call may or may not have reached the remote system.
  ///
  /// Used when an MCP session expiry interrupted an `execute`/`task` call: the
  /// operation is never retried automatically (SPEC 7.10), so the model or user
  /// must decide whether to retry deliberately (R4C-01).
  static const String uncertainOutcome = 'uncertain_outcome';

  /// The tool returned a non-JSON or oversized result.
  static const String invalidResult = 'invalid_result';

  /// The per-session concurrent call limit was exceeded (SPEC 7.10).
  static const String callLimit = 'call_limit';

  /// A per-tool `max_calls_per_minute` budget refused the call (SPEC 7.10).
  static const String rateLimited = 'rate_limited';

  /// A per-tool `max_calls_per_session` budget refused the call (SPEC 7.10).
  static const String sessionBudgetExceeded = 'session_budget_exceeded';

  /// A per-tool `max_concurrent_calls` budget refused the call (SPEC 7.10).
  static const String concurrencyLimit = 'concurrency_limit';

  /// A per-tool `max_duration_ms` budget refused the call (SPEC 7.10).
  static const String durationBudgetExceeded = 'duration_budget_exceeded';

  /// A per-tool `max_volume_bytes` budget refused or discarded the result
  /// (SPEC 7.10).
  static const String volumeBudgetExceeded = 'volume_budget_exceeded';

  /// Another active call in the same session already uses this call id.
  ///
  /// A duplicate is refused before hooks and confirmation, so it can never
  /// overwrite a pending confirmation entry (step4a-review R4-05).
  static const String duplicateCall = 'duplicate_call';

  /// A `task` call names a parent task that does not exist in this session.
  static const String invalidParent = 'invalid_parent';

  /// A `tool.beforeCall` hook retargeted the call to a tool with a different
  /// mode or confirmation policy. A hook may change arguments, not the
  /// cancellation/confirmation semantics of the call (step4a-review R4-02).
  static const String retargetRejected = 'retarget_rejected';

  /// The task store failed to persist a record (step4a-review C4-02).
  static const String storeError = 'store_error';
}

/// Trusted sources of `confirmation.response` (SPEC 7.8, 7.10).
///
/// Only a trusted UI may allow a dangerous call. The default trusts nodes of
/// kind `screen_chat`; the settings layer (SPEC 15 step 8) will supply the real
/// configuration. A response from any other source is rejected with a
/// diagnostic and never executes the call (step4a-review R4-01).
final class ToolConfirmationTrust {
  /// Creates a trusted-source configuration.
  ///
  /// [trustedNodeIds] matches graph node ids; [trustedKinds] matches node kinds
  /// resolved by the router. Both lists must be non-null; an empty list means
  /// that dimension trusts nothing.
  const ToolConfirmationTrust({
    this.trustedNodeIds = const <String>{},
    this.trustedKinds = const <String>{'screen_chat'},
  });

  /// Node ids allowed to answer confirmations.
  final Set<String> trustedNodeIds;

  /// Node kinds allowed to answer confirmations.
  final Set<String> trustedKinds;

  /// Whether a response from [nodeId] of [kind] is trusted.
  bool isTrusted({required String nodeId, String? kind}) =>
      trustedNodeIds.contains(nodeId) ||
      (kind != null && trustedKinds.contains(kind));
}

/// Resolves the kind of a graph node id for confirmation authorization.
typedef ToolNodeKindResolver = String? Function(String nodeId);

/// Stable `tool.status` payload states for the UI (SPEC 5, 7.1).
abstract final class ToolStatusStates {
  /// Waiting for a `confirmation.response` (SPEC 7.8).
  static const String awaitingConfirmation = 'awaiting_confirmation';

  /// The handler is running.
  static const String running = 'running';

  /// A task was created and started.
  static const String started = 'started';

  /// The call finished successfully.
  static const String complete = 'complete';

  /// The call failed, was refused or timed out.
  static const String error = 'error';

  /// A `request` call was cancelled; its result is discarded.
  static const String cancelled = 'cancelled';
}

/// Tool runtime limits (SPEC 7.10).
///
/// The defaults are the Stage 1 baseline; the settings layer (SPEC 15 step 8)
/// supplies the configured values through the same injected object.
final class ToolRuntimeConfig {
  const ToolRuntimeConfig._({
    required this.callTimeout,
    required this.confirmationTimeout,
    required this.taskTimeout,
    required this.maxResultBytes,
    required this.maxConcurrentCallsPerSession,
    required this.eventTtl,
    required this.storageTimeout,
  });

  /// Creates a configuration.
  ///
  /// Throws [ArgumentError] for a non-positive duration or limit.
  factory ToolRuntimeConfig({
    Duration callTimeout = const Duration(seconds: 30),
    Duration confirmationTimeout = const Duration(seconds: 60),
    Duration? taskTimeout,
    int maxResultBytes = 1024 * 1024,
    int maxConcurrentCallsPerSession = 8,
    int eventTtl = 16,
    Duration storageTimeout = const Duration(seconds: 10),
  }) {
    if (callTimeout <= Duration.zero) {
      throw ArgumentError.value(
        callTimeout,
        'callTimeout',
        'the per-call timeout must be positive',
      );
    }
    if (confirmationTimeout <= Duration.zero) {
      throw ArgumentError.value(
        confirmationTimeout,
        'confirmationTimeout',
        'the confirmation timeout must be positive',
      );
    }
    if (taskTimeout != null && taskTimeout <= Duration.zero) {
      throw ArgumentError.value(
        taskTimeout,
        'taskTimeout',
        'the task timeout must be positive when set',
      );
    }
    if (maxResultBytes <= 0) {
      throw ArgumentError.value(
        maxResultBytes,
        'maxResultBytes',
        'the result size limit must be positive',
      );
    }
    if (maxConcurrentCallsPerSession <= 0) {
      throw ArgumentError.value(
        maxConcurrentCallsPerSession,
        'maxConcurrentCallsPerSession',
        'the concurrent call limit must be positive',
      );
    }
    if (eventTtl <= 0) {
      throw ArgumentError.value(
        eventTtl,
        'eventTtl',
        'router-produced tool events need at least one hop',
      );
    }
    if (storageTimeout <= Duration.zero) {
      throw ArgumentError.value(
        storageTimeout,
        'storageTimeout',
        'the storage-operation timeout must be positive',
      );
    }
    return ToolRuntimeConfig._(
      callTimeout: callTimeout,
      confirmationTimeout: confirmationTimeout,
      taskTimeout: taskTimeout,
      maxResultBytes: maxResultBytes,
      maxConcurrentCallsPerSession: maxConcurrentCallsPerSession,
      eventTtl: eventTtl,
      storageTimeout: storageTimeout,
    );
  }

  /// Timeout of one `request`/`execute` handler invocation.
  final Duration callTimeout;

  /// How long a dangerous call waits for `confirmation.response` before it is
  /// refused (SPEC 7.8).
  final Duration confirmationTimeout;

  /// Optional timeout of a `task` handler; `null` means tasks are intentionally
  /// long-running and have no artificial call limit.
  final Duration? taskTimeout;

  /// Maximum serialized size of one tool result.
  final int maxResultBytes;

  /// Maximum number of unfinished calls per session, confirmations included.
  final int maxConcurrentCallsPerSession;

  /// TTL of router-produced tool events.
  final int eventTtl;

  /// Deadline for one task-store operation inside the runtime (default 10 s).
  ///
  /// A hung `init`/`save`/`find` must not leave task startup or router work
  /// pending forever. On timeout the runtime follows its explicit
  /// `store_error`/`task.failed` path; the underlying I/O is not cancellable
  /// and may still complete later. A timed-out running-record save is
  /// reconciled with [TaskStore.discard] so a late success does not publish a
  /// phantom task (R4B-06).
  final Duration storageTimeout;
}

enum _ConfirmationOutcome { allow, reject, timeout, cancelled, interrupted }

/// One unfinished tool call.
final class _ActiveCall {
  _ActiveCall({
    required this.session,
    required this.tool,
    required this.description,
    required this.mode,
    required this.correlationId,
    required this.providerCallId,
    required this.epoch,
    required this.seq,
    required this.turnId,
    required this.responseId,
    required this.parent,
  });

  final RouterSession session;
  String tool;
  String description;
  final ToolMode mode;
  final String correlationId;
  final String? providerCallId;
  final int epoch;
  final int seq;
  final String? turnId;
  final String? responseId;
  final String? parent;

  String? taskId;
  bool background = false;

  /// Effective budget of [tool], or `null` when budgeting is disabled.
  ToolBudget? budget;

  /// Whether [budget] holds one per-tool concurrency slot.
  bool budgetConcurrencyReserved = false;

  /// Whether [ToolBudgetLimiter.beginExecution] charged this call.
  bool budgetExecutionStarted = false;

  /// Runtime clock value taken when the execution charge started.
  int? budgetStartedAt;

  final Completer<void> _cancelled = Completer<void>();

  bool get isRequest => mode == ToolMode.request;

  bool get cancelled => _cancelled.isCompleted;

  Future<void> get cancellationFuture => _cancelled.future;

  void cancel() {
    if (!_cancelled.isCompleted) _cancelled.complete();
  }
}

final class _PendingConfirmation {
  _PendingConfirmation(this.call, this.completer);

  final _ActiveCall call;
  final Completer<_ConfirmationOutcome> completer;
  Timer? timer;
}

final class _ToolTimeout implements Exception {
  const _ToolTimeout();
}

/// Internal marker: the request handler was cancelled while running.
final class _ToolCancelled implements Exception {
  const _ToolCancelled();
}

/// Internal marker: the late-work fence stopped this pipeline step.
///
/// Raised instead of starting a handler, hook, confirmation, timer or normal
/// store/context write after shutdown began (N5R-01). Explicit interruption
/// store operations bypass the fence.
final class _ToolFenced implements Exception {
  const _ToolFenced();
}

/// Executes tool calls for the router (SPEC 7.1–7.3).
final class ToolRuntime implements AiuiDisposable {
  /// Creates a runtime.
  ///
  /// [hooks] is the frozen plugin registry; it supplies the
  /// `tool.beforeCall`/`tool.afterCall` chains and the error reporter wired to
  /// `session.error` (SPEC 11.5, F-01). [eventSink] may also be attached later
  /// with [attachEventSink]; the router attaches its dispatch callback so the
  /// runtime does not depend on the router implementation.
  ToolRuntime({
    required this._registry,
    required this._taskStore,
    required this._hooks,
    required this._diagnostics,
    this._eventSink,
    ToolClock? clock,
    ToolRuntimeConfig? config,
    ToolArgumentValidator? validator,
    ToolConfirmationTrust? confirmationTrust,
    ToolNodeKindResolver? kindResolver,
    TaskIdGenerator? taskIdGenerator,
    ToolBudgetResolver? budgetResolver,
  }) : _clock = clock ?? _systemClock,
       _config = config ?? ToolRuntimeConfig(),
       _validator = validator ?? const ToolArgumentValidator(),
       _confirmationTrust = confirmationTrust ?? const ToolConfirmationTrust(),
       _nodeKindResolver = kindResolver,
       _taskIdGenerator = taskIdGenerator ?? newTaskId,
       // ignore: prefer_initializing_formals
       _budgetResolver = budgetResolver;

  final ToolRegistry _registry;
  final TaskStore _taskStore;
  final AiuiRegistryImpl _hooks;
  final RouterDiagnosticSink _diagnostics;
  final ToolArgumentValidator _validator;
  final ToolRuntimeConfig _config;
  final ToolConfirmationTrust _confirmationTrust;
  final TaskIdGenerator _taskIdGenerator;
  final ToolBudgetResolver? _budgetResolver;
  ToolNodeKindResolver? _nodeKindResolver;
  ToolBudgetLimiter? _budgetLimiter;

  ToolEventSink? _eventSink;
  final List<ToolEventSink> _extraEventSinks = <ToolEventSink>[];
  ToolClock _clock;

  final Map<RouterSession, Set<_ActiveCall>> _pendingRequestCalls =
      <RouterSession, Set<_ActiveCall>>{};
  final Map<RouterSession, int> _activeCounts = <RouterSession, int>{};
  final Set<String> _activeCorrelationIds = <String>{};
  final Set<_ActiveCall> _activeCalls = <_ActiveCall>{};
  final Map<String, _PendingConfirmation> _pendingConfirmations =
      <String, _PendingConfirmation>{};
  final List<Completer<void>> _idleWaiters = <Completer<void>>[];
  final List<Completer<void>> _quiescenceWaiters = <Completer<void>>[];
  final Set<Timer> _timers = <Timer>{};

  int _backgroundTasks = 0;
  int _anonymousIds = 0;
  bool _disposed = false;

  /// Late-work fence (N5R-01).
  ///
  /// Set when the shutdown drain expires, before still-running tasks are marked
  /// interrupted, and at the start of [dispose]. After it is set, no handler,
  /// hook, confirmation, timer or normal context/store write may start; only the
  /// explicit interruption-store operations and the fence's own correlated
  /// confirmation results are allowed. [_disposed] additionally tears down
  /// timers and waiters.
  bool _fenced = false;
  Future<void>? _shutdownFuture;

  /// Message written to a running task that shutdown interrupts (R5-05).
  static const String _shutdownInterruptedMessage =
      'interrupted: the application shut down while the task was running; it '
      'was not resumed';

  /// Number of unfinished calls, confirmations included.
  int get activeCalls =>
      _activeCounts.values.fold<int>(0, (sum, count) => sum + count);

  /// Number of calls waiting for a confirmation response.
  int get pendingConfirmations => _pendingConfirmations.length;

  /// Number of tasks still running in the background.
  int get backgroundTasks => _backgroundTasks;

  /// Number of invocation, confirmation and storage timers currently armed.
  ///
  /// Exposed so shutdown tests can prove that no framework timer outlives the
  /// runtime (R5-05).
  int get activeTimers => _timers.length;

  /// Current call/time/volume usage of [tool] in [sessionId] (SPEC 7.10).
  ///
  /// Returns [ToolBudgetUsage.empty] when no budget resolver is configured.
  ToolBudgetUsage budgetUsageFor(String tool, String sessionId) =>
      _budgetLimiter?.usageFor(tool, sessionId) ?? ToolBudgetUsage.empty;

  ToolBudgetLimiter get _limiter =>
      _budgetLimiter ??= ToolBudgetLimiter(clock: () => _clock());

  /// Attaches the router dispatch callback.
  ///
  /// This is the primary sink. Additional sinks may be registered with
  /// [addEventSink]; for example the graph `tool_caller` node forwards runtime
  /// events to its declared graph outputs while the router keeps broadcasting
  /// them to every node that declares the kind.
  void attachEventSink(ToolEventSink sink) {
    _eventSink = sink;
  }

  /// Adds a secondary runtime-event sink.
  ///
  /// Sinks run in registration order after the primary [attachEventSink] sink.
  /// A sink is never added twice.
  void addEventSink(ToolEventSink sink) {
    if (_extraEventSinks.contains(sink)) return;
    _extraEventSinks.add(sink);
  }

  /// Removes a sink previously registered with [addEventSink].
  bool removeEventSink(ToolEventSink sink) => _extraEventSinks.remove(sink);

  void _emitRuntimeEvent(RouterSession session, EventPacket event) {
    _eventSink?.call(session, event);
    for (final sink in List<ToolEventSink>.of(_extraEventSinks)) {
      sink(session, event);
    }
  }

  /// Attaches the graph node-kind resolver used to authorize confirmations.
  ///
  /// The router supplies it because only the graph knows node kinds. Without a
  /// resolver, only [ToolConfirmationTrust.trustedNodeIds] can authorize a
  /// response.
  void attachNodeKindResolver(ToolNodeKindResolver resolver) {
    _nodeKindResolver = resolver;
  }

  /// Replaces the clock (tests).
  void attachClock(ToolClock clock) {
    _clock = clock;
  }

  /// Handles one intercepted `tool.call` (SPEC 7.1).
  ///
  /// Never throws to the caller: every failure becomes a `tool.result` error
  /// or a diagnostic. The future completes when the call reached a terminal
  /// state; `task` calls complete when the task started and continue in the
  /// background (see [waitForIdle]).
  Future<void> handleToolCall(RouterSession session, EventPacket event) async {
    if (_fenced) return;
    try {
      await _handleToolCall(session, event);
    } catch (error) {
      _diagnose(
        RouterDiagnosticLevel.error,
        RouterDiagnosticCodes.toolExecutionError,
        'tool call handling failed (${error.runtimeType})',
        session,
      );
    }
  }

  /// Applies one `confirmation.response` event (SPEC 7.8).
  ///
  /// Returns whether the response matched a pending confirmation. An unknown
  /// or malformed response is ignored with a diagnostic; it never executes
  /// anything by itself.
  bool handleConfirmationResponse(RouterSession session, EventPacket response) {
    final payload = response.payload ?? const <String, Object?>{};
    final callId = payload['call_id'];
    if (callId is! String || callId.isEmpty) {
      _diagnose(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.toolCallInvalid,
        'confirmation.response has no call_id',
        session,
      );
      return false;
    }
    final allow = _readDecision(payload);
    if (allow == null) {
      _diagnose(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.toolCallInvalid,
        'confirmation.response has no allow/reject decision',
        session,
        callId: callId,
      );
      return false;
    }
    final kind = _nodeKindResolver?.call(response.src);
    if (!_confirmationTrust.isTrusted(nodeId: response.src, kind: kind)) {
      _diagnose(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.toolConfirmationForbidden,
        'confirmation.response from untrusted source "${response.src}" was '
        'rejected; nothing was executed',
        session,
        callId: callId,
      );
      return false;
    }
    final matched = _completeConfirmation(
      session,
      callId,
      allow ? _ConfirmationOutcome.allow : _ConfirmationOutcome.reject,
    );
    if (!matched) {
      _diagnose(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.toolCallInvalid,
        'confirmation response for an unknown or expired call',
        session,
        callId: callId,
      );
    }
    return matched;
  }

  /// Cancels unfinished `request` calls of [session] (SPEC 7.3, 7.9).
  ///
  /// Called by the router after a `cancel` advanced the epoch. `execute` and
  /// `task` calls are not touched; pending confirmations of such calls stay
  /// open until the user answers or the timeout refuses them.
  void onCancel(RouterSession session, {int? cancelledEpoch}) {
    final pending = _pendingRequestCalls[session];
    if (pending == null) return;
    for (final active in List<_ActiveCall>.of(pending)) {
      if (cancelledEpoch != null && active.epoch > cancelledEpoch) continue;
      active.cancel();
    }
  }

  /// Cancels `request` calls and refuses pending confirmations when a session
  /// closes (SPEC 6.4, 7.3).
  ///
  /// `execute` and `task` calls keep running; their result is still written to
  /// the task store/context log but there is no session to notify.
  void onSessionClosed(RouterSession session) {
    for (final active in List<_ActiveCall>.of(
      _pendingRequestCalls[session] ?? const <_ActiveCall>{},
    )) {
      active.cancel();
    }
    for (final pending in _pendingConfirmations.values.toList()) {
      if (!identical(pending.call.session, session)) continue;
      _completeConfirmation(
        session,
        pending.call.correlationId,
        _ConfirmationOutcome.reject,
      );
    }
    _maybeReleaseSessionBudget(session);
  }

  /// Waits until every background `task` handler finished.
  Future<void> waitForIdle() {
    if (_backgroundTasks == 0) return Future<void>.value();
    final completer = Completer<void>();
    _idleWaiters.add(completer);
    return completer.future;
  }

  /// Waits until no call (request, execute or task) and no background
  /// operation is unfinished.
  ///
  /// Confirmations are part of an active call, so this also waits for them
  /// until [closeSession]/[dispose] refuses them.
  Future<void> waitForQuiescence() {
    if (_disposed || _isQuiescent) return Future<void>.value();
    final completer = Completer<void>();
    _quiescenceWaiters.add(completer);
    return completer.future;
  }

  /// Shuts the runtime down with a bounded drain (R5-05).
  ///
  /// Waits up to [drainTimeout] for active `execute`/`task` calls and background
  /// reconciliation to finish. When the bound expires, the late-work fence is
  /// set BEFORE interruption handling (N5R-01): pending confirmations are
  /// resolved with a correlated result, running task records are marked
  /// [TaskState.error] with an explicit interruption reason and a pending
  /// notification for the next session, and work that is still executing has
  /// its late results ignored. The runtime is then disposed: all invocation,
  /// confirmation and storage timers are cancelled and no further normal store
  /// or context writes are made. Idempotent.
  Future<void> shutdown({Duration drainTimeout = const Duration(seconds: 2)}) {
    final existing = _shutdownFuture;
    if (existing != null) return existing;
    final completer = Completer<void>();
    _shutdownFuture = completer.future;
    Future<void>(() async {
      Object? failure;
      StackTrace? failureStack;
      try {
        var drained = false;
        try {
          await waitForQuiescence().timeout(drainTimeout);
          drained = true;
        } on TimeoutException {
          drained = false;
        }
        if (!drained) {
          // Fence FIRST: late pipeline continuations must not start handlers,
          // hooks, confirmations, timers or normal writes while the
          // interruption records are being written (N5R-01).
          _fenceLateWork();
          await _interruptOutstandingTasks();
        }
      } catch (error, stackTrace) {
        failure = error;
        failureStack = stackTrace;
      } finally {
        dispose();
        if (!completer.isCompleted) {
          if (failure != null) {
            completer.completeError(failure, failureStack);
          } else {
            completer.complete();
          }
        }
      }
    });
    return completer.future;
  }

  /// Releases timers and waiters; safe to call more than once.
  ///
  /// The late-work fence is set first: pending confirmations are resolved as
  /// interrupted (with a correlated best-effort result while the session is
  /// still open) and no handler, hook, timer or normal context/store write can
  /// start afterwards. Every tracked invocation, confirmation and storage timer
  /// is cancelled. Results of handlers that still finish after disposal are
  /// ignored: no session log or task-store write happens after this call
  /// (R5-05, N5R-01).
  @override
  void dispose() {
    if (_disposed) return;
    _fenceLateWork();
    _disposed = true;
    for (final timer in _timers.toList()) {
      timer.cancel();
    }
    _timers.clear();
    _pendingConfirmations.clear();
    for (final pending in _pendingRequestCalls.values) {
      for (final active in pending) {
        active.cancel();
      }
    }
    for (final waiter in _idleWaiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
    _idleWaiters.clear();
    _completeQuiescenceWaiters();
  }

  /// Sets the fence and resolves confirmations pending at fence time.
  ///
  /// A call that waited for confirmation is completed with
  /// [_ConfirmationOutcome.interrupted] and receives one correlated `tool.result`
  /// error while its session is still open, so it can never stay hanging on
  /// shutdown (N5R-01). The pipeline continuation returns silently for the
  /// interrupted outcome; it does not start a handler or write again.
  void _fenceLateWork() {
    if (_fenced) return;
    _fenced = true;
    for (final key in _pendingConfirmations.keys.toList()) {
      final pending = _pendingConfirmations.remove(key);
      if (pending == null) continue;
      _cancelTrackedTimer(pending.timer);
      if (pending.completer.isCompleted) continue;
      _emitTerminalError(
        session: pending.call.session,
        event: null,
        active: pending.call,
        tool: pending.call.tool,
        mode: pending.call.mode,
        correlationId: pending.call.correlationId,
        code: ToolErrorCodes.executionError,
        message:
            'the application shut down while the call awaited confirmation; '
            'it was not executed',
        diagnosticCode: RouterDiagnosticCodes.toolExecutionError,
        allowAfterFence: true,
      );
      pending.completer.complete(_ConfirmationOutcome.interrupted);
    }
  }

  bool get _isQuiescent => _activeCalls.isEmpty && _backgroundTasks == 0;

  void _completeQuiescenceWaiters() {
    final waiters = List<Completer<void>>.of(_quiescenceWaiters);
    _quiescenceWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  /// Marks task records of still-active calls as interrupted on shutdown.
  ///
  /// Uses the same bounded storage path as normal writes; these interruption
  /// operations are explicitly allowed after the late-work fence (N5R-01). A
  /// store failure is a diagnostic and leaves the record for the restart
  /// interruption pass.
  Future<void> _interruptOutstandingTasks() async {
    if (_disposed) return;
    for (final active in List<_ActiveCall>.of(_activeCalls)) {
      final taskId = active.taskId;
      if (taskId == null) continue;
      try {
        final record = await _storeOperation(
          'find interrupted task record',
          () => _taskStore.find(taskId),
          allowAfterFence: true,
        );
        if (record == null ||
            (record.state != TaskState.running &&
                record.state != TaskState.newTask)) {
          continue;
        }
        if (_disposed) return;
        await _storeOperation(
          'save interrupted task record',
          () => _taskStore.save(
            record.copyWith(
              state: TaskState.error,
              updatedAt: _clock(),
              error: _shutdownInterruptedMessage,
              notificationPending: record.parent == null && !record.archived,
            ),
          ),
          allowAfterFence: true,
        );
      } catch (error) {
        _diagnose(
          RouterDiagnosticLevel.warning,
          RouterDiagnosticCodes.taskStoreError,
          'the running task "$taskId" could not be marked interrupted '
          '(${_storeFailureText(error)})',
          active.session,
          callId: active.correlationId,
        );
      }
    }
  }

  Future<void> _handleToolCall(RouterSession session, EventPacket event) async {
    final payload = event.payload ?? const <String, Object?>{};
    final toolName = payload['name'];
    final correlationId = _correlationId(session, event, payload);

    if (toolName is! String || toolName.trim().isEmpty) {
      _emitTerminalError(
        session: session,
        event: event,
        tool: null,
        mode: null,
        correlationId: correlationId,
        code: ToolErrorCodes.invalidCall,
        message: 'the tool call has no tool name',
        diagnosticCode: RouterDiagnosticCodes.toolCallInvalid,
      );
      return;
    }

    final arguments = _readArguments(payload['arguments']);
    if (arguments == null) {
      _emitTerminalError(
        session: session,
        event: event,
        tool: toolName,
        mode: null,
        correlationId: correlationId,
        code: ToolErrorCodes.invalidCall,
        message: 'tool arguments must be a JSON object',
        diagnosticCode: RouterDiagnosticCodes.toolCallInvalid,
      );
      return;
    }

    final registration = _registry.find(toolName);
    if (registration == null) {
      final known = _registry.isKnown(toolName);
      _emitTerminalError(
        session: session,
        event: event,
        tool: toolName,
        mode: null,
        correlationId: correlationId,
        code: known ? ToolErrorCodes.toolDisabled : ToolErrorCodes.unknownTool,
        message: known ? 'the tool is disabled' : 'the tool is not registered',
        diagnosticCode: known
            ? RouterDiagnosticCodes.toolDisabled
            : RouterDiagnosticCodes.toolUnknown,
      );
      return;
    }

    final active = _ActiveCall(
      session: session,
      tool: toolName,
      description: registration.spec.description,
      mode: registration.spec.mode,
      correlationId: correlationId,
      providerCallId: payload['call_id'] is String
          ? payload['call_id'] as String
          : null,
      epoch: event.epoch,
      seq: event.seq,
      turnId: event.turnId,
      responseId: event.responseId,
      parent: payload['parent'] is String ? payload['parent'] as String : null,
    );

    final correlationKey = _confirmationKey(session, correlationId);
    if (_activeCorrelationIds.contains(correlationKey)) {
      _emitTerminalError(
        session: session,
        event: event,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.duplicateCall,
        message:
            'an active call in this session already uses this call id; the '
            'duplicate was not started',
        diagnosticCode: RouterDiagnosticCodes.toolCallInvalid,
      );
      return;
    }

    if (!_tryBeginActive(active)) {
      _emitTerminalError(
        session: session,
        event: event,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.callLimit,
        message: 'too many concurrent tool calls in this session',
        diagnosticCode: RouterDiagnosticCodes.toolLimitExceeded,
      );
      return;
    }

    try {
      final admission = _acquireBudget(
        active,
        active.tool,
        _jsonByteLength(arguments) ?? 0,
      );
      if (admission != null) {
        _emitBudgetViolation(active, admission);
        return;
      }
      if (active.mode == ToolMode.task &&
          active.parent != null &&
          !await _validateParent(active)) {
        return;
      }
      if (_fenced) return;
      if (!_validateArguments(active, registration.spec, arguments)) return;

      var effectiveCall = ToolCall(
        name: active.tool,
        arguments: arguments,
        callId: active.providerCallId,
        sessionId: session.sid,
        epoch: active.epoch,
        cancellation: active.isRequest ? active.cancellationFuture : null,
      );

      ToolCallResult decision;
      try {
        decision = await _hooks.runHook(
          HookPoints.toolBeforeCall,
          ToolCallInput(call: effectiveCall, sessionId: session.sid),
          (input) async => ToolCallResult.allow(input.call),
          sid: session.sid,
          epoch: active.epoch,
          seq: active.seq,
        );
      } catch (error) {
        _emitTerminalError(
          session: session,
          event: event,
          tool: active.tool,
          mode: active.mode,
          correlationId: active.correlationId,
          code: ToolErrorCodes.executionError,
          message: 'tool.beforeCall hook failed (${error.runtimeType})',
          diagnosticCode: RouterDiagnosticCodes.toolExecutionError,
        );
        return;
      }

      // The hook is an await point; shutdown may have begun while it ran.
      // Never continue into confirmation, afterCall or a handler after the
      // fence (N5R-01).
      if (_fenced) return;

      if (decision.refused) {
        if (active.cancelled) {
          _emitCancelled(active);
          return;
        }
        _emitTerminalError(
          session: session,
          event: event,
          tool: active.tool,
          mode: active.mode,
          correlationId: active.correlationId,
          code: ToolErrorCodes.refused,
          message: decision.reason ?? 'the tool call was refused by a hook',
          diagnosticCode: RouterDiagnosticCodes.toolRefused,
        );
        return;
      }

      effectiveCall = decision.call!.copyWith(
        sessionId: session.sid,
        epoch: active.epoch,
        cancellation: active.isRequest ? active.cancellationFuture : null,
      );
      if (active.cancelled) {
        _emitCancelled(active);
        return;
      }

      // Freeze the hook's replacement once; the confirmation snapshot and the
      // handler receive this same immutable object (C4-03).
      final frozenArguments = freezeJsonObject(effectiveCall.arguments);
      if (frozenArguments == null) {
        _emitTerminalError(
          session: session,
          event: event,
          tool: effectiveCall.name,
          mode: active.mode,
          correlationId: active.correlationId,
          code: ToolErrorCodes.invalidArguments,
          message: 'the modified arguments are not JSON-compatible',
          diagnosticCode: RouterDiagnosticCodes.toolArgumentsInvalid,
        );
        return;
      }
      effectiveCall = effectiveCall.copyWith(arguments: frozenArguments);

      final effectiveRegistration = effectiveCall.name == active.tool
          ? registration
          : _registry.find(effectiveCall.name);
      if (effectiveRegistration == null) {
        if (active.cancelled) {
          _emitCancelled(active);
          return;
        }
        final known = _registry.isKnown(effectiveCall.name);
        _emitTerminalError(
          session: session,
          event: event,
          tool: effectiveCall.name,
          mode: active.mode,
          correlationId: active.correlationId,
          code: known
              ? ToolErrorCodes.toolDisabled
              : ToolErrorCodes.unknownTool,
          message: known
              ? 'the modified tool is disabled'
              : 'the modified tool is not registered',
          diagnosticCode: known
              ? RouterDiagnosticCodes.toolDisabled
              : RouterDiagnosticCodes.toolUnknown,
        );
        return;
      }
      // A beforeCall hook may change arguments and (same-policy) the tool
      // name, but not the cancellation mode or the confirmation policy: that
      // would let a hook turn a cancelled call into a protected one or skip a
      // confirmation. Explicit rejection keeps cancellation bookkeeping
      // coherent (step4a-review R4-02).
      if (effectiveRegistration.spec.mode != active.mode ||
          effectiveRegistration.spec.confirmation !=
              registration.spec.confirmation) {
        _emitTerminalError(
          session: session,
          event: event,
          tool: active.tool,
          mode: active.mode,
          correlationId: active.correlationId,
          code: ToolErrorCodes.retargetRejected,
          message:
              'tool.beforeCall cannot retarget "${active.tool}" to '
              '"${effectiveCall.name}": the mode or confirmation policy '
              'differs',
          diagnosticCode: RouterDiagnosticCodes.toolRetargetRejected,
        );
        return;
      }
      if (effectiveCall.name != active.tool) {
        final retarget = _retargetBudget(
          active,
          active.tool,
          effectiveCall.name,
          _jsonByteLength(effectiveCall.arguments) ?? 0,
        );
        if (retarget != null) {
          active.tool = effectiveCall.name;
          _emitBudgetViolation(active, retarget);
          return;
        }
      }
      active.tool = effectiveCall.name;
      active.description = effectiveRegistration.spec.description;
      if (!_validateArguments(
        active,
        effectiveRegistration.spec,
        effectiveCall.arguments,
      )) {
        return;
      }

      if (effectiveRegistration.spec.confirmation ==
          ToolConfirmationPolicy.required) {
        // Compute the target before any pending state exists. A throwing
        // tool-supplied extractor must produce a correlated terminal error and
        // leave no confirmation entry behind (step4a-review N4-02).
        final String confirmationTarget;
        try {
          confirmationTarget = _confirmationTarget(
            effectiveRegistration.spec,
            effectiveCall.arguments,
          );
        } catch (error) {
          _emitTerminalError(
            session: session,
            event: null,
            active: active,
            tool: active.tool,
            mode: active.mode,
            correlationId: active.correlationId,
            code: ToolErrorCodes.executionError,
            message:
                'the confirmation target could not be built '
                '(${error.runtimeType}); the call was not executed',
            diagnosticCode: RouterDiagnosticCodes.toolExecutionError,
          );
          return;
        }
        _diagnose(
          RouterDiagnosticLevel.info,
          RouterDiagnosticCodes.toolConfirmationRequired,
          'tool "${active.tool}" requires confirmation',
          session,
          callId: active.correlationId,
        );
        _emitStatus(active, ToolStatusStates.awaitingConfirmation);
        final outcome = await _awaitConfirmation(
          active,
          effectiveCall,
          effectiveRegistration.spec,
          confirmationTarget,
        );
        if (outcome != _ConfirmationOutcome.allow) {
          // The fence already emitted the correlated interruption result.
          if (outcome == _ConfirmationOutcome.interrupted) return;
          if (active.cancelled) {
            _emitCancelled(active);
          } else if (outcome == _ConfirmationOutcome.cancelled) {
            _emitCancelled(active);
          } else if (outcome == _ConfirmationOutcome.timeout) {
            _emitTerminalError(
              session: session,
              event: null,
              active: active,
              tool: active.tool,
              mode: active.mode,
              correlationId: active.correlationId,
              code: ToolErrorCodes.confirmationTimeout,
              message: 'confirmation timed out; the call was not executed',
              diagnosticCode: RouterDiagnosticCodes.toolConfirmationTimeout,
            );
          } else {
            _emitTerminalError(
              session: session,
              event: null,
              active: active,
              tool: active.tool,
              mode: active.mode,
              correlationId: active.correlationId,
              code: ToolErrorCodes.confirmationRejected,
              message: 'the call was rejected; it was not executed',
              diagnosticCode: RouterDiagnosticCodes.toolConfirmationRejected,
            );
          }
          return;
        }
      }

      if (_fenced) return;
      if (active.cancelled) {
        _emitCancelled(active);
        return;
      }

      // Snapshot-vs-recheck: the registration resolved above is the pipeline
      // snapshot; the tool may have been disabled while the call waited for
      // confirmation. Re-check immediately before execution (TOOL-01).
      if (!_registry.isEnabled(active.tool)) {
        _emitTerminalError(
          session: session,
          event: event,
          active: active,
          tool: active.tool,
          mode: active.mode,
          correlationId: active.correlationId,
          code: ToolErrorCodes.toolDisabled,
          message: 'the tool was disabled before execution',
          diagnosticCode: RouterDiagnosticCodes.toolDisabled,
        );
        return;
      }

      // Authoritative rate/session/duration/argument-volume check. It charges
      // the call only when it may execute (SPEC 7.10).
      final budgetViolation = _beginBudgetExecution(
        active,
        effectiveCall.arguments,
      );
      if (budgetViolation != null) {
        _emitBudgetViolation(active, budgetViolation);
        return;
      }

      if (active.mode == ToolMode.task) {
        await _startTask(active, effectiveCall, effectiveRegistration);
        return;
      }

      if (_fenced) return;
      _emitStatus(active, ToolStatusStates.running);
      // ignore: avoid_init_to_null
      Object? raw = null;
      ToolBudgetViolation? afterExecution;
      try {
        raw = await _invoke(
          effectiveRegistration.handler,
          effectiveCall,
          _effectiveCallTimeout(active),
          cancel: active.isRequest ? active.cancellationFuture : null,
        );
      } on _ToolFenced {
        return;
      } on _ToolCancelled {
        _emitCancelled(active);
        return;
      } on _ToolTimeout {
        if (active.cancelled) {
          _emitCancelled(active);
          return;
        }
        _emitTerminalError(
          session: session,
          event: event,
          tool: active.tool,
          mode: active.mode,
          correlationId: active.correlationId,
          code: ToolErrorCodes.timeout,
          message: 'the tool did not finish in time; it was not retried',
          diagnosticCode: RouterDiagnosticCodes.toolTimeout,
        );
        return;
      } catch (error) {
        if (active.cancelled) {
          _emitCancelled(active);
          return;
        }
        _emitTerminalError(
          session: session,
          event: event,
          tool: active.tool,
          mode: active.mode,
          correlationId: active.correlationId,
          code: _errorCode(error),
          message: _executionErrorText(error),
          diagnosticCode: RouterDiagnosticCodes.toolExecutionError,
        );
        return;
      } finally {
        afterExecution = _endBudgetExecution(active, raw);
      }

      if (afterExecution != null) {
        _emitBudgetViolation(active, afterExecution);
        return;
      }
      if (active.cancelled) {
        _emitCancelled(active);
        return;
      }

      // Shutdown may have begun while the handler ran: never enter afterCall or
      // write a late result after the fence (N5R-01).
      if (_fenced) return;
      await _finishCall(active, effectiveCall, raw);
    } finally {
      if (!active.background) _endActive(active);
    }
  }

  Future<void> _finishCall(
    _ActiveCall active,
    ToolCall call,
    Object? raw,
  ) async {
    if (_fenced) return;
    if (active.cancelled) {
      _emitCancelled(active);
      return;
    }
    final resultProblem = _resultProblem(
      raw,
      maxBytes: _effectiveMaxResultBytes(active),
    );
    if (resultProblem != null) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.invalidResult,
        message: resultProblem,
        diagnosticCode: RouterDiagnosticCodes.toolResultInvalid,
      );
      return;
    }

    final output = await _runAfterCall(active, call, raw, false);
    if (_fenced) return;
    if (active.cancelled) {
      _emitCancelled(active);
      return;
    }
    if (output.isError) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.executionError,
        message: 'the tool result was marked as an error',
        diagnosticCode: RouterDiagnosticCodes.toolExecutionError,
      );
      return;
    }
    // Freeze the FINAL post-afterCall value once. The same immutable snapshot
    // is validated, emitted, appended to the context and stored, so a handler
    // or hook that retains the original object cannot mutate what the user or
    // the store sees (step4a-review N4-01).
    final frozenResult = freezeJsonValue(output.result);
    if (output.result != null && frozenResult == null) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.invalidResult,
        message: 'the tool result is not JSON-compatible',
        diagnosticCode: RouterDiagnosticCodes.toolResultInvalid,
      );
      return;
    }
    final afterProblem = _resultProblem(
      frozenResult,
      maxBytes: _effectiveMaxResultBytes(active),
    );
    if (afterProblem != null) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.invalidResult,
        message: afterProblem,
        diagnosticCode: RouterDiagnosticCodes.toolResultInvalid,
      );
      return;
    }

    _deliverSuccess(active, frozenResult);
  }

  /// Validates a model-supplied `parent` task id (step4a-review R4-04).
  ///
  /// A parent must exist in the task store and belong to the same session.
  /// An invalid parent is rejected explicitly instead of silently treating the
  /// child as parentless (which would change notification semantics).
  Future<bool> _validateParent(_ActiveCall active) async {
    final parentId = active.parent;
    if (parentId == null || parentId.isEmpty) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.invalidParent,
        message: 'the parent task id is empty',
        diagnosticCode: RouterDiagnosticCodes.toolCallInvalid,
      );
      return false;
    }
    final TaskRecord? parent;
    try {
      parent = await _storeOperation(
        'find parent task',
        () => _taskStore.find(parentId),
      );
    } catch (error) {
      if (_fenced) return false;
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.storeError,
        message:
            'the task store ${_storeFailureText(error)} while verifying the '
            'parent task',
        diagnosticCode: RouterDiagnosticCodes.taskStoreError,
      );
      return false;
    }
    if (parent == null || parent.sid != active.session.sid) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.invalidParent,
        message: 'the parent task does not exist in this session',
        diagnosticCode: RouterDiagnosticCodes.toolCallInvalid,
      );
      return false;
    }
    return true;
  }

  Future<void> _startTask(
    _ActiveCall active,
    ToolCall call,
    ToolRegistration registration,
  ) async {
    if (_fenced) return;
    final String taskId;
    try {
      taskId = _taskIdGenerator();
    } catch (error) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.executionError,
        message:
            'the task id generator failed (${error.runtimeType}); the task '
            'was not started',
        diagnosticCode: RouterDiagnosticCodes.toolExecutionError,
      );
      return;
    }
    if (taskId.isEmpty) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.executionError,
        message:
            'the task id generator returned an empty id; the task was '
            'not started',
        diagnosticCode: RouterDiagnosticCodes.toolExecutionError,
      );
      return;
    }
    active.taskId = taskId;
    final now = _clock();
    try {
      await _storeOperation(
        'save running task record',
        () => _taskStore.save(
          TaskRecord(
            taskId: taskId,
            tool: active.tool,
            state: TaskState.running,
            epoch: active.epoch,
            createdAt: now,
            updatedAt: now,
            parent: active.parent,
            sid: active.session.sid,
          ),
        ),
      );
    } catch (error) {
      active.taskId = null;
      if (_fenced) return;
      // The caller stopped waiting, but the backend I/O may still complete. A
      // late success must not leave a phantom running task that would notify as
      // interrupted on restart. `discard` is ordered after the pending save and
      // removes the record if the late write lands (R4B-06). It is tracked as a
      // background operation so `waitForIdle` includes it, but it is not part of
      // the call's active-call count.
      _beginBackground();
      unawaited(
        _reconcileAbandonedTask(active, taskId).whenComplete(_endBackground),
      );
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.storeError,
        message:
            'the task store ${_storeFailureText(error)}; the task was not '
            'started',
        diagnosticCode: RouterDiagnosticCodes.taskStoreError,
      );
      return;
    }
    if (_fenced) {
      // The running record stays for the restart interruption pass; no event or
      // background work may start after shutdown (R5-05, N5R-01).
      return;
    }
    _emit(active.session, EventKinds.taskStarted, <String, Object?>{
      'task_id': taskId,
      'tool': active.tool,
      'parent': active.parent,
    }, active);
    _emitSuccess(active, <String, Object?>{
      'task_id': taskId,
      'status': 'started',
    });
    _emitStatus(active, ToolStatusStates.started);
    _diagnose(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.taskStarted,
      'task "$taskId" started for tool "${active.tool}"',
      active.session,
      callId: active.correlationId,
    );

    active.background = true;
    _beginBackground();
    unawaited(
      _runTask(active, call, registration).whenComplete(() {
        _endBackground();
        _endActive(active);
      }),
    );
  }

  /// Reconciles a running record whose save outcome is unknown (R4B-06).
  ///
  /// The runtime already reported `store_error` and never started the task. The
  /// discard operation is queued behind the pending save, so a late success is
  /// removed instead of becoming a phantom running task. Failures are
  /// diagnostic-only: the model was already told the task did not start.
  Future<void> _reconcileAbandonedTask(
    _ActiveCall active,
    String taskId,
  ) async {
    if (_fenced) return;
    try {
      await _storeOperation(
        'discard abandoned task record',
        () => _taskStore.discard(taskId),
      );
    } catch (error) {
      _diagnose(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.taskStoreError,
        'the abandoned task record could not be reconciled '
        '(${_storeFailureText(error)})',
        active.session,
        callId: active.correlationId,
      );
    }
  }

  Future<void> _runTask(
    _ActiveCall active,
    ToolCall call,
    ToolRegistration registration,
  ) async {
    var budgetSettled = false;
    Object? rawForBudget;
    try {
      if (_fenced) return;
      if (!_registry.isEnabled(active.tool)) {
        await _failTask(
          active,
          ToolErrorCodes.toolDisabled,
          'the tool was disabled before execution',
        );
        return;
      }
      final taskTimeout = _effectiveTaskTimeout(active);
      final raw = await _invoke(
        registration.handler,
        call,
        taskTimeout,
        timeoutEnabled: taskTimeout != null,
      );
      rawForBudget = raw;
      if (_fenced) return;
      final problem = _resultProblem(
        raw,
        maxBytes: _effectiveMaxResultBytes(active),
      );
      if (problem != null) {
        await _failTask(active, ToolErrorCodes.invalidResult, problem);
        return;
      }
      if (_fenced) return;
      final output = await _runAfterCall(active, call, raw, false);
      if (_fenced) return;
      if (output.isError) {
        await _failTask(
          active,
          ToolErrorCodes.executionError,
          'the task result was marked as an error',
        );
        return;
      }
      // Freeze the final value once, before any await on the store. The store
      // record and the task.completed event share this single immutable
      // snapshot; a delayed handler alias cannot change them (N4-01).
      final frozenResult = freezeJsonValue(output.result);
      if (output.result != null && frozenResult == null) {
        await _failTask(
          active,
          ToolErrorCodes.invalidResult,
          'the task result is not JSON-compatible',
        );
        return;
      }
      final afterProblem = _resultProblem(
        frozenResult,
        maxBytes: _effectiveMaxResultBytes(active),
      );
      if (afterProblem != null) {
        await _failTask(active, ToolErrorCodes.invalidResult, afterProblem);
        return;
      }
      final volumeViolation = _endBudgetExecution(active, frozenResult);
      budgetSettled = true;
      if (volumeViolation != null) {
        await _failTask(
          active,
          ToolErrorCodes.volumeBudgetExceeded,
          volumeViolation.message,
        );
        return;
      }
      try {
        await _completeTask(active, frozenResult);
      } catch (error) {
        await _failTask(
          active,
          ToolErrorCodes.storeError,
          'the task result could not be stored '
          '(${_storeFailureText(error)})',
        );
      }
    } on _ToolFenced {
      return;
    } on _ToolTimeout {
      await _failTask(
        active,
        ToolErrorCodes.timeout,
        'the task did not finish in time; it was not retried',
      );
    } catch (error) {
      await _failTask(
        active,
        _errorCode(error),
        _executionErrorText(error, task: true),
      );
    } finally {
      if (!budgetSettled) _endBudgetExecution(active, rawForBudget);
    }
  }

  Future<void> _completeTask(_ActiveCall active, Object? result) async {
    if (_fenced) return;
    final taskId = active.taskId!;
    final record = await _storeOperation(
      'find running task record',
      () => _taskStore.find(taskId),
    );
    if (_fenced) return;
    if (record != null) {
      await _storeOperation(
        'save completed task record',
        () => _taskStore.save(
          record.copyWith(
            state: TaskState.complete,
            updatedAt: _clock(),
            result: result,
            notificationPending: active.parent == null,
          ),
        ),
      );
      if (_fenced) return;
    }
    final stale = _isStale(active);
    _emit(
      active.session,
      EventKinds.taskCompleted,
      <String, Object?>{
        'task_id': taskId,
        'tool': active.tool,
        'parent': active.parent,
        'result': result,
        'stale': stale,
      },
      active,
      epoch: active.epoch,
    );
    // Only a top-level task notifies the ContextBuilder; a child task keeps
    // its task event and store record (SPEC 7.4, step4a-review R4-04). The
    // session-level claim deduplicates a live completion against the initial
    // context build (R5-02).
    if (active.parent == null &&
        !_fenced &&
        active.session.isOpen &&
        active.session.claimTaskNotification(taskId)) {
      active.session.appendContextEntry(
        SessionContextEntry(
          kind: SessionContextKinds.taskCompleted,
          epoch: active.epoch,
          seq: active.seq,
          ts: _clock(),
          callId: active.correlationId,
          taskId: taskId,
          tool: active.tool,
          data: result,
          stale: stale,
        ),
      );
      // The live context has the notification now: archive it so the NEXT
      // session does not deliver it again (N5R-02).
      await _archiveLiveNotification(active, taskId);
    }
    _emitStatus(active, ToolStatusStates.complete);
    _diagnose(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.taskCompleted,
      'task "$taskId" completed',
      active.session,
      callId: active.correlationId,
    );
  }

  Future<void> _failTask(
    _ActiveCall active,
    String code,
    String message,
  ) async {
    if (_fenced) return;
    final taskId = active.taskId!;
    try {
      final record = await _storeOperation(
        'find task record before failure',
        () => _taskStore.find(taskId),
      );
      if (_fenced) return;
      if (record != null) {
        await _storeOperation(
          'save failed task record',
          () => _taskStore.save(
            record.copyWith(
              state: TaskState.error,
              updatedAt: _clock(),
              error: message,
              notificationPending: active.parent == null,
            ),
          ),
        );
        if (_fenced) return;
      }
    } catch (error) {
      if (_fenced) return;
      // The failure path itself must not throw: the model still receives the
      // task.failed event and the diagnostic (C4-02).
      _diagnose(
        RouterDiagnosticLevel.error,
        RouterDiagnosticCodes.taskStoreError,
        'the task failure could not be persisted '
        '(${_storeFailureText(error)})',
        active.session,
        callId: active.correlationId,
      );
    }
    final stale = _isStale(active);
    final error = <String, Object?>{'code': code, 'message': message};
    _emit(
      active.session,
      EventKinds.taskFailed,
      <String, Object?>{
        'task_id': taskId,
        'tool': active.tool,
        'parent': active.parent,
        'error': error,
        'stale': stale,
      },
      active,
      epoch: active.epoch,
    );
    if (active.parent == null &&
        !_fenced &&
        active.session.isOpen &&
        active.session.claimTaskNotification(taskId)) {
      active.session.appendContextEntry(
        SessionContextEntry(
          kind: SessionContextKinds.taskFailed,
          epoch: active.epoch,
          seq: active.seq,
          ts: _clock(),
          callId: active.correlationId,
          taskId: taskId,
          tool: active.tool,
          data: error,
          isError: true,
          stale: stale,
        ),
      );
      // The live context has the failure notification now (N5R-02).
      await _archiveLiveNotification(active, taskId);
    }
    _emitStatus(active, ToolStatusStates.error);
    _diagnose(
      RouterDiagnosticLevel.warning,
      RouterDiagnosticCodes.taskFailed,
      'task "$taskId" failed ($code)',
      active.session,
      callId: active.correlationId,
    );
  }

  /// Archives a top-level completion that was delivered to the live session.
  ///
  /// The session-log append happens first; this is ONE atomic
  /// [TaskStore.markArchived] afterwards (N5R-02). A failure leaves the record
  /// notification-pending for the next session (at-least-once) and is reported
  /// as a `task_store_error` diagnostic; it never turns a completed task into a
  /// failure.
  Future<void> _archiveLiveNotification(
    _ActiveCall active,
    String taskId,
  ) async {
    try {
      await _storeOperation(
        'archive delivered task notification',
        () => _taskStore.markArchived(taskId),
      );
    } catch (error) {
      _diagnose(
        RouterDiagnosticLevel.warning,
        RouterDiagnosticCodes.taskStoreError,
        'the delivered notification of task "$taskId" could not be archived '
        '(${_storeFailureText(error)}); it stays pending for the next session',
        active.session,
        callId: active.correlationId,
      );
    }
  }

  Future<_ConfirmationOutcome> _awaitConfirmation(
    _ActiveCall active,
    ToolCall call,
    ToolSpec spec,
    String target,
  ) {
    if (_fenced) {
      // The drain expired before the confirmation was registered: never arm a
      // late confirmation timer or register a new pending entry (N5R-01).
      return Future<_ConfirmationOutcome>.value(
        _ConfirmationOutcome.interrupted,
      );
    }
    final key = _confirmationKey(active.session, active.correlationId);
    if (_pendingConfirmations.containsKey(key)) {
      // Defensive: an active correlation id is unique, so this can only be a
      // programming error. Never overwrite the pending entry (R4-05).
      _diagnose(
        RouterDiagnosticLevel.error,
        RouterDiagnosticCodes.toolCallInvalid,
        'a confirmation for this call id is already pending; the new '
        'confirmation was not registered',
        active.session,
        callId: active.correlationId,
      );
      return Future<_ConfirmationOutcome>.value(_ConfirmationOutcome.reject);
    }
    final completer = Completer<_ConfirmationOutcome>();
    final pending = _PendingConfirmation(active, completer);
    _pendingConfirmations[key] = pending;

    pending.timer = _startTrackedTimer(_config.confirmationTimeout, () {
      if (completer.isCompleted) return;
      completer.complete(_ConfirmationOutcome.timeout);
    });
    if (active.isRequest) {
      active.cancellationFuture.then((_) {
        if (!completer.isCompleted) {
          completer.complete(_ConfirmationOutcome.cancelled);
        }
      });
    }

    _emit(active.session, EventKinds.confirmationRequired, <String, Object?>{
      'call_id': active.correlationId,
      'tool': active.tool,
      'target': target,
      'mode': active.mode.wireName,
      'description': spec.description,
      'arguments': call.arguments,
    }, active);

    return completer.future.whenComplete(() {
      _cancelTrackedTimer(pending.timer);
      if (identical(_pendingConfirmations[key], pending)) {
        _pendingConfirmations.remove(key);
      }
    });
  }

  /// Builds the human-readable confirmation target (SPEC 7.10, R4-08).
  ///
  /// The per-tool extractor wins; without one, the tool name is enriched with
  /// an obvious key argument. The complete argument snapshot is always carried
  /// separately in the same event.
  String _confirmationTarget(ToolSpec spec, Map<String, Object?> arguments) {
    final explicit = spec.target?.call(arguments);
    if (explicit != null && explicit.isNotEmpty) return explicit;
    const keyArguments = <String>[
      'url',
      'path',
      'file',
      'target',
      'destination',
    ];
    for (final key in keyArguments) {
      final value = arguments[key];
      if (value is String && value.isNotEmpty) {
        return '${spec.name}: $key=$value';
      }
    }
    return spec.name;
  }

  bool _completeConfirmation(
    RouterSession session,
    String callId,
    _ConfirmationOutcome outcome,
  ) {
    final key = _confirmationKey(session, callId);
    final pending = _pendingConfirmations.remove(key);
    if (pending == null) return false;
    _cancelTrackedTimer(pending.timer);
    if (!pending.completer.isCompleted) pending.completer.complete(outcome);
    return true;
  }

  /// Invokes a handler, racing it against cancellation and a timeout.
  ///
  /// A `request` handler that ignores [ToolCall.cancellation] must not retain
  /// the call or its timeout timer: cancellation wins immediately and the late
  /// handler outcome is ignored (step4a-review C4-04). After the late-work fence
  /// the handler is never started and no timer is armed (N5R-01).
  Future<Object?> _invoke(
    ToolHandler handler,
    ToolCall call,
    Duration? timeout, {
    bool timeoutEnabled = true,
    Future<void>? cancel,
  }) {
    if (_fenced) return Future<Object?>.error(const _ToolFenced());
    final future = Future<Object?>.sync(() => handler(call));
    if (cancel == null && (!timeoutEnabled || timeout == null)) return future;

    final completer = Completer<Object?>();
    Timer? timer;
    var settled = false;

    void fail(Object error) {
      if (settled) return;
      settled = true;
      _cancelTrackedTimer(timer);
      completer.completeError(error);
    }

    future.then(
      (value) {
        if (settled) return;
        settled = true;
        _cancelTrackedTimer(timer);
        completer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        if (settled) return;
        settled = true;
        _cancelTrackedTimer(timer);
        completer.completeError(error, stackTrace);
      },
    );
    cancel?.then((_) => fail(const _ToolCancelled()));
    if (timeoutEnabled && timeout != null) {
      timer = _startTrackedTimer(timeout, () => fail(const _ToolTimeout()));
    }
    return completer.future;
  }

  Future<ToolResultOutput> _runAfterCall(
    _ActiveCall active,
    ToolCall call,
    Object? result,
    bool isError,
  ) async {
    if (_fenced) {
      // Never enter the afterCall hook after the fence; the caller discards
      // this placeholder and writes nothing (N5R-01).
      return const ToolResultOutput(result: null, isError: true);
    }
    try {
      return await _hooks.runHook(
        HookPoints.toolAfterCall,
        ToolResultInput(call: call, result: result, isError: isError),
        (input) async =>
            ToolResultOutput(result: input.result, isError: input.isError),
        sid: active.session.sid,
        epoch: active.epoch,
        seq: active.seq,
      );
    } catch (error) {
      _diagnose(
        RouterDiagnosticLevel.error,
        RouterDiagnosticCodes.toolExecutionError,
        'tool.afterCall hook failed (${error.runtimeType})',
        active.session,
        callId: active.correlationId,
      );
      return const ToolResultOutput(result: null, isError: true);
    }
  }

  bool _validateArguments(
    _ActiveCall active,
    ToolSpec spec,
    Map<String, Object?> arguments,
  ) {
    try {
      _validator.validate(spec.name, spec.parameters, arguments);
      return true;
    } on UnsupportedToolSchemaException catch (error) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.unsupportedSchema,
        message: 'the tool schema cannot be validated: ${error.keyword}',
        diagnosticCode: RouterDiagnosticCodes.toolSchemaUnsupported,
      );
      return false;
    } on ToolArgumentException catch (error) {
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.invalidArguments,
        message: error.issues.join('; '),
        diagnosticCode: RouterDiagnosticCodes.toolArgumentsInvalid,
      );
      return false;
    } catch (error) {
      // An invalid schema declaration (unknown type, bad keyword type) is a
      // programming error in the tool declaration; refuse the call explicitly.
      _emitTerminalError(
        session: active.session,
        event: null,
        active: active,
        tool: active.tool,
        mode: active.mode,
        correlationId: active.correlationId,
        code: ToolErrorCodes.unsupportedSchema,
        message: 'the tool schema is invalid (${error.runtimeType})',
        diagnosticCode: RouterDiagnosticCodes.toolSchemaUnsupported,
      );
      return false;
    }
  }

  void _deliverSuccess(_ActiveCall active, Object? result) {
    _emitSuccess(active, result);
    _emitStatus(active, ToolStatusStates.complete);
  }

  void _emitSuccess(_ActiveCall active, Object? result) {
    if (_fenced) return;
    final stale = _isStale(active);
    _emit(
      active.session,
      EventKinds.toolResult,
      <String, Object?>{
        'call_id': active.correlationId,
        'tool': active.tool,
        'mode': active.mode.wireName,
        'result': result,
        'stale': stale,
      },
      active,
      epoch: active.epoch,
    );
    if (_fenced || _disposed || !active.session.isOpen) return;
    active.session.appendContextEntry(
      SessionContextEntry(
        kind: SessionContextKinds.toolResult,
        epoch: active.epoch,
        seq: active.seq,
        ts: _clock(),
        callId: active.correlationId,
        tool: active.tool,
        data: result,
        stale: stale,
      ),
    );
  }

  void _emitCancelled(_ActiveCall active) {
    _emitStatus(active, ToolStatusStates.cancelled);
    _diagnose(
      RouterDiagnosticLevel.info,
      RouterDiagnosticCodes.toolCancelled,
      'request tool "${active.tool}" cancelled; result discarded',
      active.session,
      callId: active.correlationId,
    );
  }

  void _emitTerminalError({
    required RouterSession session,
    EventPacket? event,
    _ActiveCall? active,
    required String? tool,
    required ToolMode? mode,
    required String correlationId,
    required String code,
    required String message,
    required String diagnosticCode,
    bool allowAfterFence = false,
  }) {
    final error = <String, Object?>{'code': code, 'message': message};
    final epoch = active?.epoch ?? event?.epoch ?? session.epoch;
    final seq = active?.seq ?? event?.seq ?? 0;
    final turnId = active?.turnId ?? event?.turnId;
    final responseId = active?.responseId ?? event?.responseId;
    final stale = epoch < session.epoch;
    // The fence's own correlated confirmation results are the only terminal
    // writes allowed after it was set (N5R-01); every pipeline caller checks
    // the fence before reaching this method.
    final canWrite =
        !_disposed && session.isOpen && (allowAfterFence || !_fenced);

    if (canWrite) {
      _emitRuntimeEvent(
        session,
        EventPacket(
          sid: session.sid,
          ttl: _config.eventTtl,
          epoch: epoch,
          seq: session.nextOutboundSeq(),
          ts: _clock(),
          src: routerSourceId,
          producerId: tool,
          kind: EventKinds.toolResult,
          turnId: turnId,
          responseId: responseId,
          payload: <String, Object?>{
            'call_id': correlationId,
            'tool': tool,
            'description': active?.description,
            'mode': mode?.wireName,
            'error': error,
            'stale': stale,
          },
        ),
      );
    }

    if (canWrite) {
      session.appendContextEntry(
        SessionContextEntry(
          kind: SessionContextKinds.toolResult,
          epoch: epoch,
          seq: seq,
          ts: _clock(),
          callId: correlationId,
          tool: tool,
          data: error,
          isError: true,
          stale: stale,
        ),
      );
    }
    if (canWrite) {
      _emitRuntimeEvent(
        session,
        EventPacket(
          sid: session.sid,
          ttl: _config.eventTtl,
          epoch: session.epoch,
          seq: session.nextOutboundSeq(),
          ts: _clock(),
          src: routerSourceId,
          producerId: tool,
          kind: EventKinds.toolStatus,
          turnId: turnId,
          responseId: responseId,
          payload: <String, Object?>{
            'call_id': correlationId,
            'tool': tool,
            'description': active?.description,
            'mode': mode?.wireName,
            'state': ToolStatusStates.error,
            'stale': stale,
          },
        ),
      );
    }
    _diagnose(
      RouterDiagnosticLevel.warning,
      diagnosticCode,
      message,
      session,
      callId: correlationId,
    );
  }

  void _emitStatus(_ActiveCall active, String state) {
    _emit(active.session, EventKinds.toolStatus, <String, Object?>{
      'call_id': active.correlationId,
      'tool': active.tool,
      'description': active.description,
      'mode': active.mode.wireName,
      'state': state,
      'stale': _isStale(active),
    }, active);
  }

  void _emit(
    RouterSession session,
    String kind,
    Map<String, Object?> payload,
    _ActiveCall active, {
    int? epoch,
  }) {
    if (_fenced || _disposed || !session.isOpen) return;
    _emitRuntimeEvent(
      session,
      EventPacket(
        sid: session.sid,
        ttl: _config.eventTtl,
        epoch: epoch ?? session.epoch,
        seq: session.nextOutboundSeq(),
        ts: _clock(),
        src: routerSourceId,
        producerId: active.tool,
        kind: kind,
        turnId: active.turnId,
        responseId: active.responseId,
        payload: payload,
      ),
    );
  }

  void _diagnose(
    RouterDiagnosticLevel level,
    String code,
    String message,
    RouterSession session, {
    String? callId,
  }) {
    _diagnostics.onDiagnostic(
      RouterDiagnostic(
        level: level,
        code: code,
        message: message,
        sid: session.sid,
        epoch: session.epoch,
        callId: callId,
      ),
    );
  }

  /// Reserves an active call and its correlation id.
  ///
  /// Acceptance here is the "started" boundary for `execute`/`task`
  /// protection: a cancel after this point does not cancel them, even while
  /// they wait for a hook or a confirmation (SPEC 7.3, 7.9).
  bool _tryBeginActive(_ActiveCall active) {
    final count = _activeCounts[active.session] ?? 0;
    if (count >= _config.maxConcurrentCallsPerSession) return false;
    _activeCounts[active.session] = count + 1;
    _activeCalls.add(active);
    _activeCorrelationIds.add(
      _confirmationKey(active.session, active.correlationId),
    );
    if (active.isRequest) {
      (_pendingRequestCalls[active.session] ??= <_ActiveCall>{}).add(active);
    }
    return true;
  }

  void _endActive(_ActiveCall active) {
    // A call that never reached its normal completion still consumed the
    // execution charge (for example a task whose record could not be saved).
    _endBudgetExecution(active, null);
    _releaseBudgetConcurrency(active, active.tool);
    _activeCalls.remove(active);
    _activeCorrelationIds.remove(
      _confirmationKey(active.session, active.correlationId),
    );
    if (active.isRequest) {
      _pendingRequestCalls[active.session]?.remove(active);
      if (_pendingRequestCalls[active.session]?.isEmpty ?? false) {
        _pendingRequestCalls.remove(active.session);
      }
    }
    final count = (_activeCounts[active.session] ?? 0) - 1;
    if (count <= 0) {
      _activeCounts.remove(active.session);
    } else {
      _activeCounts[active.session] = count;
    }
    _maybeReleaseSessionBudget(active.session);
    if (_isQuiescent) _completeQuiescenceWaiters();
  }

  /// Drops closed-session budget counters once no call of that session runs.
  void _maybeReleaseSessionBudget(RouterSession session) {
    if (session.isOpen) return;
    if (_activeCalls.any((active) => identical(active.session, session))) {
      return;
    }
    _budgetLimiter?.releaseSession(session.sid);
  }

  void _beginBackground() {
    _backgroundTasks++;
  }

  void _endBackground() {
    _backgroundTasks--;
    if (_isQuiescent) _completeQuiescenceWaiters();
    if (_backgroundTasks != 0) return;
    final waiters = List<Completer<void>>.of(_idleWaiters);
    _idleWaiters.clear();
    for (final waiter in waiters) {
      if (!waiter.isCompleted) waiter.complete();
    }
  }

  bool _isStale(_ActiveCall active) => active.epoch < active.session.epoch;

  /// Runs one task-store operation under the storage timeout policy.
  ///
  /// The timeout stops waiting; it cannot cancel the underlying I/O. The
  /// runtime proceeds on the explicit error path, and a timed-out running-record
  /// save is reconciled with [TaskStore.discard] instead of assuming that late
  /// I/O side effects never landed (R4B-06). The timer is tracked so [dispose]
  /// cancels it (R5-05).
  ///
  /// After the late-work fence a normal caller gets [_ToolFenced] before any
  /// write or timer starts. Only explicit interruption-store operations pass
  /// [allowAfterFence] (N5R-01).
  Future<T> _storeOperation<T>(
    String operation,
    Future<T> Function() action, {
    bool allowAfterFence = false,
  }) {
    if (_disposed || (_fenced && !allowAfterFence)) {
      // Shutdown already fenced late work; a late pipeline step must not start
      // a new store write or timer (R5-05, N5R-01).
      return Future<T>.error(const _ToolFenced());
    }
    final future = Future<T>.sync(action);
    final completer = Completer<T>();
    final timer = _startTrackedTimer(_config.storageTimeout, () {
      if (!completer.isCompleted) {
        completer.completeError(
          TaskStoreTimeoutException(operation, _config.storageTimeout),
        );
      }
    });
    future.then(
      (value) {
        _cancelTrackedTimer(timer);
        if (!completer.isCompleted) completer.complete(value);
      },
      onError: (Object error, StackTrace stackTrace) {
        _cancelTrackedTimer(timer);
        if (!completer.isCompleted) completer.completeError(error, stackTrace);
      },
    );
    return completer.future;
  }

  /// Starts a timer and tracks it for cancellation on [dispose].
  Timer _startTrackedTimer(Duration duration, void Function() callback) {
    late final Timer timer;
    timer = Timer(duration, () {
      _timers.remove(timer);
      if (!_disposed) callback();
    });
    _timers.add(timer);
    return timer;
  }

  void _cancelTrackedTimer(Timer? timer) {
    if (timer == null) return;
    timer.cancel();
    _timers.remove(timer);
  }

  String _storeFailureText(Object error) => error is TaskStoreTimeoutException
      ? 'timed out after ${error.timeout.inMilliseconds} ms'
      : 'failed (${error.runtimeType})';

  /// Selects the stable error code for a handler failure.
  ///
  /// Only the handler-selectable codes are trusted from
  /// [ToolExecutionException]; an arbitrary string or a framework-reserved code
  /// such as `store_error` falls back to a generic execution error (N4C-04).
  String _errorCode(Object error) {
    if (error is ToolExecutionException &&
        _handlerSelectableErrorCodes.contains(error.code)) {
      return error.code;
    }
    return ToolErrorCodes.executionError;
  }

  /// Builds the model-visible handler-failure message.
  ///
  /// A [ToolExecutionException] carries a deliberate, secret-free explanation;
  /// any other error is reported by runtime type only, so an arbitrary
  /// exception text (which may contain sensitive data) never reaches the
  /// context. The message is bounded to keep a misbehaving handler from
  /// flooding the context.
  String _executionErrorText(Object error, {bool task = false}) {
    final text = error is ToolExecutionException
        ? error.message
        : 'the ${task ? 'task' : 'tool'} handler failed '
              '(${error.runtimeType})';
    if (text.length <= 500) return text;
    return '${text.substring(0, 497)}...';
  }

  String _correlationId(
    RouterSession session,
    EventPacket event,
    Map<String, Object?> payload,
  ) {
    final callId = payload['call_id'];
    if (callId is String && callId.isNotEmpty) return callId;
    return 'tool-${session.sid}-${event.seq}-${_anonymousIds++}';
  }

  static String _confirmationKey(RouterSession session, String callId) =>
      '${session.sid}\u0000$callId';

  Map<String, Object?>? _readArguments(Object? raw) {
    Object? value = raw;
    if (value == null) return const <String, Object?>{};
    if (value is String) {
      try {
        value = jsonDecode(value);
      } on FormatException {
        return null;
      }
    }
    if (value is! Map) return null;
    return freezeJsonObject(value);
  }

  bool? _readDecision(Map<String, Object?> payload) {
    final decision = payload['decision'];
    if (decision is String) {
      switch (decision.toLowerCase()) {
        case 'allow':
        case 'allowed':
        case 'approve':
        case 'approved':
        case 'accept':
        case 'accepted':
          return true;
        case 'reject':
        case 'rejected':
        case 'deny':
        case 'denied':
        case 'refuse':
        case 'refused':
          return false;
      }
    }
    if (payload['allow'] is bool) return payload['allow'] as bool;
    if (payload['approved'] is bool) return payload['approved'] as bool;
    return null;
  }

  /// Resolves the effective budget of [tool]; `null` disables budgeting.
  ToolBudget? _budgetFor(String tool) => _budgetResolver?.budgetFor(tool);

  /// Checks the budget and reserves one per-tool concurrency slot.
  ///
  /// Only the concurrency counter is charged here; rate/session/volume are
  /// charged by [_beginBudgetExecution] immediately before execution, so a
  /// confirmation refusal does not consume the call budget.
  ToolBudgetViolation? _acquireBudget(
    _ActiveCall active,
    String tool,
    int argumentBytes,
  ) {
    final budget = _budgetFor(tool);
    if (budget == null) {
      active.budget = null;
      return null;
    }
    final violation = _limiter.tryAcquire(
      budget: budget,
      tool: tool,
      sessionId: active.session.sid,
      argumentBytes: argumentBytes,
    );
    if (violation != null) return violation;
    active.budget = budget;
    active.budgetConcurrencyReserved = true;
    return null;
  }

  /// Moves the concurrency reservation to a hook-retargeted tool.
  ToolBudgetViolation? _retargetBudget(
    _ActiveCall active,
    String oldTool,
    String newTool,
    int argumentBytes,
  ) {
    if (newTool == oldTool) return null;
    _releaseBudgetConcurrency(active, oldTool);
    active.budget = null;
    return _acquireBudget(active, newTool, argumentBytes);
  }

  /// Releases the per-tool concurrency slot of [tool], when held.
  void _releaseBudgetConcurrency(_ActiveCall active, String tool) {
    if (!active.budgetConcurrencyReserved) return;
    _limiter.releaseConcurrency(tool);
    active.budgetConcurrencyReserved = false;
  }

  /// Charges one execution start and records the start time.
  ToolBudgetViolation? _beginBudgetExecution(
    _ActiveCall active,
    Map<String, Object?> arguments,
  ) {
    final budget = active.budget;
    if (budget == null) return null;
    final violation = _limiter.beginExecution(
      budget: budget,
      tool: active.tool,
      sessionId: active.session.sid,
      argumentBytes: _jsonByteLength(arguments) ?? 0,
    );
    if (violation != null) return violation;
    active.budgetExecutionStarted = true;
    active.budgetStartedAt = _clock();
    return null;
  }

  /// Records execution duration and result volume once.
  ///
  /// Returns a volume violation when the result itself pushed the session over
  /// its volume budget; the caller must then discard the result.
  ToolBudgetViolation? _endBudgetExecution(
    _ActiveCall active,
    Object? rawResult,
  ) {
    if (!active.budgetExecutionStarted) return null;
    final budget = active.budget;
    active.budgetExecutionStarted = false;
    final started = active.budgetStartedAt ?? _clock();
    active.budgetStartedAt = null;
    if (budget == null) return null;
    final elapsed = _clock() - started;
    final resultBytes = rawResult == null
        ? 0
        : (_jsonByteLength(rawResult) ?? 0);
    return _limiter.endExecution(
      budget: budget,
      tool: active.tool,
      sessionId: active.session.sid,
      durationMs: elapsed < 0 ? 0 : elapsed,
      resultBytes: resultBytes,
    );
  }

  int _effectiveMaxResultBytes(_ActiveCall active) =>
      active.budget?.maxResultBytes ?? _config.maxResultBytes;

  /// Per-call timeout, capped by the remaining session duration budget.
  ///
  /// The cap stops one call from overshooting `max_duration_ms`; a call that
  /// hits it fails as a normal `timeout` and is not retried.
  Duration _effectiveCallTimeout(_ActiveCall active) {
    final budget = active.budget;
    final base = budget?.callTimeout ?? _config.callTimeout;
    final cap = _remainingDurationCap(active);
    if (cap == null) return base;
    return base <= cap ? base : cap;
  }

  /// Task timeout: the configured task timeout, capped by the remaining
  /// session duration budget when that budget is configured.
  Duration? _effectiveTaskTimeout(_ActiveCall active) {
    final configured = _config.taskTimeout;
    final cap = _remainingDurationCap(active);
    if (cap == null) return configured;
    if (configured == null) return cap;
    return configured <= cap ? configured : cap;
  }

  /// Remaining duration of the tool's session budget, or `null` when the
  /// budget is unlimited.
  Duration? _remainingDurationCap(_ActiveCall active) {
    final budget = active.budget;
    if (budget == null || budget.maxDurationMs <= 0) return null;
    final used = _limiter.usageFor(active.tool, active.session.sid).durationMs;
    final remaining = budget.maxDurationMs - used;
    if (remaining <= 0) return const Duration(milliseconds: 1);
    return Duration(milliseconds: remaining);
  }

  /// Emits a correlated budget error and the matching diagnostic.
  void _emitBudgetViolation(_ActiveCall active, ToolBudgetViolation violation) {
    final (code, diagnosticCode) = switch (violation.limit) {
      ToolBudgetLimit.callsPerMinute => (
        ToolErrorCodes.rateLimited,
        RouterDiagnosticCodes.toolLimitExceeded,
      ),
      ToolBudgetLimit.callsPerSession => (
        ToolErrorCodes.sessionBudgetExceeded,
        RouterDiagnosticCodes.toolLimitExceeded,
      ),
      ToolBudgetLimit.duration => (
        ToolErrorCodes.durationBudgetExceeded,
        RouterDiagnosticCodes.toolLimitExceeded,
      ),
      ToolBudgetLimit.volume => (
        ToolErrorCodes.volumeBudgetExceeded,
        RouterDiagnosticCodes.toolLimitExceeded,
      ),
      ToolBudgetLimit.concurrency => (
        ToolErrorCodes.concurrencyLimit,
        RouterDiagnosticCodes.toolLimitExceeded,
      ),
    };
    _emitTerminalError(
      session: active.session,
      event: null,
      active: active,
      tool: active.tool,
      mode: active.mode,
      correlationId: active.correlationId,
      code: code,
      message: violation.message,
      diagnosticCode: diagnosticCode,
    );
  }

  /// Serialized JSON byte size, or `null` when [value] is not JSON-compatible.
  int? _jsonByteLength(Object? value) {
    if (!_isJsonCompatible(value)) return null;
    try {
      return utf8.encode(jsonEncode(value)).length;
    } on Object {
      return null;
    }
  }

  String? _resultProblem(Object? value, {int? maxBytes}) {
    if (!_isJsonCompatible(value)) {
      return 'the tool result is not JSON-compatible';
    }
    final limit = maxBytes ?? _config.maxResultBytes;
    try {
      final size = utf8.encode(jsonEncode(value)).length;
      if (size > limit) {
        return 'the tool result exceeds the $limit byte limit';
      }
    } on Object {
      return 'the tool result cannot be serialized';
    }
    return null;
  }

  bool _isJsonCompatible(Object? value, [int depth = 0]) {
    if (depth > 64) return false;
    if (value == null || value is bool || value is int || value is String) {
      return true;
    }
    if (value is double) return value.isFinite;
    if (value is List) {
      return value.every((item) => _isJsonCompatible(item, depth + 1));
    }
    if (value is Map) {
      return value.keys.every((key) => key is String) &&
          value.values.every((item) => _isJsonCompatible(item, depth + 1));
    }
    return false;
  }
}

int _systemClock() => DateTime.now().millisecondsSinceEpoch;
