/// Full-screen camera scanner for recovery-key QR codes (proposal T19).
///
/// The route pops with the validated 12 words; invalid codes show a transient
/// message and keep the camera running. The scanned phrase is never logged.
library;

import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'recovery_qr.dart';

/// Pushes [RecoveryQrScannerPage] and returns the scanned words, if any.
Future<List<String>?> scanRecoveryQrCode(BuildContext context) {
  return Navigator.of(context).push<List<String>>(
    MaterialPageRoute<List<String>>(
      fullscreenDialog: true,
      builder: (_) => const RecoveryQrScannerPage(),
    ),
  );
}

/// Camera view that decodes a recovery-key QR code.
class RecoveryQrScannerPage extends StatefulWidget {
  /// Creates the scanner page.
  const RecoveryQrScannerPage({super.key});

  @override
  State<RecoveryQrScannerPage> createState() => _RecoveryQrScannerPageState();
}

class _RecoveryQrScannerPageState extends State<RecoveryQrScannerPage> {
  /// How long the same raw value is ignored after a rejected scan.
  static const Duration _repeatGuard = Duration(seconds: 2);

  final MobileScannerController _controller = MobileScannerController(
    formats: const <BarcodeFormat>[BarcodeFormat.qrCode],
  );

  /// Last raw value handled, used to avoid reacting to the same code on every
  /// camera frame.
  String? _lastRawValue;
  bool _closing = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_closing) return;
    final raw = _firstRawValue(capture);
    if (raw == null || raw == _lastRawValue) return;
    _lastRawValue = raw;

    final words = recoveryQrWords(raw);
    if (words == null) {
      _showInvalid();
      // Allow the same code to be retried after the message disappears.
      unawaited(
        Future<void>.delayed(_repeatGuard, () {
          if (mounted && !_closing) _lastRawValue = null;
        }),
      );
      return;
    }

    _closing = true;
    Navigator.of(context).pop(words);
  }

  String? _firstRawValue(BarcodeCapture capture) {
    for (final barcode in capture.barcodes) {
      final value = barcode.rawValue;
      if (value != null && value.isNotEmpty) return value;
    }
    return null;
  }

  void _showInvalid() {
    if (!mounted) return;
    final l10n = aiuiL10n(context);
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(l10n.recoveryQrInvalid)));
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    return Scaffold(
      key: const Key('recovery-qr-scanner'),
      appBar: AppBar(
        title: Text(l10n.recoveryQrScanTitle),
        leading: IconButton(
          key: const Key('recovery-qr-scanner-close'),
          tooltip: l10n.actionClose,
          icon: const Icon(Icons.close),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
      ),
      body: Column(
        children: <Widget>[
          Expanded(
            child: MobileScanner(
              key: const Key('recovery-qr-scanner-camera'),
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error) =>
                  _CameraUnavailable(message: l10n.recoveryQrCameraUnavailable),
            ),
          ),
          Container(
            width: double.infinity,
            color: tokens.palette.surfaceVariant,
            padding: EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Text(
              l10n.recoveryQrScanHint,
              key: const Key('recovery-qr-scanner-hint'),
              textAlign: TextAlign.center,
            ),
          ),
        ],
      ),
    );
  }
}

class _CameraUnavailable extends StatelessWidget {
  const _CameraUnavailable({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: <Widget>[
            const Icon(Icons.videocam_off_outlined, size: 48),
            const SizedBox(height: 12),
            Text(message, textAlign: TextAlign.center),
            const SizedBox(height: 12),
            TextButton(
              key: const Key('recovery-qr-scanner-error-close'),
              onPressed: () => Navigator.of(context).maybePop(),
              child: Text(aiuiL10n(context).actionClose),
            ),
          ],
        ),
      ),
    );
  }
}
