import 'dart:typed_data';

/// Fallback backend for platforms with neither `dart:io` nor
/// `dart:js_interop` (not expected in practice).
class SpeakerEmbeddingBackend {
  SpeakerEmbeddingBackend({
    required this.modelAssetPath,
    required this.embeddingDim,
    required this.sampleRate,
  });

  final String modelAssetPath;
  final int embeddingDim;
  final int sampleRate;

  bool get isInitialized => false;

  Future<void> initialize() async {
    throw UnsupportedError(
      'Speaker embedding extraction is not supported on this platform',
    );
  }

  Float32List extract(Float32List pcm16le16khz) {
    throw UnsupportedError(
      'Speaker embedding extraction is not supported on this platform',
    );
  }

  String? match(
    Float32List embedding,
    Map<String, List<Float32List>> voices,
    double threshold,
  ) {
    throw UnsupportedError(
      'Speaker embedding extraction is not supported on this platform',
    );
  }

  void dispose() {}
}
