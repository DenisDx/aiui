/// The panels that are available without a voice model.
///
/// These panels are shared by the voice page and the no-voice workspace: the
/// server account panel plus the two setup prompts. The prompt panels register
/// only while their condition holds, so callers must rebuild the descriptor
/// list when the account session or `server.endpoint` changes; the helper is
/// therefore a pure function of the current state.
library;

import 'dart:async';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../auth/account_session.dart';
import '../auth/recovery_key_store.dart';
import '../nodes/qwenaudio_node.dart';
import '../server/server_stats_controller.dart';
import 'l10n/l10n.dart';
import 'panel_model.dart';
import 'status_panels.dart';
import 'theme/aiui_tokens.dart';

/// Builds the non-voice panel descriptors for the current state.
///
/// [server] always registers and shows the server account data from
/// [serverStats] without the Qwen connection badge. [AiuiPanelIds.serverConfig]
/// registers only while [serverConfigured] is `false`, and
/// [AiuiPanelIds.recoveryKey] only while there is no recovery key (neither
/// [hasRecoveryKey] nor the live [accountSession] reports one).
///
/// [connectionState] and [connectionChanges] are supplied by the voice page so
/// its `server` panel keeps the connection badge; the no-voice workspace omits
/// them and gets the account data alone. [recoveryKeyStore] is accepted here so
/// the caller keeps the same objects the create-key flow needs in one place;
/// visibility still uses the resolved [hasRecoveryKey] because the store check
/// is asynchronous.
List<AiuiPanelDescriptor> buildNonVoicePanels({
  required ServerStatsController? serverStats,
  required AccountSession? accountSession,
  required RecoveryKeyStore? recoveryKeyStore,
  required bool serverConfigured,
  required bool hasRecoveryKey,
  required VoidCallback onSetupServer,
  required VoidCallback onCreateKey,
  QwenConnectionState? connectionState,
  Stream<QwenConnectionState>? connectionChanges,
}) {
  final keyPresent =
      hasRecoveryKey || (accountSession?.hasRecoveryKey ?? false);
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
    if (!keyPresent)
      AiuiPanelDescriptor(
        id: AiuiPanelIds.recoveryKey,
        kind: AiuiPanelKind.standard,
        title: (l10n) => l10n.panelRecoveryKey,
        icon: Icons.key_outlined,
        builder: (_) => RecoveryKeyPromptPanel(onCreateKey: onCreateKey),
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
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonal(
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

/// Prompt shown while no recovery key is configured.
///
/// [onCreateKey] opens the new-user flow (the shell shows `NewUserFlow`).
class RecoveryKeyPromptPanel extends StatelessWidget {
  /// Creates the prompt.
  const RecoveryKeyPromptPanel({super.key, required this.onCreateKey});

  /// Creates a recovery key.
  final VoidCallback onCreateKey;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Padding(
      padding: EdgeInsets.all(tokens.spacing.small),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          Expanded(
            child: Text(
              l10n.accountNoKeyPanel,
              key: const Key('recovery-key-message'),
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
          SizedBox(height: tokens.spacing.extraSmall),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: FilledButton.tonal(
              key: const Key('recovery-key-create'),
              onPressed: onCreateKey,
              child: Text(l10n.accountCreateKeyNow),
            ),
          ),
        ],
      ),
    );
  }
}
