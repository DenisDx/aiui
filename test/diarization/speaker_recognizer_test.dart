/// Tests of [SpeakerRecognizer] with a fake embedding service.
library;

import 'dart:typed_data';

import 'package:aiui/diarization/speaker_recognizer.dart';
import 'package:aiui/diarization/speaker_embedding_service.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeEmbeddingService extends SpeakerEmbeddingService {
  _FakeEmbeddingService({this.matchResult});

  final String? matchResult;
  int extractCalls = 0;
  Float32List? extracted;
  Map<String, List<Float32List>>? lastVoices;
  double? lastThreshold;

  @override
  Float32List extract(Float32List pcm16le16khz) {
    extractCalls++;
    extracted = pcm16le16khz;
    return Float32List(SpeakerEmbeddingService.embeddingDim);
  }

  @override
  String? match(
    Float32List embedding,
    Map<String, List<Float32List>> voices,
    double threshold,
  ) {
    lastVoices = voices;
    lastThreshold = threshold;
    return matchResult;
  }
}

Float32List _samples(int count) => Float32List(count);

SpeakerRecognizer _recognizer({
  required _FakeEmbeddingService service,
  bool enabled = true,
  double threshold = 0.65,
  double minAudioSeconds = 0.1,
  double maxAudioSeconds = 10,
  Map<String, List<Float32List>> voices = const <String, List<Float32List>>{},
  void Function()? onLoad,
}) {
  return SpeakerRecognizer(
    enabled: enabled,
    threshold: threshold,
    minAudioSeconds: minAudioSeconds,
    maxAudioSeconds: maxAudioSeconds,
    voices: voices,
    serviceLoader: () async {
      onLoad?.call();
      return service;
    },
  );
}

void main() {
  group('SpeakerRecognizer', () {
    test(
      'returns too_short below min_audio_seconds without extracting',
      () async {
        final service = _FakeEmbeddingService();
        var loads = 0;
        final recognizer = _recognizer(
          service: service,
          minAudioSeconds: 0.5,
          onLoad: () => loads++,
        );
        recognizer.beginUtterance();
        recognizer.addAudio(_samples(1600), 16000); // 0.1 s
        final result = await recognizer.endUtterance();
        expect(result, isNotNull);
        expect(result!.status, LocalSpeakerStatus.tooShort);
        expect(result.name, isNull);
        expect(result.toPayload(), <String, Object?>{'status': 'too_short'});
        expect(loads, 0);
        expect(service.extractCalls, 0);
      },
    );

    test('returns unknown_voice above min when no voice matches', () async {
      final service = _FakeEmbeddingService();
      final recognizer = _recognizer(
        service: service,
        minAudioSeconds: 0.1,
        voices: <String, List<Float32List>>{
          'Alice': <Float32List>[Float32List(192)],
        },
      );
      recognizer.beginUtterance();
      recognizer.addAudio(_samples(1600), 16000); // 0.1 s
      final result = await recognizer.endUtterance();
      expect(result, isNotNull);
      expect(result!.status, LocalSpeakerStatus.unknownVoice);
      expect(result.name, isNull);
      expect(result.toPayload(), <String, Object?>{'status': 'unknown_voice'});
      expect(service.extractCalls, 1);
      expect(service.lastVoices, contains('Alice'));
      expect(service.lastThreshold, 0.65);
    });

    test('returns recognized with the matched voice name', () async {
      final service = _FakeEmbeddingService(matchResult: 'Alice');
      final recognizer = _recognizer(
        service: service,
        minAudioSeconds: 0.1,
        threshold: 0.8,
      );
      recognizer.beginUtterance();
      recognizer.addAudio(_samples(1600), 16000);
      final result = await recognizer.endUtterance();
      expect(result, isNotNull);
      expect(result!.status, LocalSpeakerStatus.recognized);
      expect(result.name, 'Alice');
      expect(result.toPayload(), <String, Object?>{
        'name': 'Alice',
        'status': 'recognized',
      });
    });

    test('returns null when recognition is disabled', () async {
      final service = _FakeEmbeddingService();
      var loads = 0;
      final recognizer = _recognizer(
        service: service,
        enabled: false,
        onLoad: () => loads++,
      );
      recognizer.beginUtterance();
      recognizer.addAudio(_samples(16000), 16000);
      expect(recognizer.enabled, isFalse);
      expect(await recognizer.endUtterance(), isNull);
      expect(loads, 0);
      expect(service.extractCalls, 0);
    });

    test('returns no_speech for an utterance without audio', () async {
      final service = _FakeEmbeddingService();
      final recognizer = _recognizer(service: service);
      recognizer.beginUtterance();
      final result = await recognizer.endUtterance();
      expect(result, isNotNull);
      expect(result!.status, LocalSpeakerStatus.noSpeech);
      expect(result.toPayload(), <String, Object?>{'status': 'no_speech'});
      expect(service.extractCalls, 0);
    });

    test(
      'resamples to 16 kHz and caps buffered audio at max_audio_seconds',
      () async {
        final service = _FakeEmbeddingService();
        final recognizer = _recognizer(
          service: service,
          minAudioSeconds: 0.05,
          maxAudioSeconds: 0.1,
        );
        recognizer.beginUtterance();
        // 0.5 s at 48 kHz -> resampled to 0.5 s at 16 kHz, capped at 0.1 s.
        recognizer.addAudio(_samples(24000), 48000);
        final result = await recognizer.endUtterance();
        expect(result!.status, LocalSpeakerStatus.unknownVoice);
        expect(service.extracted, isNotNull);
        expect(service.extracted!.length, 1600);
      },
    );

    test('reset clears buffered audio and the last result', () async {
      final service = _FakeEmbeddingService();
      final recognizer = _recognizer(service: service, minAudioSeconds: 0.1);
      recognizer.beginUtterance();
      recognizer.addAudio(_samples(1600), 16000);
      await recognizer.endUtterance();
      expect(recognizer.result, isNotNull);
      recognizer.reset();
      expect(recognizer.result, isNull);
      recognizer.beginUtterance();
      recognizer.addAudio(_samples(800), 16000); // 0.05 s
      final result = await recognizer.endUtterance();
      expect(result!.status, LocalSpeakerStatus.tooShort);
    });
  });
}
