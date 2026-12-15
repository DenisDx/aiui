// Unit tests for the recovery-key QR payload helpers (proposal T19).

import 'dart:typed_data';

import 'package:aiui/presentation/account/recovery_qr.dart';
import 'package:aiui/presentation/account/recovery_qr_image.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

const List<String> _referenceWords = <String>[
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'abandon',
  'about',
];

void main() {
  group('recoveryQrData', () {
    test('is the canonical space-joined phrase', () {
      expect(recoveryQrData(_referenceWords), _referenceWords.join(' '));
    });
  });

  group('recoveryQrWords', () {
    test('round-trips the phrase encoded by recoveryQrData', () {
      final data = recoveryQrData(_referenceWords);
      expect(recoveryQrWords(data), _referenceWords);
    });

    test('normalizes surrounding and repeated whitespace', () {
      final padded = '  ${_referenceWords.join('\t')} \n';
      expect(recoveryQrWords(padded), _referenceWords);
    });

    test('rejects a non-12-word phrase', () {
      expect(recoveryQrWords('abandon abandon'), isNull);
      expect(recoveryQrWords(_referenceWords.sublist(0, 11).join(' ')), isNull);
    });

    test('rejects a wrong checksum', () {
      final wrong = List<String>.filled(12, 'abandon');
      expect(recoveryQrWords(wrong.join(' ')), isNull);
    });

    test('rejects a non-mnemonic string', () {
      expect(recoveryQrWords('https://example.test/recovery'), isNull);
      expect(recoveryQrWords(''), isNull);
    });
  });

  group('decodeRecoveryQrImage', () {
    test('decodes a QR code image into its payload', () {
      final png = _qrPng(_referenceWords.join(' '));
      expect(decodeRecoveryQrImage(png), _referenceWords.join(' '));
    });

    test('returns null for non-image bytes and a code-free image', () {
      expect(
        decodeRecoveryQrImage(Uint8List.fromList(<int>[1, 2, 3])),
        isNull,
      );
      final blank = img.Image(width: 64, height: 64);
      img.fill(blank, color: img.ColorRgb8(255, 255, 255));
      expect(decodeRecoveryQrImage(img.encodePng(blank)), isNull);
    });
  });
}

/// Renders [text] as a QR PNG with a quiet zone, for the decoder test.
Uint8List _qrPng(String text) {
  final matrix = Encoder.encode(text, ErrorCorrectionLevel.m).matrix!;
  const scale = 8;
  const quiet = 4;
  final size = (matrix.width + 2 * quiet) * scale;
  final image = img.Image(width: size, height: size, numChannels: 3);
  for (var y = 0; y < size; y++) {
    for (var x = 0; x < size; x++) {
      image.setPixelRgb(x, y, 255, 255, 255);
    }
  }
  for (var y = 0; y < matrix.height; y++) {
    for (var x = 0; x < matrix.width; x++) {
      if (matrix.get(x, y) != 1) continue;
      final left = (x + quiet) * scale;
      final top = (y + quiet) * scale;
      for (var dy = 0; dy < scale; dy++) {
        for (var dx = 0; dx < scale; dx++) {
          image.setPixelRgb(left + dx, top + dy, 0, 0, 0);
        }
      }
    }
  }
  return img.encodePng(image);
}
