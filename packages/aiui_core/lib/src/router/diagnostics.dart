/// Structured router diagnostics (SPEC 13).
library;

/// Severity of a router diagnostic.
enum RouterDiagnosticLevel {
  /// Trace information useful while debugging.
  debug,

  /// Normal lifecycle information.
  info,

  /// Something was dropped or ignored but the session continues.
  warning,

  /// A packet or node operation failed.
  error,
}

/// Stable codes of router diagnostics.
abstract final class RouterDiagnosticCodes {
  /// A packet names a session the registry does not know or that is closed.
  static const String unknownSid = 'unknown_sid';

  /// The packet type is neither `audio` nor `event`.
  static const String unknownType = 'unknown_type';

  /// The packet violates the schema rules (the generated `validate()`).
  static const String invalidPacket = 'invalid_packet';

  /// A packet names a source node that is not part of the graph.
  static const String unknownSource = 'unknown_source';

  /// The requested source port is not an output of the source node or its
  /// type does not match the packet.
  static const String invalidSourcePort = 'invalid_source_port';

  /// The packet arrived with `ttl == 0` and was dropped (SPEC 4.1, A-12).
  static const String ttlExhausted = 'ttl_exhausted';

  /// The packet epoch is older than the session epoch (SPEC 6.3.4).
  static const String staleEpoch = 'stale_epoch';

  /// The event id was already delivered in this session (SPEC 5).
  static const String duplicateEvent = 'duplicate_event';

  /// An event had no subscribed input; it is safely ignored (SPEC 5).
  static const String unroutedEvent = 'unrouted_event';

  /// The router packet queue reached its bound.
  static const String routerQueueOverflow = 'router_queue_overflow';

  /// A node input queue dropped a packet because of its overflow policy.
  static const String inputQueueOverflow = 'input_queue_overflow';

  /// A node input queue rejected a packet (`QueueOverflowPolicy.reject`).
  static const String inputQueueRejected = 'input_queue_rejected';

  /// A node handler threw; the router continued (SPEC 13).
  static const String nodeError = 'node_error';

  /// A node operation exceeded its declared execution timeout; the router
  /// treats it as a failure and ignores the abandoned operation (SPEC 6.1).
  static const String nodeTimeout = 'node_timeout';

  /// A node operation failed and will be attempted again under the node's
  /// retry policy (SPEC 6.1).
  static const String nodeRetry = 'node_retry';

  /// An unrecovered node failure was reported to the session as
  /// `session.error`; the failing attempt itself carries the cause
  /// code (SPEC 5, 13).
  static const String sessionErrorPublished = 'session_error_published';

  /// A packet whose node operation failed was handed to the node's
  /// declared fallback input (SPEC 6.1).
  static const String nodeFallback = 'node_fallback';

  /// The declared fallback node cannot take the packet: it is
  /// unknown, has no input of the packet type, or would loop (SPEC 6.1).
  static const String nodeFallbackUnavailable = 'node_fallback_unavailable';

  /// A node failure was not published as `session.error`, because
  /// its session had closed or because the packet already was a
  /// `session.error`: reporting it again would loop (SPEC 13).
  static const String sessionErrorSuppressed = 'session_error_suppressed';

  /// A `session.error` report of a node failure could not be delivered to
  /// any input (closed session, invalid report, or every target
  /// queue full). The failure is therefore lost to the nodes and is
  /// recorded here instead of being reported as delivered (SPEC 13).
  static const String sessionErrorUndelivered = 'session_error_undelivered';

  /// The router itself failed to dispatch a packet; the packet was dropped.
  static const String internalError = 'internal_error';

  /// A session was opened.
  static const String sessionOpened = 'session_opened';

  /// A session was closed.
  static const String sessionClosed = 'session_closed';

  /// Closing a session (or rolling back a failed open) reported a cleanup
  /// failure. The cleanup itself still ran (R5-04).
  static const String sessionCloseFailed = 'session_close_failed';

  /// A cancel command was executed (SPEC 6.3.3).
  static const String cancelAccepted = 'cancel_accepted';

  /// A `tool.call` names a tool the registry does not know.
  static const String toolUnknown = 'tool_unknown';

  /// A `tool.call` names a disabled tool (SPEC 7.7, TOOL-01).
  static const String toolDisabled = 'tool_disabled';

  /// A `tool.call` payload is malformed.
  static const String toolCallInvalid = 'tool_call_invalid';

  /// Tool arguments do not satisfy the tool's JSON Schema (SPEC 7.10).
  static const String toolArgumentsInvalid = 'tool_arguments_invalid';

  /// The tool schema uses a construct the validator does not support; the call
  /// is refused instead of being executed without validation (SPEC 7.10).
  static const String toolSchemaUnsupported = 'tool_schema_unsupported';

  /// A `tool.beforeCall` hook refused the call (SPEC 11.8).
  static const String toolRefused = 'tool_refused';

  /// A dangerous tool awaits `confirmation.response` (SPEC 7.8).
  static const String toolConfirmationRequired = 'tool_confirmation_required';

  /// The user rejected a dangerous tool call; nothing was executed.
  static const String toolConfirmationRejected = 'tool_confirmation_rejected';

  /// The confirmation timed out; it counts as a refusal (SPEC 7.8).
  static const String toolConfirmationTimeout = 'tool_confirmation_timeout';

  /// A confirmation response came from an untrusted source and was rejected
  /// (SPEC 7.10, step4a-review R4-01).
  static const String toolConfirmationForbidden = 'tool_confirmation_forbidden';

  /// A `tool.beforeCall` hook tried to change the cancellation mode or the
  /// confirmation policy (step4a-review R4-02).
  static const String toolRetargetRejected = 'tool_retarget_rejected';

  /// The task store failed to persist or read a record (step4a-review C4-02).
  static const String taskStoreError = 'task_store_error';

  /// A tool handler failed or exceeded its time limit (SPEC 7.10).
  static const String toolExecutionError = 'tool_execution_error';

  /// A tool handler exceeded the per-call timeout (SPEC 7.10).
  static const String toolTimeout = 'tool_timeout';

  /// The tool returned a value that is not JSON-compatible or exceeds the
  /// result size limit (SPEC 7.10).
  static const String toolResultInvalid = 'tool_result_invalid';

  /// A `request` call was cancelled by barge-in or session close (SPEC 7.3).
  static const String toolCancelled = 'tool_cancelled';

  /// The per-session concurrent call limit was exceeded (SPEC 7.10).
  static const String toolLimitExceeded = 'tool_limit_exceeded';

  /// A task started (SPEC 7.4).
  static const String taskStarted = 'task_started';

  /// A task completed and its result was stored (SPEC 7.4).
  static const String taskCompleted = 'task_completed';

  /// A task failed (SPEC 7.4).
  static const String taskFailed = 'task_failed';

  /// A plugin hook failed and was published as a non-fatal `session.error`
  /// (SPEC 11.5, PLG-07).
  static const String registryHookFailure = 'registry_hook_failure';

  /// The initial session context could not be built (SPEC 8).
  static const String contextBuildFailed = 'context_build_failed';
}

/// One structured diagnostic record.
///
/// Messages contain identifiers and codes only: no payloads, audio or
/// secrets (SPEC 13).
final class RouterDiagnostic {
  /// Creates a diagnostic record.
  const RouterDiagnostic({
    required this.level,
    required this.code,
    required this.message,
    this.sid,
    this.epoch,
    this.seq,
    this.turnId,
    this.responseId,
    this.configRevision,
    this.nodeId,
    this.port,
    this.callId,
  });

  /// Severity of the diagnostic.
  final RouterDiagnosticLevel level;

  /// Stable code from [RouterDiagnosticCodes].
  final String code;

  /// Human-readable description without sensitive content.
  final String message;

  /// Session the diagnostic belongs to, when applicable.
  final String? sid;

  /// Session epoch at the time of the diagnostic.
  final int? epoch;

  /// Packet sequence number, when applicable.
  final int? seq;

  /// User utterance / dialogue turn the record belongs to, when the packet
  /// carries one (SPEC 13).
  final String? turnId;

  /// Response the record belongs to, when the packet carries one (SPEC 13).
  final String? responseId;

  /// Configuration revision the packet was produced under, when present
  /// (SPEC 13).
  final int? configRevision;

  /// Node the diagnostic belongs to, when applicable.
  final String? nodeId;

  /// Port the diagnostic belongs to, when applicable.
  final String? port;

  /// Tool call id the diagnostic belongs to, when applicable (SPEC 13).
  final String? callId;

  @override
  String toString() => '${level.name} $code: $message';
}

/// Receiver of router diagnostics.
abstract interface class RouterDiagnosticSink {
  /// Handles one diagnostic record.
  void onDiagnostic(RouterDiagnostic diagnostic);
}

/// Sink that discards every diagnostic.
final class NullRouterDiagnosticSink implements RouterDiagnosticSink {
  /// Creates a null sink.
  const NullRouterDiagnosticSink();

  @override
  void onDiagnostic(RouterDiagnostic diagnostic) {}
}
