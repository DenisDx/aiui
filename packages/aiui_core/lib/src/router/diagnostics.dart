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

  /// The router itself failed to dispatch a packet; the packet was dropped.
  static const String internalError = 'internal_error';

  /// A session was opened.
  static const String sessionOpened = 'session_opened';

  /// A session was closed.
  static const String sessionClosed = 'session_closed';

  /// A cancel command was executed (SPEC 6.3.3).
  static const String cancelAccepted = 'cancel_accepted';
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
    this.nodeId,
    this.port,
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

  /// Node the diagnostic belongs to, when applicable.
  final String? nodeId;

  /// Port the diagnostic belongs to, when applicable.
  final String? port;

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
