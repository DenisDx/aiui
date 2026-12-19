/// The "test recognition" dialog for speaker enrollment.
///
/// The user records a short utterance at 16 kHz mono, extracts its embedding
/// with [SpeakerEmbeddingService] and matches it against every enrolled voice
/// with [matchSpeakerEmbedding]. The matched voice, confidence and recording
/// duration are shown in the same dialog; recording starts only on an explicit
/// button press.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../audio/audio_level.dart';
import '../../audio/live_audio_analysis.dart';
import '../../audio/pcm_converter.dart';
import '../../audio/platform_audio_backend.dart';
import '../../diarization/speaker_embedding_match.dart';
import '../../diarization/speaker_embedding_service.dart';
import '../l10n/l10n.dart';
import '../live_audio_indicators.dart';
import '../theme/aiui_tokens.dart';

enum _TestPhase { idle, recording, analyzing, done }

/// Dialog that records one utterance and tests it against enrolled voices.
class VoiceRecognitionTestDialog extends StatefulWidget {
  /// Creates the test-recognition dialog.
  ///
  /// [voices] maps resolved voice names to their reference embeddings;
  /// [threshold] is the minimum cosine similarity for a match. Recordings
  /// shorter than [minAudioSeconds] are still analyzed and flagged as too
  /// short; recording stops automatically after [maxDuration]. [deviceId]
  /// selects a capture device, or the platform default when `null`/empty.
  const VoiceRecognitionTestDialog({
    super.key,
    required this.backend,
    required this.embeddingServiceLoader,
    required this.voices,
    required this.threshold,
    this.minAudioSeconds = 2.5,
    this.maxDuration = const Duration(seconds: 30),
    this.deviceId,
  });

  /// Platform capture backend.
  final PlatformAudioBackend backend;

  /// Loads an initialized [SpeakerEmbeddingService] when a recording is
  /// analyzed.
  final Future<SpeakerEmbeddingService> Function() embeddingServiceLoader;

  /// Resolved voice name to reference embeddings.
  final Map<String, List<Float32List>> voices;

  /// Minimum cosine similarity for a match.
  final double threshold;

  /// Minimum recording length in seconds.
  final double minAudioSeconds;

  /// Maximum recording length before automatic stop.
  final Duration maxDuration;

  /// Capture device id, or the platform default when `null`/empty.
  final String? deviceId;

  @override
  State<VoiceRecognitionTestDialog> createState() =>
      _VoiceRecognitionTestDialogState();
}

class _VoiceRecognitionTestDialogState
    extends State<VoiceRecognitionTestDialog> {
  late final AccumulatingAudioBuffer _buffer = AccumulatingAudioBuffer(
    maxDuration: widget.maxDuration,
  );
  Timer? _maxTimer;
  _TestPhase _phase = _TestPhase.idle;
  bool _starting = false;
  bool _finishing = false;
  bool _captureOpen = false;
  bool _closed = false;
  String? _error;
  String? _recognizedName;
  int? _scorePercent;
  Duration _recordingDuration = Duration.zero;
  bool _tooShort = false;

  @override
  void dispose() {
    _closed = true;
    _maxTimer?.cancel();
    if (_captureOpen) {
      _captureOpen = false;
      unawaited(_stopCaptureQuietly());
    }
    super.dispose();
  }

  Future<void> _startRecording() async {
    if (_starting ||
        _phase == _TestPhase.recording ||
        _phase == _TestPhase.analyzing ||
        _finishing) {
      return;
    }
    _maxTimer?.cancel();
    setState(() {
      _starting = true;
      _finishing = false;
      _error = null;
      _recognizedName = null;
      _scorePercent = null;
      _recordingDuration = Duration.zero;
      _tooShort = false;
      _buffer.clear();
    });
    try {
      await widget.backend.startCapture(
        request: AudioCaptureRequest(
          format: PcmFormat(sampleRate: 16000),
          processing: const AudioProcessingSettings(),
          frameMs: 20,
          deviceId: widget.deviceId,
        ),
        onFrame: _onFrame,
        onGap: (_) {},
        onError: _onBackendError,
      );
      if (_closed) {
        await _stopCaptureQuietly();
        return;
      }
      if (!mounted) return;
      _captureOpen = true;
      setState(() {
        _starting = false;
        _phase = _TestPhase.recording;
      });
      _maxTimer = Timer(widget.maxDuration, () {
        unawaited(_stopAndAnalyze());
      });
    } on AudioCaptureException catch (failure) {
      if (!mounted || _closed) return;
      setState(() {
        _starting = false;
        _phase = _TestPhase.idle;
        _error = _captureFailureMessage(aiuiL10n(context), failure.reason);
      });
    } on Object {
      if (!mounted || _closed) return;
      setState(() {
        _starting = false;
        _phase = _TestPhase.idle;
        _error = aiuiL10n(context).chatMicrophoneUnavailable;
      });
    }
  }

  Future<void> _stopCaptureQuietly() async {
    try {
      await widget.backend.stopCapture();
    } on Object {
      // Releasing an already stopped capture is harmless.
    }
  }

  void _onFrame(CapturedFrame frame) {
    if (_closed || _phase != _TestPhase.recording) return;
    if (!frame.format.isMono) return;
    final samples = normalizedSamples(frame.pcm, frame.format);
    if (samples.isEmpty) return;
    _buffer.add(samples, sampleRate: frame.format.sampleRate);
    if (!mounted) return;
    setState(() {});
  }

  void _onBackendError(AudioBackendError error) {
    if (_closed || _phase != _TestPhase.recording) return;
    _maxTimer?.cancel();
    _finishing = false;
    if (_captureOpen) {
      _captureOpen = false;
      unawaited(_stopCaptureQuietly());
    }
    if (!mounted) return;
    setState(() {
      _phase = _TestPhase.idle;
      _error = aiuiL10n(context).chatMicrophoneUnavailable;
    });
  }

  Future<void> _close() async {
    if (_closed) return;
    _closed = true;
    _maxTimer?.cancel();
    _starting = false;
    if (_captureOpen) {
      _captureOpen = false;
      await _stopCaptureQuietly();
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _stopAndAnalyze() async {
    if (_phase != _TestPhase.recording || _finishing) return;
    _maxTimer?.cancel();
    _finishing = true;
    setState(() => _phase = _TestPhase.analyzing);
    if (_captureOpen) {
      _captureOpen = false;
      await _stopCaptureQuietly();
    }
    if (!mounted || _closed) return;
    final l10n = aiuiL10n(context);
    final minDuration = Duration(
      microseconds: math.max(1, (widget.minAudioSeconds * 1000000).round()),
    );
    final duration = _buffer.duration;
    final tooShort = duration < minDuration;
    try {
      final rate = _buffer.sampleRate;
      final raw = _buffer.all();
      final samples = rate == SpeakerEmbeddingService.sampleRate || rate <= 0
          ? raw
          : resampleNormalizedSamples(
              raw,
              inputSampleRate: rate,
              outputSampleRate: SpeakerEmbeddingService.sampleRate,
            );
      final service = await widget.embeddingServiceLoader();
      final embedding = service.extract(samples);
      final result = embedding.length == SpeakerEmbeddingService.embeddingDim
          ? matchSpeakerEmbedding(embedding, widget.voices, widget.threshold)
          : null;
      if (!mounted || _closed) return;
      setState(() {
        _finishing = false;
        _phase = _TestPhase.done;
        _recognizedName = result?.name;
        _scorePercent = result == null ? null : (result.score * 100).round();
        _recordingDuration = duration;
        _tooShort = tooShort;
      });
    } on Object {
      if (!mounted || _closed) return;
      setState(() {
        _finishing = false;
        _phase = _TestPhase.idle;
        _error = l10n.speakerSampleAnalysisFailed;
      });
    }
  }

  String _captureFailureMessage(
    AppLocalizations l10n,
    AudioCaptureFailure reason,
  ) => switch (reason) {
    AudioCaptureFailure.insecureContext => l10n.settingsSoundSecureContext,
    AudioCaptureFailure.permissionDenied => l10n.settingsSoundPermissionDenied,
    AudioCaptureFailure.noDevice => l10n.settingsNoDevices,
    AudioCaptureFailure.unknown => l10n.chatMicrophoneUnavailable,
  };

  String _formatSeconds(Duration duration) =>
      _formatSecondsValue(duration.inMicroseconds / 1000000);

  String _formatSecondsValue(double seconds) {
    final fixed = seconds.toStringAsFixed(1);
    return fixed.endsWith('.0') ? fixed.substring(0, fixed.length - 2) : fixed;
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = AiuiTokens.of(context);
    final scheme = Theme.of(context).colorScheme;
    final maxLabel = _formatSeconds(widget.maxDuration);
    final elapsed = _phase == _TestPhase.done
        ? _recordingDuration
        : _buffer.duration;
    final elapsedLabel = _formatSecondsValue(elapsed.inMicroseconds / 1000000);
    final status = _starting
        ? l10n.chatStartingMicrophone
        : _phase == _TestPhase.recording
        ? l10n.chatRecording
        : '';
    final showWaveform = _phase != _TestPhase.idle || _starting;
    final showHint =
        _phase == _TestPhase.idle || _phase == _TestPhase.recording;
    return AlertDialog(
      key: const Key('speaker-test-dialog'),
      title: Row(
        children: <Widget>[
          Expanded(child: Text(l10n.speakerTestTitle)),
          IconButton(
            key: const Key('speaker-test-close'),
            tooltip: l10n.actionClose,
            onPressed: () => unawaited(_close()),
            icon: const Icon(Icons.close),
          ),
        ],
      ),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            if (showHint) ...<Widget>[
              Text(l10n.speakerTestHint),
              SizedBox(height: tokens.spacing.small),
            ],
            if (showWaveform) ...<Widget>[
              Semantics(
                label: l10n.a11yAudioWaveform,
                child: CustomPaint(
                  key: const Key('speaker-test-waveform'),
                  painter: WaveformPainter(
                    columns: _buffer.envelope(liveWaveformColumns),
                    color: scheme.primary,
                    baselineColor: scheme.outline.withValues(alpha: 0.5),
                  ),
                  child: const SizedBox(height: 64, width: double.infinity),
                ),
              ),
              SizedBox(height: tokens.spacing.extraSmall),
            ],
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    status,
                    key: const Key('speaker-test-status'),
                    style: Theme.of(context).textTheme.labelMedium?.copyWith(
                      color: _phase == _TestPhase.recording
                          ? scheme.primary
                          : null,
                    ),
                  ),
                ),
                Text(
                  l10n.speakerSampleElapsed(elapsedLabel, maxLabel),
                  key: const Key('speaker-test-elapsed'),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
            if (_phase == _TestPhase.done) ...<Widget>[
              SizedBox(height: tokens.spacing.small),
              Column(
                key: const Key('speaker-test-result'),
                crossAxisAlignment: CrossAxisAlignment.start,
                children: <Widget>[
                  if (_recognizedName != null) ...<Widget>[
                    Text(
                      l10n.speakerTestRecognized(_recognizedName!),
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    Text(
                      l10n.speakerTestConfidence(_scorePercent ?? 0),
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ] else
                    Text(
                      l10n.speakerTestUnknown,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  SizedBox(height: tokens.spacing.extraSmall),
                  Text(
                    l10n.speakerTestDuration(elapsedLabel),
                    style: Theme.of(context).textTheme.bodyMedium,
                  ),
                  if (_tooShort) ...<Widget>[
                    SizedBox(height: tokens.spacing.extraSmall),
                    Text(
                      l10n.speakerTestTooShort,
                      key: const Key('speaker-test-too-short'),
                      style: Theme.of(context).textTheme.labelSmall
                          ?.copyWith(color: scheme.error),
                    ),
                  ],
                ],
              ),
            ],
            if (_error != null) ...<Widget>[
              SizedBox(height: tokens.spacing.small),
              Text(
                _error!,
                key: const Key('speaker-test-error'),
                style: TextStyle(color: scheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        if (_phase == _TestPhase.recording)
          FilledButton.icon(
            key: const Key('speaker-test-record'),
            onPressed: _finishing ? null : () => unawaited(_stopAndAnalyze()),
            icon: const Icon(Icons.stop),
            label: Text(l10n.speakerSampleStop),
          )
        else if (_phase == _TestPhase.done)
          OutlinedButton.icon(
            key: const Key('speaker-test-record'),
            onPressed: () => unawaited(_startRecording()),
            icon: const Icon(Icons.fiber_manual_record),
            label: Text(l10n.speakerTestRetry),
          )
        else
          FilledButton.icon(
            key: const Key('speaker-test-record'),
            onPressed: _starting || _phase == _TestPhase.analyzing
                ? null
                : () => unawaited(_startRecording()),
            icon: const Icon(Icons.fiber_manual_record),
            label: Text(l10n.speakerTestRecord),
          ),
      ],
    );
  }
}
