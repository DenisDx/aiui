/// Shared helpers for the `lib/auth` unit tests.
library;

import 'dart:typed_data';

/// Encodes [bytes] as lowercase hexadecimal.
String hexEncode(List<int> bytes) =>
    bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// Decodes a hex string into bytes.
Uint8List hexDecode(String hex) {
  final normalized = hex.replaceAll(RegExp(r'\s+'), '');
  if (normalized.length.isOdd) {
    throw ArgumentError('Hex string has an odd length');
  }
  final out = Uint8List(normalized.length ~/ 2);
  for (var i = 0; i < out.length; i++) {
    out[i] = int.parse(normalized.substring(i * 2, i * 2 + 2), radix: 16);
  }
  return out;
}
