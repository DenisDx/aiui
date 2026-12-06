/// Normalized amplitude measurement for captured PCM (SPEC §9.1).
///
/// Both the energy VAD and the voice-chat recording panel need the same cheap
/// per-frame level. This helper is the single measure: one RMS pass over the
/// samples, no copies and no allocation beyond the byte view.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'pcm_converter.dart';

/// Normalized RMS amplitude in `0..1` of mono PCM [pcm] in [format].
///
/// Each sample is scaled to `[-1, 1]` before squaring, so a full-scale square
/// wave yields `1.0` and silence yields `0.0`. Empty or truncated input yields
/// zero instead of throwing. Supports the capture encodings the backends
/// deliver: PCM16LE and F32LE.
double normalizedRms(Uint8List pcm, PcmFormat format) {
  final sampleBytes = format.bytesPerSample;
  if (pcm.isEmpty || pcm.length < sampleBytes) return 0;
  final data = ByteData.sublistView(pcm);
  final count = pcm.length ~/ sampleBytes;
  var sum = 0.0;
  switch (format.sampleFormat) {
    case PcmSampleFormat.s16le:
      for (var index = 0; index < count; index++) {
        final sample = data.getInt16(index * 2, Endian.little) / 32768.0;
        sum += sample * sample;
      }
    case PcmSampleFormat.f32le:
      for (var index = 0; index < count; index++) {
        final sample = data.getFloat32(index * 4, Endian.little);
        sum += sample * sample;
      }
  }
  final rms = math.sqrt(sum / count);
  // Float capture can overshoot full scale; keep the displayed level bounded.
  return rms.isFinite ? rms.clamp(0.0, 1.0) : 0.0;
}

/// Copies mono PCM [pcm] into normalized `Float32List` samples in `-1..1`.
///
/// The live indicators need the actual waveform samples, not only the scalar
/// RMS. Empty or truncated input yields an empty list. Supports the capture
/// encodings the backends deliver: PCM16LE and F32LE.
Float32List normalizedSamples(Uint8List pcm, PcmFormat format) {
  final sampleBytes = format.bytesPerSample;
  if (pcm.isEmpty || pcm.length < sampleBytes) return Float32List(0);
  final data = ByteData.sublistView(pcm);
  final count = pcm.length ~/ sampleBytes;
  final samples = Float32List(count);
  switch (format.sampleFormat) {
    case PcmSampleFormat.s16le:
      for (var index = 0; index < count; index++) {
        samples[index] = data.getInt16(index * 2, Endian.little) / 32768.0;
      }
    case PcmSampleFormat.f32le:
      for (var index = 0; index < count; index++) {
        final sample = data.getFloat32(index * 4, Endian.little);
        samples[index] = sample.isFinite ? sample : 0.0;
      }
  }
  return samples;
}

/// Normalized RMS amplitude in `0..1` of already normalized [samples].
///
/// The voice indicators use this to derive the level from the same sample
/// array as the FFT and the waveform.
double rmsOfSamples(Float32List samples) {
  if (samples.isEmpty) return 0;
  var sum = 0.0;
  for (var index = 0; index < samples.length; index++) {
    final sample = samples[index];
    if (sample.isFinite) sum += sample * sample;
  }
  final rms = math.sqrt(sum / samples.length);
  return rms.isFinite ? rms.clamp(0.0, 1.0) : 0.0;
}
