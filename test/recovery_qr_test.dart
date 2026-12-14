// Unit tests for the recovery-key QR payload helpers (proposal T19).

import 'package:aiui/presentation/account/recovery_qr.dart';
import 'package:flutter_test/flutter_test.dart';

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
}
