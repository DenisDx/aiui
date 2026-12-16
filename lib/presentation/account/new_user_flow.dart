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
import 'dialog_header.dart';
import 'email_sent_dialog.dart';
import 'mnemonic_words_view.dart';
import 'no_server_notice_dialog.dart';
import 'recovery_qr_dialog.dart';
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
    this.viewExisting = false,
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

  /// Shows the already-stored key instead of generating a new one.
  final bool viewExisting;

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
  bool _missing = false;
  late bool _revealed = widget.viewExisting;
  bool _loadFailed = false;

  @override
  void initState() {
    super.initState();
    if (widget.viewExisting) {
      _words = const <String>[];
      _loadExisting();
    } else {
      _words = (widget.generateWords ?? generateMnemonic)();
      _save();
    }
  }

  Future<void> _loadExisting() async {
    try {
      final words = await widget.store.loadWords();
      if (!mounted) return;
      setState(() {
        _busy = false;
        _words = words ?? const <String>[];
        _missing = words == null;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _loadFailed = true;
      });
    }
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
              // Closing the sent notice also completes the parent flow; the
              // registration itself already succeeded.
              onClose: () {
                Navigator.of(emailContext).pop();
                widget.onClose();
              },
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
    final hasWords = _words.isNotEmpty;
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
              DialogHeader(
                title: widget.viewExisting
                    ? l10n.accountSettingsShowKeyTitle
                    : l10n.accountNewUserTitle,
                onSelectLocale: widget.onSelectLocale,
                helpTitle: l10n.helpNewUserTitle,
                helpBody: l10n.helpRecoveryKeyBody,
                languageKey: const Key('new-user-language'),
                helpKey: const Key('new-user-help'),
                closeKey: const Key('new-user-close'),
                onClose: widget.onClose,
              ),
              SizedBox(height: tokens.spacing.medium),
              if (widget.viewExisting) ...<Widget>[
                if (_loadFailed)
                  Text(
                    l10n.accountSettingsShowKeyFailed,
                    key: const Key('new-user-status'),
                    style: TextStyle(color: tokens.palette.error),
                  )
                else if (_missing)
                  Text(
                    l10n.accountSettingsShowKeyMissing,
                    key: const Key('new-user-status'),
                    style: TextStyle(color: tokens.palette.error),
                  )
                else if (_busy)
                  Text(
                    l10n.accountWorking,
                    key: const Key('new-user-status'),
                    style: TextStyle(color: tokens.palette.onSurfaceVariant),
                  )
                else ...<Widget>[
                  Text(l10n.accountSettingsShowKeyWarning),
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
                        SizedBox(width: tokens.spacing.small),
                        IconButton.filled(
                          key: const Key('new-user-qr'),
                          tooltip: l10n.recoveryQrShow,
                          onPressed: () =>
                              showRecoveryKeyQrDialog(context, _words),
                          icon: const Icon(Icons.qr_code_2),
                        ),
                      ],
                    ),
                  ],
                ],
              ] else ...<Widget>[
                Text(l10n.accountNewUserIntro),
                SizedBox(height: tokens.spacing.medium),
                AccountWarningBox(message: l10n.accountNewUserWarning),
                SizedBox(height: tokens.spacing.medium),
                if (_revealed && hasWords)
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
              ],
              SizedBox(height: tokens.spacing.small),
              if (!widget.viewExisting) ...<Widget>[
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
            ],
          ),
        ),
      ),
    );
  }
}
