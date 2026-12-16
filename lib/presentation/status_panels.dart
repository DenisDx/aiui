/// Stage-1 status panels: token usage and aiui.services (spec_panel_view.md §5).
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/account_session.dart';
import '../auth/auth_client.dart' show AuthErrorKind;
import '../nodes/node_qwen_live_sound_llm.dart';
import '../server/server_models.dart';
import '../server/server_stats_controller.dart';
import 'account/account_messages.dart';
import 'connection_badge.dart';
import 'l10n/l10n.dart';
import 'panel_usage.dart';
import 'theme/aiui_tokens.dart';

export '../server/server_models.dart'
    show ServerAccountSnapshot, ServerLedgerSummary;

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

/// Connection state to aiui.services plus server-owned balance/spending data.
///
/// Account data comes from [stats] (a [ServerStatsController] built from the
/// resolved server origin and API token). Without a controller or credentials
/// the panel renders an explicit placeholder; a failed request renders the
/// typed failure category, never a fabricated balance. [account] remains as a
/// prepared-state seam for embedding and tests.
///
/// When an origin exists but no token does, [accountSession] drives the
/// placeholder: an unconfigured key offers [onGenerateKey], an unregistered key
/// offers [onRegister], a pending registration explains the confirmation, and a
/// failed/suspended/deleted account shows the mapped failure.
class ServerPanel extends StatefulWidget {
  /// Creates the panel.
  const ServerPanel({
    super.key,
    this.connectionState = QwenConnectionState.disconnected,
    this.connectionChanges = const Stream<QwenConnectionState>.empty(),
    this.showConnection = true,
    this.account,
    this.stats,
    this.accountSession,
    this.onGenerateKey,
    this.onRegister,
    this.onOpenServerSettings,
  });

  /// Whether the Qwen connection badge is shown.
  ///
  /// The non-voice workspace has no model connection, so it registers the
  /// server panel without the badge; the voice page keeps it.
  final bool showConnection;

  /// Current model/session connection state.
  final QwenConnectionState connectionState;

  /// Connection transitions.
  final Stream<QwenConnectionState> connectionChanges;

  /// Prepared account data, or `null` while no client is configured.
  final ServerAccountSnapshot? account;

  /// Live account loader; when present it wins over [account].
  final ServerStatsController? stats;

  /// Account session that selects the no-token prompt.
  final AccountSession? accountSession;

  /// Opens the new-user flow that generates and shows a recovery key.
  final VoidCallback? onGenerateKey;

  /// Opens the e-mail registration dialog for the configured key.
  final VoidCallback? onRegister;

  /// Opens Settings in the advanced mode with the Server settings section;
  /// `null` hides the "Open server settings" action.
  final VoidCallback? onOpenServerSettings;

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
    final stats = widget.stats;
    if (stats == null) {
      return _content(context, account: widget.account);
    }
    return ListenableBuilder(
      listenable: stats,
      builder: (context, _) =>
          _content(context, account: stats.snapshot, stats: stats),
    );
  }

  Widget _content(
    BuildContext context, {
    required ServerAccountSnapshot? account,
    ServerStatsController? stats,
  }) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final status = stats == null
        ? null
        : _statusBlock(context, l10n, tokens, stats);
    return Padding(
      padding: EdgeInsets.all(tokens.spacing.small),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          if (widget.showConnection) ...<Widget>[
            QwenConnectionBadge(state: _connection),
            SizedBox(height: tokens.spacing.extraSmall),
          ],
          if (status != null)
            ...status
          else if (account == null) ...<Widget>[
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
          ] else
            ..._accountBlock(context, l10n, tokens, account, stats),
        ],
      ),
    );
  }

  /// Explicit non-account state: missing credentials, loading or a failure.
  List<Widget>? _statusBlock(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens,
    ServerStatsController stats,
  ) {
    if (stats.error case final error?) {
      final title = switch (error.kind) {
        AiuiServerErrorKind.unauthorized => l10n.serverErrorUnauthorized,
        AiuiServerErrorKind.network => l10n.serverErrorNetwork,
        AiuiServerErrorKind.server => l10n.serverErrorServer,
        AiuiServerErrorKind.protocol => l10n.serverErrorProtocol,
      };
      // One scrollable block: the panel can be shorter than the title, the
      // detail and the two actions together (for example a standard panel on a
      // small viewport), and a fixed Column would overflow instead.
      return <Widget>[
        Expanded(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  title,
                  key: const Key('server-error'),
                  style: Theme.of(context).textTheme.titleSmall,
                ),
                if (error.kind == AiuiServerErrorKind.network &&
                    stats.origin != null)
                  Text(
                    '${l10n.serverSettingsAddress}: ${stats.origin}',
                    key: const Key('server-error-address'),
                    style: Theme.of(context).textTheme.labelSmall
                        ?.copyWith(color: tokens.palette.onSurfaceVariant),
                  ),
                SizedBox(height: tokens.spacing.extraSmall),
                Text(
                  l10n.serverErrorDetail(error.code, error.message),
                  key: const Key('server-error-detail'),
                  style: Theme.of(context).textTheme.labelSmall
                      ?.copyWith(color: tokens.palette.onSurfaceVariant),
                ),
                SizedBox(height: tokens.spacing.extraSmall),
                Wrap(
                  spacing: tokens.spacing.small,
                  runSpacing: tokens.spacing.extraSmall,
                  children: <Widget>[
                    TextButton(
                      key: const Key('server-error-retry'),
                      onPressed: () => unawaited(stats.refresh()),
                      child: Text(l10n.accountRetry),
                    ),
                    if (widget.onOpenServerSettings case final open?)
                      TextButton(
                        key: const Key('server-error-open-settings'),
                        onPressed: open,
                        child: Text(l10n.serverOpenSettings),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ];
    }
    if (!stats.configured) {
      if (!stats.hasOrigin) {
        return _messageBlock(
          context,
          l10n,
          tokens,
          title: l10n.serverNotConfigured,
          hint: l10n.serverNotConfiguredHint,
          titleKey: const Key('server-not-configured'),
          hintKey: const Key('server-not-configured-hint'),
        );
      }
      final accountState = _accountStateBlock(context, l10n, tokens);
      if (accountState != null) return accountState;
      return _messageBlock(
        context,
        l10n,
        tokens,
        title: l10n.serverNoApiKey,
        hint: l10n.serverNoApiKeyHint,
        titleKey: const Key('server-no-key'),
        hintKey: const Key('server-no-key-hint'),
      );
    }
    if (stats.snapshot == null && stats.loading) {
      return _messageBlock(
        context,
        l10n,
        tokens,
        title: l10n.serverLoading,
        hint: l10n.serverBalanceHint,
        titleKey: const Key('server-loading'),
        hintKey: const Key('server-loading-hint'),
      );
    }
    return null;
  }

  List<Widget> _messageBlock(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens, {
    required String title,
    required String hint,
    required Key titleKey,
    required Key hintKey,
    Widget? action,
  }) {
    return <Widget>[
      Text(title, key: titleKey, style: Theme.of(context).textTheme.titleSmall),
      SizedBox(height: tokens.spacing.extraSmall),
      Expanded(
        child: Text(
          hint,
          key: hintKey,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: tokens.palette.onSurfaceVariant),
        ),
      ),
      if (action != null) ...<Widget>[
        SizedBox(height: tokens.spacing.extraSmall),
        Align(alignment: AlignmentDirectional.centerStart, child: action),
      ],
    ];
  }

  /// No-token branch driven by the account state.
  ///
  /// Returns `null` when there is no session, or it is already active (a token
  /// should exist then), so the caller keeps the credential placeholder.
  List<Widget>? _accountStateBlock(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens,
  ) {
    final session = widget.accountSession;
    if (session == null) return null;
    switch (session.state) {
      case AccountState.unconfigured:
        return _promptBlock(
          context,
          tokens,
          message: l10n.accountNoKeyPanel,
          messageKey: const Key('server-no-key'),
          actionLabel: l10n.accountCreateKeyNow,
          actionKey: const Key('server-create-key'),
          onPressed: widget.onGenerateKey,
        );
      case AccountState.unregistered:
        return _promptBlock(
          context,
          tokens,
          message: l10n.serverRegisterPrompt,
          messageKey: const Key('server-register-prompt'),
          actionLabel: l10n.serverRegisterAction,
          actionKey: const Key('server-register'),
          onPressed: widget.onRegister,
        );
      case AccountState.pending:
        return _messageBlock(
          context,
          l10n,
          tokens,
          title: accountStateLabel(l10n, session.state),
          hint: l10n.accountAuthConfirmRegistration,
          titleKey: const Key('server-pending'),
          hintKey: const Key('server-pending-hint'),
          action: TextButton(
            key: const Key('server-pending-confirm'),
            onPressed: () => unawaited(session.refresh()),
            child: Text(l10n.accountConfirmedRegistration),
          ),
        );
      case AccountState.error:
      case AccountState.suspended:
      case AccountState.deleted:
        final failure = session.lastError;
        final canOpenSettings =
            widget.onOpenServerSettings != null &&
            (failure?.kind == AuthErrorKind.network ||
                failure?.kind == AuthErrorKind.protocol);
        return _messageBlock(
          context,
          l10n,
          tokens,
          title: accountStateLabel(l10n, session.state),
          hint: failure == null
              ? l10n.serverAccountError
              : accountFailureMessage(
                  l10n,
                  failure,
                  session.client.origin.toString(),
                ),
          titleKey: const Key('server-account-error'),
          hintKey: const Key('server-account-error-detail'),
          action: canOpenSettings
              ? TextButton(
                  key: const Key('server-account-open-settings'),
                  onPressed: widget.onOpenServerSettings,
                  child: Text(l10n.serverOpenSettings),
                )
              : null,
        );
      case AccountState.active:
        return null;
    }
  }

  /// Message with a single action button, used by the no-key/registration
  /// prompts.
  List<Widget> _promptBlock(
    BuildContext context,
    AiuiTokens tokens, {
    required String message,
    required Key messageKey,
    required String actionLabel,
    required Key actionKey,
    required VoidCallback? onPressed,
  }) {
    return <Widget>[
      Expanded(
        child: Text(
          message,
          key: messageKey,
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
      SizedBox(height: tokens.spacing.extraSmall),
      SizedBox(
        width: double.infinity,
        child: FilledButton(
          key: actionKey,
          onPressed: onPressed,
          child: Text(actionLabel),
        ),
      ),
    ];
  }

  List<Widget> _accountBlock(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens,
    ServerAccountSnapshot account,
    ServerStatsController? stats,
  ) {
    final balanceText =
        account.balanceText ??
        (account.balance == null
            ? null
            : _money(context, account.balance!, account.currency));
    final identity = _identity(l10n, account);
    final details = <Widget>[
      if (account.spend case final spend?)
        Text(
          l10n.serverSpend(_money(context, spend, account.currency)),
          key: const Key('server-spend'),
          style: Theme.of(context).textTheme.labelSmall,
        ),
      if (account.ledger?.recentSpendMicro case final micro?)
        Text(
          l10n.serverRecentSpend(formatMicroPoints(micro)),
          key: const Key('server-recent-spend'),
          style: Theme.of(context).textTheme.labelSmall,
        ),
      if (account.ledger case final ledger?) ...<Widget>[
        Text(
          l10n.serverLedgerSummary('${ledger.entryCount}'),
          key: const Key('server-ledger'),
          style: Theme.of(context).textTheme.labelSmall,
        ),
        if (ledger.latestKind case final kind?)
          Text(
            l10n.serverLedgerLatest(
              kind,
              formatMicroPoints(ledger.latestAmountMicro ?? '0'),
            ),
            key: const Key('server-ledger-latest'),
            style: Theme.of(context).textTheme.labelSmall,
          ),
      ],
      if (stats?.ledgerError != null)
        Text(
          l10n.serverLedgerUnavailable,
          key: const Key('server-ledger-error'),
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: tokens.palette.onSurfaceVariant),
        ),
    ];
    return <Widget>[
      if (identity != null)
        Text(
          identity,
          key: const Key('server-identity'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: tokens.palette.onSurfaceVariant),
        ),
      if (account.accountStatus case final status?)
        Text(
          l10n.serverAccountStatus(status),
          key: const Key('server-status'),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.labelSmall
              ?.copyWith(color: tokens.palette.onSurfaceVariant),
        ),
      Row(
        children: <Widget>[
          Expanded(
            child: Text(
              balanceText == null
                  ? l10n.serverBalanceUnavailable
                  : l10n.serverBalance(balanceText),
              key: const Key('server-balance'),
              style: Theme.of(context).textTheme.titleSmall,
            ),
          ),
          if (stats != null)
            IconButton(
              key: const Key('server-refresh'),
              tooltip: l10n.serverRefresh,
              visualDensity: VisualDensity.compact,
              iconSize: 18,
              padding: EdgeInsets.all(tokens.spacing.none),
              constraints: BoxConstraints.tightFor(
                width: tokens.spacing.extraLarge,
                height: tokens.spacing.extraLarge,
              ),
              onPressed: () => unawaited(stats.refresh()),
              icon: const Icon(Icons.refresh),
            ),
        ],
      ),
      Expanded(
        child: details.isEmpty
            ? const SizedBox.shrink()
            : SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: details,
                ),
              ),
      ),
    ];
  }

  static String? _identity(
    AppLocalizations l10n,
    ServerAccountSnapshot account,
  ) {
    final name = account.serverName;
    if (name == null || name.isEmpty) return null;
    final version = account.serverVersion;
    return version == null || version.isEmpty
        ? l10n.serverIdentity(name)
        : l10n.serverIdentityVersion(name, version);
  }

  static String _money(BuildContext context, num value, String? currency) {
    final number = formatNumber(context, value);
    return currency == null || currency.isEmpty ? number : '$number $currency';
  }
}
