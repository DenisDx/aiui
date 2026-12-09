/// New-user recovery-key window (proposal T4, UX per SPEC §14).
///
/// A fresh 12-word phrase is generated with the `mnemonic` API, saved through
/// [RecoveryKeyStore] and installed into [AccountSession]. The words stay
/// hidden behind "view now" so they are not exposed unintentionally; the window
/// recommends writing them down and offers copying. Registering an account on
/// the server is optional and can be skipped.
library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../auth/account_session.dart';
import '../../auth/mnemonic.dart';
import '../../auth/recovery_key_store.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_warning.dart';
import 'email_sent_dialog.dart';
import 'help_button.dart';
import 'language_switcher_button.dart';
import 'mnemonic_words_view.dart';
import 'no_server_notice_dialog.dart';
import 'registration_dialog.dart';

/// Modal flow that creates and saves a new recovery key.
class NewUserFlow extends StatefulWidget {
  /// Creates the flow.
  ///
  /// [generateWords] overrides the secure generator in tests; production uses
  /// [generateMnemonic]. [onSelectLocale] adds the header language switcher;
  /// [onConfigureServer] and [onExternalConfig] open Settings from the
  /// "continue without registration" notice when the host wires them.
  /// [onEnterRecoveryKey] opens the key-entry flow from the registration
  /// dialog's link.
  const NewUserFlow({
    super.key,
    required this.session,
    required this.store,
    required this.onClose,
    this.generateWords,
    this.onSelectLocale,
    this.onConfigureServer,
    this.onExternalConfig,
    this.onEnterRecoveryKey,
  });

  /// Account session that receives the new key.
  final AccountSession session;

  /// Recovery-key store that persists the new phrase.
  final RecoveryKeyStore store;

  /// Closes the flow.
  final VoidCallback onClose;

  /// Optional deterministic phrase source for tests.
  final List<String> Function()? generateWords;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  /// Closes the flow and opens Settings from the no-server notice.
  final VoidCallback? onConfigureServer;

  /// Opens Settings from the no-server notice's external-configuration link.
  final VoidCallback? onExternalConfig;

  /// Opens the recovery-key entry flow from the registration dialog's link.
  final VoidCallback? onEnterRecoveryKey;

  @override
  State<NewUserFlow> createState() => _NewUserFlowState();
}

class _NewUserFlowState extends State<NewUserFlow> {
  late List<String> _words;
  bool _busy = true;
  bool _saved = false;
  bool _saveFailed = false;
  bool _revealed = false;

  @override
  void initState() {
    super.initState();
    _words = (widget.generateWords ?? generateMnemonic)();
    _save();
  }

  @override
  void dispose() {
    // Drop the only in-memory copy when the modal goes away.
    _words = const <String>[];
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _saveFailed = false;
    });
    try {
      await widget.store.save(_words);
      if (!mounted) return;
      widget.session.useMnemonic(mnemonicToString(_words));
      setState(() {
        _busy = false;
        _saved = true;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _saveFailed = true;
      });
    }
  }

  Future<void> _openRegistration() => showDialog<void>(
    context: context,
    builder: (dialogContext) => RegistrationDialog(
      session: widget.session,
      onClose: () => Navigator.of(dialogContext).pop(),
      onSelectLocale: widget.onSelectLocale,
      onEnterRecoveryKey: widget.onEnterRecoveryKey,
      onEmailSent: (email) {
        Navigator.of(dialogContext).pop();
        unawaited(
          showDialog<void>(
            context: context,
            builder: (emailContext) => EmailSentDialog(
              email: email,
              onClose: () => Navigator.of(emailContext).pop(),
              onSelectLocale: widget.onSelectLocale,
            ),
          ),
        );
      },
    ),
  );

  /// Shows the "no server" notice for the continue-without-registration path.
  ///
  /// The notice removes itself, then the flow-level callback either closes the
  /// flow (OK), or closes every account dialog and opens Settings (configure).
  Future<void> _openNoServerNotice() => showDialog<void>(
    context: context,
    builder: (dialogContext) => NoServerNoticeDialog(
      onSelectLocale: widget.onSelectLocale,
      onConfigureServer: () =>
          (widget.onConfigureServer ?? widget.onClose).call(),
      onExternalConfig: widget.onExternalConfig,
      onOk: widget.onClose,
    ),
  );

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final phrase = mnemonicToString(_words);
    return Dialog(
      key: const Key('new-user-flow'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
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
                      l10n.accountNewUserTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (widget.onSelectLocale != null)
                    LanguageSwitcherButton(
                      key: const Key('new-user-language'),
                      onSelectLocale: widget.onSelectLocale,
                    ),
                  HelpButton(
                    key: const Key('new-user-help'),
                    title: l10n.helpNewUserTitle,
                    body: l10n.helpRecoveryKeyBody,
                  ),
                  IconButton(
                    key: const Key('new-user-close'),
                    tooltip: l10n.actionClose,
                    icon: const Icon(Icons.close),
                    onPressed: widget.onClose,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacing.medium),
              Text(l10n.accountNewUserIntro),
              SizedBox(height: tokens.spacing.medium),
              AccountWarningBox(message: l10n.accountNewUserWarning),
              SizedBox(height: tokens.spacing.medium),
              if (_revealed)
                MnemonicWordsView(words: _words)
              else
                OutlinedButton.icon(
                  key: const Key('new-user-view-now'),
                  onPressed: () => setState(() => _revealed = true),
                  icon: const Icon(Icons.visibility_outlined),
                  label: Text(l10n.accountNewUserViewNow),
                ),
              if (_revealed) ...<Widget>[
                SizedBox(height: tokens.spacing.small),
                Row(
                  children: <Widget>[
                    TextButton.icon(
                      key: const Key('new-user-copy'),
                      onPressed: () => copyMnemonicPhrase(context, phrase),
                      icon: const Icon(Icons.copy_outlined),
                      label: Text(l10n.accountCopy),
                    ),
                    TextButton(
                      key: const Key('new-user-hide'),
                      onPressed: () => setState(() => _revealed = false),
                      child: Text(l10n.accountNewUserHide),
                    ),
                  ],
                ),
              ],
              SizedBox(height: tokens.spacing.small),
              if (_busy)
                Text(
                  l10n.accountWorking,
                  key: const Key('new-user-status'),
                  style: TextStyle(color: tokens.palette.onSurfaceVariant),
                )
              else if (_saved)
                Text(
                  l10n.accountKeySaved,
                  key: const Key('new-user-status'),
                  style: TextStyle(color: tokens.palette.success),
                )
              else if (_saveFailed)
                Text(
                  l10n.accountKeySaveFailed,
                  key: const Key('new-user-status'),
                  style: TextStyle(color: tokens.palette.error),
                ),
              if (_saveFailed) ...<Widget>[
                SizedBox(height: tokens.spacing.small),
                Text(
                  l10n.accountNewUserNotSavedWarning,
                  style: TextStyle(color: tokens.palette.error),
                ),
                SizedBox(height: tokens.spacing.small),
                OutlinedButton(
                  key: const Key('new-user-retry-save'),
                  onPressed: _busy ? null : _save,
                  child: Text(l10n.accountRetry),
                ),
              ],
              SizedBox(height: tokens.spacing.large),
              if (_saved) ...<Widget>[
                Text(l10n.accountNewUserRegisterPrompt),
                SizedBox(height: tokens.spacing.small),
                FilledButton.icon(
                  key: const Key('new-user-register'),
                  onPressed: _openRegistration,
                  icon: const Icon(Icons.alternate_email),
                  label: Text(l10n.accountNewUserRegisterButton),
                ),
                SizedBox(height: tokens.spacing.extraSmall),
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton(
                    key: const Key('new-user-skip'),
                    onPressed: _openNoServerNotice,
                    child: Text(l10n.accountNewUserSkip),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
