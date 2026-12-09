/// Warning shown before re-registering an already registered account (T29).
///
/// The account is active, so registering another e-mail moves it to a new
/// account and needs a transfer confirmation from the old one. The dialog
/// offers two ways forward: continue with the e-mail registration, or abandon
/// the old identity by creating a new recovery key. The dialog itself performs
/// no server request; the host owns both flows.
library;

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_warning.dart';
import 'language_switcher_button.dart';

/// Modal warning for re-registering the active account with another e-mail.
class ReRegisterWarningDialog extends StatelessWidget {
  /// Creates the dialog.
  ///
  /// [onContinue] proceeds to the e-mail registration, [onCreateNewKey] opens
  /// the new-recovery-key flow, and [onClose] dismisses the dialog.
  /// [onSelectLocale] adds the header language switcher when set.
  const ReRegisterWarningDialog({
    super.key,
    required this.onContinue,
    required this.onCreateNewKey,
    required this.onClose,
    this.onSelectLocale,
  });

  /// Proceeds to the e-mail registration dialog.
  final VoidCallback onContinue;

  /// Opens the new-recovery-key flow.
  final VoidCallback onCreateNewKey;

  /// Dismisses the dialog without a follow-up flow.
  final VoidCallback onClose;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Dialog(
      key: const Key('re-register-warning-dialog'),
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
                      l10n.accountReRegisterTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (onSelectLocale != null)
                    LanguageSwitcherButton(
                      key: const Key('re-register-warning-language'),
                      onSelectLocale: onSelectLocale,
                    ),
                  IconButton(
                    key: const Key('re-register-warning-close-icon'),
                    tooltip: l10n.actionClose,
                    icon: const Icon(Icons.close),
                    onPressed: onClose,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacing.medium),
              AccountWarningBox.custom(
                child: _NewKeyLinkText(
                  key: const Key('re-register-warning-body'),
                  prefix: l10n.accountReRegisterWarningPrefix,
                  link: l10n.accountReRegisterWarningNewKey,
                  suffix: l10n.accountReRegisterWarningSuffix,
                  style: TextStyle(color: tokens.palette.warning),
                  onTap: onCreateNewKey,
                ),
              ),
              SizedBox(height: tokens.spacing.large),
              Row(
                children: <Widget>[
                  Expanded(
                    child: OutlinedButton(
                      key: const Key('re-register-warning-cancel'),
                      onPressed: onClose,
                      child: Text(l10n.actionClose),
                    ),
                  ),
                  SizedBox(width: tokens.spacing.small),
                  Expanded(
                    child: FilledButton(
                      key: const Key('re-register-warning-continue'),
                      onPressed: onContinue,
                      child: Text(l10n.accountReRegisterContinue),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Warning sentence whose "create a new recovery key" wording is a link.
///
/// The link span stays underlined and accent-coloured; [onTap] is always set
/// by this dialog, so the wording is never a dead link.
class _NewKeyLinkText extends StatefulWidget {
  /// Creates the sentence from [prefix] + [link] + [suffix].
  const _NewKeyLinkText({
    super.key,
    required this.prefix,
    required this.link,
    required this.onTap,
    this.suffix = '',
    this.style,
  });

  /// Text before the link, including its trailing space.
  final String prefix;

  /// Link wording that opens the new-recovery-key flow.
  final String link;

  /// Text after the link, such as the closing punctuation.
  final String suffix;

  /// Opens the new-recovery-key flow.
  final VoidCallback onTap;

  /// Base text style; the link overrides colour and decoration.
  final TextStyle? style;

  @override
  State<_NewKeyLinkText> createState() => _NewKeyLinkTextState();
}

class _NewKeyLinkTextState extends State<_NewKeyLinkText> {
  late TapGestureRecognizer _recognizer;

  @override
  void initState() {
    super.initState();
    _recognizer = TapGestureRecognizer()..onTap = widget.onTap;
  }

  @override
  void didUpdateWidget(_NewKeyLinkText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onTap != widget.onTap) _recognizer.onTap = widget.onTap;
  }

  @override
  void dispose() {
    _recognizer.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final tokens = AiuiTokens.of(context);
    final linkStyle = TextStyle(
      color: tokens.palette.primary,
      decoration: TextDecoration.underline,
      decorationColor: tokens.palette.primary,
      fontWeight: FontWeight.w600,
    );
    return Text.rich(
      TextSpan(
        children: <InlineSpan>[
          TextSpan(text: widget.prefix),
          TextSpan(
            text: widget.link,
            style: linkStyle,
            recognizer: _recognizer,
          ),
          TextSpan(text: widget.suffix),
        ],
      ),
      style: widget.style,
    );
  }
}
