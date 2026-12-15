/// Decodes a QR payload from image bytes (proposal T19).
///
/// Pure Dart so the same decoder works on Web and native: `mobile_scanner` has
/// no image analysis on Web. The decoded payload is never logged.
library;

import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:zxing2/qrcode.dart';

/// Returns the text encoded in the QR code of [bytes], or `null` when the
/// image cannot be decoded or contains no readable QR code.
String? decodeRecoveryQrImage(Uint8List bytes) {
  try {
    final decoded = img.decodeImage(bytes);
    if (decoded == null) return null;
    final pixels = Int32List(decoded.width * decoded.height);
    var index = 0;
    for (final pixel in decoded) {
      pixels[index++] =
          (pixel.r.toInt() << 16) |
          (pixel.g.toInt() << 8) |
          pixel.b.toInt();
    }
    final source = RGBLuminanceSource(decoded.width, decoded.height, pixels);
    final bitmap = BinaryBitmap(HybridBinarizer(source));
    final hints = DecodeHints()..put(DecodeHintType.tryHarder);
    final result = QRCodeReader().decode(bitmap, hints: hints);
    final text = result.text;
    return text.isEmpty ? null : text;
  } on Object {
    return null;
  }
}
