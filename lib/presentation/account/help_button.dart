/// Help affordance shared by every account window (proposal T18).
///
/// The compact question-mark button sits in each account dialog header next to
/// the language switcher. It opens [HelpDialog] as a separate modal route above
/// the current window, so closing the help always returns to the window it was
/// opened from.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';

/// Header button that opens a [HelpDialog] with window-specific text.
class HelpButton extends StatelessWidget {
  /// Creates the button.
  ///
  /// [title] and [body] are the help heading and explanatory text of the window
  /// the button belongs to.
  const HelpButton({super.key, required this.title, required this.body});

  /// Help heading shown in [HelpDialog].
  final String title;

  /// Help text shown in [HelpDialog].
  final String body;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    return IconButton(
      tooltip: l10n.actionHelp,
      icon: const Icon(Icons.help_outline, size: 18),
      onPressed: () => showDialog<void>(
        context: context,
        builder: (dialogContext) => HelpDialog(title: title, body: body),
      ),
    );
  }
}

/// Modal help window with one heading, one body and a Close action.
class HelpDialog extends StatelessWidget {
  /// Creates the help window.
  const HelpDialog({super.key, required this.title, required this.body});

  /// Heading naming the window the help belongs to.
  final String title;

  /// Explanatory text for the window the help belongs to.
  final String body;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Dialog(
      key: const Key('help-dialog'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 440),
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
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    key: const Key('help-dialog-close-icon'),
                    tooltip: l10n.actionClose,
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(),
                  ),
                ],
              ),
              SizedBox(height: tokens.spacing.medium),
              Text(body, key: const Key('help-dialog-body')),
              SizedBox(height: tokens.spacing.large),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const Key('help-dialog-close'),
                  onPressed: () => Navigator.of(context).pop(),
                  child: Text(l10n.actionClose),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
