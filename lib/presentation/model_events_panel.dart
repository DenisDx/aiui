/// The model-event debug panel (SPEC §16.4, `diagnostics.model_events_log`).
///
/// Shows the live inbound model events and the accumulated model usage. The
/// widget only consumes the adapter's summarized event stream and never affects
/// the wire protocol; audio bodies stay elided. It is the content of the `debug`
/// large panel, whose host owns the height and visibility.
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Clipboard, ClipboardData;

import '../nodes/qwen/qwen_adapter.dart';
import '../nodes/node_qwen_live_sound_llm.dart';
import 'l10n/l10n.dart';
import 'theme/aiui_tokens.dart';

/// Live model-event log with filter, formatting toggles and usage readout.
class ModelEventsPanel extends StatefulWidget {
  /// Creates the panel.
  ///
  /// [modelEvents] carries summarized inbound events; [usageChanges] publishes
  /// cumulative session usage. [initialUsage] seeds the readout before the first
  /// stream event.
  const ModelEventsPanel({
    super.key,
    this.modelEvents = const Stream<QwenServerEvent>.empty(),
    this.usageChanges = const Stream<QwenUsageTotals>.empty(),
    this.initialUsage = const QwenUsageTotals(<String, num>{}),
    this.maxEntries = 200,
  });

  /// Inbound model events, summarized by the adapter.
  final Stream<QwenServerEvent> modelEvents;

  /// Accumulated per-session model usage.
  final Stream<QwenUsageTotals> usageChanges;

  /// Usage shown before the first stream report.
  final QwenUsageTotals initialUsage;

  /// Maximum retained log entries.
  final int maxEntries;

  @override
  State<ModelEventsPanel> createState() => _ModelEventsPanelState();
}

class _ModelEventsPanelState extends State<ModelEventsPanel> {
  StreamSubscription<QwenServerEvent>? _eventSubscription;
  StreamSubscription<QwenUsageTotals>? _usageSubscription;
  final List<QwenServerEvent> _modelLog = <QwenServerEvent>[];
  final ScrollController _logScroll = ScrollController();
  final TextEditingController _filterController = TextEditingController();
  ModelEventFilter _filter = ModelEventFilter.empty;
  bool _wordWrap = true;
  bool _truncate = true;
  late QwenUsageTotals _usage = widget.initialUsage;

  @override
  void initState() {
    super.initState();
    _subscribeEvents();
    _subscribeUsage();
  }

  void _subscribeEvents() {
    _eventSubscription = widget.modelEvents.listen((event) {
      if (!mounted) return;
      setState(() {
        _modelLog.add(event);
        while (_modelLog.length > widget.maxEntries) {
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
  void didUpdateWidget(ModelEventsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.modelEvents, widget.modelEvents)) {
      unawaited(_eventSubscription?.cancel());
      _eventSubscription = null;
      _subscribeEvents();
    }
    if (!identical(oldWidget.usageChanges, widget.usageChanges)) {
      unawaited(_usageSubscription?.cancel());
      _usageSubscription = null;
      _subscribeUsage();
    }
  }

  @override
  void dispose() {
    unawaited(_eventSubscription?.cancel());
    unawaited(_usageSubscription?.cancel());
    _logScroll.dispose();
    _filterController.dispose();
    super.dispose();
  }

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

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    // The buffered log is filtered in build, so editing the filter re-evaluates
    // it live without touching the stream or the buffer.
    final visibleLog = _filter.isEmpty
        ? _modelLog
        : _modelLog
              .where((event) => _filter.matches(_formatEvent(event)))
              .toList(growable: false);
    return Padding(
      padding: EdgeInsets.symmetric(
        horizontal: tokens.spacing.small,
        vertical: tokens.spacing.extraSmall,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Row(
            children: <Widget>[
              if (_usage.values.isNotEmpty) ...<Widget>[
                Flexible(
                  child: Tooltip(
                    message: l10n.voiceModelUsageTooltip,
                    child: Row(
                      key: const Key('voice-usage'),
                      mainAxisSize: MainAxisSize.min,
                      children: <Widget>[
                        Icon(
                          Icons.query_stats,
                          size: 14,
                          color: scheme.onSurfaceVariant,
                        ),
                        SizedBox(width: tokens.spacing.extraSmall),
                        Flexible(
                          child: Text(
                            l10n.voiceModelUsage(_usageText(_usage)),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.labelSmall
                                ?.copyWith(color: scheme.onSurfaceVariant),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
              ] else
                const Spacer(),
              IconButton(
                key: const Key('model-event-copy-all'),
                tooltip: l10n.voiceModelEventsCopyAll,
                visualDensity: VisualDensity.compact,
                iconSize: 18,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                onPressed: _modelLog.isEmpty ? null : _copyLog,
                icon: const Icon(Icons.copy_all),
              ),
            ],
          ),
          SizedBox(height: tokens.spacing.extraSmall),
          TextField(
            key: const Key('model-event-filter'),
            controller: _filterController,
            onChanged: _onFilterChanged,
            textInputAction: TextInputAction.search,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(fontFamily: 'monospace'),
            decoration: InputDecoration(
              isDense: true,
              hintText: l10n.voiceModelEventsFilterHint,
              prefixIcon: const Icon(Icons.filter_alt_outlined, size: 16),
              prefixIconConstraints: const BoxConstraints(
                minWidth: 28,
                minHeight: 28,
              ),
              suffixIcon: Row(
                mainAxisSize: MainAxisSize.min,
                children: <Widget>[
                  Tooltip(
                    message: l10n.voiceModelEventsWordWrapTooltip,
                    child: IconButton(
                      key: const Key('model-event-word-wrap'),
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      padding: EdgeInsets.zero,
                      isSelected: _wordWrap,
                      onPressed: () => setState(() => _wordWrap = !_wordWrap),
                      icon: const Icon(Icons.wrap_text),
                    ),
                  ),
                  Tooltip(
                    message: l10n.voiceModelEventsTruncateTooltip,
                    child: IconButton(
                      key: const Key('model-event-truncate'),
                      visualDensity: VisualDensity.compact,
                      iconSize: 18,
                      constraints: const BoxConstraints(
                        minWidth: 28,
                        minHeight: 28,
                      ),
                      padding: EdgeInsets.zero,
                      isSelected: _truncate,
                      onPressed: () => setState(() => _truncate = !_truncate),
                      icon: const Icon(Icons.short_text),
                    ),
                  ),
                ],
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
          SizedBox(height: tokens.spacing.extraSmall),
          Expanded(
            child: SizedBox(
              key: const Key('model-event-log-viewport'),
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
          ),
        ],
      ),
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
  int get hashCode =>
      Object.hash(Object.hashAll(includes), Object.hashAll(excludes));

  static bool _sameTokens(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var index = 0; index < a.length; index++) {
      if (a[index] != b[index]) return false;
    }
    return true;
  }
}
