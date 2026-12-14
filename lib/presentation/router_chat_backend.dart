/// The live chat backend that drives the production voice graph.
///
/// It is the replacement for the scripted `ChatDemoBackend` when the shipped
/// graph and router are available. It does not own audio processing: the
/// router routes microphone and model audio between `sound_device` and
/// `qwen_live_sound_llm` (SPEC §9.1, §9.3). This layer owns the dialog session lifecycle:
///
/// * opens the router session and binds it to `screen_chat`;
/// * starts `sound_device` capture only from an explicit user action;
/// * exposes the session-connection state (the local model, or the server graph
///   when the graph runs on the server) and a hang-up/reconnect control that
///   closes or reopens only the provider session (SPEC §9.3);
/// * forwards typed text, attachments, cancel and confirmation decisions
///   through the `screen_chat` node so its ownership checks are preserved;
/// * exposes the `screen_chat` display stream to [ChatPresentationModel].
///
/// Barge-in uses the existing router cancel path: the `screen_chat` `cancel`
/// command is intercepted by the router, which advances the session epoch and
/// broadcasts `response.cancelled`; this backend additionally stops the local
/// playback buffer (SPEC §6.4).
library;

import 'dart:async';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

import '../nodes/node_aiui_graph.dart';
import '../nodes/node_screen_chat.dart';
import '../nodes/node_sound_device.dart';
import '../nodes/qwen/qwen_adapter.dart';
import '../nodes/node_qwen_live_sound_llm.dart';
import 'chat_backend.dart';

/// Session id used by the live voice dialog.
const String voiceChatSessionId = 'aiui.voice';

/// Maps the server-graph connection state onto the panel's enum.
QwenConnectionState _graphConnectionState(AiuiGraphConnectionState state) =>
    switch (state) {
      AiuiGraphConnectionState.disconnected => QwenConnectionState.disconnected,
      AiuiGraphConnectionState.connecting => QwenConnectionState.connecting,
      AiuiGraphConnectionState.connected => QwenConnectionState.connected,
      AiuiGraphConnectionState.error => QwenConnectionState.error,
    };

/// A [ChatBackend] that drives the standard voice graph through the router.
final class RouterChatBackend implements ChatBackend {
  /// Creates the backend over an already-built voice graph.
  ///
  /// [start] must be called from an explicit user action before microphone
  /// capture is opened; constructing the backend never opens it.
  RouterChatBackend({
    required this.router,
    required this.chat,
    required this.sound,
    this.model,
    this.aiuiGraph,
    this.sid = voiceChatSessionId,
  });

  /// The final application-scope router.
  final Router router;

  /// The `screen_chat` node.
  final NodeScreenChat chat;

  /// The `sound_device` node.
  final NodeSoundDevice sound;

  /// The `qwen_live_sound_llm` node, when the shipped graph built the standard one.
  ///
  /// It exposes the model-connection status and the hang-up/reconnect seam.
  final NodeQwenLiveSoundLLM? model;

  /// The `aiui_graph` node, when the graph runs the whole server graph.
  ///
  /// Its `/ws/v1/graph` connection follows the same hang-up/reconnect/dispose
  /// lifecycle as the local model session.
  final NodeAIUIGraph? aiuiGraph;

  /// Session id opened by this backend.
  final String sid;

  RouterSession? _session;
  bool _disposed = false;

  /// The session bound to the graph, or `null` before [start]/first command.
  RouterSession? get session => _session;

  /// Whether capture has been requested for the session.
  bool get isStarted => _session != null;

  @override
  Stream<EventPacket> get displayEvents => chat.displayEvents;

  /// Current session-connection state for the voice control panel.
  ///
  /// The standard local graph reports the Qwen model. A `server_full` graph has
  /// no local model, so its [aiuiGraph] `/ws/v1/graph` session is reported
  /// instead and shows "connected" while the server graph is up. When both
  /// nodes exist, the local model is authoritative.
  QwenConnectionState get connectionState {
    final model = this.model;
    if (model != null) return model.connectionState;
    return _graphConnectionState(
      aiuiGraph?.connectionState ?? AiuiGraphConnectionState.disconnected,
    );
  }

  /// Connection transitions matching [connectionState].
  Stream<QwenConnectionState> get connectionChanges => _connectionChanges;

  late final Stream<QwenConnectionState> _connectionChanges = model != null
      ? model!.connectionChanges
      : (aiuiGraph?.connectionChanges ??
                const Stream<AiuiGraphConnectionState>.empty())
            .map(_graphConnectionState);

  /// Inbound model events, summarized by the adapter (debug log).
  Stream<QwenServerEvent> get modelEvents =>
      model?.serverEvents ?? const Stream<QwenServerEvent>.empty();

  /// Accumulated per-session model usage for the voice panel.
  Stream<QwenUsageTotals> get usageChanges =>
      model?.usageChanges ?? const Stream<QwenUsageTotals>.empty();

  /// What the model heard from the user, oldest to newest.
  ///
  /// Only user input transcripts (`transcript.*`) are exposed; the model's own
  /// answer arrives as `text.*` and never appears here.
  Stream<String> get inputTranscripts => _inputTranscripts;

  late final Stream<String> _inputTranscripts = chat.displayEvents
      .where(
        (event) =>
            event.kind == EventKinds.transcriptPartial ||
            event.kind == EventKinds.transcriptFinal,
      )
      .map((event) => event.payload?['text'])
      .where((text) => text is String && text.isNotEmpty)
      .cast<String>();

  /// Opens the session (without capturing audio) and starts microphone
  /// capture. Repeated calls share the node's start future.
  Future<void> start() async {
    if (_disposed) return;
    final session = _openSession();
    await sound.start(session);
  }

  /// Stops microphone capture through the `sound_device` node.
  ///
  /// The dialog session stays open, so a later [start] reuses it. Idempotent
  /// when capture is already closed.
  Future<void> stop() async {
    if (_disposed) return;
    await sound.stopCapture();
  }

  /// Ends the model session while leaving the microphone state untouched.
  ///
  /// The provider WebSocket (and the server graph WebSocket, when the graph
  /// runs on the server) is really closed by the node; local playback is
  /// stopped first so no stale answer keeps playing. A later [reconnect] opens
  /// a fresh session.
  Future<void> hangUp() async {
    if (_disposed) return;
    try {
      await sound.stopPlayback(reason: 'hang_up');
    } on Object {
      // A local playback failure must not prevent closing the model session.
    }
    await model?.disconnect();
    await aiuiGraph?.disconnect();
  }

  /// Opens a fresh provider session after [hangUp].
  ///
  /// The router session is reused, so the chat history and typed commands are
  /// preserved; only the provider (and server graph) WebSocket is new.
  ///
  /// [codexId] is the codex selected for the next server graph session start
  /// (`codex_id` query parameter).
  Future<void> reconnect({String? codexId}) async {
    if (_disposed) return;
    final session = _openSession();
    await model?.reconnect(session);
    await aiuiGraph?.reconnect(session, codexId: codexId);
  }

  /// Opens or reopens the router session and binds it to the chat node.
  ///
  /// The model connection is opened lazily by the first captured frame
  /// (`qwen_live_sound_llm.onPacket`) or by an explicit [reconnect], so merely starting
  /// the microphone does not hold a session when no audio arrives.
  RouterSession _openSession() {
    var session = _session;
    if (session == null || router.session(session.sid) != session) {
      session = router.openSession(sid);
      _session = session;
      chat.bindSession(session);
    }
    return session;
  }

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) {
    try {
      _openSession();
      return chat.sendText(text, attachments: attachments);
    } on StateError {
      return false;
    }
  }

  @override
  bool attach(Attachment attachment) {
    try {
      _openSession();
      return chat.attach(attachment);
    } on StateError {
      return false;
    }
  }

  @override
  bool cancel() {
    try {
      _openSession();
      final accepted = chat.cancel();
      // `sound_device` has no `event_in`, so it does not receive the router's
      // `response.cancelled`: stop its local playback buffer directly.
      unawaited(sound.stopPlayback(reason: 'user_stop'));
      return accepted;
    } on StateError {
      return false;
    }
  }

  @override
  bool respondConfirmation(String callId, {required bool allow}) {
    try {
      _openSession();
      return chat.respondConfirmation(callId, allow: allow);
    } on StateError {
      return false;
    }
  }

  /// Stops local playback and closes the dialog session (idempotent).
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    try {
      await sound.stopPlayback(reason: 'dispose');
    } on Object {
      // Disposal must continue even when the platform call fails.
    }
    try {
      await aiuiGraph?.dispose();
    } on Object {
      // Disposal must continue even when the server close fails.
    }
    final current = _session;
    _session = null;
    if (current == null) return;
    try {
      router.closeSession(current.sid);
    } on Object {
      // A cleanup failure is reported by the runtime's aggregated disposal.
    }
  }
}
