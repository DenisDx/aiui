import 'dart:typed_data';

import 'package:aiui/auth/base58.dart';
import 'package:aiui/auth/identifier.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_test_utils.dart';

void main() {
  // Reference P-384 public key from `spec_auth_key_derivation.md` §3.
  final referencePublicKey = hexDecode(
    '043cd641e146091f15a62dce928a93dba7cd52f5e57bd757fcb26453673b88ef'
    '49b301f4b6a7391a1383c70049c3e77fc43651f0211eb715570c71067ea3a25'
    'f7e05885fdec8657198a2916a282d1c7f2392949822ba88910a3edc6f494796'
    '0704',
  );

  group('identifierFromPublicKey', () {
    test('matches the reference identifier vector', () {
      expect(
        identifierFromPublicKey(referencePublicKey),
        '1BMeexgXPw8LnbaFAeutQKi9kuNq1BFdm9',
      );
    });

    test('is stable for the same public key', () {
      final first = identifierFromPublicKey(referencePublicKey);
      final second = identifierFromPublicKey(
        Uint8List.fromList(referencePublicKey),
      );
      expect(second, first);
    });

    test('is a version-0 base58check payload of 20 hash bytes', () {
      final identifier = identifierFromPublicKey(referencePublicKey);
      final payload = base58CheckDecode(identifier);
      expect(payload.length, 21);
      expect(payload[0], identifierVersionByte);
      expect(identifierVersionByte, 0x00);
    });

    test('different public keys yield different identifiers', () {
      final other = Uint8List.fromList(referencePublicKey)..[10] ^= 0x01;
      expect(
        identifierFromPublicKey(other),
        isNot(identifierFromPublicKey(referencePublicKey)),
      );
    });
  });
}
