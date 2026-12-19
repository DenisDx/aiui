import 'dart:io';

import 'package:flutter/services.dart' show rootBundle;

/// Copies the bundled speaker model asset to a writable temporary file and
/// returns its absolute path.
///
/// sherpa-onnx takes a filesystem path for the ONNX model; Flutter assets are
/// not regular files on native platforms. The file is reused when its size
/// matches the asset.
Future<String> materializeSpeakerModel(String assetPath) async {
  final data = await rootBundle.load(assetPath);
  final bytes = data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes);
  final dir = Directory('${Directory.systemTemp.path}/aiui_speaker');
  if (!await dir.exists()) {
    await dir.create(recursive: true);
  }
  final file = File('${dir.path}/${assetPath.split('/').last}');
  if (!await file.exists() || await file.length() != bytes.length) {
    await file.writeAsBytes(bytes, flush: true);
  }
  return file.path;
}
