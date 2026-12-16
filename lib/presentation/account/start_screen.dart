/// "No recovery key" start screen (proposal T4, UX per SPEC §14).
///
/// The screen is modal and closable: it offers creating a new recovery key or
/// entering an existing one, and loading a saved configuration from a file. It
/// creates nothing by itself — closing it stores no key and generates no words.
///
/// The screen hides itself when a recovery key is already available either in
/// the session or in the recovery-key store, so a host can mount it
/// unconditionally (for example inside `showDialog`); [StartScreen.onHidden]
/// lets that host pop the now-empty route.
library;

import 'package:flutter/gestures.dart' show TapGestureRecognizer;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../auth/account_session.dart';
import '../../auth/recovery_key_store.dart';
import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'dialog_header.dart';

/// Modal start screen shown when no recovery key is configured.
class StartScreen extends StatefulWidget {
  /// Creates the start screen.
  const StartScreen({
    super.key,
    required this.session,
    required this.store,
    required this.onClose,
    this.allowWithKey = false,
    this.onNewUser,
    this.onEnterRecoveryKey,
    this.onScanQr,
    this.onLoadConfig,
    this.onHidden,
    this.onSelectLocale,
  });

  /// Account state used to gate the screen.
  final AccountSession session;

  /// Recovery-key store checked for an already saved phrase.
  final RecoveryKeyStore store;

  /// Closes the modal without creating a key.
  final VoidCallback onClose;

  /// Keeps the screen visible even when a key already exists.
  ///
  /// The shell uses this during onboarding so cancelling the registration step
  /// returns to this screen (the previous step) after the key was generated
  /// silently.
  final bool allowWithKey;

  /// Starts the new-user flow.
  final VoidCallback? onNewUser;

  /// Opens the 12-word entry flow.
  final VoidCallback? onEnterRecoveryKey;

  /// Scans a recovery-key QR code; `null` hides the scan button.
  final VoidCallback? onScanQr;

  /// Opens the saved-configuration file dialog (wired by the host).
  final VoidCallback? onLoadConfig;

  /// Invoked when the screen determines it must not be shown because a
  /// recovery key exists (in the session or in the store). A host that mounted
  /// this widget inside a dialog route can use it to pop the route.
  final VoidCallback? onHidden;

  /// Receives a selected UI language tag; `null` hides the switcher.
  final ValueChanged<String>? onSelectLocale;

  @override
  State<StartScreen> createState() => _StartScreenState();
}

class _StartScreenState extends State<StartScreen> {
  bool _checking = true;
  bool _storedKey = false;
  bool _hiddenReported = false;

  @override
  void initState() {
    super.initState();
    widget.session.addListener(_onSessionChanged);
    _checkStoredKey();
  }

  @override
  void dispose() {
    widget.session.removeListener(_onSessionChanged);
    super.dispose();
  }

  void _onSessionChanged() {
    if (mounted) setState(() {});
  }

  Future<void> _checkStoredKey() async {
    var stored = false;
    try {
      stored = await widget.store.isConfigured;
    } on Object {
      // An unreadable store must not block the choices; the two primary
      // actions stay available and the store errors are surfaced by them.
      stored = false;
    }
    if (!mounted) return;
    setState(() {
      _storedKey = stored;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.allowWithKey) {
      if (_checking) return const SizedBox.shrink();
      if (widget.session.hasRecoveryKey || _storedKey) {
        if (!_hiddenReported) {
          _hiddenReported = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) widget.onHidden?.call();
          });
        }
        return const SizedBox.shrink();
      }
    }
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final gap = SizedBox(height: tokens.spacing.medium);
    return Dialog(
      key: const Key('start-screen'),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 520),
        child: SingleChildScrollView(
          padding: EdgeInsets.all(tokens.spacing.large),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: <Widget>[
              DialogHeader(
                title: l10n.accountStartTitle,
                onSelectLocale: widget.onSelectLocale,
                helpTitle: l10n.helpNewUserTitle,
                helpBody: l10n.helpRecoveryKeyBody,
                languageKey: const Key('start-screen-language'),
                helpKey: const Key('start-screen-help'),
                closeKey: const Key('start-screen-close'),
                onClose: widget.onClose,
              ),
              gap,
              Text(l10n.accountStartNewDeviceMessage),
              gap,
              _StartScreenLinkText(
                key: const Key('start-screen-load-config-link'),
                prefix: l10n.accountStartLoadConfigPrefix,
                link: l10n.accountStartLoadConfigLink,
                suffix: l10n.accountStartLoadConfigSuffix,
                onTap: widget.onLoadConfig,
              ),
              gap,
              Text(
                l10n.accountStartReuseEmailNote,
                key: const Key('start-screen-reuse-email-note'),
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.palette.onSurfaceVariant),
              ),
              gap,
              FilledButton(
                key: const Key('start-screen-new-user'),
                onPressed: widget.onNewUser,
                child: Text(l10n.accountStartNewUser),
              ),
              SizedBox(height: tokens.spacing.small),
              Row(
                children: <Widget>[
                  Expanded(
                    child: FilledButton.tonal(
                      key: const Key('start-screen-enter-key'),
                      onPressed: widget.onEnterRecoveryKey,
                      child: Text(l10n.accountStartEnterKey),
                    ),
                  ),
                  if (widget.onScanQr != null) ...<Widget>[
                    SizedBox(width: tokens.spacing.small),
                    IconButton.filled(
                      key: const Key('start-screen-scan-qr'),
                      tooltip: l10n.recoveryQrScan,
                      onPressed: widget.onScanQr,
                      icon: const Icon(Icons.qr_code_scanner),
                    ),
                  ],
                ],
              ),
              gap,
              Divider(color: tokens.palette.outline.withValues(alpha: 0.5)),
              SizedBox(height: tokens.spacing.small),
              // Deferred: recovering the account from the server by deleting
              // the data on old devices is not implemented yet. The wording is
              // rendered as plain non-interactive text with the standard
              // readable foreground colour (a disabled button paints below the
              // contrast minimum) and the note stays visually subordinate.
              Text(
                l10n.accountStartRecoverFromServer,
                key: const Key('start-screen-recover-from-server'),
                style: Theme.of(context).textTheme.bodyMedium
                    ?.copyWith(color: tokens.palette.onSurfaceVariant),
              ),
              SizedBox(height: tokens.spacing.extraSmall),
              Text(
                l10n.accountStartRecoverFromServerUnavailable,
                style: Theme.of(context).textTheme.bodySmall
                    ?.copyWith(color: tokens.palette.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Sentence whose `link` segment is tappable when [onTap] is set.
class _StartScreenLinkText extends StatefulWidget {
  const _StartScreenLinkText({
    super.key,
    required this.prefix,
    required this.link,
    required this.suffix,
    required this.onTap,
  });

  final String prefix;
  final String link;
  final String suffix;
  final VoidCallback? onTap;

  @override
  State<_StartScreenLinkText> createState() => _StartScreenLinkTextState();
}

class _StartScreenLinkTextState extends State<_StartScreenLinkText> {
  TapGestureRecognizer? _recognizer;

  @override
  void initState() {
    super.initState();
    _syncRecognizer();
  }

  @override
  void didUpdateWidget(_StartScreenLinkText oldWidget) {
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
    );
  }
}
