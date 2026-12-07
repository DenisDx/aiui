/// Stage-1 status panels: token usage and aiui.services (spec_panel_view.md §4).
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../nodes/qwenaudio_node.dart';
import 'connection_badge.dart';
import 'l10n/l10n.dart';
import 'panel_usage.dart';
import 'theme/aiui_tokens.dart';

/// Token usage of the current turn or of the whole session.
class TokenUsagePanel extends StatelessWidget {
  /// Creates the panel.
  ///
  /// [turn] selects the current-turn values; otherwise the cumulative session
  /// totals are shown.
  const TokenUsagePanel({
    super.key,
    required this.controller,
    this.turn = false,
  });

  /// Usage accounting shared by both token panels.
  final PanelUsageController controller;

  /// Whether to show the current turn instead of the session total.
  final bool turn;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final values = turn ? controller.turnValues : controller.total.values;
        final headline = _count(values, 'total_tokens');
        final rows = <(String, num)>[
          if (values['input_tokens'] case final value? when value != 0)
            (l10n.tokensInputCount(formatNumber(context, value)), value),
          if (values['output_tokens'] case final value? when value != 0)
            (l10n.tokensOutputCount(formatNumber(context, value)), value),
          if (_textTokens(values, 'input') case final value? when value != 0)
            (l10n.tokensInputTextCount(formatNumber(context, value)), value),
          if (_textTokens(values, 'output') case final value? when value != 0)
            (l10n.tokensOutputTextCount(formatNumber(context, value)), value),
          if (_audioTokens(values, 'input') case final value? when value != 0)
            (l10n.tokensInputAudioCount(formatNumber(context, value)), value),
          if (_audioTokens(values, 'output') case final value? when value != 0)
            (l10n.tokensOutputAudioCount(formatNumber(context, value)), value),
        ];
        return Padding(
          padding: EdgeInsets.all(tokens.spacing.small),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(
                turn ? l10n.panelTurnTokens : l10n.panelTotalTokens,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: tokens.palette.onSurfaceVariant),
              ),
              SizedBox(height: tokens.spacing.extraSmall),
              if (headline == null && rows.isEmpty)
                Text(
                  l10n.tokensNoUsage,
                  key: Key(turn ? 'tokens-turn-empty' : 'tokens-total-empty'),
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: tokens.palette.onSurfaceVariant),
                )
              else ...<Widget>[
                Text(
                  formatNumber(context, headline ?? rows.first.$2),
                  key: Key(turn ? 'tokens-turn-total' : 'tokens-total-total'),
                  style: Theme.of(context).textTheme.headlineSmall,
                ),
                if (headline == null)
                  Text(
                    l10n.tokensTurnHint,
                    style: Theme.of(context).textTheme.labelSmall,
                  ),
                SizedBox(height: tokens.spacing.extraSmall),
                Expanded(
                  child: Wrap(
                    spacing: tokens.spacing.small,
                    runSpacing: 2,
                    children: <Widget>[
                      for (final row in rows)
                        Text(
                          row.$1,
                          style: Theme.of(context).textTheme.labelSmall
                              ?.copyWith(
                                color: tokens.palette.onSurfaceVariant,
                              ),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  static num? _count(Map<String, num> values, String key) => values[key];

  static num? _textTokens(Map<String, num> values, String direction) =>
      values['${direction}_text_tokens'];

  static num? _audioTokens(Map<String, num> values, String direction) =>
      values['${direction}_audio_tokens'];
}

/// aiui.services account data supplied by a server client, when one exists.
@immutable
final class ServerAccountSnapshot {
  /// Creates an account snapshot.
  const ServerAccountSnapshot({
    required this.balance,
    this.spend,
    this.currency,
  });

  /// Remaining balance as reported by the server.
  final num balance;

  /// Optional lifetime or period spending.
  final num? spend;

  /// Optional currency label.
  final String? currency;
}

/// Connection state to aiui.services plus server-owned balance/spending data.
///
/// Balance and ledger values are owned by the aiui.services server; this build
/// has no account client yet, so [account] stays `null` and the panel renders an
/// explicit placeholder. The seam is [account]: a future server client can pass
/// a [ServerAccountSnapshot] without changing the panel host or persistence.
class ServerPanel extends StatefulWidget {
  /// Creates the panel.
  const ServerPanel({
    super.key,
    this.connectionState = QwenConnectionState.disconnected,
    this.connectionChanges = const Stream<QwenConnectionState>.empty(),
    this.account,
  });

  /// Current model/session connection state.
  final QwenConnectionState connectionState;

  /// Connection transitions.
  final Stream<QwenConnectionState> connectionChanges;

  /// Server-owned account data, or `null` while no client is configured.
  final ServerAccountSnapshot? account;

  @override
  State<ServerPanel> createState() => _ServerPanelState();
}

class _ServerPanelState extends State<ServerPanel> {
  late QwenConnectionState _connection = widget.connectionState;
  StreamSubscription<QwenConnectionState>? _subscription;

  @override
  void initState() {
    super.initState();
    _subscribe();
  }

  void _subscribe() {
    _subscription = widget.connectionChanges.listen((next) {
      if (!mounted || next == _connection) return;
      setState(() => _connection = next);
    });
  }

  @override
  void didUpdateWidget(ServerPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.connectionChanges, widget.connectionChanges)) {
      unawaited(_subscription?.cancel());
      _subscription = null;
      _subscribe();
    }
    if (widget.connectionState != _connection) {
      _connection = widget.connectionState;
    }
  }

  @override
  void dispose() {
    unawaited(_subscription?.cancel());
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final account = widget.account;
    return Padding(
      padding: EdgeInsets.all(tokens.spacing.small),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          QwenConnectionBadge(state: _connection),
          SizedBox(height: tokens.spacing.extraSmall),
          if (account == null) ...<Widget>[
            Text(
              l10n.serverBalanceUnavailable,
              key: const Key('server-balance'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            SizedBox(height: tokens.spacing.extraSmall),
            Expanded(
              child: Text(
                l10n.serverBalanceHint,
                key: const Key('server-balance-hint'),
                style: Theme.of(context).textTheme.labelSmall
                    ?.copyWith(color: tokens.palette.onSurfaceVariant),
              ),
            ),
          ] else ...<Widget>[
            Text(
              l10n.serverBalance(
                _money(context, account.balance, account.currency),
              ),
              key: const Key('server-balance'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
            if (account.spend case final spend?)
              Text(
                l10n.serverSpend(_money(context, spend, account.currency)),
                key: const Key('server-spend'),
                style: Theme.of(context).textTheme.labelSmall,
              ),
            const Spacer(),
          ],
        ],
      ),
    );
  }

  static String _money(BuildContext context, num value, String? currency) {
    final number = formatNumber(context, value);
    return currency == null || currency.isEmpty ? number : '$number $currency';
  }
}
