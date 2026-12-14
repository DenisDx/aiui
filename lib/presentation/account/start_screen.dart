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
              if (widget.onLoadConfig != null) ...<Widget>[
                SizedBox(height: tokens.spacing.small),
                OutlinedButton(
                  key: const Key('start-screen-load-config'),
                  onPressed: widget.onLoadConfig,
                  child: Align(
                    alignment: AlignmentDirectional.centerStart,
                    widthFactor: 1,
                    child: Text(
                      l10n.accountStartLoadConfig,
                      textAlign: TextAlign.start,
                    ),
                  ),
                ),
              ],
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
