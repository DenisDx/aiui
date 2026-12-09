/// Account configuration buttons for the settings page (proposal T4).
///
/// The section reflects the current [`AccountState`] and exposes the account
/// actions: register on the server (e-mail dialog), sign in with the stored key
/// to obtain an API token, show the stored 12-word key (read once for the
/// modal), and replace the stored key through the 12-word entry flow. It owns
/// no navigation beyond those local dialogs; the host decides where the section
/// lives.
library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../auth/account_session.dart';
import '../../auth/recovery_key_store.dart';
import '../element_group.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_messages.dart';
import 'recovery_key_display_dialog.dart';
import 'recovery_key_entry.dart';
import 'registration_dialog.dart';

/// Settings block with the account state and recovery-key actions.
class AccountSettingsSection extends StatelessWidget {
  /// Creates the section.
  const AccountSettingsSection({
    super.key,
    required this.session,
    required this.store,
  });

  /// Account session shown and driven by the section.
  final AccountSession session;

  /// Recovery-key store used by the show/enter flows.
  final RecoveryKeyStore store;

  Future<void> _openRegistration(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RegistrationDialog(
      session: session,
      onClose: () => Navigator.of(dialogContext).pop(),
      onEnterRecoveryKey: () => _openEntry(context),
    ),
  );

  Future<void> _openShowKey(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RecoveryKeyDisplayDialog(
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );

  Future<void> _openEntry(BuildContext context) => showDialog<void>(
    context: context,
    builder: (dialogContext) => RecoveryKeyEntry(
      session: session,
      store: store,
      onClose: () => Navigator.of(dialogContext).pop(),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return ListenableBuilder(
      listenable: session,
      builder: (context, _) {
        final canRegister = session.hasRecoveryKey;
        final active = session.state == AccountState.active;
        final busy = session.busy;
        final canSignIn = canRegister && !busy && !active;
        return Card(
          key: const Key('account-settings-section'),
          child: Padding(
            padding: EdgeInsets.all(tokens.spacing.medium),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                Text(
                  l10n.accountSettingsTitle,
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                SizedBox(height: tokens.spacing.extraSmall),
                Text(
                  l10n.accountSettingsStateLabel(
                    accountStateLabel(l10n, session.state),
                  ),
                  key: const Key('account-settings-state'),
                  style: TextStyle(color: tokens.palette.onSurfaceVariant),
                ),
                if (session.lastError case final error?) ...<Widget>[
                  SizedBox(height: tokens.spacing.extraSmall),
                  Text(
                    accountFailureMessage(
                      l10n,
                      error,
                      session.client.origin.toString(),
                    ),
                    key: const Key('account-settings-error'),
                    style: TextStyle(color: tokens.palette.error),
                  ),
                ],
                SizedBox(height: tokens.spacing.medium),
                ElementGroup(
                  spacing: tokens.spacing.small,
                  runSpacing: tokens.spacing.small,
                  children: <Widget>[
                    FilledButton.icon(
                      key: const Key('account-settings-register'),
                      onPressed: canRegister
                          ? () => _openRegistration(context)
                          : null,
                      icon: const Icon(Icons.person_add_alt_1),
                      label: Text(l10n.accountSettingsRegister),
                    ),
                    FilledButton.tonalIcon(
                      key: const Key('account-settings-sign-in'),
                      onPressed: canSignIn
                          ? () => unawaited(session.login())
                          : null,
                      icon: Icon(
                        active
                            ? Icons.check_circle_outline
                            : Icons.login_outlined,
                      ),
                      label: Text(
                        busy
                            ? l10n.accountWorking
                            : active
                            ? l10n.accountAuthActive
                            : l10n.accountSettingsSignIn,
                      ),
                    ),
                    OutlinedButton.icon(
                      key: const Key('account-settings-show-key'),
                      onPressed: () => _openShowKey(context),
                      icon: const Icon(Icons.visibility_outlined),
                      label: Text(l10n.accountSettingsShowKey),
                    ),
                    OutlinedButton.icon(
                      key: const Key('account-settings-enter-key'),
                      onPressed: () => _openEntry(context),
                      icon: const Icon(Icons.key_outlined),
                      label: Text(l10n.accountSettingsEnterKey),
                    ),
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
