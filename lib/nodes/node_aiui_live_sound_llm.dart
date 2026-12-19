/// The `aiui_live_sound_llm` graph node (SPEC §9.4, Stage 1 stub).
///
/// The node is the thin client pipe to an aiuisrv server: audio and text enter
/// on `audio_in`/`event_in`, and server text and audio leave on
/// `event_out`/`audio_out`. Unlike `qwen_live_sound_llm`, it has **no tool round-trip**
/// and **no client-side context**: the server owns both, so the node never
/// fetches a session context, declares tool events or forwards server-side
/// tool/task events to the router.
///
/// Stage 1 has no aiuisrv server. The default [UnavailableAiuisrvTransport]
/// therefore fails every connection explicitly with a non-fatal
/// `session.error`; it never fabricates a response or reports a silent success.
/// A real transport is added later behind the [AiuisrvTransport] seam without
/// changing the node.
library;

import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';

import 'node_llm.dart';

/// The fixed aiuisrv endpoint of the Stage-1 node.
///
/// SPEC §9.4 fixes one aiuisrv target per node: the node has no per-instance
/// host/port settings. The connected server exposes its streaming session on a
/// single same-origin channel; [aiuisrvEndpoint] names that logical target for
/// a future transport. The Stage-1 stub never contacts it.
const String aiuisrvEndpoint = '/ws/v1/session';

/// Message reported when no aiuisrv transport is available.
const String aiuisrvUnavailableMessage =
    'the aiuisrv transport is not implemented in Stage 1 (no server); '
    'the input was not sent';

/// Connection request passed to an [AiuisrvTransport].
final class AiuisrvConnectRequest {
  /// Creates a request for session [sid] at the fixed aiuisrv [endpoint].
  ///
  /// [origin] and [tokenProvider] are optional overrides for a transport that
  /// is otherwise configured with them; the thin-pipe node leaves both unset.
  const AiuisrvConnectRequest({
    required this.sid,
    this.endpoint = aiuisrvEndpoint,
    this.origin,
    this.tokenProvider,
    this.codexId,
  });

  /// Session id the server session belongs to.
  final String sid;

  /// Fixed aiuisrv endpoint; never configurable per node (SPEC §9.4).
  final String endpoint;

  /// Optional server origin override for this connection.
  final Uri? origin;

  /// Optional API-token provider override, read at connect time.
  ///
  /// A transport that already holds a provider ignores this field. The value
  /// is never logged.
  final String? Function()? tokenProvider;

  /// Optional codex id sent with the session start (`codex_id` query).
  final String? codexId;
}

/// Thrown by a transport when no aiuisrv server can serve the request.
final class AiuisrvUnavailableException implements Exception {
  /// Creates an exception with a model/UI-safe [message].
  const AiuisrvUnavailableException([this.message = aiuisrvUnavailableMessage]);

  /// Human-readable reason; never contains secrets.
  final String message;

  @override
  String toString() => 'AiuisrvUnavailableException: $message';
}

/// One connected aiuisrv session.
///
/// The server owns tools and context; this contract only carries the thin data
/// pipe. A real transport maps its wire protocol to these calls and to the
/// [events] stream, whose packets belong to the requested session id.
abstract interface class AiuisrvSession {
  /// Server-originated packets for this session (`audio`, `text.*`,
  /// `transcript.*`, `response.*`, `cancel`, `session.error`).
  Stream<Packet> get events;

  /// Sends one audio packet to the server.
  Future<void> sendAudio(AudioPacket packet);

  /// Sends one text/event input to the server.
  Future<void> sendEvent(EventPacket packet);

  /// Cancels the current server response.
  Future<void> cancel();

  /// Closes the session and releases its resources.
  Future<void> close();
}

/// Connector seam of the `aiui_live_sound_llm` node.
///
/// A real aiuisrv transport is added by implementing this interface and passing
/// an instance to [NodeAIUILiveSoundLLM]; the node itself does not change.
abstract interface class AiuisrvTransport {
  /// Opens [request] and returns the connected session.
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request);
}

/// The Stage-1 default transport: there is no server, so it fails explicitly.
final class UnavailableAiuisrvTransport implements AiuisrvTransport {
  /// Creates the unavailable transport.
  const UnavailableAiuisrvTransport();

  @override
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request) =>
      Future<AiuisrvSession>.error(const AiuisrvUnavailableException());
}

/// The `aiui_live_sound_llm` node.
final class NodeAIUILiveSoundLLM implements NodeLLM, HostedNode {
  /// Creates the node.
  ///
  /// [transport] is injectable for tests and for a future real aiuisrv
  /// implementation; the default reports the endpoint as unavailable. [clock]
  /// returns milliseconds for locally produced packet timestamps.
  NodeAIUILiveSoundLLM({
    required this.id,
    AiuisrvTransport? transport,
    int Function()? clock,
  }) : _transport = transport ?? const UnavailableAiuisrvTransport(),
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  @override
  final String id;

  @override
  String get type => 'aiui_live_sound_llm';

  @override
  final List<PortSpec> inputs = <PortSpec>[
    PortSpec('audio_in', PortType.audio),
    PortSpec('event_in', PortType.event),
  ];

  @override
  final List<PortSpec> outputs = <PortSpec>[
    PortSpec('audio_out', PortType.audio),
    PortSpec('event_out', PortType.event),
  ];

  /// Input events the thin pipe understands.
  ///
  /// Tool results and task notifications are deliberately absent: tools and
  /// context live on the server (SPEC §9.4).
  @override
  final Set<String> supportedEvents = const <String>{
    EventKinds.textInput,
    EventKinds.cancel,
    EventKinds.responseCancelled,
    EventKinds.sessionError,
  };

  /// The server-side Qwen-live-compatible model consumes text and microphone
  /// audio; it has no image input.
  @override
  final Set<NodeLLMMedia> acceptedMedia = const <NodeLLMMedia>{
    NodeLLMMedia.text,
    NodeLLMMedia.audio,
  };

  @override
  bool accepts(NodeLLMMedia kind) => acceptedMedia.contains(kind);

  /// Returns the base codex unchanged.
  ///
  /// The server owns the codex for this node (SPEC §9.4), so client-side
  /// shaping has nothing to add; the method keeps the wrapper self-describing.
  @override
  CodexSpec buildCodex(NodeLLMContext context) => context.baseCodex;

  /// Offers no client-side tools: tools live on the server (SPEC §9.4).
  @override
  List<ToolSpec> buildTools(NodeLLMContext context) => const <ToolSpec>[];

  @override
  final SettingsRef settings = SettingsRef('nodes.aiui_live_sound_llm');

  @override
  final NodeCapabilities capabilities = const NodeCapabilities(
    audioCodecs: <String>{'pcm_s16le'},
    sampleRates: <int>{8000, 16000, 24000, 48000},
    channels: <int>{1},
    streamingInput: true,
    streamingOutput: true,
    incrementalOutput: true,
    promptSupport: false,
    timestamps: true,
    cancellation: true,
    location: ExecutionLocation.remote,
    resultTypes: <String>{
      'transcript.partial',
      'transcript.final',
      'text.delta',
      'text.final',
      'text.note',
      'response.started',
      'response.completed',
      'response.cancelled',
      'session.error',
      'audio',
    },
  );

  @override
  final NodeExecution execution = NodeExecution(queueSize: 64);

  final AiuisrvTransport _transport;
  final int Function() _clock;

  NodeHost? _host;
  SessionHandle? _session;
  Future<void>? _connectFuture;
  AiuisrvSession? _remote;
  StreamSubscription<Packet>? _remoteEvents;
  bool _disposed = false;
  bool _unavailable = false;
  bool _unavailableReported = false;
  bool _sendErrorReported = false;
  int _seq = 0;
  final Set<String> _rejectedServerEvents = <String>{};

  /// Binds the router host that routes this node's outbound packets.
  @override
  void bindHost(NodeHost host) => _host = host;

  /// Closes the server session and cancels the event subscription.
  ///
  /// The router has no node-disposal hook in Stage 1; the composition owner
  /// calls this on shutdown.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    final subscription = _remoteEvents;
    _remoteEvents = null;
    try {
      await subscription?.cancel();
    } on Object {
      // Disposal continues even when a cancellation fails.
    }
    final remote = _remote;
    _remote = null;
    if (remote != null) {
      try {
        await remote.close();
      } on Object {
        // Disposal continues even when a transport close fails.
      }
    }
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (_disposed) return;
    _session = session;
    await (_connectFuture ??= _connect(session));
    final remote = _remote;
    if (_unavailable || remote == null) return;
    if (packet is AudioPacket) {
      await _sendAudio(remote, packet);
      return;
    }
    if (packet is! EventPacket) return;
    switch (packet.kind) {
      case EventKinds.textInput:
        await _sendEvent(remote, packet);
      case EventKinds.cancel:
        try {
          await remote.cancel();
        } on Object {
          _reportSendError();
        }
      case EventKinds.responseCancelled:
        // The router already cancelled the response; the thin pipe keeps no
        // local buffered state that would need clearing.
        return;
      case EventKinds.sessionError:
        // Another node's error is display data, not an aiuisrv command.
        return;
      default:
        // Unknown events are tolerated (SPEC §5).
        return;
    }
  }

  Future<void> _connect(SessionHandle session) async {
    try {
      final remote = await _transport.connect(
        AiuisrvConnectRequest(sid: session.sid),
      );
      if (_disposed) {
        try {
          await remote.close();
        } on Object {
          // The node is already disposed; there is nothing left to report.
        }
        return;
      }
      _remote = remote;
      _remoteEvents = remote.events.listen(
        _onRemotePacket,
        onError: (Object _) => _reportConnectionLost(),
        onDone: _reportConnectionLost,
      );
    } on AiuisrvUnavailableException catch (error) {
      _unavailable = true;
      _reportUnavailable(error.message);
    } on Object {
      _unavailable = true;
      _reportUnavailable(aiuisrvUnavailableMessage);
    }
  }

  Future<void> _sendAudio(AiuisrvSession remote, AudioPacket packet) async {
    try {
      await remote.sendAudio(packet);
    } on Object {
      _reportSendError();
    }
  }

  Future<void> _sendEvent(AiuisrvSession remote, EventPacket packet) async {
    try {
      await remote.sendEvent(packet);
    } on Object {
      _reportSendError();
    }
  }

  void _onRemotePacket(Packet packet) {
    final host = _host;
    if (_disposed || host == null) return;
    if (packet is AudioPacket) {
      host.emit(packet, fromPort: 'audio_out');
      return;
    }
    if (packet is! EventPacket) return;
    if (_isClientOnlyEvent(packet.kind)) {
      // Tools and context are server-side (SPEC §9.4): a server-side tool or
      // task event must never turn into client-side tool execution. Report it
      // explicitly instead of silently dropping or forwarding it.
      _reportServerEventUnsupported(packet.kind);
      return;
    }
    host.emit(packet, fromPort: 'event_out');
  }

  bool _isClientOnlyEvent(String kind) =>
      kind.startsWith('tool.') ||
      kind.startsWith('confirmation.') ||
      kind.startsWith('task.');

  void _reportUnavailable(String message) {
    if (_unavailableReported) return;
    _unavailableReported = true;
    _emitError('aiuisrv_unavailable', message);
  }

  void _reportConnectionLost() {
    if (_disposed || _remote == null) return;
    _unavailable = true;
    _reportUnavailable('the aiuisrv connection was lost');
  }

  void _reportSendError() {
    if (_sendErrorReported) return;
    _sendErrorReported = true;
    _emitError(
      'aiuisrv_send_failed',
      'the aiuisrv transport could not accept the input',
    );
  }

  void _reportServerEventUnsupported(String kind) {
    if (!_rejectedServerEvents.add(kind)) return;
    _emitError(
      'aiuisrv_unsupported_event',
      'the aiui_live_sound_llm node has no client-side tools or context; '
          'the server event "$kind" was not delivered',
    );
  }

  void _emitError(String code, String message) {
    final host = _host;
    final session = _session;
    if (_disposed || host == null || session == null) return;
    host.emit(
      EventPacket(
        sid: session.sid,
        ttl: 16,
        epoch: session.epoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        kind: EventKinds.sessionError,
        payload: <String, Object?>{
          'code': code,
          'message': message,
          'text': message,
          'fatal': false,
          'source': 'aiui_live_sound_llm',
        },
      ),
      fromPort: 'event_out',
    );
  }
}
