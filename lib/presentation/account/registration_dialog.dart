/// Server registration (e-mail) window (proposal T4).
///
/// The dialog drives `AccountSession.register(email)` and renders every
/// documented outcome: `EMAIL_SENT`, `REGISTRATION_REQUIRED`,
/// `CONFIRM_REGISTRATION`/`WAIT_TO_CHANGE_EMAIL` with `wait_seconds`, and typed
/// failures such as `RATE_LIMITED` (with `retry_after`) and `EMAIL_KNOWN`.
/// Text mapping lives in [accountExchangeMessage], so the same server code is
/// explained identically elsewhere.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart' show SemanticsValidationResult;

import '../../auth/account_session.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'account_messages.dart';
import 'account_warning.dart';
import 'language_switcher_button.dart';

/// Modal e-mail registration dialog.
class RegistrationDialog extends StatefulWidget {
  /// Creates the dialog.
  const RegistrationDialog({
    super.key,
    required this.session,
    required this.onClose,
    this.onSelectLocale,
  });

  /// Account session that performs the registration.
  final AccountSession session;

  /// Closes the dialog.
  final VoidCallback onClose;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  State<RegistrationDialog> createState() => _RegistrationDialogState();
}

class _RegistrationDialogState extends State<RegistrationDialog> {
  final TextEditingController _email = TextEditingController();
  String? _localError;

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
    await widget.session.register(email);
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
        final active = widget.session.state == AccountState.active;
        final message =
            serverMessage ?? (active ? l10n.accountAuthActive : null);
        final isError =
            _localError != null || accountExchangeFailed(widget.session);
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
                  Row(
                    children: <Widget>[
                      Expanded(
                        child: Text(
                          l10n.accountRegisterTitle,
                          style: Theme.of(context).textTheme.titleLarge,
                        ),
                      ),
                      if (widget.onSelectLocale != null)
                        LanguageSwitcherButton(
                          key: const Key('registration-dialog-language'),
                          onSelectLocale: widget.onSelectLocale,
                        ),
                      IconButton(
                        key: const Key('registration-dialog-close-icon'),
                        tooltip: l10n.actionClose,
                        icon: const Icon(Icons.close),
                        onPressed: widget.onClose,
                      ),
                    ],
                  ),
                  SizedBox(height: tokens.spacing.medium),
                  Text(l10n.accountRegisterExplanation),
                  SizedBox(height: tokens.spacing.small),
                  AccountWarningBox(message: l10n.accountRegisterWarning),
                  SizedBox(height: tokens.spacing.medium),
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
                      child: Text(
                        message,
                        key: const Key('registration-dialog-message'),
                        style: TextStyle(
                          color: isError
                              ? tokens.palette.error
                              : tokens.palette.onSurfaceVariant,
                        ),
                      ),
                    ),
                  ],
                  SizedBox(height: tokens.spacing.large),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: <Widget>[
                      TextButton(
                        key: const Key('registration-dialog-cancel'),
                        onPressed: widget.onClose,
                        child: Text(l10n.actionClose),
                      ),
                      SizedBox(width: tokens.spacing.small),
                      FilledButton(
                        key: const Key('registration-dialog-submit'),
                        onPressed: busy || active ? null : _submit,
                        child: Text(l10n.accountRegisterSubmit),
                      ),
                    ],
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
