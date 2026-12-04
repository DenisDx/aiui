/// Voice activity detection for the `local_sound` node (SPEC §9.1, §6.4).
///
/// A [Vad] classifies captured frames and confirms speech edges over a minimum
/// duration, so a single noisy frame cannot start or stop an utterance. VAD
/// never drops or alters audio: the node forwards every captured frame and only
/// uses the decision to emit `speech.started`/`speech.stopped` and to decide
/// whether confirmed speech is a barge-in.
library;

import 'dart:math' as math;
import 'dart:typed_data';

import 'pcm_converter.dart';

/// One frame presented to a [Vad].
final class VadFrame {
  /// Creates a VAD frame.
  const VadFrame({
    required this.pcm,
    required this.format,
    required this.duration,
  });

  /// Mono PCM samples in [format].
  final Uint8List pcm;

  /// Format of [pcm].
  final PcmFormat format;

  /// Frame duration.
  final Duration duration;
}

/// Result of one VAD update.
final class VadDecision {
  /// Creates a decision.
  const VadDecision({
    required this.speech,
    this.started = false,
    this.stopped = false,
    this.energy = 0,
  });

  /// Confirmed speech state after this frame.
  final bool speech;

  /// Speech became confirmed on this frame.
  final bool started;

  /// Speech became unconfirmed on this frame.
  final bool stopped;

  /// Frame energy, for diagnostics. A detector that does not measure energy
  /// reports zero; confidence is never invented.
  final double energy;

  /// No speech and no edge.
  static const VadDecision silence = VadDecision(speech: false);
}

/// Voice activity detector contract.
abstract interface class Vad {
  /// Classifies [frame] and advances the confirmation state.
  VadDecision update(VadFrame frame);

  /// Clears all confirmation state.
  void reset();
}

/// Tuning of [EnergyVad].
final class VadConfig {
  /// Creates a VAD configuration.
  ///
  /// [threshold] is a normalized RMS level in `(0, 1]`; [minSpeech] is the
  /// confirmation duration for a start edge and [minSilence] for a stop edge.
  /// Defaults follow the spirit of `barge_in.min_speech_ms` (SPEC §6.4).
  const VadConfig({
    this.threshold = 0.02,
    this.minSpeech = const Duration(milliseconds: 120),
    this.minSilence = const Duration(milliseconds: 300),
  });

  /// Normalized RMS threshold between silence and speech.
  final double threshold;

  /// Duration speech must persist before a start edge.
  final Duration minSpeech;

  /// Duration silence must persist before a stop edge.
  final Duration minSilence;
}

/// Simple energy-based VAD.
///
/// Computes the normalized RMS of each frame and requires [VadConfig.minSpeech]
/// or [VadConfig.minSilence] of consistent evidence before changing state. It
/// supports mono PCM16LE and PCM32LE float; other formats throw
/// [UnsupportedError] so a misconfiguration is explicit.
final class EnergyVad implements Vad {
  /// Creates an energy VAD with [config].
  EnergyVad([this.config = const VadConfig()]);

  /// Tuning of the detector.
  final VadConfig config;

  bool _speech = false;
  double _speechMs = 0;
  double _silenceMs = 0;

  @override
  VadDecision update(VadFrame frame) {
    final energy = _normalizedRms(frame);
    final rawSpeech = energy >= config.threshold;
    var started = false;
    var stopped = false;

    if (rawSpeech) {
      _silenceMs = 0;
      if (!_speech) {
        _speechMs += _durationMs(frame.duration);
        if (_speechMs >= _durationMs(config.minSpeech)) {
          _speech = true;
          _speechMs = 0;
          started = true;
        }
      }
    } else {
      _speechMs = 0;
      if (_speech) {
        _silenceMs += _durationMs(frame.duration);
        if (_silenceMs >= _durationMs(config.minSilence)) {
          _speech = false;
          _silenceMs = 0;
          stopped = true;
        }
      }
    }

    return VadDecision(
      speech: _speech,
      started: started,
      stopped: stopped,
      energy: energy,
    );
  }

  @override
  void reset() {
    _speech = false;
    _speechMs = 0;
    _silenceMs = 0;
  }

  double _normalizedRms(VadFrame frame) {
    final bytes = frame.pcm;
    if (bytes.isEmpty) return 0;
    final sampleBytes = frame.format.bytesPerSample;
    if (bytes.length < sampleBytes) return 0;
    final data = ByteData.sublistView(bytes);
    final count = bytes.length ~/ sampleBytes;
    var sum = 0.0;
    switch (frame.format.sampleFormat) {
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
    return math.sqrt(sum / count);
  }

  double _durationMs(Duration duration) =>
      duration.inMicroseconds / Duration.microsecondsPerMillisecond;
}
