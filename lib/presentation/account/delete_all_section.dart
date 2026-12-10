/// "Delete all settings on this device" danger-zone block (proposal T11).
///
/// The block is deliberately separated from the ordinary account actions: the
/// confirmation dialog repeats what is removed, offers the recovery key for
/// copying first (once, from the store) and only then runs the host-provided
/// wipe callback. It owns no persistence itself; the shell performs the wipe.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../auth/account_session.dart';
import '../../auth/recovery_key_store.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'help_button.dart';
import 'recovery_key_display_dialog.dart';

/// Settings card that wipes the local device data after a confirmation.
class DeleteAllSettingsSection extends StatelessWidget {
  /// Creates the danger-zone block.
  ///
  /// [onDeleteAll] runs the actual wipe; [session] and [store] only decide
  /// whether the recovery key can be shown before deleting. [busy] disables the
  /// button while a wipe is already running.
  const DeleteAllSettingsSection({
    super.key,
    required this.onDeleteAll,
    this.session,
    this.store,
    this.busy = false,
  });

  /// Host callback that clears the key, session, configuration and stores.
  final Future<void> Function() onDeleteAll;

  /// Account session whose in-memory key is offered for copying first.
  final AccountSession? session;

  /// Recovery-key store used by the "view key" action.
  final RecoveryKeyStore? store;

  /// Whether the delete action is temporarily disabled.
  final bool busy;

  /// Whether a recovery key is available to show before deleting.
  bool get _canViewKey => store != null && (session?.hasRecoveryKey ?? false);

  /// Opens the read-once recovery-key dialog above the confirmation.
  Future<void> _openViewKey(BuildContext context) {
    final store = this.store;
    if (store == null) return Future<void>.value();
    return showDialog<void>(
      context: context,
      builder: (dialogContext) => RecoveryKeyDisplayDialog(
        store: store,
        onClose: () => Navigator.of(dialogContext).pop(),
      ),
    );
  }

  /// Confirms the wipe, then invokes [onDeleteAll] only on explicit consent.
  Future<void> _confirmAndDelete(BuildContext context) async {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        key: const Key('delete-all-dialog'),
        title: Text(l10n.deleteAllTitle),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              Text(l10n.deleteAllWarning),
              SizedBox(height: tokens.spacing.medium),
              Text(
                l10n.deleteAllNote,
                style: Theme.of(dialogContext).textTheme.bodySmall?.copyWith(
                  color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        actions: <Widget>[
          if (_canViewKey)
            TextButton(
              key: const Key('delete-all-view-key'),
              onPressed: () => _openViewKey(dialogContext),
              child: Text(l10n.deleteAllViewKey),
            ),
          // An explicit, default-focused escape from the destructive dialog;
          // the barrier/Escape was the only way out before.
          TextButton(
            key: const Key('delete-all-cancel'),
            autofocus: true,
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: Text(l10n.actionCancel),
          ),
          FilledButton(
            key: const Key('delete-all-confirm'),
            style: FilledButton.styleFrom(
              backgroundColor: scheme.error,
              foregroundColor: scheme.onError,
            ),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: Text(l10n.deleteAllConfirm),
          ),
        ],
      ),
    );
    if (confirmed == true) await onDeleteAll();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    return Card(
      key: const Key('settings-danger-zone'),
      // No card margin: the block spans the same form width as the save/load
      // and mode action groups; the inner padding supplies the content inset.
      margin: EdgeInsets.zero,
      child: Padding(
        padding: EdgeInsets.all(tokens.spacing.medium),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: <Widget>[
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    l10n.settingsDangerZone,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(color: scheme.error),
                  ),
                ),
                HelpButton(
                  title: l10n.settingsHelpDanger,
                  body: l10n.settingsHelpDangerBody,
                ),
              ],
            ),
            SizedBox(height: tokens.spacing.small),
            // Full width of the card, like the other action buttons of the
            // settings screen (SPEC_.md «Settings rework»: equal-width buttons).
            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                key: const Key('settings-delete-all'),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                  side: BorderSide(color: scheme.error),
                ),
                onPressed: busy ? null : () => _confirmAndDelete(context),
                icon: const Icon(Icons.delete_forever_outlined),
                label: Text(l10n.settingsDeleteAll),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
