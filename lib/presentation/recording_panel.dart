/// The voice-session control panel (SPEC §9.1, §9.3, §16.4).
///
/// It shows the microphone state and the model-connection state, a hang-up /
/// reconnect control for the provider session, the user's latest transcribed
/// utterance, and two compact live indicators driven by real captured PCM: a
/// small FFT spectrum and a scrolling amplitude waveform. The widget owns only
/// view state: capture is started and stopped by the page through the
/// `local_sound` node, and the model session through `qwenaudio`.
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../audio/live_audio_analysis.dart';
import '../nodes/local_sound_node.dart';
import '../nodes/qwen/qwen_adapter.dart';
import '../nodes/qwenaudio_node.dart';
import 'l10n/l10n.dart';
import 'live_audio_indicators.dart';
import 'theme/aiui_tokens.dart';

/// Voice-session control panel above the conversation.
class RecordingPanel extends StatefulWidget {
  /// Creates the panel.
  ///
  /// [state] is the node's capture state, [pcmStream] its live samples, and
  /// [onToggle] the microphone start/stop command. [connectionState] and
  /// [connectionChanges] describe the model session; [onHangUp] closes it and
  /// [onReconnect] opens a fresh one. [inputTranscripts] carries what the model
  /// heard from the user. [busy] disables the microphone toggle while a start
  /// or stop is in flight; [sessionBusy] does the same for hang-up/reconnect.
  const RecordingPanel({
    super.key,
    required this.state,
    required this.pcmStream,
    required this.onToggle,
    this.connectionState = QwenConnectionState.disconnected,
    this.connectionChanges = const Stream<QwenConnectionState>.empty(),
    this.inputTranscripts = const Stream<String>.empty(),
    this.onHangUp,
    this.onReconnect,
    this.busy = false,
    this.sessionBusy = false,
    this.debugModelEvents = false,
    this.modelEvents = const Stream<QwenServerEvent>.empty(),
    this.usageChanges = const Stream<QwenUsageTotals>.empty(),
  });

  /// Current `local_sound` state.
  final LocalSoundState state;

  /// Live normalized mono capture frames.
  final Stream<CaptureAudioFrame> pcmStream;

  /// Invoked by the microphone toggle; the page decides start or stop.
  final VoidCallback onToggle;

  /// Current model-connection state.
  final QwenConnectionState connectionState;

  /// Model-connection transitions.
  final Stream<QwenConnectionState> connectionChanges;

  /// User input transcripts (what the model heard), oldest to newest.
  final Stream<String> inputTranscripts;

  /// Closes the provider model session; `null` hides hang-up.
  final VoidCallback? onHangUp;

  /// Opens a fresh provider model session; `null` hides reconnect.
  final VoidCallback? onReconnect;

  /// Whether a microphone start/stop command is in flight.
  final bool busy;

  /// Whether a hang-up/reconnect command is in flight.
  final bool sessionBusy;

  /// Whether the model-event log is shown (`diagnostics.model_events_log`).
  final bool debugModelEvents;

  /// Inbound model events, summarized by the adapter.
  final Stream<QwenServerEvent> modelEvents;

  /// Accumulated per-session model usage.
  final Stream<QwenUsageTotals> usageChanges;

  @override
  State<RecordingPanel> createState() => _RecordingPanelState();
}

class _RecordingPanelState extends State<RecordingPanel> {
  static const int _maxLogEntries = 200;
  static const double _minLogHeight = 60;
  static const double _defaultLogHeight = 120;

  late QwenConnectionState _connection = widget.connectionState;
  StreamSubscription<QwenConnectionState>? _connectionSubscription;
  StreamSubscription<String>? _transcriptSubscription;
  StreamSubscription<QwenServerEvent>? _eventSubscription;
  StreamSubscription<QwenUsageTotals>? _usageSubscription;
  final List<QwenServerEvent> _modelLog = <QwenServerEvent>[];
  final ScrollController _logScroll = ScrollController();
  final TextEditingController _filterController = TextEditingController();
  ModelEventFilter _filter = ModelEventFilter.empty;
  bool _wordWrap = true;
  bool _truncate = true;
  QwenUsageTotals _usage = const QwenUsageTotals(<String, num>{});
  String? _heard;
  double _logHeight = _defaultLogHeight;

  bool get _recording => _recordingState(widget.state);

  bool get _starting => widget.busy || widget.state == LocalSoundState.starting;

  bool get _unavailable =>
      widget.state == LocalSoundState.suspended ||
      widget.state == LocalSoundState.deviceUnavailable ||
      widget.state == LocalSoundState.stopped;

  @override
  void initState() {
    super.initState();
    _subscribeConnection();
    _subscribeTranscripts();
    _subscribeEvents();
    _subscribeUsage();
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

  void _subscribeEvents() {
    // Only the visible log listens: with the setting off the stream is not
    // consumed at all, so no UI work is scheduled for inbound events.
    if (!widget.debugModelEvents) return;
    _eventSubscription = widget.modelEvents.listen((event) {
      if (!mounted || !widget.debugModelEvents) return;
      setState(() {
        _modelLog.add(event);
        while (_modelLog.length > _maxLogEntries) {
          _modelLog.removeAt(0);
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted || !_logScroll.hasClients) return;
        _logScroll.jumpTo(_logScroll.position.maxScrollExtent);
      });
    });
  }

  void _subscribeUsage() {
    _usageSubscription = widget.usageChanges.listen((usage) {
      if (!mounted) return;
      setState(() => _usage = usage);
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
    if (!identical(oldWidget.modelEvents, widget.modelEvents) ||
        oldWidget.debugModelEvents != widget.debugModelEvents) {
      unawaited(_eventSubscription?.cancel());
      _eventSubscription = null;
      _subscribeEvents();
    }
    if (!identical(oldWidget.usageChanges, widget.usageChanges)) {
      unawaited(_usageSubscription?.cancel());
      _usageSubscription = null;
      _subscribeUsage();
    }
    if (widget.connectionState != _connection) {
      _connection = widget.connectionState;
    }
  }

  @override
  void dispose() {
    unawaited(_connectionSubscription?.cancel());
    unawaited(_transcriptSubscription?.cancel());
    unawaited(_eventSubscription?.cancel());
    unawaited(_usageSubscription?.cancel());
    _logScroll.dispose();
    _filterController.dispose();
    super.dispose();
  }

  static bool _recordingState(LocalSoundState state) =>
      state == LocalSoundState.listening || state == LocalSoundState.active;

  /// One log line: type, coalescing count, event id and payload summary.
  ///
  /// With truncation off the adapter's untruncated summary is used; audio
  /// bodies stay elided in both variants.
  String _formatEvent(QwenServerEvent event) {
    final parts = <String>[event.type];
    if (event.repeatCount > 1) {
      parts.add('×${event.repeatCount}');
      final bytes = event.payloadBytes;
      if (bytes != null && bytes > 0) parts.add('(~$bytes bytes)');
    }
    if (event.eventId != null) parts.add(event.eventId!);
    final summary = !_truncate && event.fullSummary.isNotEmpty
        ? event.fullSummary
        : event.summary;
    if (summary.isNotEmpty) parts.add(summary);
    return parts.join(' ');
  }

  /// The complete log, oldest to newest, one entry per line.
  String get _logText => _modelLog.map(_formatEvent).join('\n');

  /// Puts the complete log on the clipboard.
  Future<void> _copyLog() => Clipboard.setData(ClipboardData(text: _logText));

  /// Re-parses the filter and re-evaluates the already-buffered log live.
  void _onFilterChanged(String value) {
    final next = ModelEventFilter.parse(value);
    if (next == _filter) return;
    setState(() => _filter = next);
  }



  /// Grows the log for a negative [delta] and shrinks it for a positive one.
  void _resizeLog(double delta, double maxHeight) {
    final upper = maxHeight < _minLogHeight ? _minLogHeight : maxHeight;
    final next = (_logHeight - delta).clamp(_minLogHeight, upper);
    if (next == _logHeight) return;
    setState(() => _logHeight = next);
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
        final compact =
            tokens.layout.breakpointFor(availableWidth) ==
            AiuiBreakpoint.compact;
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
            : _unavailable
            ? l10n.chatMicrophoneUnavailable
            : l10n.chatMicrophoneOff;
        final toggleLabel = _recording
            ? l10n.chatStopVoice
            : l10n.chatStartVoice;
        final heard = _heard;
        final stateLabel = Text(
          label,
          key: const Key('recording-state-label'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelMedium
              ?.copyWith(color: color),
        );
        final connection = _ConnectionBadge(state: _connection);
        final actions = <Widget>[
          if (_connection == QwenConnectionState.connected ||
              _connection == QwenConnectionState.connecting)
            IconButton(
              key: const Key('voice-hang-up'),
              tooltip: l10n.chatHangUp,
              visualDensity: VisualDensity.compact,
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
              onPressed: widget.sessionBusy ? null : widget.onReconnect,
              icon: Icon(Icons.refresh, semanticLabel: l10n.chatReconnect),
            ),
          IconButton(
            key: const Key('chat-start-voice'),
            tooltip: toggleLabel,
            visualDensity: VisualDensity.compact,
            onPressed: _starting ? null : widget.onToggle,
            icon: Icon(
              _recording ? Icons.mic : Icons.mic_off,
              semanticLabel: toggleLabel,
              color: _recording ? scheme.primary : null,
            ),
          ),
        ];
        final logMaxHeight = MediaQuery.sizeOf(context).height * 0.5;
        final logHeight = _logHeight
            .clamp(
              _minLogHeight,
              logMaxHeight < _minLogHeight ? _minLogHeight : logMaxHeight,
            )
            .toDouble();
        // The buffered log is filtered in build, so editing the filter
        // re-evaluates it live without touching the stream or the buffer.
        final visibleLog = !widget.debugModelEvents || _filter.isEmpty
            ? _modelLog
            : _modelLog
                  .where((event) => _filter.matches(_formatEvent(event)))
                  .toList(growable: false);
        return DecoratedBox(
          key: const Key('recording-panel'),
          decoration: BoxDecoration(
            color: tokens.palette.surface,
            border: BorderDirectional(
              bottom: BorderSide(
                color: tokens.palette.outline.withValues(alpha: 0.4),
                width: tokens.geometry.borderWidth,
              ),
            ),
          ),
          child: Padding(
            padding: EdgeInsets.symmetric(
              horizontal: tokens.spacing.small,
              vertical: tokens.spacing.extraSmall,
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: <Widget>[
                // Compact screens stack the state badge, the connection badge
                // and the controls by height instead of one wide row.
                if (compact) ...<Widget>[
                  Row(
                    children: <Widget>[
                      Icon(Icons.fiber_manual_record, size: 12, color: color),
                      SizedBox(width: tokens.spacing.extraSmall),
                      Expanded(child: stateLabel),
                    ],
                  ),
                  SizedBox(height: tokens.spacing.extraSmall),
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: connection,
                  ),
                  SizedBox(height: tokens.spacing.extraSmall),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: actions,
                  ),
                ] else
                  Row(
                    children: <Widget>[
                      Icon(Icons.fiber_manual_record, size: 12, color: color),
                      SizedBox(width: tokens.spacing.extraSmall),
                      Flexible(child: stateLabel),
                      const Spacer(),
                      Flexible(child: connection),
                      SizedBox(width: tokens.spacing.extraSmall),
                      ...actions,
                    ],
                  ),
                SizedBox(height: tokens.spacing.extraSmall),
                LiveAudioIndicators(
                  frames: widget.pcmStream,
                  recording: _recording,
                  color: color,
                  vertical: compact,
                ),
                if (heard != null) ...<Widget>[
                  SizedBox(height: tokens.spacing.extraSmall),
                  Row(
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
                ],
                if (_usage.values.isNotEmpty) ...<Widget>[
                  SizedBox(height: tokens.spacing.extraSmall),
                  Tooltip(
                    message: l10n.voiceModelUsageTooltip,
                    child: Row(
                      children: <Widget>[
                        Icon(
                          Icons.query_stats,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                        SizedBox(width: tokens.spacing.extraSmall),
                        Expanded(
                          child: Text(
                            l10n.voiceModelUsage(_usageText(_usage)),
                            key: const Key('voice-usage'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
                if (widget.debugModelEvents) ...<Widget>[
                  SizedBox(height: tokens.spacing.extraSmall),
                  Row(
                    children: <Widget>[
                      Icon(
                        Icons.bug_report_outlined,
                        size: 14,
                        color: scheme.onSurfaceVariant,
                      ),
                      SizedBox(width: tokens.spacing.extraSmall),
                      Expanded(
                        child: Text(
                          l10n.voiceModelEvents,
                          key: const Key('model-event-log-title'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                        ),
                      ),
                      IconButton(
                        key: const Key('model-event-copy-all'),
                        tooltip: l10n.voiceModelEventsCopyAll,
                        visualDensity: VisualDensity.compact,
                        onPressed: _modelLog.isEmpty ? null : _copyLog,
                        icon: const Icon(Icons.copy_all, size: 18),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spacing.extraSmall),
                  Tooltip(
                    message: l10n.voiceModelEventsFilterTooltip,
                    child: TextField(
                      key: const Key('model-event-filter'),
                      controller: _filterController,
                      onChanged: _onFilterChanged,
                      textInputAction: TextInputAction.search,
                      style: Theme.of(context).textTheme.labelSmall?.copyWith(
                        fontFamily: 'monospace',
                      ),
                      decoration: InputDecoration(
                        isDense: true,
                        hintText: l10n.voiceModelEventsFilterHint,
                        prefixIcon: const Icon(
                          Icons.filter_alt_outlined,
                          size: 16,
                        ),
                        prefixIconConstraints: const BoxConstraints(
                          minWidth: 28,
                          minHeight: 28,
                        ),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(4),
                        ),
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 8,
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: tokens.spacing.extraSmall),
                  Wrap(
                    spacing: tokens.spacing.small,
                    runSpacing: tokens.spacing.extraSmall,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: <Widget>[
                      Tooltip(
                        message: l10n.voiceModelEventsWordWrapTooltip,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Checkbox(
                              key: const Key('model-event-word-wrap'),
                              value: _wordWrap,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onChanged: (value) =>
                                  setState(() => _wordWrap = value ?? false),
                            ),
                            Text(
                              l10n.voiceModelEventsWordWrap,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                      Tooltip(
                        message: l10n.voiceModelEventsTruncateTooltip,
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: <Widget>[
                            Checkbox(
                              key: const Key('model-event-truncate'),
                              value: _truncate,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize:
                                  MaterialTapTargetSize.shrinkWrap,
                              onChanged: (value) =>
                                  setState(() => _truncate = value ?? true),
                            ),
                            Text(
                              l10n.voiceModelEventsTruncate,
                              style: Theme.of(context).textTheme.labelSmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spacing.extraSmall),
                  SizedBox(
                    key: const Key('model-event-log-viewport'),
                    height: logHeight,
                    child: visibleLog.isEmpty
                        ? Text(
                            l10n.voiceModelEventsEmpty,
                            key: const Key('model-event-log-empty'),
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          )
                        : SelectionArea(
                            child: ListView.builder(
                              key: const Key('model-event-log'),
                              controller: _logScroll,
                              itemCount: visibleLog.length,
                              itemBuilder: (context, index) {
                                final event = visibleLog[index];
                                return Text(
                                  _formatEvent(event),
                                  key: Key('model-event-$index'),
                                  maxLines: _wordWrap ? null : 1,
                                  softWrap: _wordWrap,
                                  overflow: _wordWrap
                                      ? TextOverflow.clip
                                      : TextOverflow.ellipsis,
                                  style: Theme.of(context).textTheme.labelSmall
                                      ?.copyWith(
                                        color: scheme.onSurfaceVariant,
                                        fontFamily: 'monospace',
                                      ),
                                );
                              },
                            ),
                          ),
                  ),
                  // Sits on the log's bottom edge so it travels with the edge
                  // being resized; dragging it down grows the log.
                  Tooltip(
                    message: l10n.voiceModelEventsResizeTooltip,
                    child: GestureDetector(
                      key: const Key('model-event-log-resize'),
                      behavior: HitTestBehavior.opaque,
                      onVerticalDragUpdate: (details) =>
                          _resizeLog(-details.delta.dy, logMaxHeight),
                      child: MouseRegion(
                        cursor: SystemMouseCursors.resizeUpDown,
                        child: SizedBox(
                          height: 14,
                          child: Center(
                            child: Container(
                              width: 40,
                              height: 3,
                              decoration: BoxDecoration(
                                color: scheme.onSurfaceVariant.withValues(
                                  alpha: 0.4,
                                ),
                                borderRadius: BorderRadius.circular(2),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  static String _usageText(QwenUsageTotals usage) {
    final parts = <String>[
      if (usage.values['seconds'] != null) '${usage.values['seconds']} s',
      for (final entry in usage.values.entries)
        if (entry.key != 'seconds') '${entry.key}: ${entry.value}',
    ];
    return parts.join(' · ');
  }
}

/// A small icon + label badge for the model-connection state.
class _ConnectionBadge extends StatelessWidget {
  const _ConnectionBadge({required this.state});

  final QwenConnectionState state;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final scheme = Theme.of(context).colorScheme;
    final (label, icon, color) = switch (state) {
      QwenConnectionState.connecting => (
        l10n.voiceModelConnecting,
        Icons.cloud_sync_outlined,
        scheme.secondary,
      ),
      QwenConnectionState.connected => (
        l10n.voiceModelConnected,
        Icons.cloud_done_outlined,
        scheme.primary,
      ),
      QwenConnectionState.error => (
        l10n.voiceModelError,
        Icons.cloud_off,
        scheme.error,
      ),
      QwenConnectionState.disconnected => (
        l10n.voiceModelDisconnected,
        Icons.cloud_off_outlined,
        scheme.onSurfaceVariant,
      ),
    };
    return Tooltip(
      message: l10n.a11yVoiceConnection(label),
      child: Semantics(
        label: l10n.a11yVoiceConnection(label),
        excludeSemantics: true,
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Icon(icon, size: 14, color: color),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                key: const Key('voice-connection-status'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall?.copyWith(
                  color: color,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Include/exclude filter for the model-event log.
///
/// The raw filter string is split on whitespace. A token that starts with a
/// single or double quote keeps its inner spaces up to the closing quote.
/// A leading `-` excludes, a leading `+` (or no prefix) includes. Matching is
/// a case-insensitive substring test against the entry's rendered text.
final class ModelEventFilter {
  /// Creates a filter from already-parsed token lists.
  const ModelEventFilter({
    this.includes = const <String>[],
    this.excludes = const <String>[],
  });

  /// A filter that shows every entry.
  static const ModelEventFilter empty = ModelEventFilter();

  /// Substrings that must match at least one; empty means "any entry".
  final List<String> includes;

  /// Substrings that hide a matching entry.
  final List<String> excludes;

  /// Whether the filter imposes no restriction.
  bool get isEmpty => includes.isEmpty && excludes.isEmpty;

  /// Parses [raw] into include and exclude tokens.
  static ModelEventFilter parse(String raw) {
    final includes = <String>[];
    final excludes = <String>[];
    var index = 0;
    while (index < raw.length) {
      while (index < raw.length && _isWhitespace(raw.codeUnitAt(index))) {
        index++;
      }
      if (index >= raw.length) break;
      var exclude = false;
      final first = raw[index];
      if (first == '-' || first == '+') {
        exclude = first == '-';
        index++;
        if (index >= raw.length) break;
      }
      final String token;
      final quote = raw[index];
      if (quote == '"' || quote == "'") {
        index++;
        final start = index;
        while (index < raw.length && raw[index] != quote) {
          index++;
        }
        token = raw.substring(start, index);
        if (index < raw.length) index++; // closing quote
      } else {
        final start = index;
        while (index < raw.length && !_isWhitespace(raw.codeUnitAt(index))) {
          index++;
        }
        token = raw.substring(start, index);
      }
      if (token.isEmpty) continue;
      if (exclude) {
        excludes.add(token);
      } else {
        includes.add(token);
      }
    }
    return ModelEventFilter(
      includes: List<String>.unmodifiable(includes),
      excludes: List<String>.unmodifiable(excludes),
    );
  }

  /// Whether [text] passes this filter.
  bool matches(String text) {
    final lower = text.toLowerCase();
    for (final token in excludes) {
      if (lower.contains(token.toLowerCase())) return false;
    }
    if (includes.isEmpty) return true;
    for (final token in includes) {
      if (lower.contains(token.toLowerCase())) return true;
    }
    return false;
  }

  static bool _isWhitespace(int code) =>
      code == 0x20 || (code >= 0x09 && code <= 0x0D);

  @override
  bool operator ==(Object other) =>
      other is ModelEventFilter &&
      _sameTokens(includes, other.includes) &&
      _sameTokens(excludes, other.excludes);

  @override
  int get hashCode => Object.hash(
    Object.hashAll(includes),
    Object.hashAll(excludes),
  );

  static bool _sameTokens(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
