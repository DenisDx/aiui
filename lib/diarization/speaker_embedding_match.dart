/// Pure-Dart speaker-embedding matching shared by the platform backends and
/// the enrollment test dialog.
///
/// Mean-pools each voice's reference embeddings and compares them with a probe
/// embedding by cosine similarity. No runtime or Flutter dependency.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// The best voice match above the configured threshold.
final class SpeakerMatch {
  /// Creates a match result.
  const SpeakerMatch({required this.name, required this.score});

  /// Name of the matched voice.
  final String name;

  /// Cosine similarity of the probe embedding and the voice's mean embedding.
  final double score;
}

/// Cosine similarity of [a] and [b], or `0` when either vector has zero norm.
///
/// Both vectors must have the same length.
double cosineSimilarity(Float32List a, Float32List b) {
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

/// Matches [embedding] against [voices] (name -> reference embeddings).
///
/// Each voice's non-empty reference list is mean-pooled before comparison.
/// Returns the best-scoring [SpeakerMatch] when its score is at least
/// [threshold], otherwise `null`. Returns `null` when no voice has embeddings.
///
/// Throws [ArgumentError] when [embedding] or any reference vector does not
/// have length [embeddingDim].
SpeakerMatch? matchSpeakerEmbedding(
  Float32List embedding,
  Map<String, List<Float32List>> voices,
  double threshold, {
  int embeddingDim = 192,
}) {
  _validateEmbedding(embedding, embeddingDim, 'embedding');
  String? bestName;
  double? bestScore;
  for (final entry in voices.entries) {
    final list = entry.value;
    if (list.isEmpty) {
      continue;
    }
    final mean = Float32List(embeddingDim);
    for (final voice in list) {
      _validateEmbedding(
        voice,
        embeddingDim,
        'voices["${entry.key}"] embedding',
      );
      for (var i = 0; i < embeddingDim; i++) {
        mean[i] += voice[i];
      }
    }
    final count = list.length.toDouble();
    for (var i = 0; i < embeddingDim; i++) {
      mean[i] /= count;
    }
    final score = cosineSimilarity(embedding, mean);
    if (bestScore == null || score > bestScore) {
      bestScore = score;
      bestName = entry.key;
    }
  }
  if (bestName == null || bestScore! < threshold) {
    return null;
  }
  return SpeakerMatch(name: bestName, score: bestScore);
}

void _validateEmbedding(Float32List embedding, int embeddingDim, String name) {
  if (embedding.length != embeddingDim) {
    throw ArgumentError.value(
      embedding.length,
      '$name.length',
      'Expected $embeddingDim',
    );
  }
}
