/// Shared "load settings from server" offer dialog for sign-in and Settings.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import 'l10n/l10n.dart';

/// Asks whether to replace the local settings with the newer server copy.
///
/// [sameRevisionNewer] selects the message for a server copy that is newer
/// only by timestamp (equal revision). Returns `true` when the user accepted.
Future<bool> showSettingsRestoreOfferDialog(
  BuildContext context, {
  required bool sameRevisionNewer,
}) async {
  final l10n = aiuiL10n(context);
  final accepted = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      key: const Key('settings-restore-offer'),
      title: Text(
        sameRevisionNewer
            ? l10n.settingsLoadFromServerNewerTimestampTitle
            : l10n.settingsLoadFromServerTitle,
      ),
      content: Text(
        sameRevisionNewer
            ? l10n.settingsLoadFromServerNewerTimestampBody
            : l10n.settingsLoadFromServerBody,
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('settings-restore-offer-cancel'),
          onPressed: () => Navigator.of(dialogContext).pop(false),
          child: Text(l10n.serverConfigResetConfirmCancel),
        ),
        FilledButton(
          key: const Key('settings-restore-offer-apply'),
          onPressed: () => Navigator.of(dialogContext).pop(true),
          child: Text(l10n.settingsLoadFromServerApply),
        ),
      ],
    ),
  );
  return accepted == true;
}
