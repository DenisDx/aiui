import 'dart:typed_data';

import 'package:aiui/auth/base58.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_test_utils.dart';

void main() {
  group('base58', () {
    test('round-trips arbitrary bytes, preserving leading zeros', () {
      final samples = <Uint8List>[
        Uint8List(0),
        Uint8List.fromList(<int>[0]),
        Uint8List.fromList(<int>[0, 0, 0, 1, 2, 3]),
        Uint8List.fromList(List<int>.generate(97, (i) => (i * 7 + 3) & 0xff)),
        hexDecode(
          '043cd641e146091f15a62dce928a93dba7cd52f5e57bd757fcb26453673b88ef'
          '49b301f4b6a7391a1383c70049c3e77fc43651f0211eb715570c71067ea3a25'
          'f7e05885fdec8657198a2916a282d1c7f2392949822ba88910a3edc6f494796'
          '0704',
        ),
      ];
      for (final sample in samples) {
        expect(base58Decode(base58Encode(sample)), sample);
      }
    });

    test('encodes leading zero bytes as leading "1" characters', () {
      expect(base58Encode(Uint8List.fromList(<int>[0, 0, 0])), '111');
      expect(base58Decode('111'), Uint8List.fromList(<int>[0, 0, 0]));
    });

    test('rejects characters outside the alphabet', () {
      for (final bad in <String>['0', 'O', 'I', 'l', '!', ' ']) {
        expect(() => base58Decode('abc${bad}def'), throwsFormatException);
      }
    });
  });

  group('base58check', () {
    test('matches the all-zero P2PKH address vector', () {
      final payload = Uint8List(21); // 0x00 version + 20 zero bytes
      expect(base58CheckEncode(payload), '1111111111111111111114oLvT2');
      expect(base58CheckDecode('1111111111111111111114oLvT2'), payload);
    });

    test('round-trips an identifier payload', () {
      final payload = hexDecode(
        '00d1b7c1bb20d2f0b6e9c6a3b5c4e2f1a0b9c8d7e6f5a4b3c2d1e0f9',
      );
      final encoded = base58CheckEncode(payload);
      expect(base58CheckDecode(encoded), payload);
    });

    test('rejects a checksum typo', () {
      final payload = hexDecode(
        '00d1b7c1bb20d2f0b6e9c6a3b5c4e2f1a0b9c8d7e6f5a4b3c2d1e0f9',
      );
      final encoded = base58CheckEncode(payload);
      // Flip one character in the middle to a different valid base58 symbol.
      final chars = encoded.split('');
      final middle = chars.length ~/ 2;
      chars[middle] = chars[middle] == 'Z' ? 'Y' : 'Z';
      final corrupted = chars.join();
      expect(corrupted, isNot(encoded));
      expect(() => base58CheckDecode(corrupted), throwsFormatException);
    });

    test('rejects inputs shorter than the checksum', () {
      expect(() => base58CheckDecode(''), throwsFormatException);
      expect(() => base58CheckDecode('2'), throwsFormatException);
    });
  });
}
