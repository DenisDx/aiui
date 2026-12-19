import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:onnxruntime_core/onnxruntime_core.dart';
import 'package:onnxruntime_web/onnxruntime_web.dart' as ort_assets;

import 'fbank.dart';

/// Web implementation of the speaker-embedding service.
///
/// Runs the CAM++ ONNX model with `onnxruntime_core` and the WASM runtime
/// shipped by `onnxruntime_web`. The model takes `[1, T, 80]` log-mel fbank
/// features from [fbank] and returns `[1, 192]` embeddings. Matching is done
/// in Dart with mean-pooled reference embeddings and cosine similarity.
class SpeakerEmbeddingBackend {
  SpeakerEmbeddingBackend({
    required this.modelAssetPath,
    required this.embeddingDim,
    required this.sampleRate,
  });

  final String modelAssetPath;
  final int embeddingDim;
  final int sampleRate;

  Session? _session;
  String? _inputName;
  String? _outputName;
  Future<void>? _initializing;
  bool _disposed = false;

  bool get isInitialized => _session != null;

  Future<void> initialize() {
    if (_disposed) {
      return Future.error(
        StateError('SpeakerEmbeddingService has been disposed'),
      );
    }
    if (_session != null) {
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
    await openOnnxRuntime(web: WebRuntimeOptions(ort_assets.ortLoaderUrl));
    final data = await rootBundle.load(modelAssetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    if (_disposed) {
      throw StateError('SpeakerEmbeddingService has been disposed');
    }
    final session = await Session.load(bytes);
    try {
      final inputs = session.inputs;
      final outputs = session.outputs;
      if (inputs.isEmpty || outputs.isEmpty) {
        throw StateError('CAM++ model has no inputs or outputs');
      }
      final input = inputs.first;
      final output = outputs.first;
      if (input.elementType != OrtElementType.float32 ||
          output.elementType != OrtElementType.float32) {
        throw StateError('CAM++ model must use float32 tensors');
      }
      if (input.shape.isEmpty ||
          input.shape.last != fbankNumMelBins ||
          output.shape.isEmpty ||
          output.shape.last != embeddingDim) {
        throw StateError(
          'Unexpected CAM++ signature: input ${input.shape}, output ${output.shape}',
        );
      }
      if (_disposed) {
        throw StateError('SpeakerEmbeddingService has been disposed');
      }
      _session = session;
      _inputName = input.name;
      _outputName = output.name;
    } catch (_) {
      session.release();
      rethrow;
    }
  }

  Float32List extract(Float32List pcm16le16khz) {
    final session = _requireSession();
    final features = fbank(pcm16le16khz);
    final frames = features.length ~/ fbankNumMelBins;
    if (frames == 0) {
      return Float32List(0);
    }
    final input = OrtTensor.fromData(OrtElementType.float32, features, [
      1,
      frames,
      fbankNumMelBins,
    ]);
    try {
      final outputs = session.run({_inputName!: input});
      try {
        final output = outputs[_outputName!];
        if (output == null) {
          throw StateError('CAM++ model returned no "$_outputName" output');
        }
        final values = output.view.float32s;
        if (values.length != embeddingDim) {
          throw StateError(
            'Unexpected speaker embedding size ${values.length} '
            '(expected $embeddingDim)',
          );
        }
        return Float32List.fromList(values);
      } finally {
        for (final tensor in outputs.values) {
          tensor.release();
        }
      }
    } finally {
      input.release();
    }
  }

  String? match(
    Float32List embedding,
    Map<String, List<Float32List>> voices,
    double threshold,
  ) {
    _requireSession();
    _validateEmbedding(embedding, 'embedding');
    String? bestName;
    double? bestScore;
    for (final entry in voices.entries) {
      final list = entry.value;
      if (list.isEmpty) {
        continue;
      }
      final mean = Float32List(embeddingDim);
      for (final voice in list) {
        _validateEmbedding(voice, 'voices["${entry.key}"] embedding');
        for (var i = 0; i < embeddingDim; i++) {
          mean[i] += voice[i];
        }
      }
      final count = list.length.toDouble();
      for (var i = 0; i < embeddingDim; i++) {
        mean[i] /= count;
      }
      final score = _cosine(embedding, mean);
      if (bestScore == null || score > bestScore) {
        bestScore = score;
        bestName = entry.key;
      }
    }
    if (bestName == null || bestScore! < threshold) {
      return null;
    }
    return bestName;
  }

  void dispose() {
    _disposed = true;
    _session?.release();
    _session = null;
    _inputName = null;
    _outputName = null;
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

  Session _requireSession() {
    final session = _session;
    if (session == null) {
      throw StateError(
        _disposed
            ? 'SpeakerEmbeddingService has been disposed'
            : 'Call initialize() first',
      );
    }
    return session;
  }
}

double _cosine(Float32List a, Float32List b) {
  var dot = 0.0;
  var normA = 0.0;
  var normB = 0.0;
  for (var i = 0; i < a.length; i++) {
    final x = a[i];
    final y = b[i];
    dot += x * y;
    normA += x * x;
    normB += y * y;
  }
  if (normA == 0.0 || normB == 0.0) {
    return 0.0;
  }
  return dot / (math.sqrt(normA) * math.sqrt(normB));
}
