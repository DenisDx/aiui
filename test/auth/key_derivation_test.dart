import 'package:aiui/auth/key_derivation.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth_test_utils.dart';

const _referenceMnemonic =
    'abandon abandon abandon abandon abandon abandon abandon abandon '
    'abandon abandon abandon about';

// Reference values from `spec_auth_key_derivation.md` §3.
const _referenceSeedHex =
    '2d75d64252081fdbc1cbd18a84209ad09ed873b8f928a009fa9e1548a1ed3138'
    '27cfcc5061687ce7e514ac6510584ac079ad0f62bfb3c2b2c352e2fed82f9b3a';
const _referenceP384BlockHex =
    '679ba086784b85c6d149175f3b97dd0d25f328fb2898262a465433f5efca3bc8'
    'a2b549bd925afdeecc0b99ece8455403fcfab277cb9faba2047c7b28881a887f';
const _referenceScalarHex =
    '679ba086784b85c6d149175f3b97dd0d25f328fb2898262a465433f5efca3bc8'
    'a2b549bd925afdeecc0b99ece8455403';
const _referenceMlDsaBlockHex =
    '0cd85bc4a25a6ff6eea1cb26e96520fcf284d79ef1e6f723c423f5f6e03261b3'
    'b83976e8c40ea38a4aea3c775fec85c8ab7d1446831187ed658c6fd53c82d62c';
const _referenceXiHex =
    '0cd85bc4a25a6ff6eea1cb26e96520fcf284d79ef1e6f723c423f5f6e03261b3';

void main() {
  group('recoverySeed', () {
    test('matches the reference seed vector', () {
      expect(hexEncode(recoverySeed(_referenceMnemonic)), _referenceSeedHex);
    });

    test('matches the documented salt/iteration/length constants', () {
      expect(recoverySaltPrefix, 'aiui-recovery');
      expect(recoveryPbkdf2Iterations, 2048);
      expect(recoverySeedBytes, 64);
    });

    test('a passphrase changes the seed', () {
      final plain = recoverySeed(_referenceMnemonic);
      final withPass = recoverySeed(_referenceMnemonic, passphrase: 'x');
      expect(withPass, isNot(plain));
      expect(withPass.length, 64);
    });
  });

  group('domain-separated expansion', () {
    final seed = hexDecode(_referenceSeedHex);

    test('P-384 block matches the reference', () {
      expect(
        hexEncode(expandSeed(seed, p384PurposeTag)),
        _referenceP384BlockHex,
      );
    });

    test('ML-DSA block matches the reference', () {
      expect(
        hexEncode(expandSeed(seed, mldsa65PurposeTag)),
        _referenceMlDsaBlockHex,
      );
    });

    test('P-384 scalar matches the reference', () {
      expect(
        deriveP384Scalar(seed),
        BigInt.parse(_referenceScalarHex, radix: 16),
      );
      expect(deriveP384Scalar(seed), lessThan(p384CurveOrder));
    });

    test('ML-DSA seed xi matches the reference', () {
      expect(hexEncode(deriveMlDsa65Seed(seed)), _referenceXiHex);
    });

    test('tags are distinct', () {
      expect(p384PurposeTag, 'aiui/p384');
      expect(mldsa65PurposeTag, 'aiui/mldsa65');
      expect(
        hexEncode(expandSeed(seed, p384PurposeTag)),
        isNot(hexEncode(expandSeed(seed, mldsa65PurposeTag))),
      );
    });
  });

  group('p384CurveOrder', () {
    test('matches the pinned curve order', () {
      expect(
        p384CurveOrder.toRadixString(16),
        'ffffffffffffffffffffffffffffffffffffffffffffffff'
        'c7634d81f4372ddf581a0db248b0a77aecec196accc52973',
      );
    });
  });
}
