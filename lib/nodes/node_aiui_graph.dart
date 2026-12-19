/// The `aiui_graph` graph node: a thin client pipe to a whole server-side
/// graph (spec_graph §NodeAIUIGraph).
///
/// This is the "smart speaker / thin client" mode. The client sends microphone
/// audio and typed text; the server runs its entire graph (STT, model, tools,
/// TTS) and returns answer audio and text/status. The node therefore has **no
/// client-side tools and no client-side context**: the server owns both.
///
/// The transport is injected behind the [AiuisrvTransport] seam. Bootstrap
/// passes an [AiuisrvWsTransport] connected to `/ws/v1/graph` whenever a server
/// origin resolves; the default [UnavailableAiuiGraphTransport] keeps failing
/// explicitly with a non-fatal `session.error` for a standalone build with no
/// server, so the node never fabricates a response.
library;

import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';

import 'node_aiui_live_sound_llm.dart';

/// Message reported when no aiui graph transport is available.
const String aiuiGraphUnavailableMessage =
    'the aiui graph transport is not implemented yet (no server-side graph '
    'execution function); the input was not sent';

/// Marker distinguishing packets of this node from sibling server pipes.
const String aiuiGraphSource = 'aiui_graph';

/// Connection state of the server graph session, for the voice control panel.
///
/// Mirrors the semantics of `QwenConnectionState`: [disconnected] also covers a
/// session the user explicitly hung up; [error] means the last connection
/// attempt or an established session failed and the panel offers reconnect.
enum AiuiGraphConnectionState {
  /// No server graph session is open.
  disconnected,

  /// A connection is being established.
  connecting,

  /// The server graph session is established and ready for audio.
  connected,

  /// The connection attempt or the established session failed.
  error,
}

/// The default transport: the server cannot execute a graph yet, so it fails
/// explicitly instead of returning a fake session.
final class UnavailableAiuiGraphTransport implements AiuisrvTransport {
  /// Creates the unavailable transport.
  const UnavailableAiuiGraphTransport();

  @override
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request) =>
      Future<AiuisrvSession>.error(
        const AiuisrvUnavailableException(aiuiGraphUnavailableMessage),
      );
}

/// The `aiui_graph` node.
final class NodeAIUIGraph implements Node, HostedNode {
  /// Creates the node.
  ///
  /// [transport] is injectable for tests and for the future real transport;
  /// the default reports the server graph as unavailable. [clock] returns
  /// milliseconds for locally produced packet timestamps.
  NodeAIUIGraph({
    required this.id,
    AiuisrvTransport? transport,
    int Function()? clock,
  }) : _transport = transport ?? const UnavailableAiuiGraphTransport(),
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  @override
  final String id;

  @override
  String get type => aiuiGraphSource;

  /// Microphone audio and typed/control events enter here.
  @override
  final List<PortSpec> inputs = <PortSpec>[
    PortSpec('audio_in', PortType.audio),
    PortSpec('event_in', PortType.event),
  ];

  /// Answer audio and text/status leave here.
  @override
  final List<PortSpec> outputs = <PortSpec>[
    PortSpec('audio_out', PortType.audio),
    PortSpec('event_out', PortType.event),
  ];

  /// Input events the thin pipe understands.
  ///
  /// Tool results and task notifications are deliberately absent: tools,
  /// model and context live on the server.
  @override
  final Set<String> supportedEvents = const <String>{
    EventKinds.textInput,
    EventKinds.cancel,
    EventKinds.responseCancelled,
    EventKinds.sessionError,
  };

  @override
  final SettingsRef settings = SettingsRef('nodes.aiui_graph');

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
      'tool.status',
      'audio.gap',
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
  bool _userDisconnected = false;
  bool _gracefulClose = false;
  bool _unavailable = false;
  bool _unavailableReported = false;
  bool _sendErrorReported = false;
  int _seq = 0;
  String? _codexId;
  final Set<String> _rejectedServerEvents = <String>{};
  AiuiGraphConnectionState _connection = AiuiGraphConnectionState.disconnected;
  final StreamController<AiuiGraphConnectionState> _connectionChanges =
      StreamController<AiuiGraphConnectionState>.broadcast();

  /// The connector seam this node uses (diagnostic and test access).
  AiuisrvTransport get transport => _transport;

  /// Current server-graph connection state shown in the voice panel.
  AiuiGraphConnectionState get connectionState => _connection;

  /// Connection-state transitions (connecting, connected, disconnected, error).
  Stream<AiuiGraphConnectionState> get connectionChanges =>
      _connectionChanges.stream;

  void _setConnection(AiuiGraphConnectionState next) {
    if (_disposed || _connection == next) return;
    _connection = next;
    if (!_connectionChanges.isClosed) _connectionChanges.add(next);
  }

  /// Binds the router host that routes this node's outbound packets.
  @override
  void bindHost(NodeHost host) => _host = host;

  /// Closes the server session and cancels the event subscription.
  ///
  /// The router has no node-disposal hook; the composition owner calls this on
  /// shutdown.
  Future<void> dispose() async {
    if (_disposed) return;
    _setConnection(AiuiGraphConnectionState.disconnected);
    _disposed = true;
    _userDisconnected = true;
    _connectFuture = null;
    await _closeRemote();
    await _connectionChanges.close();
  }

  /// Closes the server WebSocket without disposing the node.
  ///
  /// Used by the shell's hang-up control: the router session (chat history and
  /// typed commands) stays open, only the `/ws/v1/graph` connection closes.
  /// Input is ignored until [reconnect] or [ensureConnected] is used again.
  Future<void> disconnect() async {
    if (_disposed) return;
    _gracefulClose = false;
    _userDisconnected = true;
    final connect = _connectFuture;
    _connectFuture = null;
    if (connect != null) {
      try {
        await connect;
      } on Object {
        // The connect failure was already reported by the initializer.
      }
    }
    await _closeRemote();
    _setConnection(AiuiGraphConnectionState.disconnected);
    _unavailable = false;
    _unavailableReported = false;
    _sendErrorReported = false;
    _rejectedServerEvents.clear();
  }

  /// Closes the current server session and opens a fresh one for [session].
  ///
  /// [codexId] is the codex selected for the next session start; the latest
  /// value is kept so the lazy first connect uses it too. An empty value
  /// clears the override.
  Future<void> reconnect(SessionHandle session, {String? codexId}) async {
    if (_disposed) return;
    _codexId = codexId == null || codexId.isEmpty ? null : codexId;
    _gracefulClose = false;
    await disconnect();
    if (_disposed) return;
    _userDisconnected = false;
    await ensureConnected(session);
  }

  /// Binds [session] and opens the server connection unless the user hung up.
  ///
  /// The connection is normally opened by the first inbound packet; the
  /// explicit [reconnect] control uses this seam too. It is idempotent while an
  /// attempt is running or established.
  Future<void> ensureConnected(SessionHandle session) async {
    if (_disposed) return;
    _session = session;
    if (_userDisconnected || _connectFuture != null) return;
    final connect = _connectFuture = _connect(session);
    await connect;
  }

  Future<void> _closeRemote() async {
    final subscription = _remoteEvents;
    _remoteEvents = null;
    try {
      await subscription?.cancel();
    } on Object {
      // Closing continues even when a cancellation fails.
    }
    final remote = _remote;
    _remote = null;
    if (remote != null) {
      try {
        await remote.close();
      } on Object {
        // Closing continues even when a transport close fails.
      }
    }
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (_disposed) return;
    _session = session;
    await ensureConnected(session);
    final remote = _remote;
    if (_userDisconnected || _unavailable || remote == null) return;
    if (packet is AudioPacket) {
      await _sendAudio(remote, packet);
      return;
    }
    if (packet is! EventPacket) return;
    switch (packet.kind) {
      case EventKinds.textInput:
        await _sendEvent(remote, packet);
      case EventKinds.cancel:
      case EventKinds.responseCancelled:
        // The local router consumes `cancel` and broadcasts
        // `response.cancelled`; the server only sees the latter unless the
        // node forwards it. Both advance the server epoch, so both are sent.
        try {
          await remote.cancel();
        } on Object {
          _reportSendError();
        }
      case EventKinds.sessionError:
        // Another node's error is display data, not a server command.
        return;
      default:
        // Unknown events are tolerated (SPEC §5).
        return;
    }
  }

  Future<void> _connect(SessionHandle session) async {
    _setConnection(AiuiGraphConnectionState.connecting);
    try {
      final remote = await _transport.connect(
        AiuisrvConnectRequest(sid: session.sid, codexId: _codexId),
      );
      if (_disposed || _userDisconnected) {
        try {
          await remote.close();
        } on Object {
          // The node is already disposed or hung up; nothing left to report.
        }
        return;
      }
      _remote = remote;
      _remoteEvents = remote.events.listen(
        _onRemotePacket,
        onError: (Object _) => _reportConnectionLost(),
        onDone: _reportConnectionLost,
      );
      _setConnection(AiuiGraphConnectionState.connected);
    } on AiuisrvUnavailableException catch (error) {
      _unavailable = true;
      _reportUnavailable(error.message);
    } on Object {
      _unavailable = true;
      _reportUnavailable(aiuiGraphUnavailableMessage);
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
    final session = _session;
    if (_disposed || host == null || session == null) return;
    // The server's epoch is internal to its own session: after a reconnect it
    // restarts at 0 while the client router session can be at a higher epoch.
    // Forwarding it unchanged would make the router drop every inbound packet
    // as stale, so the client session id and epoch are stamped here.
    if (packet is AudioPacket) {
      host.emit(
        packet.copyWith(sid: session.sid, epoch: session.epoch),
        fromPort: 'audio_out',
      );
      return;
    }
    if (packet is! EventPacket) return;
    if (packet.kind == EventKinds.sessionEnded) {
      // A graceful close (provider idle timeout and the like) is not an error.
      // The reason is not a chat event, so it is not forwarded.
      _gracefulClose = true;
      _setConnection(AiuiGraphConnectionState.disconnected);
      return;
    }
    if (packet.kind == EventKinds.sessionError &&
        packet.payload?['fatal'] == true) {
      // A fatal server error (a refusal or an abnormal close) is the session's
      // final report; the generic "connection was lost" must not replace it.
      _unavailable = true;
      _unavailableReported = true;
      _setConnection(AiuiGraphConnectionState.error);
    }
    if (_isClientOnlyEvent(packet.kind)) {
      // Tools and context are server-side: a server-side tool or task event
      // must never turn into client-side tool execution. Report it explicitly
      // instead of silently dropping or forwarding it.
      _reportServerEventUnsupported(packet.kind);
      return;
    }
    host.emit(
      packet.copyWith(sid: session.sid, epoch: session.epoch),
      fromPort: 'event_out',
    );
  }

  /// Events that belong to server-side tools/context and must not be executed
  /// on the client. `tool.status` is a UI-safe progress note and is forwarded.
  bool _isClientOnlyEvent(String kind) =>
      kind == EventKinds.toolCall ||
      kind == EventKinds.toolResult ||
      kind.startsWith('confirmation.') ||
      kind.startsWith('task.');

  void _reportUnavailable(String message) {
    _setConnection(AiuiGraphConnectionState.error);
    if (_unavailableReported) return;
    _unavailableReported = true;
    _emitError('aiui_graph_unavailable', message);
  }

  void _reportConnectionLost() {
    if (_disposed || _remote == null) return;
    if (_gracefulClose) {
      // The stream close that follows `session.ended` is the normal end of a
      // graceful close, not a connection failure.
      _setConnection(AiuiGraphConnectionState.disconnected);
      return;
    }
    _unavailable = true;
    _reportUnavailable('the aiui graph connection was lost');
  }

  void _reportSendError() {
    if (_sendErrorReported) return;
    _sendErrorReported = true;
    _emitError(
      'aiui_graph_send_failed',
      'the aiui graph transport could not accept the input',
    );
  }

  void _reportServerEventUnsupported(String kind) {
    if (!_rejectedServerEvents.add(kind)) return;
    _emitError(
      'aiui_graph_unsupported_event',
      'the aiui_graph node has no client-side tools or context; '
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
          'source': aiuiGraphSource,
        },
      ),
      fromPort: 'event_out',
    );
  }
}
