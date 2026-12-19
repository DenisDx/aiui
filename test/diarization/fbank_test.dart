import 'dart:math';
import 'dart:typed_data';

import 'package:aiui/diarization/fbank.dart';
import 'package:flutter_test/flutter_test.dart';

/// 2 s of a 440 Hz sine followed by 1 s of silence at 16 kHz.
Float32List _syntheticAudio() {
  final samples = Float32List(16000 * 3);
  const speechEnd = 16000 * 2;
  for (var i = 0; i < speechEnd; i++) {
    final t = i / 16000;
    samples[i] = 0.3 * sin(2 * pi * 440 * t);
  }
  return samples;
}

void main() {
  test('frame count uses rounded length/hop with reflected edges', () {
    expect(fbankFrameCount(0), 0);
    expect(fbankFrameCount(160), 1);
    expect(fbankFrameCount(400), 3);
    expect(fbankFrameCount(16000), 100);
    expect(fbankFrameCount(16000 * 3), 300);
    expect(fbankFrameCount(59444), 372);
  });

  test('returns flattened finite 80-bin features with mean subtraction', () {
    final features = fbank(_syntheticAudio());
    const frames = 300;
    expect(features, isA<Float32List>());
    expect(features.length, frames * fbankNumMelBins);
    expect(features.every((value) => value.isFinite), isTrue);
    expect(features.any((value) => value.abs() > 1e-3), isTrue);

    // Per-feature mean normalisation (global-mean) removes each column mean.
    for (var m = 0; m < fbankNumMelBins; m++) {
      var sum = 0.0;
      for (var t = 0; t < frames; t++) {
        sum += features[t * fbankNumMelBins + m];
      }
      expect(sum.abs() / frames, lessThan(1e-4));
    }
  });

  test('handles empty and very short inputs', () {
    expect(fbank(Float32List(0)), isEmpty);
    final short = fbank(Float32List(100));
    expect(short.length, fbankNumMelBins);
    expect(short.every((value) => value.isFinite), isTrue);
  });

  test('silence normalises to zero features and is deterministic', () {
    final silence = fbank(Float32List(16000));
    expect(silence.length, 100 * fbankNumMelBins);
    expect(silence.every((value) => value == 0.0), isTrue);

    final audio = _syntheticAudio();
    final first = fbank(audio);
    final second = fbank(audio);
    expect(first, orderedEquals(second));
  });
}
