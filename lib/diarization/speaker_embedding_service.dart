import 'dart:typed_data';

import 'speaker_embedding_backend_stub.dart'
    if (dart.library.io) 'speaker_embedding_backend_native.dart'
    if (dart.library.js_interop) 'speaker_embedding_backend_web.dart'
    as platform;

/// Extracts CAM++ speaker embeddings and matches them against reference
/// voices.
///
/// Model: [modelAssetPath] is the int8 CAM++ zh/en speaker-embedding model
/// (192-dim, 16 kHz input, Apache-2.0), repackaged from 3D-Speaker
/// `speech_campplus_sv_zh_en_16k_common_advanced` at
/// https://huggingface.co/Luigi/campplus-zh-en-onnx.
///
/// Both platform backends compute the same 80-bin Kaldi fbank features in Dart
/// and run the same ONNX model through `onnxruntime_core`:
/// - native: native runtime from the `onnxruntime_binaries` code asset;
/// - web: `onnxruntime_web` WASM runtime.
///
/// Matching mean-pools each voice's reference embeddings and compares them with
/// cosine similarity in Dart on both platforms.
///
/// Call [initialize] before [extract] or [match]. Both platform
/// implementations share the same public API and error behavior.
class SpeakerEmbeddingService {
  /// Bundled ONNX model asset path.
  static const String modelAssetPath = 'assets/models/speaker/campplus.onnx';

  /// Embedding dimension produced by CAM++ (192 floats).
  static const int embeddingDim = 192;

  /// Sample rate expected by the model.
  static const int sampleRate = 16000;

  final platform.SpeakerEmbeddingBackend _backend =
      platform.SpeakerEmbeddingBackend(
        modelAssetPath: modelAssetPath,
        embeddingDim: embeddingDim,
        sampleRate: sampleRate,
      );

  /// Whether the service is initialized and ready for [extract]/[match].
  bool get isInitialized => _backend.isInitialized;

  /// Loads the runtime bindings and the CAM++ model.
  ///
  /// Idempotent: repeated or concurrent calls share the same initialization.
  /// Throws [StateError] if called after [dispose].
  Future<void> initialize() => _backend.initialize();

  /// Computes the 192-dim speaker embedding for [pcm16le16khz].
  ///
  /// [pcm16le16khz] is mono audio decoded from PCM16LE at 16 kHz and
  /// normalized to `[-1, 1]`. Requires [initialize]. Throws [StateError] when
  /// the service is not initialized or has been disposed.
  Float32List extract(Float32List pcm16le16khz) =>
      _backend.extract(pcm16le16khz);

  /// Matches [embedding] against [voices] (name -> reference embeddings) and
  /// returns the best matching voice above [threshold], or `null`.
  ///
  /// Mean-pools each voice's reference embeddings and compares them with
  /// [embedding] by cosine similarity. Returns `null` when [voices] is empty
  /// or no voice reaches [threshold]. Throws [ArgumentError] for embeddings
  /// whose length is not [embeddingDim] and [StateError] when not initialized
  /// or disposed.
  String? match(
    Float32List embedding,
    Map<String, List<Float32List>> voices,
    double threshold,
  ) => _backend.match(embedding, voices, threshold);

  /// Frees the runtime resources.
  ///
  /// Subsequent [initialize], [extract], and [match] calls throw
  /// [StateError]. Safe to call more than once.
  void dispose() => _backend.dispose();
}
