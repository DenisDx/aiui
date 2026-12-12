/// The "Authorize Xiaozhi device…" dialog.
///
/// One MAC field; the value is trimmed and lowercased before it is sent. The
/// server's `DEVICE_NOT_FOUND` (404) is deliberately collapsed into one message:
/// the app never enumerates who a device belongs to.
library;

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../server/server_models.dart';
import '../../tools/http_client.dart';
import '../l10n/l10n.dart';
import 'server_connection.dart';

/// Normalized MAC shape (`xx:xx:xx:xx:xx:xx`, lowercase hex).
final RegExp _macPattern = RegExp(r'^[0-9a-f]{2}(:[0-9a-f]{2}){5}$');

/// Opens the authorize dialog.
///
/// [onBound] runs after a successful bind so the caller can refresh an open
/// device list.
Future<void> showXiaozhiAuthorizeDialog(
  BuildContext context, {
  required Uri? origin,
  required ServerTokenProvider tokenProvider,
  required HttpClientPort httpClient,
  VoidCallback? onBound,
}) => showDialog<void>(
  context: context,
  builder: (dialogContext) => XiaozhiAuthorizeDialog(
    origin: origin,
    tokenProvider: tokenProvider,
    httpClient: httpClient,
    onBound: onBound,
  ),
);

/// Modal dialog that binds a pending device by MAC.
class XiaozhiAuthorizeDialog extends StatefulWidget {
  /// Creates the dialog.
  const XiaozhiAuthorizeDialog({
    super.key,
    required this.origin,
    required this.tokenProvider,
    required this.httpClient,
    this.onBound,
  });

  /// Resolved server origin, or `null` when no server is configured.
  final Uri? origin;

  /// Current account API token supplier.
  final ServerTokenProvider tokenProvider;

  /// Shared application HTTP transport.
  final HttpClientPort httpClient;

  /// Called after a successful bind.
  final VoidCallback? onBound;

  @override
  State<XiaozhiAuthorizeDialog> createState() => _XiaozhiAuthorizeDialogState();
}

class _XiaozhiAuthorizeDialogState extends State<XiaozhiAuthorizeDialog> {
  final TextEditingController _controller = TextEditingController();
  bool _busy = false;
  bool _success = false;
  String? _errorTitle;
  String? _errorDetail;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_busy || _success) return;
    final l10n = aiuiL10n(context);
    final mac = _controller.text.trim().toLowerCase();
    if (!_macPattern.hasMatch(mac)) {
      setState(() {
        _errorTitle = l10n.serverAuthorizeInvalidMac;
        _errorDetail = null;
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
      });
      return;
    }
    setState(() {
      _busy = true;
      _errorTitle = null;
      _errorDetail = null;
    });
    try {
      await client.bindDevice(mac);
      if (!mounted) return;
      setState(() {
        _busy = false;
        _success = true;
      });
      widget.onBound?.call();
    } on AiuiServerException catch (error) {
      if (!mounted) return;
      final notFound =
          error.code == 'DEVICE_NOT_FOUND' || error.statusCode == 404;
      final failure = describeXiaozhiFailure(l10n, error);
      setState(() {
        _busy = false;
        _errorTitle = notFound ? l10n.serverAuthorizeNotFound : failure.title;
        _errorDetail = notFound ? null : failure.detail;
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
                key: const Key('xiaozhi-authorize-submit'),
                onPressed: _busy || !clientAvailable ? null : _submit,
                child: Text(l10n.serverAuthorizeAction),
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
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        TextField(
          key: const Key('xiaozhi-authorize-mac'),
          controller: _controller,
          autofocus: true,
          enabled: !_busy,
          keyboardType: TextInputType.text,
          textInputAction: TextInputAction.done,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: l10n.serverAuthorizeMacLabel,
            hintText: l10n.serverAuthorizeMacHint,
          ),
          onSubmitted: (_) => _submit(),
        ),
        if (_errorTitle case final title?) ...<Widget>[
          const SizedBox(height: 12),
          Text(
            title,
            key: const Key('xiaozhi-authorize-error'),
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
    );
  }
}
