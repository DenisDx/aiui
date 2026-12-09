/// The `aiui_graph` graph node: a thin client pipe to a whole server-side
/// graph (spec_graph §NodeAIUIGraph).
///
/// This is the "smart speaker / thin client" mode. The client sends microphone
/// audio and typed text; the server runs its entire graph (STT, model, tools,
/// TTS) and returns answer audio and text/status. The node therefore has **no
/// client-side tools and no client-side context**: the server owns both.
///
/// No server-side graph-execution function exists yet, so the default
/// transport fails every connection explicitly with a non-fatal `session.error`
/// and never fabricates a response. A real transport is added behind the
/// existing [AiuisrvTransport] seam without changing the node; the fixed
/// endpoint is left at the seam default until that protocol is defined.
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
  /// The router has no node-disposal hook yet; the composition owner calls
  /// this on shutdown.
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
        // Another node's error is display data, not a server command.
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
    if (_disposed || host == null) return;
    if (packet is AudioPacket) {
      host.emit(packet, fromPort: 'audio_out');
      return;
    }
    if (packet is! EventPacket) return;
    if (_isClientOnlyEvent(packet.kind)) {
      // Tools and context are server-side: a server-side tool or task event
      // must never turn into client-side tool execution. Report it explicitly
      // instead of silently dropping or forwarding it.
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
    _emitError('aiui_graph_unavailable', message);
  }

  void _reportConnectionLost() {
    if (_disposed || _remote == null) return;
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
