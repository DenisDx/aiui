/// "Key created" confirmation window for the finish-setup flow.
///
/// Shown after the setup panel silently generated and saved a new recovery key.
/// "Continue" closes the window; the "view key" link opens the New Recovery Key
/// window showing the current key ([NewUserFlow] with `viewExisting: true`).
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'dialog_header.dart';
import 'link_text.dart';

/// Modal that confirms a new recovery key was created.
class KeyCreatedDialog extends StatelessWidget {
  /// Creates the dialog.
  const KeyCreatedDialog({
    super.key,
    required this.onClose,
    this.onViewKey,
    this.onSelectLocale,
  });

  /// Closes the dialog ("Continue").
  final VoidCallback onClose;

  /// Opens the New Recovery Key window showing the current key.
  final VoidCallback? onViewKey;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Dialog(
      key: const Key('key-created-dialog'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spacing.large),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              DialogHeader(
                title: l10n.finishSetupKeyCreatedTitle,
                showClose: false,
                onClose: onClose,
                onSelectLocale: onSelectLocale,
                languageKey: const Key('key-created-dialog-language'),
              ),
              SizedBox(height: tokens.spacing.medium),
              Text(
                l10n.finishSetupKeyCreatedBody,
                key: const Key('key-created-dialog-body'),
              ),
              SizedBox(height: tokens.spacing.small),
              LinkText(
                key: const Key('key-created-dialog-view-key'),
                prefix: l10n.finishSetupViewKeyPrefix,
                link: l10n.finishSetupViewKeyLink,
                suffix: l10n.finishSetupViewKeySuffix,
                onTap: onViewKey,
                style: TextStyle(color: tokens.palette.onSurfaceVariant),
              ),
              SizedBox(height: tokens.spacing.large),
              FilledButton(
                key: const Key('key-created-dialog-continue'),
                onPressed: onClose,
                child: Text(l10n.accountRecoveryEntryContinue),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
