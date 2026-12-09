/// "Show recovery key" modal (proposal T4, SPEC §14).
///
/// [`AccountSession`] deliberately exposes no mnemonic getter, so the words are
/// loaded from [`RecoveryKeyStore`] for the lifetime of this modal only and
/// dropped when it closes. The words are never logged or persisted elsewhere.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../auth/recovery_key_store.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_warning.dart';
import 'help_button.dart';
import 'language_switcher_button.dart';
import 'mnemonic_words_view.dart';

/// Modal that displays the stored 12-word recovery key.
class RecoveryKeyDisplayDialog extends StatefulWidget {
  /// Creates the dialog.
  const RecoveryKeyDisplayDialog({
    super.key,
    required this.store,
    required this.onClose,
    this.onSelectLocale,
  });

  /// Store that holds the recovery key.
  final RecoveryKeyStore store;

  /// Closes the dialog.
  final VoidCallback onClose;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  State<RecoveryKeyDisplayDialog> createState() =>
      _RecoveryKeyDisplayDialogState();
}

class _RecoveryKeyDisplayDialogState extends State<RecoveryKeyDisplayDialog> {
  List<String>? _words;
  bool _loading = true;
  bool _missing = false;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _words = null;
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final phrase = await widget.store.loadPhrase();
      if (!mounted) return;
      setState(() {
        _loading = false;
        _words = phrase?.split(' ');
        _missing = phrase == null;
      });
    } on RecoveryKeyStoreException {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _failed = true;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final words = _words;
    return Dialog(
      key: const Key('recovery-key-display'),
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
                      l10n.accountSettingsShowKeyTitle,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  if (widget.onSelectLocale != null)
                    LanguageSwitcherButton(
                      key: const Key('recovery-key-display-language'),
                      onSelectLocale: widget.onSelectLocale,
                    ),
                  HelpButton(
                    key: const Key('recovery-key-display-help'),
                    title: l10n.helpRecoveryKeyTitle,
                    body: l10n.helpRecoveryKeyBody,
                  ),
                  IconButton(
                    key: const Key('recovery-key-display-close-icon'),
                    tooltip: l10n.actionClose,
                    icon: const Icon(Icons.close),
                    onPressed: widget.onClose,
                  ),
                ],
              ),
              SizedBox(height: tokens.spacing.medium),
              if (_loading)
                Text(l10n.accountWorking)
              else if (_failed)
                Text(
                  l10n.accountSettingsShowKeyFailed,
                  key: const Key('recovery-key-display-message'),
                  style: TextStyle(color: tokens.palette.error),
                )
              else if (_missing)
                Text(
                  l10n.accountSettingsShowKeyMissing,
                  key: const Key('recovery-key-display-message'),
                  style: TextStyle(color: tokens.palette.onSurfaceVariant),
                )
              else if (words != null) ...<Widget>[
                AccountWarningBox(message: l10n.accountSettingsShowKeyWarning),
                SizedBox(height: tokens.spacing.medium),
                MnemonicWordsView(words: words),
                SizedBox(height: tokens.spacing.small),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const Key('recovery-key-display-copy'),
                    onPressed: () =>
                        copyMnemonicPhrase(context, words.join(' ')),
                    icon: const Icon(Icons.copy_outlined),
                    label: Text(l10n.accountCopy),
                  ),
                ),
              ],
              SizedBox(height: tokens.spacing.large),
              Align(
                alignment: AlignmentDirectional.centerEnd,
                child: TextButton(
                  key: const Key('recovery-key-display-close'),
                  onPressed: widget.onClose,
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
