// Normalized amplitude and sample conversion used by the VAD and the voice
// indicators.

import 'dart:typed_data';

import 'package:aiui/audio/audio_level.dart';
import 'package:aiui/audio/pcm_converter.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart' show pcm16Tone;

void main() {
  group('normalizedRms', () {
    test('a constant PCM16 half-scale tone has RMS 0.5', () {
      final bytes = pcm16Tone(sampleCount: 320, amplitude: 0.5);
      final level = normalizedRms(bytes, PcmFormat(sampleRate: 16000));
      expect(level, closeTo(0.5, 1e-6));
    });

    test('silence is zero and full scale is one', () {
      final silence = Uint8List(320 * 2);
      expect(normalizedRms(silence, PcmFormat(sampleRate: 16000)), 0.0);
      final full = pcm16Tone(sampleCount: 320, amplitude: 1.0);
      expect(
        normalizedRms(full, PcmFormat(sampleRate: 16000)),
        closeTo(1.0, 1e-4),
      );
    });

    test('an alternating square wave has RMS equal to its amplitude', () {
      final bytes = Uint8List(8 * 2);
      final data = ByteData.sublistView(bytes);
      final amplitude = (0.25 * 32768).round();
      for (var index = 0; index < 8; index++) {
        final value = index.isEven ? amplitude : -amplitude;
        data.setInt16(index * 2, value, Endian.little);
      }
      final level = normalizedRms(bytes, PcmFormat(sampleRate: 16000));
      expect(level, closeTo(0.25, 1e-6));
    });

    test('PCM32 float samples are measured and clamped to one', () {
      final samples = Float32List.fromList(<double>[0.25, -0.25, 0.25, -0.25]);
      final bytes = Uint8List.view(samples.buffer);
      final format = PcmFormat(
        sampleRate: 16000,
        sampleFormat: PcmSampleFormat.f32le,
      );
      expect(normalizedRms(bytes, format), closeTo(0.25, 1e-6));

      final loud = Float32List.fromList(<double>[4.0, -4.0]);
      expect(normalizedRms(Uint8List.view(loud.buffer), format), 1.0);
    });

    test('empty or truncated input yields zero', () {
      final format = PcmFormat(sampleRate: 16000);
      expect(normalizedRms(Uint8List(0), format), 0.0);
      expect(normalizedRms(Uint8List(1), format), 0.0);
    });
  });

  group('normalizedSamples', () {
    test('converts PCM16LE samples to the -1..1 range', () {
      final bytes = pcm16Tone(sampleCount: 4, amplitude: 0.5);
      final samples = normalizedSamples(bytes, PcmFormat(sampleRate: 16000));
      expect(samples, hasLength(4));
      expect(samples.every((sample) => (sample - 0.5).abs() < 1e-6), isTrue);
    });

    test('converts float samples and neutralizes non-finite values', () {
      final values = Float32List.fromList(<double>[
        0.25,
        double.nan,
        double.infinity,
        -1.5,
      ]);
      final format = PcmFormat(
        sampleRate: 16000,
        sampleFormat: PcmSampleFormat.f32le,
      );
      final samples = normalizedSamples(Uint8List.view(values.buffer), format);
      expect(samples, hasLength(4));
      expect(samples[0], closeTo(0.25, 1e-6));
      expect(samples[1], 0.0);
      expect(samples[2], 0.0);
      expect(samples[3], closeTo(-1.5, 1e-6));
    });

    test('empty or truncated input yields an empty list', () {
      final format = PcmFormat(sampleRate: 16000);
      expect(normalizedSamples(Uint8List(0), format), isEmpty);
      expect(normalizedSamples(Uint8List(1), format), isEmpty);
    });
  });

  group('rmsOfSamples', () {
    test('matches normalizedRms for the same signal', () {
      final bytes = pcm16Tone(sampleCount: 320, amplitude: 0.5);
      final format = PcmFormat(sampleRate: 16000);
      final samples = normalizedSamples(bytes, format);
      expect(
        rmsOfSamples(samples),
        closeTo(normalizedRms(bytes, format), 1e-6),
      );
    });

    test('empty input is silent', () {
      expect(rmsOfSamples(Float32List(0)), 0.0);
    });
  });
}
