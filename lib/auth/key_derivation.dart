/// Recovery-key seed derivation and domain-separated expansion (proposal T2).
///
/// Pins the exact bytes of `spec_auth_key_derivation.md`:
///
/// ```
/// seed = PBKDF2-HMAC-SHA512(mnemonic, "aiui-recovery" ‖ passphrase, 2048, 64)
/// I    = HMAC-SHA512(seed, tag)                 # tag ∈ {"aiui/p384", "aiui/mldsa65"}
/// ```
///
/// Any change to these constants shifts every identifier and is a breaking
/// wire change.
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:pointycastle/api.dart';
import 'package:pointycastle/key_derivators/pbkdf2.dart';
import 'package:pointycastle/key_derivators/api.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/digests/sha512.dart';

/// PBKDF2 salt prefix, followed by the user passphrase.
const String recoverySaltPrefix = 'aiui-recovery';

/// PBKDF2 iteration count.
const int recoveryPbkdf2Iterations = 2048;

/// Derived seed length in bytes.
const int recoverySeedBytes = 64;

/// Domain-separation tag for the ECDSA P-384 key.
const String p384PurposeTag = 'aiui/p384';

/// Domain-separation tag for the ML-DSA-65 key.
const String mldsa65PurposeTag = 'aiui/mldsa65';

/// P-384 group order `n`.
final BigInt p384CurveOrder = BigInt.parse(
  'ffffffffffffffffffffffffffffffffffffffffffffffff'
  'c7634d81f4372ddf581a0db248b0a77aecec196accc52973',
  radix: 16,
);

/// Derives the 64-byte recovery seed from [mnemonic] and [passphrase].
///
/// The salt is exactly `"aiui-recovery" ‖ passphrase`, so an empty passphrase
/// yields the 13 ASCII bytes `"aiui-recovery"`.
Uint8List recoverySeed(String mnemonic, {String passphrase = ''}) {
  final salt = Uint8List.fromList(utf8.encode(recoverySaltPrefix + passphrase));
  final derivator = PBKDF2KeyDerivator(HMac(SHA512Digest(), 128))
    ..init(Pbkdf2Parameters(salt, recoveryPbkdf2Iterations, recoverySeedBytes));
  return derivator.process(Uint8List.fromList(utf8.encode(mnemonic)));
}

/// Expands [seed] with HMAC-SHA512 keyed by the seed and [tag] as message.
///
/// Returns the full 64-byte `I` block.
Uint8List expandSeed(Uint8List seed, String tag) {
  final hmac = HMac(SHA512Digest(), 128)..init(KeyParameter(seed));
  return hmac.process(Uint8List.fromList(utf8.encode(tag)));
}

/// Derives the ECDSA P-384 signing scalar from [seed].
///
/// `scalar = int(I[0:48]) mod n`, with `0 → 1` per the specification.
BigInt deriveP384Scalar(Uint8List seed) {
  final block = expandSeed(seed, p384PurposeTag);
  final candidate = _bytesToBigInt(Uint8List.sublistView(block, 0, 48));
  final scalar = candidate % p384CurveOrder;
  return scalar == BigInt.zero ? BigInt.one : scalar;
}

/// Derives the 32-byte FIPS 204 key-generation seed `ξ` for ML-DSA-65.
Uint8List deriveMlDsa65Seed(Uint8List seed) {
  final block = expandSeed(seed, mldsa65PurposeTag);
  return Uint8List.fromList(block.sublist(0, 32));
}

BigInt _bytesToBigInt(Uint8List bytes) {
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = (value << 8) | BigInt.from(byte);
  }
  return value;
}
