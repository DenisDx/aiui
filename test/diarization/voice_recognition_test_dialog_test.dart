import 'dart:typed_data';

import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/diarization/speaker_embedding_match.dart';
import 'package:aiui/diarization/speaker_embedding_service.dart';
import 'package:aiui/presentation/diarization/voice_recognition_test_dialog.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../sound_device_fakes.dart';

Float32List _oneHot(int index, {int dim = 192}) {
  final vector = Float32List(dim);
  vector[index] = 1;
  return vector;
}

final class _FakeEmbeddingService extends SpeakerEmbeddingService {
  _FakeEmbeddingService(this.embedding);

  final Float32List embedding;
  int extractCalls = 0;

  @override
  Future<void> initialize() async {}

  @override
  Float32List extract(Float32List pcm16le16khz) {
    extractCalls++;
    return embedding;
  }

  @override
  void dispose() {}
}

Future<void> _pumpDialog(
  WidgetTester tester, {
  required PlatformAudioBackend backend,
  required Future<SpeakerEmbeddingService> Function() loader,
  required Map<String, List<Float32List>> voices,
  double threshold = 0.65,
  double minAudioSeconds = 2.5,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: ElevatedButton(
              key: const Key('open-dialog'),
              onPressed: () => showDialog<void>(
                context: context,
                barrierDismissible: false,
                builder: (context) => VoiceRecognitionTestDialog(
                  backend: backend,
                  embeddingServiceLoader: loader,
                  voices: voices,
                  threshold: threshold,
                  minAudioSeconds: minAudioSeconds,
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('open-dialog')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'records on demand and shows the matched voice, confidence and duration',
    (tester) async {
      final backend = FakePlatformAudioBackend();
      final probe = _oneHot(0);
      final voices = <String, List<Float32List>>{
        'Alice': <Float32List>[_oneHot(0)],
        'Bob': <Float32List>[_oneHot(1)],
      };
      final expected = matchSpeakerEmbedding(probe, voices, 0.65);
      expect(expected, isNotNull);
      expect(expected!.name, 'Alice');
      final service = _FakeEmbeddingService(probe);
      await _pumpDialog(
        tester,
        backend: backend,
        loader: () async => service,
        voices: voices,
      );

      expect(find.byKey(const Key('speaker-test-dialog')), findsOneWidget);
      expect(
        find.text('Press Record, say something, then press Stop.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('speaker-test-close')), findsOneWidget);
      expect(find.text('Record'), findsOneWidget);
      expect(find.byKey(const Key('speaker-test-waveform')), findsNothing);
      expect(backend.startCaptureCalls, 0);

      await tester.tap(find.byKey(const Key('speaker-test-record')));
      await tester.pumpAndSettle();
      expect(backend.startCaptureCalls, 1);
      expect(backend.request?.format.sampleRate, 16000);
      expect(backend.request?.format.channels, 1);
      expect(find.byKey(const Key('speaker-test-waveform')), findsOneWidget);
      expect(find.text('Stop'), findsOneWidget);
      expect(find.text('Recording'), findsOneWidget);

      backend.capture(pcm16Tone(sampleCount: 48000, amplitude: 0.5));
      await tester.pump();
      expect(find.text('3 / 30 s'), findsOneWidget);

      await tester.tap(find.byKey(const Key('speaker-test-record')));
      await tester.pumpAndSettle();

      expect(backend.stopCaptureCalls, 1);
      expect(service.extractCalls, 1);
      expect(find.byKey(const Key('speaker-test-result')), findsOneWidget);
      expect(find.text('Recognized: Alice'), findsOneWidget);
      expect(
        find.text('Confidence: ${(expected.score * 100).round()}%'),
        findsOneWidget,
      );
      expect(find.text('Duration: 3 s'), findsOneWidget);
      expect(find.text('Record again'), findsOneWidget);
    },
  );

  testWidgets('no match shows the unknown message and duration', (
    tester,
  ) async {
    final backend = FakePlatformAudioBackend();
    final voices = <String, List<Float32List>>{
      'Alice': <Float32List>[_oneHot(0)],
      'Bob': <Float32List>[_oneHot(1)],
    };
    final service = _FakeEmbeddingService(_oneHot(2));
    await _pumpDialog(
      tester,
      backend: backend,
      loader: () async => service,
      voices: voices,
    );

    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 48000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('speaker-test-result')), findsOneWidget);
    expect(find.text('No voice recognized'), findsOneWidget);
    expect(find.textContaining('Recognized:'), findsNothing);
    expect(find.text('Duration: 3 s'), findsOneWidget);
  });

  testWidgets('a too-short recording is analyzed and notes its length', (
    tester,
  ) async {
    final backend = FakePlatformAudioBackend();
    final service = _FakeEmbeddingService(_oneHot(0));
    await _pumpDialog(
      tester,
      backend: backend,
      loader: () async => service,
      voices: <String, List<Float32List>>{
        'Alice': <Float32List>[_oneHot(0)],
      },
    );

    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 16000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();

    expect(service.extractCalls, 1);
    expect(find.byKey(const Key('speaker-test-result')), findsOneWidget);
    expect(find.text('Recognized: Alice'), findsOneWidget);
    expect(find.byKey(const Key('speaker-test-too-short')), findsOneWidget);
    expect(find.text('The recording was too short.'), findsOneWidget);
    expect(find.byKey(const Key('speaker-test-error')), findsNothing);
    expect(find.text('Record again'), findsOneWidget);
  });

  testWidgets('a too-short recording with no embedding shows the note', (
    tester,
  ) async {
    final backend = FakePlatformAudioBackend();
    final service = _FakeEmbeddingService(Float32List(0));
    await _pumpDialog(
      tester,
      backend: backend,
      loader: () async => service,
      voices: <String, List<Float32List>>{
        'Alice': <Float32List>[_oneHot(0)],
      },
    );

    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 16000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();

    expect(service.extractCalls, 1);
    expect(find.byKey(const Key('speaker-test-result')), findsOneWidget);
    expect(find.text('No voice recognized'), findsOneWidget);
    expect(find.byKey(const Key('speaker-test-too-short')), findsOneWidget);
    expect(find.byKey(const Key('speaker-test-error')), findsNothing);
  });

  testWidgets('the close X stops capture and dismisses the dialog', (
    tester,
  ) async {
    final backend = FakePlatformAudioBackend();
    final service = _FakeEmbeddingService(_oneHot(0));
    await _pumpDialog(
      tester,
      backend: backend,
      loader: () async => service,
      voices: <String, List<Float32List>>{
        'Alice': <Float32List>[_oneHot(0)],
      },
    );

    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();
    expect(backend.captureStarted, isTrue);

    await tester.tap(find.byKey(const Key('speaker-test-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-test-dialog')), findsNothing);
    expect(backend.captureStarted, isFalse);
    expect(backend.stopCaptureCalls, 1);
  });

  testWidgets('resamples a non-16 kHz capture before extraction', (
    tester,
  ) async {
    final backend = FakePlatformAudioBackend(
      captureFormat: PcmFormat(sampleRate: 48000),
    );
    final probe = _oneHot(0);
    Float32List? extractedFrom;
    final service = _RecordingEmbeddingService(probe, (pcm) {
      extractedFrom = pcm;
    });
    await _pumpDialog(
      tester,
      backend: backend,
      loader: () async => service,
      voices: <String, List<Float32List>>{
        'Alice': <Float32List>[_oneHot(0)],
      },
    );

    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 144000, amplitude: 0.5));
    await tester.pump();
    await tester.tap(find.byKey(const Key('speaker-test-record')));
    await tester.pumpAndSettle();

    expect(extractedFrom, isNotNull);
    expect(extractedFrom!.length, inInclusiveRange(47990, 48010));
    expect(find.text('Recognized: Alice'), findsOneWidget);
    expect(find.text('Duration: 3 s'), findsOneWidget);
  });
}

final class _RecordingEmbeddingService extends SpeakerEmbeddingService {
  _RecordingEmbeddingService(this.embedding, this.onExtract);

  final Float32List embedding;
  final void Function(Float32List pcm) onExtract;

  @override
  Future<void> initialize() async {}

  @override
  Float32List extract(Float32List pcm16le16khz) {
    onExtract(pcm16le16khz);
    return embedding;
  }

  @override
  void dispose() {}
}
