import 'dart:math';
import 'dart:typed_data';

import 'package:aiui/auth/mnemonic.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_test_utils.dart';

const _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

void main() {
  group('generateMnemonic', () {
    test('produces 12 distinct-position words from the dictionary', () {
      final words = generateMnemonic(Random(42));
      expect(words.length, mnemonicWordCount);
      expect(words.every(isMnemonicWord), isTrue);
      expect(validateMnemonic(words).isValid, isTrue);
    });

    test('different entropy gives different phrases', () {
      expect(generateMnemonic(Random(1)), isNot(generateMnemonic(Random(2))));
    });
  });

  group('validateMnemonic', () {
    test('accepts the reference phrase', () {
      final validation = validateMnemonicPhrase(_referenceMnemonic);
      expect(validation.isComplete, isTrue);
      expect(validation.checksumValid, isTrue);
      expect(validation.isValid, isTrue);
      expect(
        validation.words.every((s) => s == MnemonicWordStatus.valid),
        isTrue,
      );
    });

    test('rejects a word outside the dictionary', () {
      final words = _referenceMnemonic.split(' ')..[3] = 'notaword';
      final validation = validateMnemonic(words);
      expect(validation.isComplete, isFalse);
      expect(validation.isValid, isFalse);
      expect(validation.words[3], MnemonicWordStatus.unknown);
    });

    test('reports partial input word by word', () {
      final validation = validateMnemonic(const <String>['abandon', 'zoo', '']);
      expect(validation.words, <MnemonicWordStatus>[
        MnemonicWordStatus.valid,
        MnemonicWordStatus.valid,
        MnemonicWordStatus.empty,
      ]);
      expect(validation.isComplete, isFalse);
    });

    test('rejects a dictionary phrase with a bad checksum', () {
      final allAbandon = List<String>.filled(12, 'abandon');
      final validation = validateMnemonic(allAbandon);
      expect(validation.isComplete, isTrue);
      expect(validation.checksumValid, isFalse);
      expect(validation.isValid, isFalse);
    });

    test('rejects an 11-word phrase', () {
      final words = _referenceMnemonic.split(' ')..removeLast();
      expect(validateMnemonic(words).isComplete, isFalse);
    });
  });

  group('entropy <-> mnemonic', () {
    test('round-trips 16 entropy bytes', () {
      final entropy = Uint8List.fromList(List<int>.generate(16, (i) => i));
      final words = entropyToMnemonic(entropy);
      expect(words.length, 12);
      expect(mnemonicToEntropy(words), entropy);
    });

    test('zero entropy yields the reference phrase', () {
      final words = entropyToMnemonic(Uint8List(16));
      expect(mnemonicToString(words), _referenceMnemonic);
    });

    test('hex-locked vector: 00..0f entropy', () {
      final entropy = hexDecode('000102030405060708090a0b0c0d0e0f');
      final words = entropyToMnemonic(entropy);
      expect(validateMnemonic(words).isValid, isTrue);
      expect(
        hexEncode(mnemonicToEntropy(words)),
        '000102030405060708090a0b0c0d0e0f',
      );
    });
  });
}
