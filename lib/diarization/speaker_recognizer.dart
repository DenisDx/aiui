/// Local speaker recognition for the client graph.
///
/// Buffers one utterance of mono speech, resamples it to 16 kHz and compares
/// its CAM++ embedding against the locally stored `local`/`both` voices.
/// Independent of the graph node so it can be tested with a fake embedding
/// service.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import '../audio/pcm_converter.dart';
import 'speaker_embedding_service.dart';

/// Loads an initialized embedding service, or `null` when unavailable.
typedef SpeakerEmbeddingServiceLoader =
    Future<SpeakerEmbeddingService?> Function();

/// Loads the current resolved local voices (name -> reference embeddings).
typedef SpeakerVoiceEmbeddingsLoader =
    Future<Map<String, List<Float32List>>> Function();

/// Recognition decision for one utterance.
enum LocalSpeakerStatus {
  /// A reference voice matched above the configured threshold.
  recognized('recognized'),

  /// The embedding did not match any local voice.
  unknownVoice('unknown_voice'),

  /// Less speech than `min_audio_seconds` was available.
  tooShort('too_short'),

  /// The utterance contained no audio at all.
  noSpeech('no_speech');

  const LocalSpeakerStatus(this.wireName);

  /// Value used in the `speaker` packet payload.
  final String wireName;
}

/// Outcome of recognising one utterance.
final class LocalSpeakerResult {
  const LocalSpeakerResult._(this.status, [this.name]);

  /// A matched voice.
  const LocalSpeakerResult.recognized(String name)
    : this._(LocalSpeakerStatus.recognized, name);

  /// No local voice matched.
  const LocalSpeakerResult.unknownVoice()
    : this._(LocalSpeakerStatus.unknownVoice);

  /// The utterance was shorter than the minimum duration.
  const LocalSpeakerResult.tooShort() : this._(LocalSpeakerStatus.tooShort);

  /// The utterance contained no captured audio.
  const LocalSpeakerResult.noSpeech() : this._(LocalSpeakerStatus.noSpeech);

  /// Recognition status.
  final LocalSpeakerStatus status;

  /// Matched voice name for [LocalSpeakerStatus.recognized], else `null`.
  final String? name;

  /// The `extraFields['speaker']` payload: `{name, status}` when recognized,
  /// `{status}` otherwise.
  Map<String, Object?> toPayload() {
    final matched = name;
    if (status == LocalSpeakerStatus.recognized && matched != null) {
      return <String, Object?>{'name': matched, 'status': status.wireName};
    }
    return <String, Object?>{'status': status.wireName};
  }
}

/// Buffers one speech utterance and matches it against local voices.
///
/// [enabled] gates all buffering and recognition: when `false`,
/// [beginUtterance]/[addAudio] are no-ops and [endUtterance] returns `null`.
/// [serviceLoader] and [voiceLoader] may fail (for example an unavailable
/// model or offline storage reference); [endUtterance] then returns `null` so
/// the caller attaches no speaker field.
final class SpeakerRecognizer {
  /// Creates a recognizer.
  ///
  /// [voices] maps a voice name to its already-resolved reference embeddings.
  /// When [voiceLoader] is supplied its result is used instead, allowing
  /// `storage:` references to resolve asynchronously at recognition time.
  SpeakerRecognizer({
    required this.serviceLoader,
    required this.enabled,
    this.voices = const <String, List<Float32List>>{},
    this.voiceLoader,
    this.threshold = 0.65,
    this.minAudioSeconds = 2.5,
    this.maxAudioSeconds = 10,
  }) : _maxSamples = math.max(
         0,
         (maxAudioSeconds * SpeakerEmbeddingService.sampleRate).round(),
       );

  /// Loads the initialized embedding service.
  final SpeakerEmbeddingServiceLoader serviceLoader;

  /// Whether local recognition is enabled.
  final bool enabled;

  /// Resolved local/`both` reference embeddings by voice name.
  final Map<String, List<Float32List>> voices;

  /// Optional current-voice loader; overrides [voices] when supplied.
  final SpeakerVoiceEmbeddingsLoader? voiceLoader;

  /// Cosine-similarity match threshold.
  final double threshold;

  /// Minimum buffered speech duration before a decision, in seconds.
  final double minAudioSeconds;

  /// Cap on buffered speech duration, in seconds.
  final double maxAudioSeconds;

  final int _maxSamples;
  Float32List _buffer = Float32List(0);
  int _bufferLength = 0;
  bool _utteranceOpen = false;
  LocalSpeakerResult? _result;

  /// Result of the last completed [endUtterance], or `null`.
  LocalSpeakerResult? get result => _result;

  /// Starts buffering a new utterance, discarding any previous audio/result.
  void beginUtterance() {
    _bufferLength = 0;
    _result = null;
    _utteranceOpen = enabled;
  }

  /// Adds mono normalized [samples] captured at [sampleRate].
  ///
  /// Audio is resampled to 16 kHz and capped at `max_audio_seconds`. Samples
  /// outside an open utterance are ignored.
  void addAudio(Float32List samples, int sampleRate) {
    if (!enabled || !_utteranceOpen || samples.isEmpty) return;
    if (sampleRate <= 0) {
      throw ArgumentError.value(sampleRate, 'sampleRate', 'must be positive');
    }
    final normalized = sampleRate == SpeakerEmbeddingService.sampleRate
        ? samples
        : resampleNormalizedSamples(
            samples,
            inputSampleRate: sampleRate,
            outputSampleRate: SpeakerEmbeddingService.sampleRate,
          );
    _append(normalized);
  }

  /// Ends the utterance and returns its recognition result.
  ///
  /// Returns `null` when recognition is disabled or the service/voices cannot
  /// be loaded. Otherwise returns [LocalSpeakerResult.noSpeech] for no audio,
  /// [LocalSpeakerResult.tooShort] below [minAudioSeconds],
  /// [LocalSpeakerResult.recognized] for a match, or
  /// [LocalSpeakerResult.unknownVoice] when no voice reaches [threshold].
  Future<LocalSpeakerResult?> endUtterance() async {
    _utteranceOpen = false;
    if (!enabled) return null;
    final length = _bufferLength;
    final audio = length == 0
        ? Float32List(0)
        : Float32List.fromList(_buffer.sublist(0, length));
    _bufferLength = 0;
    if (audio.isEmpty) return _result = const LocalSpeakerResult.noSpeech();
    if (audio.length < minAudioSeconds * SpeakerEmbeddingService.sampleRate) {
      return _result = const LocalSpeakerResult.tooShort();
    }
    try {
      final service = await serviceLoader();
      if (service == null) return null;
      final resolved = await _resolveVoices();
      final embedding = service.extract(audio);
      final matched = service.match(embedding, resolved, threshold);
      final result = matched == null || matched.isEmpty
          ? const LocalSpeakerResult.unknownVoice()
          : LocalSpeakerResult.recognized(matched);
      return _result = result;
    } on Object {
      return null;
    }
  }

  /// Clears the buffered audio and the last result.
  void reset() {
    _bufferLength = 0;
    _utteranceOpen = false;
    _result = null;
  }

  Future<Map<String, List<Float32List>>> _resolveVoices() async {
    final loader = voiceLoader;
    if (loader == null) return voices;
    try {
      return await loader();
    } on Object {
      return voices;
    }
  }

  void _append(Float32List samples) {
    final remaining = _maxSamples - _bufferLength;
    if (remaining <= 0) return;
    final count = math.min(samples.length, remaining);
    final required = _bufferLength + count;
    if (required > _buffer.length) {
      final grown = math.max(required, math.max(1024, _buffer.length * 2));
      final next = Float32List(math.min(_maxSamples, grown));
      next.setRange(0, _bufferLength, _buffer);
      _buffer = next;
    }
    _buffer.setRange(_bufferLength, required, samples, 0);
    _bufferLength = required;
  }
}
