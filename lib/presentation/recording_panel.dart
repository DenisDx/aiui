/// The recording standard panel (spec_panel_view.md §5.1, SPEC §9.1/§9.3).
///
/// It shows the microphone state and the model-connection state, the
/// hang-up/reconnect control, the user's latest transcribed utterance, and two
/// compact live indicators driven by real captured PCM: a 50–3000 Hz spectrum
/// and a left-scrolling amplitude waveform. The widget owns only view state:
/// capture is started and stopped by the page through the `sound_device` node,
/// and the model session through `qwen_live_sound_llm`. The event log lives in the
/// `debug` large panel; token usage lives in the token panels.
library;

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueListenable;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../audio/live_audio_analysis.dart';
import '../nodes/node_sound_device.dart';
import '../nodes/node_qwen_live_sound_llm.dart';
import 'connection_badge.dart';
import 'l10n/l10n.dart';
import 'live_audio_indicators.dart';
import 'session_duration.dart';
import 'theme/aiui_tokens.dart';

/// Voice-session control panel.
class RecordingPanel extends StatefulWidget {
  /// Creates the panel.
  ///
  /// [state] is the node's capture state, [pcmStream] its live samples, and
  /// [onToggle] the microphone start/stop command. [connectionState] and
  /// [connectionChanges] describe the model session; [onHangUp] closes it and
  /// [onReconnect] opens a fresh one. [sessionDuration] is the shared
  /// connected-session clock shown next to the badge, when provided.
  /// [inputTranscripts] carries what the model heard from the user. [busy] disables the microphone toggle while a start
  /// or stop is in flight; [sessionBusy] does the same for hang-up/reconnect.
  const RecordingPanel({
    super.key,
    required this.state,
    required this.pcmStream,
    required this.onToggle,
    this.connectionState = QwenConnectionState.disconnected,
    this.connectionChanges = const Stream<QwenConnectionState>.empty(),
    this.sessionDuration,
    this.inputTranscripts = const Stream<String>.empty(),
    this.onHangUp,
    this.onReconnect,
    this.soundSettings,
    this.onSoundSettingsClosed,
    this.busy = false,
    this.sessionBusy = false,
  });

  /// Current `sound_device` state.
  final LocalSoundState state;

  /// Live normalized mono capture frames.
  final Stream<CaptureAudioFrame> pcmStream;

  /// Invoked by the microphone toggle; the page decides start or stop.
  final VoidCallback onToggle;

  /// Current model-connection state.
  final QwenConnectionState connectionState;

  /// Model-connection transitions.
  final Stream<QwenConnectionState> connectionChanges;

  /// Shared connected-session duration; `null` hides the digits.
  final ValueListenable<Duration>? sessionDuration;

  /// User input transcripts (what the model heard), oldest to newest.
  final Stream<String> inputTranscripts;

  /// Closes the provider model session; `null` hides hang-up.
  final VoidCallback? onHangUp;

  /// Opens a fresh provider model session; `null` hides reconnect.
  final VoidCallback? onReconnect;

  /// Content of the sound-settings dialog; `null` hides the gear icon.
  ///
  /// The page builds the shared `SoundConfigView` so this panel stays free of
  /// configuration wiring.
  final Widget? soundSettings;

  /// Called after the sound dialog closes, so the page can apply a changed
  /// device to the live graph.
  final VoidCallback? onSoundSettingsClosed;

  /// Whether a microphone start/stop command is in flight.
  final bool busy;

  /// Whether a hang-up/reconnect command is in flight.
  final bool sessionBusy;

  @override
  State<RecordingPanel> createState() => _RecordingPanelState();
}

class _RecordingPanelState extends State<RecordingPanel> {
  late QwenConnectionState _connection = widget.connectionState;
  StreamSubscription<QwenConnectionState>? _connectionSubscription;
  StreamSubscription<String>? _transcriptSubscription;
  String? _heard;

  bool get _recording => _recordingState(widget.state);

  bool get _starting => widget.busy || widget.state == LocalSoundState.starting;

  bool get _unavailable =>
      widget.state == LocalSoundState.suspended ||
      widget.state == LocalSoundState.deviceUnavailable ||
      widget.state == LocalSoundState.permissionDenied ||
      widget.state == LocalSoundState.secureContextRequired ||
      widget.state == LocalSoundState.stopped;

  @override
  void initState() {
    super.initState();
    _subscribeConnection();
    _subscribeTranscripts();
  }

  void _subscribeConnection() {
    _connectionSubscription = widget.connectionChanges.listen((next) {
      if (!mounted || next == _connection) return;
      setState(() => _connection = next);
    });
  }

  void _subscribeTranscripts() {
    _transcriptSubscription = widget.inputTranscripts.listen((text) {
      final trimmed = text.trim();
      if (!mounted || trimmed.isEmpty || trimmed == _heard) return;
      setState(() => _heard = trimmed);
    });
  }

  @override
  void didUpdateWidget(RecordingPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.connectionChanges, widget.connectionChanges)) {
      unawaited(_connectionSubscription?.cancel());
      _connectionSubscription = null;
      _subscribeConnection();
    }
    if (!identical(oldWidget.inputTranscripts, widget.inputTranscripts)) {
      unawaited(_transcriptSubscription?.cancel());
      _transcriptSubscription = null;
      _subscribeTranscripts();
    }
    if (widget.connectionState != _connection) {
      _connection = widget.connectionState;
    }
  }

  @override
  void dispose() {
    unawaited(_connectionSubscription?.cancel());
    unawaited(_transcriptSubscription?.cancel());
    super.dispose();
  }

  static bool _recordingState(LocalSoundState state) =>
      state == LocalSoundState.listening || state == LocalSoundState.active;

  /// Opens the shared sound configuration in a dialog.
  Future<void> _openSoundSettings() async {
    final content = widget.soundSettings;
    if (content == null) return;
    final onClosed = widget.onSoundSettingsClosed;
    final l10n = aiuiL10n(context);
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('recording-sound-dialog'),
        title: Text(l10n.settingsSoundTitle),
        content: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: SingleChildScrollView(child: content),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('recording-sound-close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionClose),
          ),
        ],
      ),
    );
    onClosed?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final availableWidth = constraints.maxWidth.isFinite
            ? constraints.maxWidth
            : MediaQuery.sizeOf(context).width;
        final narrow = availableWidth < 480;
        final scheme = Theme.of(context).colorScheme;
        final color = _recording
            ? scheme.primary
            : _unavailable
            ? scheme.error
            : scheme.onSurfaceVariant;
        final label = _recording
            ? l10n.chatRecording
            : _starting
            ? l10n.chatStartingMicrophone
            : widget.state == LocalSoundState.permissionDenied
            ? l10n.settingsSoundPermissionDenied
            : widget.state == LocalSoundState.secureContextRequired
            ? l10n.settingsSoundSecureContext
            : _unavailable
            ? l10n.chatMicrophoneUnavailable
            : l10n.chatMicrophoneOff;
        final toggleLabel = _recording
            ? l10n.chatStopVoice
            : l10n.chatStartVoice;
        final heard = _heard;
        final actions = <Widget>[
          if (widget.soundSettings != null)
            IconButton(
              key: const Key('recording-sound-settings'),
              tooltip: l10n.settingsSoundSettings,
              visualDensity: VisualDensity.compact,
              iconSize: 20,
              constraints: const BoxConstraints(minWidth: 34, minHeight: 34),
              padding: EdgeInsets.zero,
              onPressed: () => unawaited(_openSoundSettings()),
              icon: Icon(
                Icons.settings,
                semanticLabel: l10n.settingsSoundSettings,
              ),
            ),
          if (_connection == QwenConnectionState.connected ||
              _connection == QwenConnectionState.connecting)
            IconButton(
              key: const Key('voice-hang-up'),
              tooltip: l10n.chatHangUp,
              visualDensity: VisualDensity.compact,
              iconSize: 28,
              constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
              padding: EdgeInsets.zero,
              onPressed: widget.sessionBusy ? null : widget.onHangUp,
              icon: Icon(
                Icons.call_end,
                semanticLabel: l10n.chatHangUp,
                color: scheme.error,
              ),
            )
          else
            IconButton(
              key: const Key('voice-reconnect'),
              tooltip: l10n.chatReconnect,
              visualDensity: VisualDensity.compact,
              iconSize: 28,
              constraints: const BoxConstraints(minWidth: 46, minHeight: 46),
              padding: EdgeInsets.zero,
              onPressed: widget.sessionBusy ? null : widget.onReconnect,
              icon: Icon(
                Icons.call,
                semanticLabel: l10n.chatReconnect,
                color: tokens.palette.success,
              ),
            ),
          IconButton(
            key: const Key('chat-start-voice'),
            tooltip: toggleLabel,
            visualDensity: VisualDensity.compact,
            iconSize: 24,
            constraints: const BoxConstraints(minWidth: 38, minHeight: 38),
            padding: EdgeInsets.zero,
            onPressed: _starting ? null : widget.onToggle,
            icon: Icon(
              _recording ? Icons.mic : Icons.mic_off,
              semanticLabel: toggleLabel,
              color: _recording ? scheme.primary : null,
            ),
          ),
        ];
        return DecoratedBox(
          key: const Key('recording-panel'),
          decoration: BoxDecoration(color: tokens.palette.surface),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacing.small,
              vertical: tokens.spacing.extraSmall,
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                Row(
                  children: <Widget>[
                    Icon(Icons.fiber_manual_record, size: 12, color: color),
                    SizedBox(width: tokens.spacing.extraSmall),
                    Expanded(
                      child: Tooltip(
                        message: label,
                        child: Text(
                          label,
                          key: const Key('recording-state-label'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelMedium
                              ?.copyWith(color: color),
                        ),
                      ),
                    ),
                    SizedBox(width: tokens.spacing.extraSmall),
                    if (widget.sessionDuration != null &&
                        _connection == QwenConnectionState.connected)
                      ValueListenableBuilder<Duration>(
                        valueListenable: widget.sessionDuration!,
                        builder: (context, duration, _) => Padding(
                          padding: EdgeInsetsDirectional.only(
                            end: tokens.spacing.extraSmall,
                          ),
                          child: Text(
                            formatSessionDuration(duration),
                            key: const Key('recording-session-duration'),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ),
                    Flexible(
                      child: QwenConnectionBadge(
                        state: _connection,
                        compact: availableWidth < 300,
                      ),
                    ),
                  ],
                ),
                SizedBox(height: tokens.spacing.extraSmall),
                Expanded(
                  child: Align(
                    alignment: Alignment.center,
                    child: LiveAudioIndicators(
                      frames: widget.pcmStream,
                      recording: _recording,
                      color: color,
                      vertical: narrow,
                      height: narrow ? 30 : 34,
                    ),
                  ),
                ),
                SizedBox(height: tokens.spacing.extraSmall),
                Row(
                  children: <Widget>[
                    if (heard != null)
                      Expanded(
                        child: Row(
                          children: <Widget>[
                            Icon(
                              Icons.hearing,
                              size: 14,
                              color: scheme.onSurfaceVariant,
                            ),
                            SizedBox(width: tokens.spacing.extraSmall),
                            Expanded(
                              child: Text(
                                l10n.chatHeard(heard),
                                key: const Key('voice-heard'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: Theme.of(context).textTheme.labelSmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                            ),
                          ],
                        ),
                      )
                    else
                      const Spacer(),
                    ...actions,
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}
