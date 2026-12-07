import 'dart:typed_data';

import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/ecdsa_p384.dart';
import 'package:aiui/auth/key_derivation.dart';
import 'package:aiui/auth/signing_keys.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_test_utils.dart';

const _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

const _referencePublicKeyHex =
    '043cd641e146091f15a62dce928a93dba7cd52f5e57bd757fcb26453673b88ef'
    '49b301f4b6a7391a1383c70049c3e77fc43651f0211eb715570c71067ea3a25'
    'f7e05885fdec8657198a2916a282d1c7f2392949822ba88910a3edc6f494796'
    '0704';

void main() {
  final scalar = deriveP384Scalar(recoverySeed(_referenceMnemonic));

  group('public key derivation', () {
    test('matches the reference uncompressed key', () {
      expect(
        hexEncode(p384PublicKeyFromScalar(scalar)),
        _referencePublicKeyHex,
      );
      expect(p384PublicKeyFromScalar(scalar).length, 97);
      expect(p384PublicKeyFromScalar(scalar)[0], 0x04);
    });

    test('rejects a zero scalar', () {
      expect(() => p384PublicKeyFromScalar(BigInt.zero), throwsArgumentError);
    });

    test('decodes the reference key to a valid curve point', () {
      final point = p384PointFromPublicKey(hexDecode(_referencePublicKeyHex));
      expect(point, isNotNull);
      expect(point!.isInfinity, isFalse);
    });
  });

  group('sign / verify', () {
    test('produces a 96-byte low-S signature that verifies', () {
      final publicKey = p384PublicKeyFromScalar(scalar);
      final message = buildAuthMessage(
        alg: authAlgEcdsaP384,
        identifier: '1BMeexgXPw8LnbaFAeutQKi9kuNq1BFdm9',
        nonce: 'nonce-123',
        timestamp: 1764921600,
      );

      final signature = signP384(scalar, message);
      expect(signature.length, p384SignatureBytes);

      final r = _bytesToBigInt(Uint8List.sublistView(signature, 0, 48));
      final s = _bytesToBigInt(Uint8List.sublistView(signature, 48, 96));
      expect(r, greaterThan(BigInt.zero));
      expect(r, lessThan(p384CurveOrder));
      expect(s, greaterThan(BigInt.zero));
      expect(s, lessThanOrEqualTo(p384CurveOrder >> 1)); // low-S

      expect(verifyP384(publicKey, message, signature), isTrue);
    });

    test('is deterministic (RFC 6979)', () {
      final message = Uint8List.fromList(List<int>.generate(32, (i) => i));
      expect(signP384(scalar, message), signP384(scalar, message));
    });

    test('rejects a tampered message', () {
      final publicKey = p384PublicKeyFromScalar(scalar);
      final message = Uint8List.fromList(List<int>.filled(16, 7));
      final signature = signP384(scalar, message);
      final tampered = Uint8List.fromList(message)..[0] ^= 0x01;
      expect(verifyP384(publicKey, tampered, signature), isFalse);
    });

    test('rejects a tampered signature', () {
      final publicKey = p384PublicKeyFromScalar(scalar);
      final message = Uint8List.fromList(List<int>.filled(16, 9));
      final signature = signP384(scalar, message);
      final tampered = Uint8List.fromList(signature)..[95] ^= 0x01;
      expect(verifyP384(publicKey, message, tampered), isFalse);
    });

    test('rejects malformed inputs without throwing', () {
      final publicKey = p384PublicKeyFromScalar(scalar);
      final message = Uint8List.fromList(<int>[1, 2, 3]);
      final signature = signP384(scalar, message);
      expect(verifyP384(Uint8List(3), message, signature), isFalse);
      expect(verifyP384(publicKey, message, Uint8List(2)), isFalse);
      // A compressed-looking key byte cannot pass the uncompressed check.
      final badKey = Uint8List.fromList(publicKey)..[0] = 0x02;
      expect(verifyP384(badKey, message, signature), isFalse);
    });
  });

  group('P384SigningKey', () {
    test('derives the reference key and signs/verifies', () {
      final key = deriveP384SigningKey(_referenceMnemonic);
      expect(hexEncode(key.publicKey), _referencePublicKeyHex);
      expect(key.identifier, '1BMeexgXPw8LnbaFAeutQKi9kuNq1BFdm9');

      final message = buildAuthMessage(
        alg: authAlgEcdsaP384,
        identifier: key.identifier,
        nonce: 'abc',
        timestamp: 1,
      );
      expect(verifyP384(key.publicKey, message, key.sign(message)), isTrue);
    });
  });

  group('buildAuthMessage', () {
    test('joins the fields with "|" per the wire contract', () {
      expect(
        String.fromCharCodes(
          buildAuthMessage(
            alg: 'ecdsa-p384',
            identifier: 'ID',
            nonce: 'N',
            timestamp: 1764921600,
          ),
        ),
        'aiui-auth|ecdsa-p384|ID|N|1764921600',
      );
    });
  });
}

BigInt _bytesToBigInt(Uint8List bytes) {
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = (value << 8) | BigInt.from(byte);
  }
  return value;
}
