/// Responsive header shared by the account dialogs.
///
/// On a narrow surface the title takes a full row and the language/help/close
/// actions wrap below it; on a wide surface they share one row. The optional
/// key parameters preserve the per-dialog widget keys used by tests and hosts.
library;

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'help_button.dart';
import 'language_switcher_button.dart';

/// Title plus the language switcher, help and close actions.
class DialogHeader extends StatelessWidget {
  /// Creates the header.
  ///
  /// [onSelectLocale] hides the language switcher when `null`; [helpTitle] and
  /// [helpBody] hide the help button when either is `null`. [languageKey],
  /// [helpKey] and [closeKey] are applied to the corresponding actions.
  const DialogHeader({
    super.key,
    required this.title,
    required this.onClose,
    this.showClose = true,
    this.onSelectLocale,
    this.helpTitle,
    this.helpBody,
    this.languageKey,
    this.helpKey,
    this.closeKey,
  });

  /// Dialog title.
  final String title;

  /// Closes the dialog.
  final VoidCallback onClose;

  /// Whether the header renders the close (X) icon; `false` keeps the close
  /// action reachable only through the dialog's own buttons.
  final bool showClose;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  /// Help heading; `null` hides the help button.
  final String? helpTitle;

  /// Help body; `null` hides the help button.
  final String? helpBody;

  /// Key of the language switcher.
  final Key? languageKey;

  /// Key of the help button.
  final Key? helpKey;

  /// Key of the close icon.
  final Key? closeKey;

  /// Below this width the actions move to a second row.
  static const double narrowWidth = 360;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final titleText = Text(
      title,
      style: Theme.of(context).textTheme.titleLarge,
    );
    final actions = <Widget>[
      if (onSelectLocale != null)
        LanguageSwitcherButton(
          key: languageKey,
          onSelectLocale: onSelectLocale!,
        ),
      if (helpTitle != null && helpBody != null)
        HelpButton(key: helpKey, title: helpTitle!, body: helpBody!),
      if (showClose)
        IconButton(
          key: closeKey,
          tooltip: l10n.actionClose,
          icon: const Icon(Icons.close),
          onPressed: onClose,
        ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < narrowWidth) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              titleText,
              SizedBox(height: tokens.spacing.extraSmall),
              Row(mainAxisAlignment: MainAxisAlignment.end, children: actions),
            ],
          );
        }
        return Row(
          children: <Widget>[
            Expanded(child: titleText),
            ...actions,
          ],
        );
      },
    );
  }
}
