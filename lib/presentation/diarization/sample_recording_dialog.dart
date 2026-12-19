/// The "add sample" recording dialog for speaker enrollment (Stage 3b).
///
/// The dialog opens the platform capture device at 16 kHz mono, accumulates
/// normalized samples into an [AccumulatingAudioBuffer] and renders an
/// accumulating waveform (growing with time, not scrolling). Recording stops on
/// the stop button or after [sampleRecordingMaxDuration] (30 s); a sample
/// shorter than [minDuration] is rejected with a message. The completed sample
/// is returned as a [SampleRecording] for embedding extraction and storage.
library;

import 'dart:async';
import 'dart:typed_data';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../../audio/audio_level.dart';
import '../../audio/live_audio_analysis.dart';
import '../../audio/pcm_converter.dart';
import '../../audio/platform_audio_backend.dart';
import '../l10n/l10n.dart';
import '../live_audio_indicators.dart';
import '../theme/aiui_tokens.dart';

/// Maximum length of one enrollment recording sample.
const Duration sampleRecordingMaxDuration = Duration(seconds: 30);

/// One completed enrollment recording before embedding extraction.
final class SampleRecording {
  /// Creates a completed recording.
  const SampleRecording({required this.samples, required this.sampleRate});

  /// Normalized mono samples in `-1..1`, oldest first.
  final Float32List samples;

  /// Samples per second of [samples].
  final int sampleRate;
}

/// Dialog that records one speaker-enrollment sample.
class SampleRecordingDialog extends StatefulWidget {
  /// Creates the recording dialog.
  ///
  /// [backend] is the platform capture seam, [voiceName] is shown in the title,
  /// [minDuration] is the shortest accepted recording and [maxDuration] the
  /// automatic stop limit. [deviceId] selects a capture device, or the default
  /// when `null`/empty.
  const SampleRecordingDialog({
    super.key,
    required this.backend,
    required this.voiceName,
    this.minDuration = const Duration(milliseconds: 2500),
    this.maxDuration = sampleRecordingMaxDuration,
    this.deviceId,
  });

  /// Platform capture backend.
  final PlatformAudioBackend backend;

  /// Voice name shown in the dialog title.
  final String voiceName;

  /// Minimum accepted recording length.
  final Duration minDuration;

  /// Maximum recording length before automatic stop.
  final Duration maxDuration;

  /// Capture device id, or the platform default when `null`/empty.
  final String? deviceId;

  @override
  State<SampleRecordingDialog> createState() => _SampleRecordingDialogState();
}

class _SampleRecordingDialogState extends State<SampleRecordingDialog> {
  late final AccumulatingAudioBuffer _buffer = AccumulatingAudioBuffer(
    maxDuration: widget.maxDuration,
  );
  Timer? _maxTimer;
  bool _starting = false;
  bool _recording = false;
  bool _finishing = false;
  bool _captureOpen = false;
  bool _closed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_startRecording());
  }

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
    if (_starting || _recording || _finishing) return;
    _maxTimer?.cancel();
    setState(() {
      _starting = true;
      _error = null;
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
        _recording = true;
      });
      _maxTimer = Timer(widget.maxDuration, () {
        unawaited(_stopAndFinish());
      });
    } on AudioCaptureException catch (failure) {
      if (!mounted || _closed) return;
      setState(() {
        _starting = false;
        _recording = false;
        _error = _captureFailureMessage(aiuiL10n(context), failure.reason);
      });
    } on Object {
      if (!mounted || _closed) return;
      setState(() {
        _starting = false;
        _recording = false;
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
    if (_closed || !_recording) return;
    if (!frame.format.isMono) return;
    final samples = normalizedSamples(frame.pcm, frame.format);
    if (samples.isEmpty) return;
    _buffer.add(samples, sampleRate: frame.format.sampleRate);
    if (!mounted) return;
    setState(() {});
  }

  void _onBackendError(AudioBackendError error) {
    if (_closed || !_recording) return;
    _maxTimer?.cancel();
    _recording = false;
    _finishing = false;
    if (_captureOpen) {
      _captureOpen = false;
      unawaited(_stopCaptureQuietly());
    }
    if (!mounted) return;
    setState(() => _error = aiuiL10n(context).chatMicrophoneUnavailable);
  }

  void _cancel() {
    _maxTimer?.cancel();
    _recording = false;
    _finishing = true;
    _closed = true;
    Navigator.of(context).pop();
  }

  Future<void> _stopAndFinish() async {
    if (!_recording || _finishing) return;
    _maxTimer?.cancel();
    _finishing = true;
    setState(() => _recording = false);
    if (_captureOpen) {
      _captureOpen = false;
      await _stopCaptureQuietly();
    }
    if (!mounted || _closed) return;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return;
    final l10n = aiuiL10n(context);
    if (_buffer.duration < widget.minDuration) {
      setState(() {
        _finishing = false;
        _error = l10n.speakerSampleTooShort(_formatSeconds(widget.minDuration));
      });
      return;
    }
    Navigator.of(context).pop(
      SampleRecording(samples: _buffer.all(), sampleRate: _buffer.sampleRate),
    );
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
    final minLabel = _formatSeconds(widget.minDuration);
    final maxLabel = _formatSeconds(widget.maxDuration);
    final elapsedLabel = _formatSecondsValue(
      _buffer.duration.inMicroseconds / 1000000,
    );
    final status = _starting
        ? l10n.chatStartingMicrophone
        : _recording
        ? l10n.chatRecording
        : '';
    final canRetry = _error != null && !_starting && !_recording && !_finishing;
    return AlertDialog(
      key: const Key('speaker-sample-dialog'),
      title: Text(l10n.speakerSampleTitle(widget.voiceName)),
      content: SizedBox(
        width: 360,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: <Widget>[
            Text(l10n.speakerSampleHint(minLabel, maxLabel)),
            SizedBox(height: tokens.spacing.small),
            Semantics(
              label: l10n.a11yAudioWaveform,
              child: CustomPaint(
                key: const Key('speaker-sample-waveform'),
                painter: WaveformPainter(
                  columns: _buffer.envelope(liveWaveformColumns),
                  color: scheme.primary,
                  baselineColor: scheme.outline.withValues(alpha: 0.5),
                ),
                child: const SizedBox(height: 64, width: double.infinity),
              ),
            ),
            SizedBox(height: tokens.spacing.extraSmall),
            Row(
              children: <Widget>[
                Expanded(
                  child: Text(
                    status,
                    key: const Key('speaker-sample-status'),
                    style: Theme.of(context).textTheme.labelMedium
                        ?.copyWith(color: _recording ? scheme.primary : null),
                  ),
                ),
                Text(
                  l10n.speakerSampleElapsed(elapsedLabel, maxLabel),
                  key: const Key('speaker-sample-elapsed'),
                  style: Theme.of(context).textTheme.labelMedium,
                ),
              ],
            ),
            if (_error != null) ...<Widget>[
              SizedBox(height: tokens.spacing.small),
              Text(
                _error!,
                key: const Key('speaker-sample-error'),
                style: TextStyle(color: scheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: <Widget>[
        TextButton(
          key: const Key('speaker-sample-cancel'),
          onPressed: _cancel,
          child: Text(l10n.actionCancel),
        ),
        if (canRetry)
          OutlinedButton.icon(
            key: const Key('speaker-sample-retry'),
            onPressed: () => unawaited(_startRecording()),
            icon: const Icon(Icons.fiber_manual_record),
            label: Text(l10n.speakerSampleRetry),
          ),
        if (_recording)
          FilledButton.icon(
            key: const Key('speaker-sample-stop'),
            onPressed: _finishing ? null : () => unawaited(_stopAndFinish()),
            icon: const Icon(Icons.stop),
            label: Text(l10n.speakerSampleStop),
          ),
      ],
    );
  }
}
