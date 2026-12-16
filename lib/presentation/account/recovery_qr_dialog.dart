/// Shared "recovery key as QR code" popup (proposal T19).
///
/// Used by the show-key dialog and the new-user window so both offer the same
/// QR view. The phrase stays in memory only for the lifetime of the popup and
/// is never logged or persisted.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_warning.dart';
import 'recovery_qr.dart';

/// Shows [words] as a QR code in a popup for another device to scan.
Future<void> showRecoveryKeyQrDialog(
  BuildContext context,
  List<String> words,
) {
  return showDialog<void>(
    context: context,
    builder: (dialogContext) {
      final l10n = aiuiL10n(dialogContext);
      final tokens = AiuiTokens.of(dialogContext);
      return AlertDialog(
        key: const Key('recovery-key-qr-dialog'),
        title: Text(l10n.recoveryQrTitle),
        content: SingleChildScrollView(
          child: SizedBox(
            width: 320,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                AccountWarningBox(message: l10n.recoveryQrWarning),
                SizedBox(height: tokens.spacing.small),
                QrImageView(
                  key: const Key('recovery-key-qr-image'),
                  data: recoveryQrData(words),
                  size: 280,
                  backgroundColor: const Color(0xFFFFFFFF),
                  errorCorrectionLevel: QrErrorCorrectLevel.M,
                ),
                SizedBox(height: tokens.spacing.small),
                Text(
                  l10n.recoveryQrHint,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: tokens.palette.onSurfaceVariant),
                ),
              ],
            ),
          ),
        ),
        actions: <Widget>[
          TextButton(
            key: const Key('recovery-key-qr-close'),
            onPressed: () => Navigator.of(dialogContext).pop(),
            child: Text(l10n.actionClose),
          ),
        ],
      );
    },
  );
}
