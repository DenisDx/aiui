/// Compact real-input FFT for the live voice indicators (SPEC §9.1, §16.4).
///
/// The recording panel needs a small, dependency-free spectrum. This is a
/// standard iterative radix-2 Cooley–Tukey transform with a Hann window and a
/// single-sided magnitude output; the buffers are reused between frames so a
/// 50 Hz capture stream does not allocate.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Reusable real-input FFT of a fixed power-of-two [size].
final class RealFft {
  /// Creates an FFT of [size] samples.
  ///
  /// [size] must be a power of two greater than one.
  RealFft({this.size = 512})
    : assert(size > 1, 'the FFT size must be greater than one'),
      assert((size & (size - 1)) == 0, 'the FFT size must be a power of two') {
    _resample = Float32List(size);
    _imaginary = Float32List(size);
    _magnitudes = Float32List(size ~/ 2);
    _cos = Float32List(size ~/ 2);
    _sin = Float32List(size ~/ 2);
    _window = Float32List(size);
    for (var index = 0; index < size ~/ 2; index++) {
      final angle = -2 * math.pi * index / size;
      _cos[index] = math.cos(angle);
      _sin[index] = math.sin(angle);
    }
    for (var index = 0; index < size; index++) {
      _window[index] = 0.5 - 0.5 * math.cos(2 * math.pi * index / size);
    }
  }

  /// Number of input samples per transform.
  final int size;

  late final Float32List _resample;
  late final Float32List _imaginary;
  late final Float32List _magnitudes;
  late final Float32List _cos;
  late final Float32List _sin;
  late final Float32List _window;

  /// Single-sided magnitudes of the most recent [analyze] call.
  ///
  /// The view is reused; callers must copy it before the next transform.
  Float32List get magnitudes => _magnitudes;

  /// Windows the newest samples and computes the single-sided magnitudes.
  ///
  /// Samples shorter than [size] are zero-padded and longer input is truncated
  /// to its newest [size] samples. Magnitudes are scaled so a full-scale sine
  /// at a bin centre reads approximately `1.0`.
  void analyze(Float32List samples) {
    final count = math.min(samples.length, size);
    final offset = samples.length - count;
    for (var index = 0; index < size; index++) {
      _resample[index] = index < count
          ? samples[offset + index] * _window[index]
          : 0.0;
      _imaginary[index] = 0;
    }
    _transform();
    // Single-sided amplitude (x2) and Hann coherent-gain (x2) correction.
    final scale = 4.0 / size;
    for (var index = 0; index < _magnitudes.length; index++) {
      final real = _resample[index];
      final imaginary = _imaginary[index];
      _magnitudes[index] =
          scale * math.sqrt(real * real + imaginary * imaginary);
    }
  }

  void _transform() {
    // Bit-reversal permutation.
    for (var index = 1, reversed = 0; index < size; index++) {
      var bit = size >> 1;
      while ((reversed & bit) != 0) {
        reversed ^= bit;
        bit >>= 1;
      }
      reversed ^= bit;
      if (index < reversed) {
        final real = _resample[index];
        _resample[index] = _resample[reversed];
        _resample[reversed] = real;
        final imaginary = _imaginary[index];
        _imaginary[index] = _imaginary[reversed];
        _imaginary[reversed] = imaginary;
      }
    }
    // Butterflies, stage by stage.
    for (var length = 2; length <= size; length <<= 1) {
      final half = length >> 1;
      final step = size ~/ length;
      for (var start = 0; start < size; start += length) {
        for (var index = 0; index < half; index++) {
          final other = start + index + half;
          final cos = _cos[index * step];
          final sin = _sin[index * step];
          final real = _resample[other] * cos - _imaginary[other] * sin;
          final imaginary = _resample[other] * sin + _imaginary[other] * cos;
          _resample[other] = _resample[start + index] - real;
          _imaginary[other] = _imaginary[start + index] - imaginary;
          _resample[start + index] += real;
          _imaginary[start + index] += imaginary;
        }
      }
    }
  }
}

/// Folds single-sided [magnitudes] into [bins] normalized display bands.
///
/// Only the [minHz]–[maxHz] band of the [sampleRate] input is rendered, so the
/// 16 kHz capture shows the speech band (~50–3000 Hz) instead of the mostly
/// empty high half of the Nyquist range. Each band keeps the peak magnitude of
/// its frequency range, converts it to dB relative to full scale and clamps it
/// to `floorDb..ceilingDb`, so silence draws nothing and a loud tone approaches
/// `1.0`. DC is ignored. A non-positive [sampleRate] keeps the whole spectrum.
List<double> spectrumBands(
  Float32List magnitudes, {
  int bins = 24,
  double sampleRate = 16000,
  double minHz = 50,
  double maxHz = 3000,
  double floorDb = -60,
  double ceilingDb = 0,
}) {
  if (bins <= 0) return const <double>[];
  final result = List<double>.filled(bins, 0);
  if (magnitudes.isEmpty || ceilingDb <= floorDb) return result;
  var start = magnitudes.length > 2 ? 1 : 0;
  var end = magnitudes.length;
  if (sampleRate > 0 && maxHz > minHz) {
    final binHz = sampleRate / (magnitudes.length * 2);
    start = math.max(start, (minHz / binHz).floor());
    end = math.min(end, (maxHz / binHz).ceil());
  }
  if (end <= start) {
    end = magnitudes.length;
    start = magnitudes.length > 2 ? 1 : 0;
  }
  final usable = end - start;
  if (usable <= 0) return result;
  for (var band = 0; band < bins; band++) {
    final from = start + band * usable ~/ bins;
    final to = math.max(from + 1, start + (band + 1) * usable ~/ bins);
    var peak = 0.0;
    for (var index = from; index < to; index++) {
      if (magnitudes[index] > peak) peak = magnitudes[index];
    }
    if (peak <= 0) continue;
    final decibels = 20 * math.log(peak) / math.ln10;
    result[band] = ((decibels - floorDb) / (ceilingDb - floorDb)).clamp(
      0.0,
      1.0,
    );
  }
  return result;
}
