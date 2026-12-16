/// Setup-completion and low-balance panels for the main workspace.
///
/// [FinishSetupPanel] is the single fallback panel shown while a call is
/// impossible (server or mixed mode without a configured server or API token).
/// Its action follows the account state. [BalancePanel] appears when the server
/// is configured, the mode uses the server and the known balance is below the
/// threshold.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/account_session.dart';
import '../server/server_models.dart';
import '../settings/app_config_runtime.dart';
import 'account/account_messages.dart';
import 'account/link_text.dart';
import 'l10n/l10n.dart';
import 'theme/aiui_tokens.dart';

/// Fallback threshold when neither the config nor the server publishes one.
const int defaultLowBalanceThresholdMicro = 500000;

/// Visible state of the balance panel.
enum BalancePanelState {
  /// No panel: not applicable, unknown balance or enough balance.
  hidden,

  /// Positive balance below the threshold.
  low,

  /// Zero or negative balance.
  empty,
}

/// Computes the balance panel state for the current snapshot and mode.
BalancePanelState balancePanelState({
  required ServerAccountSnapshot? snapshot,
  required int? configuredThresholdMicro,
  required bool serverConfigured,
  required AiuiWorkingMode workingMode,
}) {
  if (!serverConfigured || workingMode == AiuiWorkingMode.offline) {
    return BalancePanelState.hidden;
  }
  final raw = snapshot?.balanceMicro;
  if (raw == null) return BalancePanelState.hidden;
  final balance = BigInt.tryParse(raw.trim());
  if (balance == null) return BalancePanelState.hidden;
  final threshold =
      configuredThresholdMicro ??
      snapshot?.lowBalanceThresholdMicro ??
      defaultLowBalanceThresholdMicro;
  if (balance <= BigInt.zero) return BalancePanelState.empty;
  if (balance >= BigInt.from(threshold)) return BalancePanelState.hidden;
  return BalancePanelState.low;
}

/// Single panel shown while the required setup is incomplete.
class FinishSetupPanel extends StatelessWidget {
  /// Creates the panel.
  const FinishSetupPanel({
    super.key,
    required this.session,
    required this.serverConfigured,
    required this.registrationAttempted,
    required this.onCreateKey,
    required this.onRegister,
    required this.onOtherEmail,
    required this.onSetupServer,
  });

  /// Account session that selects the required action, or `null`.
  final AccountSession? session;

  /// Whether `server.endpoint` is configured.
  final bool serverConfigured;

  /// Whether a registration was attempted earlier in this session.
  final bool registrationAttempted;

  /// Generates and saves a fresh key, then shows the "key created" popup.
  final VoidCallback onCreateKey;

  /// Tries to obtain a token and opens registration when still unregistered.
  final VoidCallback onRegister;

  /// Reopens the e-mail registration dialog from the pending state.
  final VoidCallback onOtherEmail;

  /// Opens the server configuration.
  final VoidCallback onSetupServer;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final content = _stateContent(context, l10n, tokens);
    final busy = session?.busy ?? false;
    return Padding(
      padding: EdgeInsets.all(tokens.spacing.small),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Text(
            l10n.finishSetupMessage,
            key: const Key('finish-setup-message'),
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: tokens.palette.onSurfaceVariant,
            ),
          ),
          SizedBox(height: tokens.spacing.extraSmall),
          Expanded(
            child: SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  Text(
                    content.message,
                    key: const Key('finish-setup-status'),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (content.extra case final extra?) ...<Widget>[
                    SizedBox(height: tokens.spacing.extraSmall),
                    extra,
                  ],
                ],
              ),
            ),
          ),
          if (content.actionLabel != null) ...<Widget>[
            SizedBox(height: tokens.spacing.extraSmall),
            SizedBox(
              width: double.infinity,
              child: FilledButton(
                key: content.actionKey,
                onPressed: busy ? null : content.action,
                child: Text(content.actionLabel!),
              ),
            ),
          ],
        ],
      ),
    );
  }

  _FinishSetupContent _stateContent(
    BuildContext context,
    AppLocalizations l10n,
    AiuiTokens tokens,
  ) {
    if (!serverConfigured) {
      return _FinishSetupContent(
        message: l10n.serverSetupMessage,
        actionLabel: l10n.accountConfigureServerNow,
        actionKey: const Key('finish-setup-setup-server'),
        action: onSetupServer,
      );
    }
    final session = this.session;
    if (session == null) {
      return _FinishSetupContent(
        message: l10n.serverNoApiKeyHint,
        actionLabel: l10n.accountConfigureServerNow,
        actionKey: const Key('finish-setup-setup-server'),
        action: onSetupServer,
      );
    }
    switch (session.state) {
      case AccountState.unconfigured:
        return _FinishSetupContent(
          message: l10n.accountNoKeyPanel,
          actionLabel: l10n.accountCreateKeyNow,
          actionKey: const Key('finish-setup-create-key'),
          action: onCreateKey,
        );
      case AccountState.unregistered:
        return _FinishSetupContent(
          message: l10n.serverRegisterPrompt,
          actionLabel: registrationAttempted
              ? l10n.finishSetupCheckStatus
              : l10n.finishSetupRegister,
          actionKey: registrationAttempted
              ? const Key('finish-setup-check-status')
              : const Key('finish-setup-register'),
          action: onRegister,
        );
      case AccountState.pending:
        return _FinishSetupContent(
          message: l10n.finishSetupEmailSent,
          actionLabel: l10n.finishSetupCheckStatus,
          actionKey: const Key('finish-setup-check-status'),
          action: onRegister,
          extra: LinkText(
            key: const Key('finish-setup-other-email'),
            prefix: l10n.finishSetupOtherEmailPrefix,
            link: l10n.finishSetupOtherEmailLink,
            suffix: l10n.finishSetupOtherEmailSuffix,
            onTap: onOtherEmail,
            style: TextStyle(color: tokens.palette.onSurfaceVariant),
          ),
        );
      case AccountState.active:
        if (!session.hasRecoveryKey) {
          return _FinishSetupContent(
            message: l10n.accountNoKeyPanel,
            actionLabel: l10n.finishSetupRequestNewKey,
            actionKey: const Key('finish-setup-request-key'),
            action: onCreateKey,
          );
        }
        return _FinishSetupContent(message: l10n.finishSetupMessage);
      case AccountState.error:
      case AccountState.suspended:
      case AccountState.deleted:
        final failure = session.lastError;
        final message = failure == null
            ? accountStateLabel(l10n, session.state)
            : accountFailureMessage(
                l10n,
                failure,
                session.client.origin.toString(),
              );
        return _FinishSetupContent(
          message: message,
          actionLabel: l10n.finishSetupCheckStatus,
          actionKey: const Key('finish-setup-check-status'),
          action: onRegister,
        );
    }
  }
}

final class _FinishSetupContent {
  const _FinishSetupContent({
    required this.message,
    this.actionLabel,
    this.actionKey,
    this.action,
    this.extra,
  });

  final String message;
  final String? actionLabel;
  final Key? actionKey;
  final VoidCallback? action;
  final Widget? extra;
}

/// Low-balance / empty-balance panel with a top-up action.
class BalancePanel extends StatelessWidget {
  /// Creates the panel.
  const BalancePanel({super.key, required this.state, required this.onTopUp});

  /// Why the panel is shown; [BalancePanelState.hidden] is not allowed.
  final BalancePanelState state;

  /// Runs the top-up action.
  final VoidCallback onTopUp;

  @override
  Widget build(BuildContext context) {
    assert(state != BalancePanelState.hidden);
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final message = state == BalancePanelState.empty
        ? l10n.balancePanelEmpty
        : l10n.balancePanelLow;
    return Padding(
      padding: EdgeInsets.all(tokens.spacing.small),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: <Widget>[
          Expanded(
            child: SingleChildScrollView(
              child: Text(
                message,
                key: const Key('balance-panel-message'),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          ),
          SizedBox(height: tokens.spacing.extraSmall),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('balance-top-up'),
              onPressed: onTopUp,
              child: Text(l10n.balanceTopUpAction),
            ),
          ),
        ],
      ),
    );
  }
}
