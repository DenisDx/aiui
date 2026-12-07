/// ECDSA over P-384 (secp384r1) for aiui key authentication (proposal T2).
///
/// The public key is the uncompressed 97-byte point `0x04 ‖ X ‖ Y`; a signature
/// is the 96-byte compact `r ‖ s` with **low-S** enforced (`s ≤ n/2`), as
/// required by `docs/aiui_client_api.md` §3.1. Messages are hashed with
/// SHA-384 before signing; the nonce is deterministic (RFC 6979).
library;

import 'dart:typed_data';

import 'package:pointycastle/api.dart';
import 'package:pointycastle/digests/sha384.dart';
import 'package:pointycastle/ecc/api.dart';
import 'package:pointycastle/ecc/curves/secp384r1.dart';
import 'package:pointycastle/macs/hmac.dart';
import 'package:pointycastle/signers/ecdsa_signer.dart';

import 'base58.dart';
import 'key_derivation.dart';

/// Length of one P-384 field element / coordinate in bytes.
const int p384FieldBytes = 48;

/// Length of an uncompressed P-384 public key (`0x04 ‖ X ‖ Y`).
const int p384PublicKeyBytes = 1 + 2 * p384FieldBytes;

/// Length of a compact ECDSA `r ‖ s` signature.
const int p384SignatureBytes = 2 * p384FieldBytes;

/// The secp384r1 curve parameters.
final ECCurve_secp384r1 p384Curve = ECCurve_secp384r1();

/// Returns the uncompressed `0x04 ‖ X ‖ Y` public key for [scalar].
///
/// Throws [ArgumentError] when [scalar] is not in `[1, n-1]`.
Uint8List p384PublicKeyFromScalar(BigInt scalar) {
  if (scalar <= BigInt.zero || scalar >= p384CurveOrder) {
    throw ArgumentError.value(scalar, 'scalar', 'Must be in [1, n-1]');
  }
  final point = (p384Curve.G * scalar)!;
  final x = point.x!.toBigInteger()!;
  final y = point.y!.toBigInteger()!;
  return concatBytes(<Uint8List>[
    Uint8List.fromList(const <int>[0x04]),
    _bigIntToFixed(x, p384FieldBytes),
    _bigIntToFixed(y, p384FieldBytes),
  ]);
}

/// Signs [message] with the P-384 [scalar], returning compact low-S `r ‖ s`.
///
/// [message] is hashed with SHA-384 by this function. A high-S result is
/// normalized to `n - s`; the returned signature is always low-S.
Uint8List signP384(BigInt scalar, Uint8List message) {
  final signer = _newSigner();
  signer.init(
    true,
    PrivateKeyParameter<ECPrivateKey>(ECPrivateKey(scalar, p384Curve)),
  );
  final signature = signer.generateSignature(message) as ECSignature;

  var s = signature.s;
  if (s > (p384CurveOrder >> 1)) {
    s = p384CurveOrder - s;
  }
  return concatBytes(<Uint8List>[
    _bigIntToFixed(signature.r, p384FieldBytes),
    _bigIntToFixed(s, p384FieldBytes),
  ]);
}

/// Verifies a compact P-384 `r ‖ s` [signature] over [message].
///
/// [publicKey] is the uncompressed 97-byte point. Returns `false` for any
/// malformed input (wrong lengths, invalid point, out-of-range `r`/`s`) rather
/// than throwing.
bool verifyP384(Uint8List publicKey, Uint8List message, Uint8List signature) {
  if (publicKey.length != p384PublicKeyBytes ||
      signature.length != p384SignatureBytes) {
    return false;
  }
  final point = p384PointFromPublicKey(publicKey);
  if (point == null) return false;

  final r = _bytesToBigInt(Uint8List.sublistView(signature, 0, 48));
  final s = _bytesToBigInt(Uint8List.sublistView(signature, 48, 96));

  final signer = _newSigner();
  signer.init(
    false,
    PublicKeyParameter<ECPublicKey>(ECPublicKey(point, p384Curve)),
  );
  return signer.verifySignature(message, ECSignature(r, s));
}

/// Decodes an uncompressed 97-byte P-384 public key into a curve point.
///
/// Returns `null` when the key is malformed or not on the curve.
ECPoint? p384PointFromPublicKey(Uint8List publicKey) {
  if (publicKey.length != p384PublicKeyBytes || publicKey[0] != 0x04) {
    return null;
  }
  try {
    final x = _bytesToBigInt(Uint8List.sublistView(publicKey, 1, 49));
    final y = _bytesToBigInt(Uint8List.sublistView(publicKey, 49, 97));
    final curve = p384Curve.curve;
    final xField = curve.fromBigInteger(x);
    final yField = curve.fromBigInteger(y);
    // Reject coordinates reduced modulo p (out-of-range input).
    if (xField.toBigInteger() != x || yField.toBigInteger() != y) return null;
    final a = curve.a!;
    final b = curve.b!;
    final lhs = yField * yField;
    final rhs = ((xField * xField) * xField) + (a * xField) + b;
    if (lhs != rhs) return null;
    return curve.createPoint(x, y);
  } catch (_) {
    return null;
  }
}

ECDSASigner _newSigner() =>
    ECDSASigner(SHA384Digest(), HMac(SHA384Digest(), 128));

Uint8List _bigIntToFixed(BigInt value, int length) {
  final out = Uint8List(length);
  var remaining = value;
  for (var i = length - 1; i >= 0; i--) {
    out[i] = (remaining & BigInt.from(0xff)).toInt();
    remaining >>= 8;
  }
  return out;
}

BigInt _bytesToBigInt(Uint8List bytes) {
  var value = BigInt.zero;
  for (final byte in bytes) {
    value = (value << 8) | BigInt.from(byte);
  }
  return value;
}
