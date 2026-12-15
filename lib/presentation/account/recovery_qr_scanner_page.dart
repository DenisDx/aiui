/// Full-screen scanner for recovery-key QR codes (proposal T19).
///
/// The route pops with the validated 12 words; invalid codes show a transient
/// message and keep the camera running. A QR code can also be decoded from a
/// picked image file, which also works where the camera is unavailable. The
/// scanned phrase is never logged.
library;

import 'dart:async';
import 'dart:typed_data';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../l10n/l10n.dart';
import '../theme/aiui_tokens.dart';
import 'recovery_qr.dart';
import 'recovery_qr_image.dart';

/// Picks an image and returns its encoded bytes, or `null` when cancelled.
typedef RecoveryQrPickImage = Future<Uint8List?> Function();

/// Decodes the raw QR payload text from image bytes, or `null` when none.
typedef RecoveryQrDecodeImage = String? Function(Uint8List bytes);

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
  ///
  /// [pickImage] and [decodeImage] override the platform picker and the
  /// pure-Dart image decoder for tests.
  const RecoveryQrScannerPage({super.key, this.pickImage, this.decodeImage});

  /// Image picker override, or `null` for the platform gallery picker.
  final RecoveryQrPickImage? pickImage;

  /// Image decoder override, or `null` for [decodeRecoveryQrImage].
  final RecoveryQrDecodeImage? decodeImage;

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
  bool _picking = false;

  @override
  void dispose() {
    unawaited(_controller.dispose());
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_closing) return;
    final raw = _firstRawValue(capture);
    if (raw == null) return;
    _handleRawValue(raw);
  }

  /// Picks an image file, decodes its QR payload and feeds it to the shared
  /// validation/close path. Undecodable images report the invalid message.
  Future<void> _pickImageFile() async {
    if (_closing || _picking) return;
    _picking = true;
    try {
      final bytes = await (widget.pickImage ?? _pickImageBytes)();
      if (!mounted || bytes == null || _closing) return;
      final raw = (widget.decodeImage ?? decodeRecoveryQrImage)(bytes);
      if (!mounted || _closing) return;
      if (raw == null) {
        _showInvalid();
        return;
      }
      _handleRawValue(raw);
    } on Object {
      if (!mounted || _closing) return;
      _showInvalid();
    } finally {
      _picking = false;
    }
  }

  Future<Uint8List?> _pickImageBytes() async {
    final file = await ImagePicker().pickImage(source: ImageSource.gallery);
    return file?.readAsBytes();
  }

  /// Validates [raw], pops with the words on a valid key, or reports an invalid
  /// value. Shared by the camera and image-file paths.
  void _handleRawValue(String raw) {
    if (_closing || raw == _lastRawValue) return;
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
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                Text(
                  l10n.recoveryQrScanHint,
                  key: const Key('recovery-qr-scanner-hint'),
                  textAlign: TextAlign.center,
                ),
                SizedBox(height: tokens.spacing.small),
                OutlinedButton.icon(
                  key: const Key('recovery-qr-scanner-pick-file'),
                  onPressed: _pickImageFile,
                  icon: const Icon(Icons.image_outlined),
                  label: Text(l10n.recoveryQrPickImage),
                ),
              ],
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
