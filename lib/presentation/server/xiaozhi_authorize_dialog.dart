/// The "Authorize Xiaozhi device…" dialog.
///
/// Two independent credentials identify the same pending device: the six-digit
/// activation code and the MAC address. The pressed button *is* the credential
/// choice, so exactly one field is validated and sent and the other is ignored.
/// The server's `DEVICE_NOT_FOUND` (404) is deliberately collapsed into one
/// message: the app never enumerates who a device belongs to.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../server/server_config_sync.dart';
import '../../server/server_models.dart';
import '../../tools/http_client.dart';
import '../l10n/l10n.dart';
import 'server_connection.dart';
import 'voice_recognition_prompt.dart';

/// Normalized MAC shape (`xx:xx:xx:xx:xx:xx`, lowercase hex).
final RegExp _macPattern = RegExp(r'^[0-9a-f]{2}(:[0-9a-f]{2}){5}$');

/// Six decimal digits (activation code or share code).
final RegExp _codePattern = RegExp(r'^[0-9]{6}$');

/// The credential a submit action sends; the pressed button chooses it.
enum _CredentialMode { code, shareCode, mac }

/// Opens the authorize dialog.
///
/// [onBound] runs after a successful bind so the caller can refresh an open
/// device list. [serverConfigSync]/[serverConfigContent] enable the
/// recognition prompt after adding a shared device; [onOpenSpeakers] and
/// [onOpenRecognitionSettings] are exposed as prompt links.
Future<void> showXiaozhiAuthorizeDialog(
  BuildContext context, {
  required Uri? origin,
  required ServerTokenProvider tokenProvider,
  required HttpClientPort httpClient,
  ServerTokenRefresher? tokenRefresher,
  VoidCallback? onBound,
  ServerConfigSync? serverConfigSync,
  Map<String, Object?> Function()? serverConfigContent,
  VoidCallback? onOpenSpeakers,
  VoidCallback? onOpenRecognitionSettings,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) => XiaozhiAuthorizeDialog(
    origin: origin,
    tokenProvider: tokenProvider,
    httpClient: httpClient,
    tokenRefresher: tokenRefresher,
    onBound: onBound,
    serverConfigSync: serverConfigSync,
    serverConfigContent: serverConfigContent,
    onOpenSpeakers: onOpenSpeakers,
    onOpenRecognitionSettings: onOpenRecognitionSettings,
  ),
);

/// Modal dialog that binds a pending device by activation code or by MAC.
class XiaozhiAuthorizeDialog extends StatefulWidget {
  /// Creates the dialog.
  const XiaozhiAuthorizeDialog({
    super.key,
    required this.origin,
    required this.tokenProvider,
    required this.httpClient,
    this.tokenRefresher,
    this.onBound,
    this.serverConfigSync,
    this.serverConfigContent,
    this.onOpenSpeakers,
    this.onOpenRecognitionSettings,
  });

  /// Resolved server origin, or `null` when no server is configured.
  final Uri? origin;

  /// Current account API token supplier.
  final ServerTokenProvider tokenProvider;

  /// Shared application HTTP transport.
  final HttpClientPort httpClient;

  /// Refreshes an expired API token after an `unauthorized` response.
  final ServerTokenRefresher? tokenRefresher;

  /// Called after a successful bind.
  final VoidCallback? onBound;

  /// Syncer used by the "enable recognition" prompt; `null` hides the prompt.
  final ServerConfigSync? serverConfigSync;

  /// Supplies the synced server config content for the recognition check.
  final Map<String, Object?> Function()? serverConfigContent;

  /// Opens the speakers screen from the recipient recognition prompt.
  final VoidCallback? onOpenSpeakers;

  /// Opens the recognition settings from the recipient recognition prompt.
  final VoidCallback? onOpenRecognitionSettings;

  @override
  State<XiaozhiAuthorizeDialog> createState() => _XiaozhiAuthorizeDialogState();
}

class _XiaozhiAuthorizeDialogState extends State<XiaozhiAuthorizeDialog> {
  final TextEditingController _codeController = TextEditingController();
  final TextEditingController _macController = TextEditingController();
  bool _busy = false;
  bool _success = false;
  String? _codeError;
  String? _macError;
  String? _errorTitle;
  String? _errorDetail;
  String? _errorKey;

  @override
  void dispose() {
    _codeController.dispose();
    _macController.dispose();
    super.dispose();
  }

  Future<void> _submit(_CredentialMode mode) async {
    if (_busy || _success) return;
    final l10n = aiuiL10n(context);
    final byMac = mode == _CredentialMode.mac;
    final credential = byMac
        ? _macController.text.trim().toLowerCase()
        : _codeController.text.trim();
    final valid = byMac
        ? _macPattern.hasMatch(credential)
        : _codePattern.hasMatch(credential);
    if (!valid) {
      setState(() {
        _codeError = byMac ? null : l10n.serverAuthorizeInvalidCode;
        _macError = byMac ? l10n.serverAuthorizeInvalidMac : null;
        _errorTitle = null;
        _errorDetail = null;
        _errorKey = null;
      });
      return;
    }
    final client = resolveXiaozhiServerClient(
      origin: widget.origin,
      tokenProvider: widget.tokenProvider,
      httpClient: widget.httpClient,
    );
    if (client == null) {
      setState(() {
        _errorTitle = l10n.serverDevicesNoServerHint;
        _errorDetail = null;
        _errorKey = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _codeError = null;
      _macError = null;
      _errorTitle = null;
      _errorDetail = null;
      _errorKey = null;
    });
    try {
      final result = await xiaozhiRequest<XiaozhiBindResult>(
        client: client,
        origin: widget.origin,
        tokenRefresher: widget.tokenRefresher,
        httpClient: widget.httpClient,
        request: (client) => client.bindDevice(
          code: mode == _CredentialMode.code ? credential : null,
          mac: mode == _CredentialMode.mac ? credential : null,
          shareCode: mode == _CredentialMode.shareCode ? credential : null,
        ),
      );
      if (!mounted) return;
      setState(() {
        _busy = false;
        _success = true;
      });
      widget.onBound?.call();
      if (result.shared) {
        await maybeShowRecipientRecognitionPrompt(
          context,
          serverConfigContent: widget.serverConfigContent,
          serverConfigSync: widget.serverConfigSync,
          onOpenSpeakers: widget.onOpenSpeakers,
          onOpenRecognitionSettings: widget.onOpenRecognitionSettings,
        );
      }
    } on AiuiServerException catch (error) {
      if (!mounted) return;
      final notFound =
          error.code == 'DEVICE_NOT_FOUND' || error.statusCode == 404;
      final invalid =
          error.code == 'VALIDATION_ERROR' || error.statusCode == 422;
      final failure = describeXiaozhiFailure(l10n, error);
      setState(() {
        _busy = false;
        if (invalid) {
          _errorTitle = l10n.serverAuthorizeInvalidInput;
          _errorDetail = null;
          _errorKey = 'xiaozhi-authorize-invalid';
        } else if (notFound) {
          _errorTitle = l10n.serverAuthorizeNotFound;
          _errorDetail = null;
          _errorKey = 'xiaozhi-authorize-notfound';
        } else {
          _errorTitle = failure.title;
          _errorDetail = failure.detail;
          _errorKey = null;
        }
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final clientAvailable =
        resolveXiaozhiServerClient(
          origin: widget.origin,
          tokenProvider: widget.tokenProvider,
          httpClient: widget.httpClient,
        ) !=
        null;
    return AlertDialog(
      key: const Key('xiaozhi-authorize-dialog'),
      title: Text(l10n.serverAuthorizeTitle),
      content: _content(context, l10n, clientAvailable),
      actions: _success
          ? <Widget>[
              TextButton(
                key: const Key('xiaozhi-authorize-close'),
                onPressed: () => Navigator.of(context).pop(),
                child: Text(l10n.actionClose),
              ),
            ]
          : <Widget>[
              TextButton(
                key: const Key('xiaozhi-authorize-cancel'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(l10n.actionCancel),
              ),
              FilledButton(
                key: const Key('xiaozhi-authorize-code'),
                onPressed: _busy || !clientAvailable
                    ? null
                    : () => _submit(_CredentialMode.code),
                child: Text(l10n.serverAuthorizeCodeAction),
              ),
              FilledButton(
                key: const Key('xiaozhi-authorize-share'),
                onPressed: _busy || !clientAvailable
                    ? null
                    : () => _submit(_CredentialMode.shareCode),
                child: Text(l10n.serverAuthorizeShareAction),
              ),
              FilledButton(
                key: const Key('xiaozhi-authorize-mac'),
                onPressed: _busy || !clientAvailable
                    ? null
                    : () => _submit(_CredentialMode.mac),
                child: Text(l10n.serverAuthorizeMacAction),
              ),
            ],
    );
  }

  Widget _content(
    BuildContext context,
    AppLocalizations l10n,
    bool clientAvailable,
  ) {
    if (!clientAvailable) {
      return Text(
        l10n.serverDevicesNoServerHint,
        key: const Key('xiaozhi-authorize-no-server'),
      );
    }
    if (_success) {
      return Text(
        l10n.serverAuthorizeSuccess,
        key: const Key('xiaozhi-authorize-success'),
      );
    }
    final detailStyle = Theme.of(context).textTheme.bodySmall
        ?.copyWith(color: Theme.of(context).colorScheme.error);
    return SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: <Widget>[
          TextField(
            key: const Key('xiaozhi-code'),
            controller: _codeController,
            autofocus: true,
            enabled: !_busy,
            keyboardType: TextInputType.number,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.serverAuthorizeCodeLabel,
              hintText: l10n.serverAuthorizeCodeHint,
              errorText: _codeError,
            ),
            onSubmitted: (_) => _submit(_CredentialMode.code),
          ),
          const SizedBox(height: 12),
          TextField(
            key: const Key('xiaozhi-mac'),
            controller: _macController,
            enabled: !_busy,
            keyboardType: TextInputType.text,
            textInputAction: TextInputAction.done,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l10n.serverAuthorizeMacLabel,
              hintText: l10n.serverAuthorizeMacHint,
              errorText: _macError,
            ),
            onSubmitted: (_) => _submit(_CredentialMode.mac),
          ),
          if (_errorTitle case final title?) ...<Widget>[
            const SizedBox(height: 12),
            Text(
              title,
              key: Key(_errorKey ?? 'xiaozhi-authorize-error'),
              style: detailStyle,
            ),
            if (_errorDetail case final detail?)
              Text(
                detail,
                key: const Key('xiaozhi-authorize-error-detail'),
                style: Theme.of(context).textTheme.labelSmall,
              ),
          ],
        ],
      ),
    );
  }
}
