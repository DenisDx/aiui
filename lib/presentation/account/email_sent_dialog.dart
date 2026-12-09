/// "Check your e-mail" confirmation window (proposal T26).
///
/// Shown after a successful `EMAIL_SENT` registration response. It only names
/// the address the confirmation e-mail was sent to and closes on request; it
/// performs no server request.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'language_switcher_button.dart';

/// Modal that confirms a confirmation e-mail was sent to [email].
class EmailSentDialog extends StatelessWidget {
  /// Creates the dialog.
  const EmailSentDialog({
    super.key,
    required this.email,
    required this.onClose,
    this.onSelectLocale,
  });

  /// Address the confirmation e-mail was sent to.
  final String email;

  /// Closes the dialog.
  final VoidCallback onClose;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Dialog(
      key: const Key('email-sent-dialog'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spacing.large),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              Row(
                children: <Widget>[
                  Expanded(
                    child: Text(
                      l10n.accountEmailSentTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (onSelectLocale != null)
                    LanguageSwitcherButton(
                      key: const Key('email-sent-dialog-language'),
                      onSelectLocale: onSelectLocale,
                    ),
                  IconButton(
                    key: const Key('email-sent-dialog-close-icon'),
                    tooltip: l10n.actionClose,
                    icon: const Icon(Icons.close),
                    onPressed: onClose,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacing.medium),
              Text(
                l10n.accountEmailSentBody(email),
                key: const Key('email-sent-dialog-body'),
              ),
              SizedBox(height: tokens.spacing.large),
              FilledButton(
                key: const Key('email-sent-dialog-close'),
                onPressed: onClose,
                child: Text(l10n.actionClose),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
