/// 12-word recovery-key entry window (proposal T4, UX per SPEC §14).
///
/// Each word is validated individually: a word outside the BIP-39 English
/// dictionary is flagged in red. On continue the checksum is verified, the
/// phrase is saved through [RecoveryKeyStore] and installed into
/// [AccountSession]. With the "I have an account on the server" checkbox set
/// (the default) the session then calls `login()` so the account is verified
/// and the outcome is shown in place.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsValidationResult;

import '../../auth/account_session.dart';
import '../../auth/auth_client.dart';
import '../../auth/mnemonic.dart';
import '../../auth/recovery_key_store.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_messages.dart';
import 'dialog_header.dart';
import 'recovery_qr_scanner_page.dart';

/// Modal word-by-word recovery-key entry.
class RecoveryKeyEntry extends StatefulWidget {
  /// Creates the entry flow.
  const RecoveryKeyEntry({
    super.key,
    required this.session,
    required this.store,
    required this.onClose,
    this.onCompleted,
    this.onSelectLocale,
  });

  /// Account session that receives the entered key.
  final AccountSession session;

  /// Recovery-key store that persists the phrase.
  final RecoveryKeyStore store;

  /// Closes the flow.
  final VoidCallback onClose;

  /// Called after a successful save (and optional login check).
  final VoidCallback? onCompleted;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  State<RecoveryKeyEntry> createState() => RecoveryKeyEntryState();
}

class RecoveryKeyEntryState extends State<RecoveryKeyEntry> {
  /// Minimum width of one word field before the grid drops a column.
  static const double _minFieldWidth = 130;

  late final List<TextEditingController> _words =
      List<TextEditingController>.generate(
        mnemonicWordCount,
        (_) => TextEditingController(),
      );
  final List<FocusNode> _focus = List<FocusNode>.generate(
    mnemonicWordCount,
    (_) => FocusNode(),
  );
  bool _hasAccount = true;
  bool _busy = false;
  bool _savedLocally = false;
  String? _status;
  bool _statusIsError = false;

  @override
  void dispose() {
    for (final controller in _words) {
      controller.dispose();
    }
    for (final node in _focus) {
      node.dispose();
    }
    super.dispose();
  }

  List<String> get _normalizedWords => <String>[
    for (final controller in _words) controller.text.trim().toLowerCase(),
  ];

  /// Opens the camera scanner and fills the fields with a valid scanned key.
  Future<void> _scanQr() async {
    final words = await scanRecoveryQrCode(context);
    if (!mounted || words == null) return;
    fillWords(words);
  }

  /// Fills the 12 word fields with [words] and clears stale status text.
  ///
  /// Ignores lists of the wrong length. Exposed for tests of the scan-fill
  /// path, which cannot start a camera in CI.
  @visibleForTesting
  void fillWords(List<String> words) {
    if (words.length != mnemonicWordCount) return;
    setState(() {
      for (var i = 0; i < mnemonicWordCount; i++) {
        _words[i].text = words[i];
      }
      _status = null;
      _statusIsError = false;
      _savedLocally = false;
    });
  }

  Future<void> _submit() async {
    final l10n = aiuiL10n(context);
    final words = _normalizedWords;
    final validation = validateMnemonic(words);
    if (!validation.isComplete) {
      setState(() {
        _status = l10n.accountRecoveryEntryIncomplete;
        _statusIsError = true;
      });
      return;
    }
    if (!validation.checksumValid) {
      setState(() {
        _status = l10n.accountRecoveryEntryChecksumInvalid;
        _statusIsError = true;
      });
      return;
    }

    setState(() {
      _busy = true;
      _status = l10n.accountWorking;
      _statusIsError = false;
    });
    try {
      await widget.store.save(words);
    } on RecoveryKeyStoreException {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = l10n.accountKeySaveFailed;
        _statusIsError = true;
      });
      return;
    } on Object {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = l10n.accountKeySaveFailed;
        _statusIsError = true;
      });
      return;
    }
    if (!mounted) return;

    widget.session.useMnemonic(mnemonicToString(words));
    if (!_hasAccount) {
      setState(() {
        _busy = false;
        _savedLocally = true;
        _status = null;
        _statusIsError = false;
      });
      widget.onCompleted?.call();
      return;
    }

    setState(() {
      _busy = false;
      _savedLocally = true;
      _status = l10n.accountRecoveryEntryChecking;
      _statusIsError = false;
    });
    await widget.session.login();
    if (!mounted) return;
    final registrable =
        widget.session.lastOutcomeCode == AuthOutcomeCode.registrationRequired;
    setState(() {
      _busy = false;
      _status = registrable
          ? l10n.accountRecoveryEntryUnknownKey
          : accountExchangeMessage(l10n, widget.session);
      _statusIsError = accountExchangeFailed(widget.session);
    });
    widget.onCompleted?.call();
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final validation = validateMnemonic(_normalizedWords);
    return Dialog(
      key: const Key('recovery-key-entry'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 620),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            Flexible(
              child: SingleChildScrollView(
                padding: EdgeInsets.all(tokens.spacing.large),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: <Widget>[
                    DialogHeader(
                      title: l10n.accountRecoveryEntryTitle,
                      onSelectLocale: widget.onSelectLocale,
                      helpTitle: l10n.helpRecoveryKeyTitle,
                      helpBody: l10n.helpRecoveryKeyBody,
                      languageKey: const Key('recovery-key-entry-language'),
                      helpKey: const Key('recovery-key-entry-help'),
                      closeKey: const Key('recovery-key-entry-close-icon'),
                      onClose: widget.onClose,
                    ),
                    SizedBox(height: tokens.spacing.medium),
                    Text(l10n.accountRecoveryEntryHint),
                    SizedBox(height: tokens.spacing.medium),
                    _wordGrid(context, tokens, validation),
                    SizedBox(height: tokens.spacing.small),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Tooltip(
                        message: l10n.recoveryQrScan,
                        child: OutlinedButton.icon(
                          key: const Key('recovery-key-entry-scan'),
                          onPressed: _busy ? null : _scanQr,
                          icon: const Icon(Icons.qr_code_scanner),
                          label: Text(l10n.recoveryQrScan),
                        ),
                      ),
                    ),
                    SizedBox(height: tokens.spacing.small),
                    CheckboxListTile(
                      key: const Key('recovery-key-entry-has-account'),
                      value: _hasAccount,
                      onChanged: _busy
                          ? null
                          : (value) =>
                                setState(() => _hasAccount = value ?? false),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(l10n.accountRecoveryEntryHasAccount),
                    ),
                    if (_savedLocally) ...<Widget>[
                      SizedBox(height: tokens.spacing.small),
                      Text(
                        l10n.accountKeySaved,
                        key: const Key('recovery-key-entry-saved'),
                        style: TextStyle(color: tokens.palette.success),
                      ),
                    ],
                    if (_status != null) ...<Widget>[
                      SizedBox(height: tokens.spacing.small),
                      Semantics(
                        liveRegion: true,
                        child: Text(
                          _status!,
                          key: const Key('recovery-key-entry-status'),
                          style: TextStyle(
                            color: _statusIsError
                                ? tokens.palette.error
                                : tokens.palette.onSurfaceVariant,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Divider(
              height: 1,
              color: tokens.palette.outline.withValues(alpha: 0.5),
            ),
            Padding(
              padding: EdgeInsets.symmetric(
                horizontal: tokens.spacing.large,
                vertical: tokens.spacing.small,
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: <Widget>[
                  TextButton(
                    key: const Key('recovery-key-entry-cancel'),
                    onPressed: widget.onClose,
                    child: Text(l10n.actionClose),
                  ),
                  SizedBox(width: tokens.spacing.small),
                  FilledButton(
                    key: const Key('recovery-key-entry-save'),
                    onPressed: _busy ? null : _submit,
                    child: Text(l10n.accountRecoveryEntryContinue),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// Lays the 12 fields out in a flexible grid and reserves the error line.
  Widget _wordGrid(
    BuildContext context,
    AiuiTokens tokens,
    MnemonicValidation validation,
  ) {
    final l10n = aiuiL10n(context);
    return LayoutBuilder(
      builder: (context, constraints) {
        final spacing = tokens.spacing.small;
        final available = constraints.maxWidth;
        final columns = available.isFinite
            ? ((available + spacing) / (_minFieldWidth + spacing))
                  .floor()
                  .clamp(1, 3)
            : 3;
        final rows = <Widget>[];
        for (var start = 0; start < mnemonicWordCount; start += columns) {
          if (start > 0) rows.add(SizedBox(height: spacing));
          rows.add(
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: <Widget>[
                for (var offset = 0; offset < columns; offset++) ...<Widget>[
                  if (offset > 0) SizedBox(width: spacing),
                  Expanded(
                    child: start + offset < mnemonicWordCount
                        ? _wordField(context, l10n, start + offset, validation)
                        : const SizedBox.shrink(),
                  ),
                ],
              ],
            ),
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: rows,
        );
      },
    );
  }

  /// Splits a pasted multi-word phrase across the fields starting at [index].
  ///
  /// Pasting all 12 words at once into one field spreads them across the cells
  /// instead of leaving the whole phrase in the first field.
  void _onWordChanged(int index) {
    final text = _words[index].text;
    if (!text.contains(RegExp(r'\s'))) {
      setState(() {});
      return;
    }
    final parts = text.trim().split(RegExp(r'\s+'));
    var part = 0;
    for (var i = index; i < mnemonicWordCount; i++) {
      _words[i].text = part < parts.length ? parts[part].toLowerCase() : '';
      part++;
    }
    setState(() {});
  }

  /// One word input with a reserved helper line and an ARIA-invalid state.
  Widget _wordField(
    BuildContext context,
    AppLocalizations l10n,
    int index,
    MnemonicValidation validation,
  ) {
    final invalid =
        validation.words.length > index &&
        validation.words[index] == MnemonicWordStatus.unknown;
    return Semantics(
      validationResult: invalid
          ? SemanticsValidationResult.invalid
          : SemanticsValidationResult.none,
      child: TextField(
        key: ValueKey<String>('recovery-key-word-$index'),
        controller: _words[index],
        focusNode: _focus[index],
        enabled: !_busy,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: index == mnemonicWordCount - 1
            ? TextInputAction.done
            : TextInputAction.next,
        onChanged: (_) => _onWordChanged(index),
        onSubmitted: (_) {
          if (index == mnemonicWordCount - 1) {
            if (!_busy) _submit();
          } else {
            _focus[index + 1].requestFocus();
          }
        },
        decoration: InputDecoration(
          labelText: l10n.accountRecoveryEntryWordHint(index + 1),
          // Keep the helper/error line reserved so an error does not move
          // the rows or the action row below.
          helperText: invalid ? null : ' ',
          errorText: invalid ? l10n.accountRecoveryEntryInvalidWord : null,
        ),
      ),
    );
  }
}
