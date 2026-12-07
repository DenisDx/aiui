/// aiui key identifier derivation (proposal T2).
///
/// Implements `spec_aiui_user_auth.md` §4 and `spec_auth_key_derivation.md`
/// step 4: a Bitcoin P2PKH-style base58check address of the raw public key
/// bytes.
library;

import 'dart:typed_data';

import 'package:pointycastle/digests/ripemd160.dart';
import 'package:pointycastle/digests/sha256.dart';

import 'base58.dart';

/// Version byte prepended to the hash160 payload before base58check.
///
/// It is part of the derivation and must never change once deployed.
const int identifierVersionByte = 0x00;

/// Derives the base58check identifier from canonical public-key bytes.
///
/// `identifier = Base58Check(0x00 ‖ RIPEMD160(SHA256(publicKey)))`.
///
/// [publicKey] must be the raw single-algorithm public key (uncompressed
/// 97-byte P-384 point, or the 1952-byte ML-DSA-65 key).
String identifierFromPublicKey(Uint8List publicKey) {
  final sha256 = SHA256Digest().process(publicKey);
  final hash160 = RIPEMD160Digest().process(sha256);
  final payload = Uint8List(1 + hash160.length)
    ..[0] = identifierVersionByte
    ..setRange(1, 1 + hash160.length, hash160);
  return base58CheckEncode(payload);
}
