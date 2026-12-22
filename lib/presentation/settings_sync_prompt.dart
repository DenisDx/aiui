/// Shared "another device changed this configuration" conflict popup.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'l10n/l10n.dart';

/// How the user chose to resolve a whole-config sync conflict.
enum ConfigSyncConflictChoice {
  /// Replace the local configuration with the server copy.
  takeServer,

  /// Upload the local configuration over the server copy.
  replaceServer,
}

/// Asks how to resolve a whole-config sync conflict.
///
/// Closing the dialog with X, the barrier or the back action takes the server
/// copy, matching the popup's single "take from server" default.
Future<ConfigSyncConflictChoice> showConfigSyncConflictDialog(
  BuildContext context,
) async {
  final l10n = aiuiL10n(context);
  final choice = await showDialog<ConfigSyncConflictChoice>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('config-sync-conflict'),
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.configSyncConflictTitle)),
          IconButton(
            key: const Key('config-sync-conflict-close'),
            icon: const Icon(Icons.close),
            tooltip: MaterialLocalizations.of(dialogContext).closeButtonTooltip,
            onPressed: () => Navigator.of(
              dialogContext,
            ).pop(ConfigSyncConflictChoice.takeServer),
          ),
        ],
      ),
      content: Text(l10n.configSyncConflictBody),
      actions: <Widget>[
        Row(
          children: <Widget>[
            Expanded(
              child: FilledButton(
                key: const Key('config-sync-conflict-take-server'),
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(ConfigSyncConflictChoice.takeServer),
                child: Text(l10n.configSyncConflictTakeServer),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: TextButton(
                key: const Key('config-sync-conflict-replace-server'),
                onPressed: () => Navigator.of(
                  dialogContext,
                ).pop(ConfigSyncConflictChoice.replaceServer),
                child: Text(l10n.configSyncConflictReplaceServer),
              ),
            ),
          ],
        ),
      ],
    ),
  );
  return choice ?? ConfigSyncConflictChoice.takeServer;
}
