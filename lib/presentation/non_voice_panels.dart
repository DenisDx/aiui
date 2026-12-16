/// The panels that are available without a voice model.
///
/// These panels are shared by the voice page and the no-voice workspace: the
/// server account panel plus the server setup prompt. The prompt panel
/// registers only while its condition holds, so callers must rebuild the
/// descriptor list when `server.endpoint` changes; the helper is therefore a
/// pure function of the current state.
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/account_session.dart';
import '../nodes/node_qwen_live_sound_llm.dart';
import '../server/server_stats_controller.dart';
import '../settings/app_config_runtime.dart';
import 'l10n/l10n.dart';
import 'panel_model.dart';
import 'setup_panels.dart';
import 'status_panels.dart';
import 'theme/aiui_tokens.dart';

/// Whether a call cannot work in the active mode.
///
/// `server` and mixed (`localModelServer`) modes need a configured server and
/// an API token; offline mode does not.
bool isCallImpossible({
  required AiuiWorkingMode workingMode,
  required bool serverConfigured,
  required bool hasToken,
}) =>
    workingMode != AiuiWorkingMode.offline &&
    (!serverConfigured || !hasToken);

/// Builds the non-voice panel descriptors for the current state.
///
/// [server] always registers and shows the server account data from
/// [serverStats] without the Qwen connection badge; its no-token placeholder
/// follows [accountSession] and runs [onGenerateKey] (new recovery key) or
/// [onRegister] (server registration). [AiuiPanelIds.serverConfig] registers
/// only while [serverConfigured] is `false`.
///
/// [connectionState] and [connectionChanges] are supplied by the voice page so
/// its `server` panel keeps the connection badge; the no-voice workspace omits
/// them and gets the account data alone.
///
/// When a call is impossible ([isCallImpossible]) only the setup-completion
/// panel registers, so every other panel and the conversation are suppressed.
/// With a completed setup, the low-balance panel registers while the known
/// balance is below the threshold in server or mixed mode.
List<AiuiPanelDescriptor> buildNonVoicePanels({
  required ServerStatsController? serverStats,
  required AccountSession? accountSession,
  required bool serverConfigured,
  required VoidCallback onSetupServer,
  required VoidCallback onGenerateKey,
  required VoidCallback onRegister,
  VoidCallback? onOpenServerSettings,
  QwenConnectionState? connectionState,
  Stream<QwenConnectionState>? connectionChanges,
  AiuiWorkingMode workingMode = AiuiWorkingMode.serverFull,
  bool registrationAttempted = false,
  int? lowBalanceThresholdMicro,
  VoidCallback? onFinishSetupKey,
  VoidCallback? onFinishSetupRegister,
  VoidCallback? onFinishSetupAnotherEmail,
  VoidCallback? onTopUp,
}) {
  final hasToken =
      accountSession?.apiToken != null || (serverStats?.hasToken ?? false);
  if (isCallImpossible(
    workingMode: workingMode,
    serverConfigured: serverConfigured,
    hasToken: hasToken,
  )) {
    return <AiuiPanelDescriptor>[
      AiuiPanelDescriptor(
        id: AiuiPanelIds.finishSetup,
        kind: AiuiPanelKind.standard,
        title: (l10n) => l10n.panelFinishSetup,
        icon: Icons.checklist_outlined,
        builder: (_) => FinishSetupPanel(
          session: accountSession,
          serverConfigured: serverConfigured,
          registrationAttempted: registrationAttempted,
          onCreateKey: onFinishSetupKey ?? onGenerateKey,
          onRegister: onFinishSetupRegister ?? onRegister,
          onOtherEmail: onFinishSetupAnotherEmail ?? onRegister,
          onSetupServer: onSetupServer,
        ),
      ),
    ];
  }
  final balanceState = balancePanelState(
    snapshot: serverStats?.snapshot,
    configuredThresholdMicro: lowBalanceThresholdMicro,
    serverConfigured: serverConfigured,
    workingMode: workingMode,
  );
  return <AiuiPanelDescriptor>[
    AiuiPanelDescriptor(
      id: AiuiPanelIds.server,
      kind: AiuiPanelKind.standard,
      title: (l10n) => l10n.panelServer,
      icon: Icons.cloud_outlined,
      builder: (_) => ServerPanel(
        showConnection: connectionState != null,
        connectionState: connectionState ?? QwenConnectionState.disconnected,
        connectionChanges:
            connectionChanges ?? const Stream<QwenConnectionState>.empty(),
        stats: serverStats,
        accountSession: accountSession,
        onGenerateKey: onGenerateKey,
        onRegister: onRegister,
        onOpenServerSettings: onOpenServerSettings,
      ),
    ),
    if (balanceState != BalancePanelState.hidden)
      AiuiPanelDescriptor(
        id: AiuiPanelIds.balance,
        kind: AiuiPanelKind.standard,
        title: (l10n) => l10n.panelBalance,
        icon: Icons.account_balance_wallet_outlined,
        builder: (_) => BalancePanel(
          state: balanceState,
          onTopUp: onTopUp ?? () {},
        ),
      ),
    if (!serverConfigured)
      AiuiPanelDescriptor(
        id: AiuiPanelIds.serverConfig,
        kind: AiuiPanelKind.standard,
        title: (l10n) => l10n.panelServerSetup,
        icon: Icons.dns_outlined,
        builder: (_) => ServerConfigPromptPanel(onSetup: onSetupServer),
      ),
  ];
}

/// Prompt shown while the server endpoint is empty.
///
/// [onSetup] opens the server/account configuration (the shell opens Settings).
class ServerConfigPromptPanel extends StatelessWidget {
  /// Creates the prompt.
  const ServerConfigPromptPanel({super.key, required this.onSetup});

  /// Opens the server configuration.
  final VoidCallback onSetup;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Padding(
      padding: EdgeInsets.all(tokens.spacing.small),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Text(
            l10n.serverSetupMessage,
            key: const Key('server-config-message'),
            style: Theme.of(context).textTheme.titleSmall,
          ),
          SizedBox(height: tokens.spacing.extraSmall),
          Expanded(
            child: Text(
              l10n.serverNotConfiguredHint,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: tokens.palette.onSurfaceVariant),
            ),
          ),
          SizedBox(
            width: double.infinity,
            child: FilledButton(
              key: const Key('server-config-setup'),
              onPressed: onSetup,
              child: Text(l10n.serverSetupAction),
            ),
          ),
        ],
      ),
    );
  }
}
