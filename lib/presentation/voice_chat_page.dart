/// The live voice dialog screen.
///
/// Unlike [ChatPreparedDemoPage], this page is bound to the production voice
/// graph: an explicit microphone control opens the router session and starts
/// capture, while text/transcript/status events flow through `local_chat`.
/// Microphone capture is never opened merely by rendering the page.
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:aiui_core/aiui_core.dart' as core show Router;

import '../nodes/local_chat_node.dart';
import '../nodes/local_sound_node.dart';
import '../nodes/qwenaudio_node.dart';
import 'chat_backend.dart';
import 'chat_page.dart';
import 'chat_presentation_model.dart';
import 'l10n/l10n.dart';
import 'recording_panel.dart';
import 'router_chat_backend.dart';

/// A chat page backed by the real router and voice graph.
class VoiceChatPage extends StatefulWidget {
  /// Creates the live page over the already-built graph nodes.
  const VoiceChatPage({
    super.key,
    required this.router,
    required this.chat,
    required this.sound,
    this.model,
    this.filePicker,
    this.actions = const <Widget>[],
    this.secondaryPanel,
    this.debugModelEvents = false,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
  });

  /// The final application-scope router (possibly plugin-wrapped).
  final core.Router router;

  /// The `local_chat` node (display stream and typed commands).
  final LocalChatNode chat;

  /// The `local_sound` node (capture and playback).
  final LocalSoundNode sound;

  /// The `qwenaudio` node (model connection and hang-up seam), if present.
  final QwenAudioNode? model;

  /// Platform attachment picker; `null` disables the attach button.
  final ChatFilePicker? filePicker;

  /// Extra app-bar actions (the application menu).
  final List<Widget> actions;

  /// Navigation shown in the expanded secondary panel.
  final Widget? secondaryPanel;

  /// Whether the model-event log is shown (`diagnostics.model_events_log`).
  final bool debugModelEvents;

  /// Pixel threshold of the adaptive working area (`ui.layout.max_width_px`).
  final int maxWidthPx;

  /// Viewport share of the adaptive working area (`ui.layout.width_percent`).
  final int widthPercent;

  @override
  State<VoiceChatPage> createState() => _VoiceChatPageState();
}

class _VoiceChatPageState extends State<VoiceChatPage> {
  RouterChatBackend? _backend;
  ChatPresentationModel? _model;
  StreamSubscription<LocalSoundState>? _stateSubscription;
  bool _starting = false;
  bool _sessionBusy = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_backend != null) return;
    _backend = RouterChatBackend(
      router: widget.router,
      chat: widget.chat,
      sound: widget.sound,
      model: widget.model,
    );
    _model = ChatPresentationModel(backend: _backend!);
    _stateSubscription = widget.sound.stateChanges.listen((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _stateSubscription?.cancel();
    _model?.dispose();
    final backend = _backend;
    if (backend != null) unawaited(backend.dispose());
    super.dispose();
  }

  Future<void> _toggleVoice() async {
    final backend = _backend;
    if (backend == null || _starting) return;
    final state = widget.sound.state;
    final recording =
        state == LocalSoundState.listening || state == LocalSoundState.active;
    setState(() => _starting = true);
    try {
      // The toggle reflects the actual capture state: a running microphone is
      // stopped, anything else starts it. The microphone is never opened by
      // rendering the page (SPEC §9.1).
      if (recording) {
        await backend.stop();
      } else {
        await backend.start();
      }
    } on Object {
      // The node reports capture failures as session.error/state; the page
      // only clears its transient busy flag.
    } finally {
      if (mounted) setState(() => _starting = false);
    }
  }

  Future<void> _hangUp() async {
    final backend = _backend;
    if (backend == null || _sessionBusy) return;
    setState(() => _sessionBusy = true);
    try {
      await backend.hangUp();
    } on Object {
      // The node reports failures as session.error; the panel state remains.
    } finally {
      if (mounted) setState(() => _sessionBusy = false);
    }
  }

  Future<void> _reconnect() async {
    final backend = _backend;
    if (backend == null || _sessionBusy) return;
    setState(() => _sessionBusy = true);
    try {
      await backend.reconnect();
    } on Object {
      // The node reports the failure as session.error and the error state.
    } finally {
      if (mounted) setState(() => _sessionBusy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    final backend = _backend;
    if (model == null || backend == null) return const SizedBox.shrink();
    final l10n = aiuiL10n(context);
    return ChatPage(
      model: model,
      filePicker: widget.filePicker,
      title: l10n.appTitle,
      actions: widget.actions,
      recordingPanel: RecordingPanel(
        state: widget.sound.state,
        pcmStream: widget.sound.captureFrames,
        busy: _starting,
        sessionBusy: _sessionBusy,
        onToggle: _toggleVoice,
        connectionState: backend.connectionState,
        connectionChanges: backend.connectionChanges,
        inputTranscripts: backend.inputTranscripts,
        debugModelEvents: widget.debugModelEvents,
        modelEvents: backend.modelEvents,
        usageChanges: backend.usageChanges,
        onHangUp: _hangUp,
        onReconnect: _reconnect,
      ),
      secondaryPanel: widget.secondaryPanel,
      maxWidthPx: widget.maxWidthPx,
      widthPercent: widget.widthPercent,
    );
  }
}
