/// Server registration (e-mail) window (proposal T4).
///
/// The dialog drives `AccountSession.register(email)` and renders every
/// documented outcome: `EMAIL_SENT`, `REGISTRATION_REQUIRED`,
/// `CONFIRM_REGISTRATION`/`WAIT_TO_CHANGE_EMAIL` with `wait_seconds`, and typed
/// failures such as `RATE_LIMITED` (with `retry_after`) and `EMAIL_KNOWN`.
/// Text mapping lives in [accountExchangeMessage], so the same server code is
/// explained identically elsewhere.
library;

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsValidationResult;

import '../../auth/account_session.dart';
import '../../auth/auth_client.dart' show AuthErrorCodes, AuthOutcomeCode;
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_messages.dart';
import 'account_warning.dart';
import 'dialog_header.dart';

/// Modal e-mail registration dialog.
class RegistrationDialog extends StatefulWidget {
  /// Creates the dialog.
  const RegistrationDialog({
    super.key,
    required this.session,
    required this.onClose,
    this.onSelectLocale,
    this.onEnterRecoveryKey,
    this.onViewCurrentKey,
    this.onRegisterAttempt,
    this.onEmailSent,
    this.allowWhileRegistered = false,
    this.onboarding = false,
  });

  /// Account session that performs the registration.
  final AccountSession session;

  /// Closes the dialog.
  final VoidCallback onClose;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  /// Opens the recovery-key entry flow from the "enter your recovery key"
  /// link; `null` renders that wording as plain text.
  final VoidCallback? onEnterRecoveryKey;

  /// Opens the New Recovery Key window showing the current stored key.
  final VoidCallback? onViewCurrentKey;

  /// Called on the first register attempt of this dialog (the shell marks the
  /// session as past onboarding mode).
  final VoidCallback? onRegisterAttempt;

  /// Receives the registered address after an `EMAIL_SENT` outcome, so the host
  /// can replace this dialog with a confirmation window.
  ///
  /// When `null`, the inline [accountExchangeMessage] result stays visible.
  final ValueChanged<String>? onEmailSent;

  /// Keeps the form editable while the account is active.
  ///
  /// The re-registration flow starts from a registered account, so the active
  /// state must not lock the e-mail field there. Normal registration leaves
  /// this `false` and still prevents a second submit once a token is held.
  final bool allowWhileRegistered;

  /// Whether the dialog is the onboarding step before any registration attempt;
  /// enables the "view your current key" line.
  final bool onboarding;

  @override
  State<RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<RegistrationDialog> {
  final TextEditingController _email = TextEditingController();
  String? _localError;
  bool _attempted = false;

  @override
  void dispose() {
    _email.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final l10n = aiuiL10n(context);
    final email = _email.text.trim();
    if (email.isEmpty) {
      setState(() => _localError = l10n.accountRegisterEmailRequired);
      return;
    }
    if (!_looksLikeEmail(email)) {
      setState(() => _localError = l10n.accountRegisterEmailInvalid);
      return;
    }
    setState(() => _localError = null);
    if (!_attempted) {
      setState(() => _attempted = true);
      widget.onRegisterAttempt?.call();
    }
    await widget.session.register(email);
    if (!mounted) return;
    if (widget.session.lastOutcomeCode == AuthOutcomeCode.emailSent) {
      widget.onEmailSent?.call(email);
    }
  }

  static bool _looksLikeEmail(String value) {
    final at = value.indexOf('@');
    if (at <= 0 || at == value.length - 1) return false;
    final domain = value.substring(at + 1);
    return domain.contains('.') &&
        !domain.startsWith('.') &&
        !domain.endsWith('.');
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return ListenableBuilder(
      listenable: widget.session,
      builder: (context, _) {
        final busy = widget.session.busy;
        final serverMessage = accountExchangeMessage(l10n, widget.session);
        final active =
            widget.session.state == AccountState.active &&
            !widget.allowWhileRegistered;
        final message =
            serverMessage ?? (active ? l10n.accountAuthActive : null);
        final emailKnown =
            widget.session.lastError?.code == AuthErrorCodes.emailKnown;
        final isError =
            _localError != null || accountExchangeFailed(widget.session);
        final messageStyle = TextStyle(
          color: isError
              ? tokens.palette.error
              : tokens.palette.onSurfaceVariant,
        );
        final showViewKey = widget.onboarding && !_attempted;
        return Dialog(
          key: const Key('registration-dialog'),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: SingleChildScrollView(
              padding: EdgeInsets.all(tokens.spacing.large),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: <Widget>[
                  DialogHeader(
                    title: l10n.accountRegisterTitle,
                    showClose: false,
                    onClose: widget.onClose,
                    onSelectLocale: widget.onSelectLocale,
                    helpTitle: l10n.helpRegisterTitle,
                    helpBody: l10n.helpRegisterBody,
                    languageKey: const Key('registration-dialog-language'),
                    helpKey: const Key('registration-dialog-help'),
                    closeKey: const Key('registration-dialog-close-icon'),
                  ),
                  SizedBox(height: tokens.spacing.medium),
                  Text(l10n.accountRegisterExplanation),
                  SizedBox(height: tokens.spacing.small),
                  Semantics(
                    validationResult: _localError != null
                        ? SemanticsValidationResult.invalid
                        : SemanticsValidationResult.none,
                    child: TextField(
                      key: const Key('registration-dialog-email'),
                      controller: _email,
                      enabled: !busy && !active,
                      keyboardType: TextInputType.emailAddress,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.done,
                      onChanged: (_) {
                        if (_localError != null) {
                          setState(() => _localError = null);
                        }
                      },
                      onSubmitted: (_) {
                        if (!busy && !active) _submit();
                      },
                      decoration: InputDecoration(
                        labelText: l10n.accountRegisterEmailLabel,
                        errorText: _localError,
                      ),
                    ),
                  ),
                  if (message != null) ...<Widget>[
                    SizedBox(height: tokens.spacing.medium),
                    Semantics(
                      liveRegion: true,
                      child: emailKnown
                          ? _RecoveryKeyLinkText(
                              key: const Key('registration-dialog-message'),
                              prefix: l10n.accountAuthEmailKnownPrefix,
                              link: l10n.accountEnterRecoveryKeyLink,
                              suffix: l10n.accountAuthEmailKnownSuffix,
                              style: messageStyle,
                              onTap: widget.onEnterRecoveryKey,
                            )
                          : Text(
                              message,
                              key: const Key('registration-dialog-message'),
                              style: messageStyle,
                            ),
                    ),
                  ],
                  SizedBox(height: tokens.spacing.medium),
                  FilledButton(
                    key: const Key('registration-dialog-submit'),
                    onPressed: busy || active ? null : _submit,
                    child: Text(l10n.accountRegisterSubmit),
                  ),
                  SizedBox(height: tokens.spacing.medium),
                  AccountWarningBox.custom(
                    child: _RecoveryKeyLinkText(
                      key: const Key('registration-dialog-warning'),
                      prefix: l10n.accountRegisterWarningPrefix,
                      link: l10n.accountEnterRecoveryKeyLink,
                      suffix: l10n.accountRegisterWarningSuffix,
                      style: TextStyle(color: tokens.palette.warning),
                      onTap: widget.onEnterRecoveryKey,
                    ),
                  ),
                  if (showViewKey) ...<Widget>[
                    SizedBox(height: tokens.spacing.small),
                    _RecoveryKeyLinkText(
                      key: const Key('registration-dialog-view-key'),
                      prefix: l10n.accountRegisterViewKeyPrefix,
                      link: l10n.accountRegisterViewKeyLink,
                      suffix: l10n.accountRegisterViewKeySuffix,
                      style: TextStyle(color: tokens.palette.onSurfaceVariant),
                      onTap: widget.onViewCurrentKey,
                    ),
                  ],
                  SizedBox(height: tokens.spacing.medium),
                  OutlinedButton(
                    key: const Key('registration-dialog-cancel'),
                    onPressed: widget.onClose,
                    child: Text(l10n.actionCancel),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Warning/error sentence whose recovery-key wording is a tappable link.
///
/// The link span is underlined and accent-coloured while [onTap] is set; with
/// no callback the same wording renders as plain text, so a host that cannot
/// open the key-entry flow never shows a dead link.
class _RecoveryKeyLinkText extends StatefulWidget {
  /// Creates the sentence from [prefix] + [link] + [suffix].
  const _RecoveryKeyLinkText({
    super.key,
    required this.prefix,
    required this.link,
    required this.onTap,
    this.suffix = '',
    this.style,
  });

  /// Text before the link, including its trailing space.
  final String prefix;

  /// Link wording that opens the recovery-key entry flow.
  final String link;

  /// Text after the link, such as the closing punctuation.
  final String suffix;

  /// Opens the recovery-key entry flow; `null` renders plain text.
  final VoidCallback? onTap;

  /// Base text style; the link overrides colour and decoration.
  final TextStyle? style;

  @override
  State<_RecoveryKeyLinkText> createState() => _RecoveryKeyLinkTextState();
}

class _RecoveryKeyLinkTextState extends State<_RecoveryKeyLinkText> {
  TapGestureRecognizer? _recognizer;

  @override
  void initState() {
    super.initState();
    _syncRecognizer();
  }

  @override
  void didUpdateWidget(_RecoveryKeyLinkText oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.onTap != widget.onTap) _syncRecognizer();
  }

  @override
  void dispose() {
    _recognizer?.dispose();
    super.dispose();
  }

  void _syncRecognizer() {
    _recognizer?.dispose();
    _recognizer = widget.onTap == null
        ? null
        : (TapGestureRecognizer()..onTap = widget.onTap);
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
            style: _recognizer == null ? null : linkStyle,
            recognizer: _recognizer,
          ),
          TextSpan(text: widget.suffix),
        ],
      ),
      style: widget.style,
    );
  }
}
