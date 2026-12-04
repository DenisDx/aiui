/// Tests for the universal PCM converters (SPEC §4.2, step 7).
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'package:aiui/audio/pcm_converter.dart';
import 'package:flutter_test/flutter_test.dart';

Uint8List _s16Sine({
  required double frequency,
  required int sampleRate,
  required int samples,
  double amplitude = 0.5,
}) {
  final bytes = Uint8List(samples * 2);
  final data = ByteData.sublistView(bytes);
  for (var index = 0; index < samples; index++) {
    final value =
        amplitude * math.sin(2 * math.pi * frequency * index / sampleRate);
    data.setInt16(index * 2, (value * 32767).round(), Endian.little);
  }
  return bytes;
}

Uint8List _f32Sine({
  required double frequency,
  required int sampleRate,
  required int samples,
  double amplitude = 0.5,
}) {
  final bytes = Uint8List(samples * 4);
  final data = ByteData.sublistView(bytes);
  for (var index = 0; index < samples; index++) {
    final value =
        amplitude * math.sin(2 * math.pi * frequency * index / sampleRate);
    data.setFloat32(index * 4, value, Endian.little);
  }
  return bytes;
}

List<double> _s16ToDoubles(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  return <double>[
    for (var offset = 0; offset < bytes.length; offset += 2)
      data.getInt16(offset, Endian.little) / 32768.0,
  ];
}

List<double> _f32ToDoubles(Uint8List bytes) {
  final data = ByteData.sublistView(bytes);
  return <double>[
    for (var offset = 0; offset < bytes.length; offset += 4)
      data.getFloat32(offset, Endian.little),
  ];
}

double _rms(List<double> samples) {
  if (samples.isEmpty) return 0;
  var sum = 0.0;
  for (final sample in samples) {
    sum += sample * sample;
  }
  return math.sqrt(sum / samples.length);
}

/// Peak-equivalent amplitude of a sine (`rms * sqrt(2)`).
double _sineAmplitude(List<double> samples) => _rms(samples) * math.sqrt(2);

Uint8List _run(AudioConverter converter, Uint8List input) {
  final builder = BytesBuilder(copy: false);
  builder.add(converter.convert(input));
  builder.add(converter.flush());
  return builder.takeBytes();
}

void main() {
  const factory = DefaultAudioConverterFactory();

  test('48 kHz to 16 kHz preserves a 440 Hz sine', () {
    final input = _s16Sine(frequency: 440, sampleRate: 48000, samples: 48000);
    final output = _run(
      factory.converterFor(
        PcmFormat(sampleRate: 48000),
        PcmFormat(sampleRate: 16000),
      ),
      input,
    );
    expect(output, hasLength(16000 * 2));

    // Skip the filter transients at both ends before measuring.
    final samples = _s16ToDoubles(output).sublist(800, 16000 - 800);
    expect(_sineAmplitude(samples) / 0.5, closeTo(1.0, 0.02));
  });

  test('24 kHz to 48 kHz preserves a 1 kHz sine in f32le', () {
    final input = _f32Sine(frequency: 1000, sampleRate: 24000, samples: 24000);
    final output = _run(
      factory.converterFor(
        PcmFormat(sampleRate: 24000, sampleFormat: PcmSampleFormat.f32le),
        PcmFormat(sampleRate: 48000, sampleFormat: PcmSampleFormat.f32le),
      ),
      input,
    );
    expect(output, hasLength(48000 * 4));

    final samples = _f32ToDoubles(output).sublist(2400, 48000 - 2400);
    expect(_sineAmplitude(samples) / 0.5, closeTo(1.0, 0.02));
  });

  test('sample counts follow the rate ratio', () {
    final down = _run(
      factory.converterFor(
        PcmFormat(sampleRate: 48000),
        PcmFormat(sampleRate: 16000),
      ),
      _s16Sine(frequency: 440, sampleRate: 48000, samples: 960),
    );
    expect(down.length ~/ 2, 320);

    final up = _run(
      factory.converterFor(
        PcmFormat(sampleRate: 24000),
        PcmFormat(sampleRate: 48000),
      ),
      _s16Sine(frequency: 440, sampleRate: 24000, samples: 480),
    );
    expect(up.length ~/ 2, 960);

    final generic = _run(
      factory.converterFor(
        PcmFormat(sampleRate: 44100),
        PcmFormat(sampleRate: 16000),
      ),
      _s16Sine(frequency: 440, sampleRate: 44100, samples: 4410),
    );
    expect(generic.length ~/ 2, (4410 * 16000 / 44100).floor());
  });

  test('chunked input matches one-shot output exactly', () {
    final input = _s16Sine(frequency: 440, sampleRate: 48000, samples: 9600);
    final oneShot = _run(
      factory.converterFor(
        PcmFormat(sampleRate: 48000),
        PcmFormat(sampleRate: 16000),
      ),
      input,
    );

    final converter = factory.converterFor(
      PcmFormat(sampleRate: 48000),
      PcmFormat(sampleRate: 16000),
    );
    final builder = BytesBuilder(copy: false);
    const chunkBytes = 514; // 257 samples, deliberately not 20 ms aligned.
    for (var offset = 0; offset < input.length; offset += chunkBytes) {
      final end = math.min(offset + chunkBytes, input.length);
      builder.add(converter.convert(Uint8List.sublistView(input, offset, end)));
    }
    builder.add(converter.flush());

    expect(builder.takeBytes(), equals(oneShot));
  });

  test('content above the output Nyquist is attenuated', () {
    final input = _s16Sine(frequency: 10000, sampleRate: 48000, samples: 48000);
    final output = _run(
      factory.converterFor(
        PcmFormat(sampleRate: 48000),
        PcmFormat(sampleRate: 16000),
      ),
      input,
    );
    final samples = _s16ToDoubles(output).sublist(800, 16000 - 800);
    expect(_rms(samples), lessThan(0.05 * _rms(_s16ToDoubles(input))));
  });

  test('non-mono formats are rejected explicitly', () {
    expect(
      () => factory.converterFor(
        PcmFormat(sampleRate: 48000, channels: 2),
        PcmFormat(sampleRate: 16000),
      ),
      throwsUnsupportedError,
    );
    expect(
      () => WindowedSincPcmResampler(
        inputFormat: PcmFormat(sampleRate: 48000, channels: 2),
        outputFormat: PcmFormat(sampleRate: 16000),
      ),
      throwsUnsupportedError,
    );
  });

  test('incomplete samples and invalid formats fail explicitly', () {
    final converter = factory.converterFor(
      PcmFormat(sampleRate: 48000),
      PcmFormat(sampleRate: 16000),
    );
    expect(() => converter.convert(Uint8List(3)), throwsArgumentError);
    expect(() => PcmFormat(sampleRate: 0), throwsArgumentError);
    expect(
      () => PcmFormat(sampleRate: 16000, channels: 0),
      throwsArgumentError,
    );
  });

  test('equal formats pass bytes through unchanged', () {
    final converter = factory.converterFor(
      PcmFormat(sampleRate: 16000),
      PcmFormat(sampleRate: 16000),
    );
    final input = Uint8List.fromList(<int>[1, 2, 3, 4]);
    expect(converter.convert(input), same(input));
    expect(converter.flush(), isEmpty);
  });
}
