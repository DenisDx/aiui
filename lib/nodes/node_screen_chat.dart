/// The `screen_chat` graph node (SPEC §9.2).
///
/// The node owns the dialog UI's outbound commands: typed text with
/// attachments, attachment-only messages, cancellation and the response to a
/// tool confirmation. Incoming events are forwarded to the presentation model
/// as display data through [displayEvents]; the node never re-emits an incoming
/// packet, so a model-supplied envelope `src` can never become an outbound
/// source (SPEC §17.1, step-6 integration rule).
///
/// Outbound commands use the standard SDK seam: the node is a [HostedNode] and
/// the router binds a [NodeHost] that stamps this node's id and routes each
/// packet from `event_out` through the regular ingress path. The node itself
/// does not know the router.
library;

import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../presentation/chat_backend.dart';

/// The `screen_chat` dialog node (SPEC §9.2).
///
/// Input `event_in` carries everything to display; output `event_out` carries
/// only user commands: `text.input` (with attachments), `attachment.added`,
/// `cancel` and `confirmation.response`. Confirmation responses are emitted
/// only for a pending confirmation the node observed and owns, correlated by
/// `call_id`; the node cannot emit an arbitrary confirmation event.
final class NodeScreenChat implements Node, HostedNode, ChatBackend {
  /// Creates the node with a unique [id].
  ///
  /// [clock] returns the current time in milliseconds and exists for tests.
  NodeScreenChat({required this.id, int Function()? clock})
    : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  @override
  final String id;

  @override
  String get type => 'screen_chat';

  @override
  final List<PortSpec> inputs = <PortSpec>[
    PortSpec('event_in', PortType.event),
  ];

  @override
  final List<PortSpec> outputs = <PortSpec>[
    PortSpec('event_out', PortType.event),
  ];

  @override
  final Set<String> supportedEvents = const <String>{
    EventKinds.textDelta,
    EventKinds.textFinal,
    EventKinds.textNote,
    EventKinds.transcriptPartial,
    EventKinds.transcriptFinal,
    EventKinds.thinking,
    EventKinds.responseStarted,
    EventKinds.responseCompleted,
    EventKinds.responseCancelled,
    EventKinds.toolStatus,
    EventKinds.toolResult,
    EventKinds.taskStarted,
    EventKinds.taskProgress,
    EventKinds.taskCompleted,
    EventKinds.taskFailed,
    EventKinds.confirmationRequired,
    EventKinds.confirmationResponse,
    EventKinds.sessionError,
  };

  @override
  final SettingsRef settings = SettingsRef('nodes.screen_chat');

  @override
  final NodeCapabilities capabilities = const NodeCapabilities(
    streamingInput: true,
    streamingOutput: true,
    cancellation: true,
    location: ExecutionLocation.local,
    resultTypes: <String>{
      'text.input',
      'attachment.added',
      'cancel',
      'confirmation.response',
    },
  );

  @override
  final NodeExecution execution = NodeExecution(queueSize: 64);

  /// Router-bound output seam; commands fail before it is bound.
  ///
  /// Tests and the prepared demo bind a capturing fake.
  NodeHost? _host;

  final int Function() _clock;
  final StreamController<EventPacket> _display =
      StreamController<EventPacket>.broadcast();
  final Set<String> _ownedConfirmations = <String>{};

  SessionHandle? _session;
  int _seq = 0;

  /// Binds the host that routes this node's outbound packets.
  @override
  void bindHost(NodeHost host) => _host = host;

  /// Display events received from the graph, in arrival order.
  ///
  /// The presentation model subscribes here; the node does not interpret the
  /// content beyond tracking confirmations it is allowed to answer.
  @override
  Stream<EventPacket> get displayEvents => _display.stream;

  /// Binds the session used to stamp outbound envelopes.
  ///
  /// The router composition root calls this when the session opens; tests bind
  /// a fake handle. Commands issued before a session is bound fail explicitly.
  void bindSession(SessionHandle session) => _session = session;

  /// Whether [callId] is a confirmation this node observed and may answer.
  bool ownsConfirmation(String callId) => _ownedConfirmations.contains(callId);

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    _session = session;
    if (packet is! EventPacket) return;
    if (packet.kind == EventKinds.confirmationRequired) {
      final callId = packet.payload?['call_id'];
      if (callId is String && callId.isNotEmpty) {
        _ownedConfirmations.add(callId);
      }
    }
    if (!_display.isClosed) _display.add(packet);
  }

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) {
    final session = _requireSession();
    final trimmed = text.trim();
    if (trimmed.isEmpty && attachments.isEmpty) return false;
    _emitCommand(
      session,
      EventKinds.textInput,
      payload: <String, Object?>{'text': trimmed},
      attachments: attachments.isEmpty ? null : attachments,
    );
    return true;
  }

  @override
  bool attach(Attachment attachment) {
    final session = _requireSession();
    _emitCommand(
      session,
      EventKinds.attachmentAdded,
      payload: <String, Object?>{
        'id': attachment.id,
        'mime': attachment.mime,
        'size': attachment.size,
      },
      attachments: <Attachment>[attachment],
    );
    return true;
  }

  @override
  bool cancel() {
    final session = _requireSession();
    _emitCommand(
      session,
      EventKinds.cancel,
      payload: const <String, Object?>{'reason': 'user_stop'},
    );
    return true;
  }

  @override
  bool respondConfirmation(String callId, {required bool allow}) {
    final session = _requireSession();
    if (!_ownedConfirmations.remove(callId)) return false;
    _emitCommand(
      session,
      EventKinds.confirmationResponse,
      payload: <String, Object?>{
        'call_id': callId,
        'decision': allow ? 'allow' : 'reject',
      },
      correlationId: callId,
      commandId: callId,
    );
    return true;
  }

  /// Closes the display stream. No command can be issued afterwards.
  void dispose() {
    _display.close();
  }

  SessionHandle _requireSession() {
    final session = _session;
    if (session == null) {
      throw StateError(
        'screen_chat node "$id" is not bound to a session; open the session '
        'before issuing dialog commands',
      );
    }
    return session;
  }

  void _emitCommand(
    SessionHandle session,
    String kind, {
    Map<String, Object?>? payload,
    List<Attachment>? attachments,
    String? correlationId,
    String? commandId,
  }) {
    final event = EventPacket(
      sid: session.sid,
      ttl: 16,
      epoch: session.epoch,
      seq: ++_seq,
      ts: _clock(),
      src: id,
      kind: kind,
      payload: payload,
      attachments: attachments,
      correlationId: correlationId,
      commandId: commandId,
    );
    _requireHost().emit(event, fromPort: 'event_out');
  }

  NodeHost _requireHost() {
    final host = _host;
    if (host == null) {
      throw StateError(
        'screen_chat node "$id" has no output host; the router binds it when '
        'the node is provided to the graph',
      );
    }
    return host;
  }
}
