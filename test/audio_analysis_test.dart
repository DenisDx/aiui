// The live audio analysis primitives: FFT, display spectrum and the rolling
// sample buffer used by the spectrum/waveform indicators.

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aiui/audio/fft.dart';
import 'package:aiui/audio/live_audio_analysis.dart';
import 'package:flutter_test/flutter_test.dart';

Float32List _sine({
  int sampleCount = 512,
  double amplitude = 1,
  double frequency = 1000,
  int sampleRate = 16000,
}) {
  final samples = Float32List(sampleCount);
  for (var index = 0; index < sampleCount; index++) {
    samples[index] =
        amplitude * math.sin(2 * math.pi * frequency * index / sampleRate);
  }
  return samples;
}

int _argMax(List<double> values) {
  var best = 0;
  for (var index = 1; index < values.length; index++) {
    if (values[index] > values[best]) best = index;
  }
  return best;
}

void main() {
  group('RealFft', () {
    test('a Hann-windowed impulse has an almost flat spectrum', () {
      final fft = RealFft(size: 64);
      final impulse = Float32List(64)..[32] = 1;
      fft.analyze(impulse);
      final magnitudes = fft.magnitudes;
      expect(magnitudes, hasLength(32));
      // The window at the centre is 1; every bin is 2/N after scaling.
      for (final magnitude in magnitudes) {
        expect(magnitude, closeTo(4 / 64, 1e-5));
      }
    });

    test('a 1 kHz tone peaks in the matching spectrum bin', () {
      final fft = RealFft(size: 512);
      fft.analyze(_sine());
      var peak = 0;
      for (var index = 1; index < fft.magnitudes.length; index++) {
        if (fft.magnitudes[index] > fft.magnitudes[peak]) peak = index;
      }
      // 512-point FFT at 16 kHz: 31.25 Hz per bin, 1 kHz lands near bin 32.
      expect(peak, inInclusiveRange(31, 33));
      // The coherent-gain correction restores the full-scale amplitude.
      expect(fft.magnitudes[peak], closeTo(1.0, 0.1));
    });
  });

  group('spectrumBands', () {
    test('silence draws nothing', () {
      final bands = spectrumBands(Float32List(256));
      expect(bands, hasLength(24));
      expect(bands.every((band) => band == 0), isTrue);
    });

    test('a tone produces a normalized band peak', () {
      final fft = RealFft(size: 512)..analyze(_sine());
      final bands = spectrumBands(fft.magnitudes, bins: 24);
      expect(bands, hasLength(24));
      expect(bands.every((band) => band >= 0 && band <= 1), isTrue);
      final peak = _argMax(bands);
      // 50–3000 Hz over 24 bands puts a 1 kHz tone around the eighth band.
      expect(peak, inInclusiveRange(6, 9));
      expect(bands[peak], greaterThan(0.6));
    });

    test('frequencies outside the 50–3000 Hz band are not drawn', () {
      final high = RealFft(size: 512)
        ..analyze(_sine(frequency: 6000, amplitude: 0.8));
      final bands = spectrumBands(high.magnitudes, bins: 24);
      expect(bands.every((band) => band < 0.1), isTrue);

      final lowTone = RealFft(size: 512)
        ..analyze(_sine(frequency: 400, amplitude: 0.8));
      final lowBands = spectrumBands(lowTone.magnitudes, bins: 24);
      expect(_argMax(lowBands), inInclusiveRange(1, 4));
    });

    test('custom bin counts and an empty spectrum are supported', () {
      expect(spectrumBands(Float32List(0), bins: 8), hasLength(8));
      expect(
        spectrumBands(Float32List(0), bins: 8).every((b) => b == 0),
        isTrue,
      );
      expect(spectrumBands(Float32List(16), bins: 0), isEmpty);
    });
  });

  group('AudioSampleRingBuffer', () {
    test('keeps the newest samples in oldest-to-newest order', () {
      final buffer = AudioSampleRingBuffer(capacity: 5);
      buffer.add(Float32List.fromList(<double>[0.1, 0.2, 0.3]), sampleRate: 10);
      buffer.add(Float32List.fromList(<double>[0.4, 0.5, 0.6]), sampleRate: 10);
      expect(buffer.length, 5);
      expect(
        buffer.latest(5),
        orderedEquals(Float32List.fromList(<double>[0.2, 0.3, 0.4, 0.5, 0.6])),
      );
      expect(buffer.latest(99), orderedEquals(buffer.latest(5)));
      expect(buffer.latest(0), isEmpty);
    });

    test('clamps values and replaces non-finite samples with zero', () {
      final buffer = AudioSampleRingBuffer(capacity: 4);
      buffer.add(
        Float32List.fromList(<double>[2, -2, double.nan, double.infinity]),
        sampleRate: 10,
      );
      expect(
        buffer.latest(4),
        orderedEquals(Float32List.fromList(<double>[1, -1, 0, 0])),
      );
    });

    test('a sample-rate change starts a fresh timeline', () {
      final buffer = AudioSampleRingBuffer(capacity: 4);
      buffer.add(Float32List.fromList(<double>[1, 1]), sampleRate: 10);
      buffer.add(Float32List.fromList(<double>[0.5, 0.5]), sampleRate: 20);
      expect(buffer.sampleRate, 20);
      expect(buffer.length, 2);
      expect(
        buffer.latest(4),
        orderedEquals(Float32List.fromList(<double>[0.5, 0.5])),
      );
    });

    test('the capacity follows the window and the sample rate', () {
      final buffer = AudioSampleRingBuffer(
        window: const Duration(seconds: 1),
        maxCapacity: 1000,
      );
      buffer.add(Float32List(3), sampleRate: 100);
      expect(buffer.capacity, 100);
    });

    test('envelope splits the history into min/max columns', () {
      final buffer = AudioSampleRingBuffer(capacity: 10);
      buffer.add(
        Float32List.fromList(<double>[
          -0.5,
          0.5,
          -0.5,
          0.5,
          -0.5,
          0.5,
          -0.5,
          0.5,
          -0.5,
          0.5,
        ]),
        sampleRate: 10,
      );
      final columns = buffer.envelope(2);
      expect(columns, hasLength(2));
      for (final column in columns) {
        expect(column.min, -0.5);
        expect(column.max, 0.5);
      }
    });

    test('the waveform starts at the right and scrolls left', () {
      final buffer = AudioSampleRingBuffer(capacity: 10);
      buffer.add(Float32List.fromList(<double>[1, 1, 1, 1, 1]), sampleRate: 10);
      final partial = buffer.envelope(2);
      // The left slot is not captured yet; the newest samples fill the right.
      expect(partial.first.isSilent, isTrue);
      expect(partial.last.max, 1);

      buffer.add(
        Float32List.fromList(<double>[-1, -1, -1, -1, -1]),
        sampleRate: 10,
      );
      final full = buffer.envelope(2);
      expect(full.first.max, 1);
      expect(full.last.min, -1);
    });

    test('an empty buffer yields silent columns', () {
      final buffer = AudioSampleRingBuffer(capacity: 8);
      final columns = buffer.envelope(3);
      expect(columns, hasLength(3));
      expect(columns.every((column) => column.isSilent), isTrue);
      expect(buffer.envelope(0), isEmpty);
      expect(buffer.all(), isEmpty);
    });

    test('clear forgets the samples and the rate', () {
      final buffer = AudioSampleRingBuffer(capacity: 4);
      buffer.add(Float32List.fromList(<double>[1, 2]), sampleRate: 10);
      buffer.clear();
      expect(buffer.isEmpty, isTrue);
      expect(buffer.sampleRate, 0);
    });
  });
}
