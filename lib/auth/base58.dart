/// Bitcoin base58 and base58check encoding (proposal T2).
///
/// base58check appends the first four bytes of `SHA256(SHA256(payload))` as a
/// checksum, exactly as used for the aiui identifier
/// (`spec_auth_key_derivation.md` §2 step 4, `spec_aiui_user_auth.md` §4).
///
/// The implementation uses [BigInt] arithmetic and preserves leading zero
/// bytes as leading `1` characters, which is the canonical Bitcoin behaviour.
library;

import 'dart:typed_data';

import 'package:pointycastle/digests/sha256.dart';

/// The Bitcoin base58 alphabet.
const String base58Alphabet =
    '123456789ABCDEFGHJKLMNPQRSTUVWXYZabcdefghijkmnopqrstuvwxyz';

final BigInt _radix = BigInt.from(58);
final BigInt _byteBase = BigInt.from(256);
final Map<String, int> _alphabetIndex = <String, int>{
  for (int i = 0; i < base58Alphabet.length; i++) base58Alphabet[i]: i,
};

/// Encodes [input] as a base58 string.
///
/// Leading zero bytes become leading `1` characters; an empty input yields an
/// empty string.
String base58Encode(Uint8List input) {
  if (input.isEmpty) return '';

  var zeros = 0;
  while (zeros < input.length && input[zeros] == 0) {
    zeros++;
  }

  var value = BigInt.zero;
  for (final byte in input) {
    value = value * _byteBase + BigInt.from(byte);
  }

  final buffer = StringBuffer();
  while (value > BigInt.zero) {
    final remainder = (value % _radix).toInt();
    value = value ~/ _radix;
    buffer.write(base58Alphabet[remainder]);
  }
  final digits = buffer.toString().split('').reversed.join();

  return '1' * zeros + digits;
}

/// Decodes a base58 string into its bytes.
///
/// Throws [FormatException] when [input] contains a character outside the
/// Bitcoin alphabet.
Uint8List base58Decode(String input) {
  if (input.isEmpty) return Uint8List(0);

  var zeros = 0;
  while (zeros < input.length && input[zeros] == '1') {
    zeros++;
  }

  var value = BigInt.zero;
  for (final char in input.split('')) {
    final index = _alphabetIndex[char];
    if (index == null) {
      throw FormatException('Invalid base58 character: "$char"', input);
    }
    value = value * _radix + BigInt.from(index);
  }

  final reversed = <int>[];
  while (value > BigInt.zero) {
    reversed.add((value % _byteBase).toInt());
    value = value ~/ _byteBase;
  }

  final out = Uint8List(zeros + reversed.length);
  for (var i = 0; i < reversed.length; i++) {
    out[out.length - 1 - i] = reversed[i];
  }
  return out;
}

/// Appends a four-byte `SHA256(SHA256(payload))` checksum and base58-encodes
/// the result (Bitcoin base58check).
String base58CheckEncode(Uint8List payload) {
  return base58Encode(concatBytes(<Uint8List>[payload, _checksum(payload)]));
}

/// Decodes a base58check string and verifies its trailing checksum.
///
/// Returns the payload without the checksum. Throws [FormatException] when the
/// string is shorter than the checksum or the checksum does not match.
Uint8List base58CheckDecode(String input) {
  final decoded = base58Decode(input);
  if (decoded.length < 4) {
    throw const FormatException('Base58check input is too short');
  }
  final payload = decoded.sublist(0, decoded.length - 4);
  final actual = decoded.sublist(decoded.length - 4);
  final expected = _checksum(payload);
  for (var i = 0; i < expected.length; i++) {
    if (actual[i] != expected[i]) {
      throw const FormatException('Base58check checksum mismatch');
    }
  }
  return payload;
}

Uint8List _checksum(Uint8List payload) {
  final sha256 = SHA256Digest();
  final first = sha256.process(payload);
  final second = sha256.process(first);
  return Uint8List.sublistView(second, 0, 4);
}

/// Concatenates [parts] into a single new byte buffer.
Uint8List concatBytes(List<Uint8List> parts) {
  final total = parts.fold<int>(0, (sum, part) => sum + part.length);
  final out = Uint8List(total);
  var offset = 0;
  for (final part in parts) {
    out.setRange(offset, offset + part.length, part);
    offset += part.length;
  }
  return out;
}
