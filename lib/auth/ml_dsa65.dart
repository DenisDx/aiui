/// ML-DSA-65 (FIPS 204) key derivation and signatures (proposal T2).
///
/// The recovery key derives a 32-byte key-generation seed `ξ`
/// (`spec_auth_key_derivation.md` step 3b); [mlDsa65KeyPairFromSeed] feeds it to
/// FIPS 204 `KeyGen_internal` so the same phrase always reproduces the same
/// key. There is intentionally no randomized-key entry point here: a random
/// key would break account recovery.
library;

import 'dart:typed_data';

import 'package:pqcrypto/pqcrypto.dart';

/// ML-DSA-65 parameters.
const DilithiumParams mlDsa65Params = DilithiumParams.mlDsa65;

/// Expected ML-DSA-65 public-key length (1952 bytes).
const int mlDsa65PublicKeyBytes = 1952;

/// Expected ML-DSA-65 signature length (3309 bytes).
const int mlDsa65SignatureBytes = 3309;

/// An ML-DSA-65 key pair derived deterministically from a seed.
final class MlDsa65KeyPair {
  /// Creates a key pair from raw FIPS 204 `pk` and `sk` bytes.
  const MlDsa65KeyPair({required this.publicKey, required this.secretKey});

  /// The 1952-byte public key.
  final Uint8List publicKey;

  /// The encoded FIPS 204 secret key.
  final Uint8List secretKey;
}

/// Deterministically derives an ML-DSA-65 key pair from the 32-byte
/// key-generation seed [xi].
///
/// Throws [ArgumentError] when [xi] is not 32 bytes.
MlDsa65KeyPair mlDsa65KeyPairFromSeed(Uint8List xi) {
  if (xi.length != 32) {
    throw ArgumentError.value(xi.length, 'xi', 'Seed must be 32 bytes');
  }
  final (publicKey, secretKey) = MlDsa.generateKeyPairSeeded(mlDsa65Params, xi);
  return MlDsa65KeyPair(publicKey: publicKey, secretKey: secretKey);
}

/// Signs [message] with [secretKey], returning a 3309-byte ML-DSA-65
/// signature.
///
/// Signing is deterministic (`rnd = 0^32`) so the same key and message always
/// produce the same signature; this matches the deterministic recovery model
/// and is easier to cross-check against server fixtures.
Uint8List signMlDsa65(Uint8List secretKey, Uint8List message) {
  return MlDsa.signDeterministic(secretKey, message, mlDsa65Params);
}

/// Verifies [signature] over [message] with [publicKey].
///
/// Returns `false` for any malformed input rather than throwing.
bool verifyMlDsa65(
  Uint8List publicKey,
  Uint8List message,
  Uint8List signature,
) {
  return MlDsa.verify(publicKey, message, signature, mlDsa65Params);
}
