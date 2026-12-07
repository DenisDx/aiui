/// High-level signing keys derived from a recovery mnemonic (proposal T2).
///
/// These helpers tie the derivation steps together: mnemonic → seed → scalar /
/// `ξ` → public key → identifier. They hold no user-facing flow (challenge,
/// proof, storage); that belongs to the auth client (T3).
library;

import 'dart:typed_data';

import 'ecdsa_p384.dart';
import 'identifier.dart';
import 'key_derivation.dart';
import 'ml_dsa65.dart';

/// An ECDSA P-384 signing key derived from a recovery mnemonic.
final class P384SigningKey {
  /// Creates a key from its scalar and derived public key.
  const P384SigningKey({
    required this.scalar,
    required this.publicKey,
    required this.identifier,
  });

  /// The private scalar in `[1, n-1]`.
  final BigInt scalar;

  /// The uncompressed 97-byte public key.
  final Uint8List publicKey;

  /// The base58check identifier.
  final String identifier;

  /// Signs [message] with low-S ECDSA (SHA-384).
  Uint8List sign(Uint8List message) => signP384(scalar, message);
}

/// An ML-DSA-65 signing key derived from a recovery mnemonic.
final class MlDsa65SigningKey {
  /// Creates a key from its deterministic key pair.
  const MlDsa65SigningKey({
    required this.publicKey,
    required this.secretKey,
    required this.identifier,
  });

  /// The 1952-byte public key.
  final Uint8List publicKey;

  /// The encoded FIPS 204 secret key.
  final Uint8List secretKey;

  /// The base58check identifier.
  final String identifier;

  /// Signs [message] with deterministic ML-DSA-65.
  Uint8List sign(Uint8List message) => signMlDsa65(secretKey, message);
}

/// Derives the default ECDSA P-384 signing key from [mnemonic].
///
/// [passphrase] is the optional BIP-39 passphrase (empty by default).
P384SigningKey deriveP384SigningKey(String mnemonic, {String passphrase = ''}) {
  final seed = recoverySeed(mnemonic, passphrase: passphrase);
  final scalar = deriveP384Scalar(seed);
  final publicKey = p384PublicKeyFromScalar(scalar);
  return P384SigningKey(
    scalar: scalar,
    publicKey: publicKey,
    identifier: identifierFromPublicKey(publicKey),
  );
}

/// Derives the ML-DSA-65 signing key from [mnemonic].
MlDsa65SigningKey deriveMlDsa65SigningKey(
  String mnemonic, {
  String passphrase = '',
}) {
  final seed = recoverySeed(mnemonic, passphrase: passphrase);
  final xi = deriveMlDsa65Seed(seed);
  final keyPair = mlDsa65KeyPairFromSeed(xi);
  return MlDsa65SigningKey(
    publicKey: keyPair.publicKey,
    secretKey: keyPair.secretKey,
    identifier: identifierFromPublicKey(keyPair.publicKey),
  );
}
