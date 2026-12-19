/// Universal PCM audio converters (SPEC §4.2, §17.3).
///
/// A node declares the format it needs and asks an [AudioConverterFactory] for
/// a converter between the incoming [PcmFormat] and that format, so no node
/// reimplements sample-format handling or resampling. Converters are
/// deterministic, do no I/O and hold no secrets.
///
/// **Algorithm.** [WindowedSincPcmResampler] is a band-limited windowed-sinc
/// interpolator with a Blackman window and eight zero crossings on each side.
/// Downsampling stretches the kernel by `inputRate / outputRate` and lowers the
/// cutoff to the output Nyquist, so frequencies above it are attenuated
/// (roughly -58 dB in the stopband) instead of being aliased. Each output
/// weight set is normalized, which gives unity DC gain. This is a short,
/// deterministic design suitable for Stage 1 speech audio; it is not intended
/// for critical music resampling. The streaming state delays the first outputs
/// by the kernel half-width (24 input samples for 48 kHz → 16 kHz, about
/// 0.5 ms) so that chunk boundaries do not create discontinuities; [flush]
/// emits the tail with zero padding.
library;

import 'dart:math' as math;
import 'dart:typed_data';

/// PCM sample encodings accepted by the converters (SPEC §4.2 `codec` names).
enum PcmSampleFormat {
  /// Signed 16-bit little-endian.
  s16le,

  /// 32-bit IEEE-754 little-endian.
  f32le,
}

/// Describes a PCM stream: sample rate, channel count and sample encoding.
///
/// The converters in this library support mono only; a multi-channel format is
/// rejected explicitly by [DefaultAudioConverterFactory] rather than mixed
/// down implicitly.
final class PcmFormat {
  /// Creates a PCM format.
  ///
  /// Throws [ArgumentError] when [sampleRate] or [channels] is not positive.
  PcmFormat({
    required this.sampleRate,
    this.channels = 1,
    this.sampleFormat = PcmSampleFormat.s16le,
  }) {
    if (sampleRate <= 0) {
      throw ArgumentError.value(
        sampleRate,
        'sampleRate',
        'a PCM sample rate must be positive',
      );
    }
    if (channels <= 0) {
      throw ArgumentError.value(
        channels,
        'channels',
        'a PCM channel count must be positive',
      );
    }
  }

  /// Samples per second.
  final int sampleRate;

  /// Interleaved channel count.
  final int channels;

  /// Sample encoding.
  final PcmSampleFormat sampleFormat;

  /// Whether this format is mono.
  bool get isMono => channels == 1;

  /// Bytes occupied by one sample (one channel).
  int get bytesPerSample => switch (sampleFormat) {
    PcmSampleFormat.s16le => 2,
    PcmSampleFormat.f32le => 4,
  };

  @override
  bool operator ==(Object other) =>
      other is PcmFormat &&
      other.sampleRate == sampleRate &&
      other.channels == channels &&
      other.sampleFormat == sampleFormat;

  @override
  int get hashCode => Object.hash(sampleRate, channels, sampleFormat);

  @override
  String toString() =>
      'PcmFormat(${sampleRate}Hz, ${channels}ch, ${sampleFormat.name})';
}

/// Converts PCM bytes from [inputFormat] to [outputFormat].
///
/// Implementations may be stateful: [convert] keeps filter and phase state so
/// that a stream fed in arbitrary chunks is filtered as one continuous signal.
/// Call [flush] when the stream ends to obtain the delayed tail, then the
/// converter is reset and may be reused for a new stream.
abstract interface class AudioConverter {
  /// Format of the bytes passed to [convert].
  PcmFormat get inputFormat;

  /// Format of the bytes returned by [convert] and [flush].
  PcmFormat get outputFormat;

  /// Converts a chunk of complete input samples.
  ///
  /// Returns every output sample whose kernel support is fully available;
  /// a final short tail is returned by [flush]. Throws [ArgumentError] when
  /// [input] does not contain a whole number of samples. A pass-through
  /// converter may return [input] unchanged when no conversion is needed.
  Uint8List convert(Uint8List input);

  /// Returns the remaining output for all input passed so far and resets.
  ///
  /// Missing future input is treated as silence. The converter must not be fed
  /// more data until a new stream is started.
  Uint8List flush();

  /// Discards buffered input, output and phase state.
  void reset();
}

/// Creates an [AudioConverter] for a given format pair.
abstract interface class AudioConverterFactory {
  /// Returns a converter from [input] to [output].
  ///
  /// Throws [UnsupportedError] for formats this factory cannot convert (the
  /// default factory supports mono PCM only).
  AudioConverter converterFor(PcmFormat input, PcmFormat output);
}

/// The default PCM converter selection.
///
/// Equal formats use a pass-through converter; mono rate or sample-format
/// changes use [WindowedSincPcmResampler]. Non-mono input is an explicit
/// [UnsupportedError], never a silent mixdown.
final class DefaultAudioConverterFactory implements AudioConverterFactory {
  /// Creates the factory.
  const DefaultAudioConverterFactory();

  @override
  AudioConverter converterFor(PcmFormat input, PcmFormat output) {
    if (!input.isMono || !output.isMono) {
      throw UnsupportedError(
        'PCM converters support mono only; got ${input.channels} channel(s) '
        'in and ${output.channels} channel(s) out',
      );
    }
    if (input == output) return IdentityAudioConverter(input);
    return WindowedSincPcmResampler(inputFormat: input, outputFormat: output);
  }
}

/// Resamples normalized mono [samples] in `-1..1` between sample rates.
///
/// Returns [samples] unchanged when the rates are equal or the input is empty.
/// Uses [WindowedSincPcmResampler] over F32LE bytes so the full normalized
/// range survives without PCM16 quantization.
Float32List resampleNormalizedSamples(
  Float32List samples, {
  required int inputSampleRate,
  required int outputSampleRate,
}) {
  if (samples.isEmpty || inputSampleRate == outputSampleRate) return samples;
  final inputFormat = PcmFormat(
    sampleRate: inputSampleRate,
    sampleFormat: PcmSampleFormat.f32le,
  );
  final outputFormat = PcmFormat(
    sampleRate: outputSampleRate,
    sampleFormat: PcmSampleFormat.f32le,
  );
  final converter = const DefaultAudioConverterFactory().converterFor(
    inputFormat,
    outputFormat,
  );
  final data = ByteData(samples.length * 4);
  for (var index = 0; index < samples.length; index++) {
    data.setFloat32(index * 4, samples[index], Endian.little);
  }
  final builder = BytesBuilder(copy: false)
    ..add(converter.convert(data.buffer.asUint8List()))
    ..add(converter.flush());
  final output = builder.takeBytes();
  final outputData = ByteData.sublistView(output);
  final result = Float32List(output.length ~/ 4);
  for (var index = 0; index < result.length; index++) {
    result[index] = outputData.getFloat32(index * 4, Endian.little);
  }
  return result;
}

/// A pass-through converter for identical formats.
final class IdentityAudioConverter implements AudioConverter {
  /// Creates an identity converter for [format].
  const IdentityAudioConverter(this.inputFormat) : outputFormat = inputFormat;

  @override
  final PcmFormat inputFormat;

  @override
  final PcmFormat outputFormat;

  @override
  Uint8List convert(Uint8List input) => input;

  @override
  Uint8List flush() => Uint8List(0);

  @override
  void reset() {}
}

/// Band-limited windowed-sinc PCM resampler (mono, s16le or f32le).
///
/// The implementation is documented in the library comment. The kernel covers
/// eight zero crossings on each side; its half-width grows by `inRate/outRate`
/// when downsampling. Weights are normalized per output sample.
final class WindowedSincPcmResampler implements AudioConverter {
  /// Creates a resampler from [inputFormat] to [outputFormat].
  ///
  /// Throws [UnsupportedError] when either format is not mono.
  factory WindowedSincPcmResampler({
    required PcmFormat inputFormat,
    required PcmFormat outputFormat,
  }) {
    if (!inputFormat.isMono || !outputFormat.isMono) {
      throw UnsupportedError(
        'PCM resampling supports mono only; got ${inputFormat.channels} '
        'channel(s) in and ${outputFormat.channels} channel(s) out',
      );
    }
    final ratio = outputFormat.sampleRate / inputFormat.sampleRate;
    final cutoff = math.min(1.0, ratio);
    return WindowedSincPcmResampler._(
      inputFormat,
      outputFormat,
      ratio,
      cutoff,
      _zeroCrossings / cutoff,
    );
  }

  WindowedSincPcmResampler._(
    this.inputFormat,
    this.outputFormat,
    this._ratio,
    this._cutoff,
    this._halfWidth,
  );

  /// Zero crossings of the sinc kernel on each side.
  static const int _zeroCrossings = 8;

  @override
  final PcmFormat inputFormat;

  @override
  final PcmFormat outputFormat;

  /// Output samples per input sample.
  final double _ratio;

  /// Kernel cutoff relative to the input Nyquist (1 for upsampling).
  final double _cutoff;

  /// Kernel half-width in input samples.
  final double _halfWidth;

  /// Input samples from the absolute index [_historyBase], as doubles.
  final List<double> _history = <double>[];

  /// Absolute input sample index of `_history[0]`.
  int _historyBase = 0;

  /// Total complete input samples received.
  int _fedSamples = 0;

  /// Total output samples produced.
  int _emittedSamples = 0;

  @override
  Uint8List convert(Uint8List input) {
    if (input.isEmpty) return Uint8List(0);
    _append(input);
    return _drain(finalPass: false);
  }

  @override
  Uint8List flush() {
    final tail = _drain(finalPass: true);
    reset();
    return tail;
  }

  @override
  void reset() {
    _history.clear();
    _historyBase = 0;
    _fedSamples = 0;
    _emittedSamples = 0;
  }

  /// Decodes [bytes] into doubles and appends them to the history.
  void _append(Uint8List bytes) {
    final sampleBytes = inputFormat.bytesPerSample;
    if (bytes.length % sampleBytes != 0) {
      throw ArgumentError.value(
        bytes.length,
        'input',
        'a ${inputFormat.sampleFormat.name} chunk must contain a whole '
            'number of $sampleBytes-byte samples',
      );
    }
    final data = ByteData.sublistView(bytes);
    switch (inputFormat.sampleFormat) {
      case PcmSampleFormat.s16le:
        for (var offset = 0; offset < bytes.length; offset += 2) {
          _history.add(data.getInt16(offset, Endian.little) / 32768.0);
        }
      case PcmSampleFormat.f32le:
        for (var offset = 0; offset < bytes.length; offset += 4) {
          _history.add(data.getFloat32(offset, Endian.little));
        }
    }
    _fedSamples += bytes.length ~/ sampleBytes;
  }

  /// Produces all currently available output samples.
  Uint8List _drain({required bool finalPass}) {
    final outputLimit = (_fedSamples * _ratio).floor();
    final samples = <double>[];
    while (true) {
      if (finalPass && _emittedSamples >= outputLimit) break;
      final position = _emittedSamples / _ratio;
      if (!finalPass) {
        final lastNeeded = position.floor() + _halfWidth.ceil();
        if (lastNeeded > _fedSamples - 1) break;
      }
      samples.add(_interpolate(position));
      _emittedSamples++;
    }
    _trim();
    return _encode(samples);
  }

  /// Drops history that the next output sample can no longer reference.
  void _trim() {
    final nextPosition = _emittedSamples / _ratio;
    final keepFrom = (nextPosition - _halfWidth).floor();
    final drop = keepFrom - _historyBase;
    if (drop <= 0) return;
    final count = math.min(drop, _history.length);
    _history.removeRange(0, count);
    _historyBase += count;
  }

  /// Interpolates one output sample at [position] (input-sample coordinates).
  double _interpolate(double position) {
    final start = (position - _halfWidth).floor();
    final end = (position + _halfWidth).ceil();
    var weighted = 0.0;
    var weightSum = 0.0;
    for (var index = start; index <= end; index++) {
      final weight = _kernel(position - index);
      if (weight == 0) continue;
      weightSum += weight;
      weighted += _sampleAt(index) * weight;
    }
    if (weightSum == 0) return 0;
    return weighted / weightSum;
  }

  /// Blackman-windowed sinc kernel at [offset] input samples.
  double _kernel(double offset) {
    final distance = offset.abs();
    if (distance > _halfWidth) return 0;
    final phase = math.pi * _cutoff * offset;
    final sinc = phase == 0 ? 1.0 : math.sin(phase) / phase;
    final windowX = offset / _halfWidth;
    final window =
        0.42 +
        0.5 * math.cos(math.pi * windowX) +
        0.08 * math.cos(2 * math.pi * windowX);
    return _cutoff * sinc * window;
  }

  /// Returns input sample [index], or zero outside the received stream.
  double _sampleAt(int index) {
    final local = index - _historyBase;
    if (local < 0 || local >= _history.length) return 0;
    return _history[local];
  }

  /// Encodes [samples] in [outputFormat].
  Uint8List _encode(List<double> samples) {
    final sampleBytes = outputFormat.bytesPerSample;
    final bytes = Uint8List(samples.length * sampleBytes);
    final data = ByteData.sublistView(bytes);
    for (var index = 0; index < samples.length; index++) {
      final value = samples[index];
      switch (outputFormat.sampleFormat) {
        case PcmSampleFormat.s16le:
          final clamped = value.isNaN ? 0.0 : value.clamp(-1.0, 1.0);
          var encoded = (clamped * 32768.0).round();
          if (encoded > 32767) encoded = 32767;
          if (encoded < -32768) encoded = -32768;
          data.setInt16(index * 2, encoded, Endian.little);
        case PcmSampleFormat.f32le:
          data.setFloat32(index * 4, value, Endian.little);
      }
    }
    return bytes;
  }
}
