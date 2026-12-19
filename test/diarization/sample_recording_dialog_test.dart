import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aiui/audio/live_audio_analysis.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/presentation/diarization/sample_recording_dialog.dart';
import 'package:aiui/presentation/live_audio_indicators.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../sound_device_fakes.dart';

void main() {
  group('AccumulatingAudioBuffer', () {
    test('grows the envelope left to right without scrolling', () {
      final buffer = AccumulatingAudioBuffer(
        maxDuration: const Duration(seconds: 4),
      );
      expect(buffer.isEmpty, isTrue);
      expect(buffer.envelope(8).every((column) => column.isSilent), isTrue);

      buffer.add(
        Float32List.fromList(List<double>.filled(16000, 0.5)),
        sampleRate: 16000,
      );
      expect(buffer.duration, const Duration(seconds: 1));
      final first = buffer.envelope(8);
      expect(first.take(2).every((column) => !column.isSilent), isTrue);
      expect(first.skip(2).every((column) => column.isSilent), isTrue);

      buffer.add(
        Float32List.fromList(List<double>.filled(16000, -0.5)),
        sampleRate: 16000,
      );
      expect(buffer.duration, const Duration(seconds: 2));
      final second = buffer.envelope(8);
      final firstFilled = first.where((column) => !column.isSilent).length;
      final secondFilled = second.where((column) => !column.isSilent).length;
      expect(secondFilled, greaterThan(firstFilled));
      expect(second.take(4).every((column) => !column.isSilent), isTrue);
      expect(second.skip(4).every((column) => column.isSilent), isTrue);
      expect(buffer.all(), hasLength(32000));

      buffer.clear();
      expect(buffer.isEmpty, isTrue);
      expect(buffer.sampleRate, 0);
    });

    test('clamps samples and ignores data beyond the maximum duration', () {
      final buffer = AccumulatingAudioBuffer(
        maxDuration: const Duration(milliseconds: 3),
      );
      buffer.add(
        Float32List.fromList(<double>[2.0, -2.0, double.nan]),
        sampleRate: 1000,
      );
      expect(buffer.all(), orderedEquals(<double>[1.0, -1.0, 0.0]));
      buffer.add(Float32List.fromList(<double>[0.25]), sampleRate: 1000);
      expect(buffer.all(), hasLength(3));
    });
  });

  test(
    'resampleNormalizedSamples converts to 16 kHz and preserves the range',
    () {
      final input = Float32List(48000);
      for (var index = 0; index < input.length; index++) {
        input[index] = 0.5 * math.sin(2 * math.pi * 440 * index / 48000);
      }
      final output = resampleNormalizedSamples(
        input,
        inputSampleRate: 48000,
        outputSampleRate: 16000,
      );
      expect(output.length, inInclusiveRange(15990, 16010));
      expect(output.every((sample) => sample.isFinite), isTrue);
      expect(output.any((sample) => sample.abs() > 0.1), isTrue);
      expect(
        identical(
          resampleNormalizedSamples(
            input,
            inputSampleRate: 16000,
            outputSampleRate: 16000,
          ),
          input,
        ),
        isTrue,
      );
    },
  );

  testWidgets('recording dialog renders and accumulates the waveform', (
    tester,
  ) async {
    final backend = FakePlatformAudioBackend();
    SampleRecording? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                key: const Key('open-dialog'),
                onPressed: () async {
                  result = await showDialog<SampleRecording>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => SampleRecordingDialog(
                      backend: backend,
                      voiceName: 'Alice',
                      minDuration: const Duration(seconds: 1),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-dialog')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('speaker-sample-dialog')), findsOneWidget);
    expect(find.byKey(const Key('speaker-sample-waveform')), findsOneWidget);
    expect(backend.startCaptureCalls, 1);
    expect(backend.request?.format.sampleRate, 16000);
    expect(backend.request?.format.channels, 1);

    WaveformPainter painter() =>
        tester
                .widget<CustomPaint>(
                  find.byKey(const Key('speaker-sample-waveform')),
                )
                .painter!
            as WaveformPainter;
    int activeColumns() =>
        painter().columns.where((column) => !column.isSilent).length;

    expect(activeColumns(), 0);
    backend.capture(pcm16Tone(sampleCount: 16000, amplitude: 0.5));
    await tester.pump();
    final firstActive = activeColumns();
    expect(firstActive, greaterThan(0));
    expect(find.text('1 / 30 s'), findsOneWidget);

    backend.capture(pcm16Tone(sampleCount: 16000, amplitude: 0.5));
    await tester.pump();
    expect(activeColumns(), greaterThan(firstActive));
    expect(find.text('2 / 30 s'), findsOneWidget);

    await tester.tap(find.byKey(const Key('speaker-sample-stop')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-sample-dialog')), findsNothing);
    expect(backend.stopCaptureCalls, 1);
    expect(result, isNotNull);
    expect(result!.sampleRate, 16000);
    expect(result!.samples.length, 32000);
  });

  testWidgets('recording dialog auto-stops at its maximum duration', (
    tester,
  ) async {
    expect(sampleRecordingMaxDuration, const Duration(seconds: 30));
    final backend = FakePlatformAudioBackend();
    SampleRecording? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                key: const Key('open-dialog'),
                onPressed: () async {
                  result = await showDialog<SampleRecording>(
                    context: context,
                    barrierDismissible: false,
                    builder: (_) => SampleRecordingDialog(
                      backend: backend,
                      voiceName: 'Alice',
                      minDuration: const Duration(seconds: 1),
                      maxDuration: const Duration(seconds: 2),
                    ),
                  );
                },
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-dialog')));
    await tester.pumpAndSettle();
    backend.capture(pcm16Tone(sampleCount: 32000, amplitude: 0.5));
    await tester.pump();

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-sample-dialog')), findsNothing);
    expect(backend.stopCaptureCalls, 1);
    expect(result, isNotNull);
    expect(result!.samples.length, 32000);
  });

  testWidgets('recording dialog reports capture errors and retries', (
    tester,
  ) async {
    final backend = FakePlatformAudioBackend()
      ..startError = const AudioCaptureException(
        AudioCaptureFailure.permissionDenied,
      );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                key: const Key('open-dialog'),
                onPressed: () => showDialog<void>(
                  context: context,
                  barrierDismissible: false,
                  builder: (_) => SampleRecordingDialog(
                    backend: backend,
                    voiceName: 'Alice',
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const Key('open-dialog')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-sample-error')), findsOneWidget);
    expect(find.byKey(const Key('speaker-sample-retry')), findsOneWidget);

    backend.startError = null;
    await tester.tap(find.byKey(const Key('speaker-sample-retry')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('speaker-sample-error')), findsNothing);
    expect(find.byKey(const Key('speaker-sample-stop')), findsOneWidget);
    expect(backend.startCaptureCalls, 1);
  });
}
