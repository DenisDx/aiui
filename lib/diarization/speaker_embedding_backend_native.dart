import 'dart:typed_data';

import 'package:sherpa_onnx/sherpa_onnx.dart' as sherpa;

import 'speaker_model_file_native.dart' as model_file;

/// Native sherpa-onnx implementation of the speaker-embedding service.
class SpeakerEmbeddingBackend {
  SpeakerEmbeddingBackend({
    required this.modelAssetPath,
    required this.embeddingDim,
    required this.sampleRate,
  });

  final String modelAssetPath;
  final int embeddingDim;
  final int sampleRate;

  sherpa.SpeakerEmbeddingExtractor? _extractor;
  sherpa.SpeakerEmbeddingManager? _manager;
  Future<void>? _initializing;
  bool _disposed = false;

  bool get isInitialized => _extractor != null;

  Future<void> initialize() {
    if (_disposed) {
      return Future.error(
        StateError('SpeakerEmbeddingService has been disposed'),
      );
    }
    if (_extractor != null) {
      return Future.value();
    }
    final pending = _initializing;
    if (pending != null) {
      return pending;
    }
    late final Future<void> future;
    future = _initialize().whenComplete(() {
      if (identical(_initializing, future)) {
        _initializing = null;
      }
    });
    _initializing = future;
    return future;
  }

  Future<void> _initialize() async {
    await sherpa.initBindingsAsync();
    final modelPath = await model_file.materializeSpeakerModel(modelAssetPath);
    if (_disposed) {
      throw StateError('SpeakerEmbeddingService has been disposed');
    }
    final extractor = sherpa.SpeakerEmbeddingExtractor(
      config: sherpa.SpeakerEmbeddingExtractorConfig(
        model: modelPath,
        numThreads: 1,
        debug: false,
      ),
    );
    final dim = extractor.dim;
    if (dim != embeddingDim) {
      extractor.free();
      throw StateError(
        'Unexpected speaker embedding dimension $dim (expected $embeddingDim)',
      );
    }
    final manager = sherpa.SpeakerEmbeddingManager(dim);
    if (_disposed) {
      manager.free();
      extractor.free();
      throw StateError('SpeakerEmbeddingService has been disposed');
    }
    _extractor = extractor;
    _manager = manager;
  }

  Float32List extract(Float32List pcm16le16khz) {
    final extractor = _requireExtractor();
    final stream = extractor.createStream();
    try {
      stream.acceptWaveform(samples: pcm16le16khz, sampleRate: sampleRate);
      stream.inputFinished();
      return extractor.compute(stream);
    } finally {
      stream.free();
    }
  }

  String? match(
    Float32List embedding,
    Map<String, List<Float32List>> voices,
    double threshold,
  ) {
    final manager = _requireManager();
    _validateEmbedding(embedding, 'embedding');
    for (final name in manager.allSpeakerNames) {
      manager.remove(name);
    }
    var added = 0;
    for (final entry in voices.entries) {
      final list = entry.value;
      if (list.isEmpty) {
        continue;
      }
      for (final voice in list) {
        _validateEmbedding(voice, 'voices["${entry.key}"] embedding');
      }
      if (!manager.addMulti(name: entry.key, embeddingList: list)) {
        throw StateError('Failed to add voice "${entry.key}"');
      }
      added += list.length;
    }
    if (added == 0) {
      return null;
    }
    final name = manager.search(embedding: embedding, threshold: threshold);
    return name.isEmpty ? null : name;
  }

  void dispose() {
    _disposed = true;
    _manager?.free();
    _manager = null;
    _extractor?.free();
    _extractor = null;
  }

  void _validateEmbedding(Float32List embedding, String name) {
    if (embedding.length != embeddingDim) {
      throw ArgumentError.value(
        embedding.length,
        '$name.length',
        'Expected $embeddingDim',
      );
    }
  }

  sherpa.SpeakerEmbeddingExtractor _requireExtractor() {
    final extractor = _extractor;
    if (extractor == null) {
      throw StateError(
        _disposed
            ? 'SpeakerEmbeddingService has been disposed'
            : 'Call initialize() first',
      );
    }
    return extractor;
  }

  sherpa.SpeakerEmbeddingManager _requireManager() {
    final manager = _manager;
    if (manager == null) {
      throw StateError(
        _disposed
            ? 'SpeakerEmbeddingService has been disposed'
            : 'Call initialize() first',
      );
    }
    return manager;
  }
}
