/// Kaldi-compatible 80-bin log-mel fbank frontend for CAM++ speaker
/// embeddings.
///
/// Matches the sherpa-onnx feature extractor configuration used by the native
/// `SpeakerEmbeddingExtractor` for 3D-Speaker models:
/// - 16 kHz mono float samples in `[-1, 1]`
/// - 25 ms frames (400 samples), 10 ms hop (160 samples), snip_edges=false
///   (reflected edges, frame count rounded to the nearest length/hop)
/// - Povey window `(0.5 - 0.5*cos(2*pi*i/(N-1)))^0.85`
/// - DC offset removal, pre-emphasis 0.97
/// - 512-point FFT power spectrum, 80 Kaldi mel filters, low 20 Hz,
///   high 7600 Hz (Nyquist - 400), natural log with float epsilon floor
/// - per-utterance mean subtraction per feature (model metadata
///   `feature_normalize_type = global-mean`; no variance division)
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// Sample rate expected by the fbank frontend and CAM++ model.
const int fbankSampleRate = 16000;

/// Number of mel feature bins produced per frame.
const int fbankNumMelBins = 80;

/// Frame length in samples (25 ms at 16 kHz).
const int fbankFrameLength = 400;

/// Frame hop in samples (10 ms at 16 kHz).
const int fbankFrameShift = 160;

/// Padded FFT size (next power of two above [fbankFrameLength]).
const int fbankFftSize = 512;

const int _lowFreq = 20;
const int _highFreq = 7600;
const double _preEmphasis = 0.97;
const double _logFloor = 1.1920928955078125e-7; // float32 epsilon

/// Number of fbank frames for [sampleCount] 16 kHz samples.
///
/// With `snip_edges=false` Kaldi rounds `sampleCount / shift` to the nearest
/// integer; edge samples are reflected into the first/last frames.
int fbankFrameCount(int sampleCount) {
  if (sampleCount <= 0) {
    return 0;
  }
  return (sampleCount + fbankFrameShift ~/ 2) ~/ fbankFrameShift;
}

/// Computes flattened `frames * 80` log-mel fbank features for
/// [pcm16le16khz] (mono float samples normalized to `[-1, 1]` at 16 kHz),
/// with per-feature mean subtraction across the utterance.
///
/// The result is row-major: frame `t`, bin `m` is at `t * 80 + m`. Returns an
/// empty list when the input has no complete/rounded frames.
Float32List fbank(Float32List pcm16le16khz) {
  final frameCount = fbankFrameCount(pcm16le16khz.length);
  if (frameCount == 0) {
    return Float32List(0);
  }
  final plan = _FbankPlan.instance;
  final features = Float32List(frameCount * fbankNumMelBins);
  final frame = Float64List(fbankFftSize);
  final real = Float64List(fbankFftSize);
  final imaginary = Float64List(fbankFftSize);
  final power = Float64List(fbankFftSize ~/ 2 + 1);

  for (var t = 0; t < frameCount; t++) {
    plan.extractFrame(pcm16le16khz, t, frame);
    plan.powerSpectrum(frame, real, imaginary, power);
    plan.logMel(power, features, t * fbankNumMelBins);
  }

  // Per-feature mean normalisation (sherpa-onnx "global-mean").
  final frames = frameCount.toDouble();
  for (var m = 0; m < fbankNumMelBins; m++) {
    var sum = 0.0;
    for (var t = 0; t < frameCount; t++) {
      sum += features[t * fbankNumMelBins + m];
    }
    final mean = sum / frames;
    for (var t = 0; t < frameCount; t++) {
      features[t * fbankNumMelBins + m] -= mean;
    }
  }
  return features;
}

final class _MelBin {
  const _MelBin(this.firstBin, this.weights);

  final int firstBin;
  final Float64List weights;
}

final class _FbankPlan {
  _FbankPlan._()
    : _window = _makePoveyWindow(fbankFrameLength),
      _melBins = _makeKaldiMelBins(),
      _bitReversed = _makeBitReversal(fbankFftSize),
      _cos = Float64List(fbankFftSize ~/ 2),
      _sin = Float64List(fbankFftSize ~/ 2) {
    for (var i = 0; i < fbankFftSize ~/ 2; i++) {
      final angle = -2 * math.pi * i / fbankFftSize;
      _cos[i] = math.cos(angle);
      _sin[i] = math.sin(angle);
    }
  }

  static final _FbankPlan instance = _FbankPlan._();

  final Float64List _window;
  final List<_MelBin> _melBins;
  final Int32List _bitReversed;
  final Float64List _cos;
  final Float64List _sin;

  static Float64List _makePoveyWindow(int length) {
    final window = Float64List(length);
    final a = 2 * math.pi / (length - 1);
    for (var i = 0; i < length; i++) {
      final value = 0.5 - 0.5 * math.cos(a * i);
      window[i] = math.pow(value, 0.85).toDouble();
    }
    return window;
  }

  static Int32List _makeBitReversal(int size) {
    final result = Int32List(size);
    var reversed = 0;
    for (var i = 1; i < size; i++) {
      var bit = size >> 1;
      while ((reversed & bit) != 0) {
        reversed ^= bit;
        bit >>= 1;
      }
      reversed ^= bit;
      result[i] = reversed;
    }
    return result;
  }

  static double _melScale(double freq) => 1127.0 * math.log(1.0 + freq / 700.0);

  static List<_MelBin> _makeKaldiMelBins() {
    const numFftBins = fbankFftSize ~/ 2;
    const fftBinWidth = fbankSampleRate / fbankFftSize;
    final melLow = _melScale(_lowFreq.toDouble());
    final melHigh = _melScale(_highFreq.toDouble());
    final melDelta = (melHigh - melLow) / (fbankNumMelBins + 1);

    final bins = <_MelBin>[];
    for (var bin = 0; bin < fbankNumMelBins; bin++) {
      final leftMel = melLow + bin * melDelta;
      final centerMel = melLow + (bin + 1) * melDelta;
      final rightMel = melLow + (bin + 2) * melDelta;
      final weights = Float64List(numFftBins);
      var first = -1;
      var last = -1;
      for (var i = 0; i < numFftBins; i++) {
        final mel = _melScale(fftBinWidth * i);
        if (mel > leftMel && mel < rightMel) {
          weights[i] = mel <= centerMel
              ? (mel - leftMel) / (centerMel - leftMel)
              : (rightMel - mel) / (rightMel - centerMel);
          if (first == -1) {
            first = i;
          }
          last = i;
        }
      }
      if (first == -1) {
        bins.add(_MelBin(0, Float64List(0)));
      } else {
        bins.add(
          _MelBin(first, Float64List.sublistView(weights, first, last + 1)),
        );
      }
    }
    return bins;
  }

  /// Fills [out] with the 512-sample padded, DC-removed, pre-emphasized,
  /// Povey-windowed frame [index] (Kaldi `snip_edges=false` reflection).
  void extractFrame(Float32List samples, int index, Float64List out) {
    final length = samples.length;
    final start =
        index * fbankFrameShift + fbankFrameShift ~/ 2 - fbankFrameLength ~/ 2;

    var sum = 0.0;
    for (var s = 0; s < fbankFrameLength; s++) {
      var source = start + s;
      while (source < 0 || source >= length) {
        source = source < 0 ? -source - 1 : 2 * length - 1 - source;
      }
      final value = samples[source];
      out[s] = value;
      sum += value;
    }
    final mean = sum / fbankFrameLength;
    for (var s = 0; s < fbankFrameLength; s++) {
      out[s] -= mean;
    }
    for (var s = fbankFrameLength - 1; s > 0; s--) {
      out[s] -= _preEmphasis * out[s - 1];
    }
    out[0] -= _preEmphasis * out[0];
    for (var s = 0; s < fbankFrameLength; s++) {
      out[s] *= _window[s];
    }
    for (var s = fbankFrameLength; s < fbankFftSize; s++) {
      out[s] = 0;
    }
  }

  /// Computes the single-sided power spectrum of [frame] into [power].
  void powerSpectrum(
    Float64List frame,
    Float64List real,
    Float64List imaginary,
    Float64List power,
  ) {
    const size = fbankFftSize;
    for (var i = 0; i < size; i++) {
      real[i] = frame[i];
      imaginary[i] = 0;
    }
    // Bit-reversal permutation.
    for (var i = 0; i < size; i++) {
      final j = _bitReversed[i];
      if (i < j) {
        final tr = real[i];
        real[i] = real[j];
        real[j] = tr;
        final ti = imaginary[i];
        imaginary[i] = imaginary[j];
        imaginary[j] = ti;
      }
    }
    // Iterative radix-2 butterflies.
    for (var length = 2; length <= size; length <<= 1) {
      final half = length >> 1;
      final step = size ~/ length;
      for (var start = 0; start < size; start += length) {
        for (var k = 0; k < half; k++) {
          final other = start + k + half;
          final cos = _cos[k * step];
          final sin = _sin[k * step];
          final tr = real[other] * cos - imaginary[other] * sin;
          final ti = real[other] * sin + imaginary[other] * cos;
          real[other] = real[start + k] - tr;
          imaginary[other] = imaginary[start + k] - ti;
          real[start + k] += tr;
          imaginary[start + k] += ti;
        }
      }
    }
    for (var i = 0; i <= size ~/ 2; i++) {
      power[i] = real[i] * real[i] + imaginary[i] * imaginary[i];
    }
  }

  /// Applies the mel filter bank and log to [power], writing 80 floats at
  /// [outOffset] in [out].
  void logMel(Float64List power, Float32List out, int outOffset) {
    for (var bin = 0; bin < fbankNumMelBins; bin++) {
      final filter = _melBins[bin];
      var energy = 0.0;
      final weights = filter.weights;
      for (var k = 0; k < weights.length; k++) {
        energy += weights[k] * power[filter.firstBin + k];
      }
      if (energy < _logFloor) {
        energy = _logFloor;
      }
      out[outOffset + bin] = math.log(energy);
    }
  }
}
