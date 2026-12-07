import 'dart:typed_data';

import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/key_derivation.dart';
import 'package:aiui/auth/ml_dsa65.dart';
import 'package:aiui/auth/signing_keys.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pointycastle/digests/sha256.dart';

import 'auth_test_utils.dart';

const _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

void main() {
  final xi = deriveMlDsa65Seed(recoverySeed(_referenceMnemonic));

  group('deterministic ML-DSA-65 key generation', () {
    test('derives the reference xi', () {
      expect(
        hexEncode(xi),
        '0cd85bc4a25a6ff6eea1cb26e96520fcf284d79ef1e6f723c423f5f6e03261b3',
      );
      expect(xi.length, 32);
    });

    test('same xi always yields the same key pair', () {
      final first = mlDsa65KeyPairFromSeed(xi);
      final second = mlDsa65KeyPairFromSeed(Uint8List.fromList(xi));
      expect(first.publicKey, second.publicKey);
      expect(first.secretKey, second.secretKey);
    });

    test('produces standard ML-DSA-65 sizes', () {
      final pair = mlDsa65KeyPairFromSeed(xi);
      expect(pair.publicKey.length, mlDsa65PublicKeyBytes);
      expect(pair.publicKey.length, 1952);
      expect(mlDsa65Params.signatureBytes, mlDsa65SignatureBytes);
    });

    test('matches the OpenSSL FIPS 204 KeyGen_internal public key', () {
      // Cross-implementation check: OpenSSL 3.5
      //   genpkey -algorithm ML-DSA-65 -pkeyopt hexseed:<xi>
      // yields this 1952-byte public key. Hashing keeps the vector compact
      // while pinning every byte.
      final pair = mlDsa65KeyPairFromSeed(xi);
      final digest = SHA256Digest().process(pair.publicKey);
      expect(
        hexEncode(digest),
        '89ee779cf9db597925f6f1d4bd036d19cb3423152a34d8aa09d3c643f7b0d750',
      );
    });

    test('rejects a non-32-byte seed', () {
      expect(() => mlDsa65KeyPairFromSeed(Uint8List(31)), throwsArgumentError);
    });
  });

  group('sign / verify', () {
    test('signs and verifies the auth message', () {
      final pair = mlDsa65KeyPairFromSeed(xi);
      final message = buildAuthMessage(
        alg: authAlgMlDsa65,
        identifier: 'ID',
        nonce: 'nonce',
        timestamp: 1764921600,
      );

      final signature = signMlDsa65(pair.secretKey, message);
      expect(signature.length, mlDsa65SignatureBytes);
      expect(signature.length, 3309);
      expect(verifyMlDsa65(pair.publicKey, message, signature), isTrue);
    });

    test('deterministic signing is reproducible', () {
      final pair = mlDsa65KeyPairFromSeed(xi);
      final message = Uint8List.fromList(<int>[1, 2, 3, 4]);
      expect(
        signMlDsa65(pair.secretKey, message),
        signMlDsa65(pair.secretKey, message),
      );
    });

    test('rejects a tampered message', () {
      final pair = mlDsa65KeyPairFromSeed(xi);
      final message = Uint8List.fromList(<int>[5, 6, 7, 8]);
      final signature = signMlDsa65(pair.secretKey, message);
      final tampered = Uint8List.fromList(message)..[0] ^= 0x01;
      expect(verifyMlDsa65(pair.publicKey, tampered, signature), isFalse);
    });

    test('rejects malformed input without throwing', () {
      final message = Uint8List.fromList(<int>[1]);
      expect(verifyMlDsa65(Uint8List(10), message, Uint8List(10)), isFalse);
    });
  });

  group('MlDsa65SigningKey', () {
    test('derives a stable identifier and signs', () {
      final key = deriveMlDsa65SigningKey(_referenceMnemonic);
      expect(key.publicKey.length, 1952);
      expect(key.identifier, isNotEmpty);

      final message = buildAuthMessage(
        alg: authAlgMlDsa65,
        identifier: key.identifier,
        nonce: 'n',
        timestamp: 2,
      );
      expect(verifyMlDsa65(key.publicKey, message, key.sign(message)), isTrue);
    });

    test('the identifier differs from the P-384 identifier', () {
      final mlDsa = deriveMlDsa65SigningKey(_referenceMnemonic);
      final p384 = deriveP384SigningKey(_referenceMnemonic);
      expect(mlDsa.identifier, isNot(p384.identifier));
    });
  });
}
