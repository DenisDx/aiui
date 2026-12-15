/// Shared sound configuration surface: playback/recording device selection
/// and a live test for each (proposal_sound_config.md).
///
/// The same widget is embedded in the dialog opened from the recording panel
/// gear icon and in the Settings "Sound" section, so both entry points show
/// identical content. The view is self-contained: it reads the persisted device
/// ids from [AppConfigRuntime], persists a selection through [onApply], and
/// uses [PlatformAudioBackend] for enumeration, playback and its own capture
/// test. When a live capture frame source is already active, the microphone
/// test reuses it instead of opening the device again.
library;

import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../audio/audio_level.dart';
import '../audio/live_audio_analysis.dart';
import '../audio/pcm_converter.dart';
import '../audio/platform_audio_backend.dart';
import '../settings/app_config_runtime.dart';
import 'l10n/l10n.dart';
import 'live_audio_indicators.dart';

/// Height cap for one device list, about five dense tiles.
///
/// Browsers can expose dozens of outputs and inputs; without a cap the lists
/// would make the recording-panel dialog taller than the window.
const double _deviceListMaxHeight = 240;

/// Playback and recording device selection with a test for each.
class SoundConfigView extends StatefulWidget {
  /// Creates the view.
  ///
  /// [backend] enumerates devices and plays the speaker test; [appConfig]
  /// supplies the persisted device ids; [onApply] stages a JSON-pointer value
  /// map through the one `AppConfig`. [liveFrames] is an already-active capture
  /// frame stream (the microphone test reuses it instead of opening capture).
  const SoundConfigView({
    super.key,
    required this.backend,
    required this.appConfig,
    required this.onApply,
    this.liveFrames,
  });

  /// Platform audio seam.
  final PlatformAudioBackend backend;

  /// Persisted configuration.
  final AppConfigRuntime appConfig;

  /// Applies `/audio/...` values through the configuration pipeline.
  final Future<void> Function(Map<String, Object?> values) onApply;

  /// Live capture frames when the microphone is already open; `null` asks the
  /// view to open capture for its own test.
  final Stream<CaptureAudioFrame>? liveFrames;

  @override
  State<SoundConfigView> createState() => _SoundConfigViewState();
}

class _SoundConfigViewState extends State<SoundConfigView> {
  final StreamController<CaptureAudioFrame> _frames =
      StreamController<CaptureAudioFrame>.broadcast();
  late final Stream<CaptureAudioFrame> _localFrames = _frames.stream;

  List<AudioDevice> _devices = const <AudioDevice>[];
  bool _loadingDevices = true;
  bool _loadInFlight = false;
  bool _permissionRequested = false;
  bool _applying = false;
  bool _testMicActive = false;
  bool _ownCapture = false;
  String? _error;
  StreamSubscription<void>? _deviceChanges;

  late String _captureId = widget.appConfig.values.audioCaptureDeviceId;
  late String _playbackId = widget.appConfig.values.audioPlaybackDeviceId;

  @override
  void initState() {
    super.initState();
    _deviceChanges = widget.backend.deviceChanges.listen(
      (_) => unawaited(_loadDevices()),
      onError: (Object _) {},
    );
    unawaited(_loadDevices());
  }

  @override
  void dispose() {
    unawaited(_deviceChanges?.cancel());
    if (_ownCapture) unawaited(widget.backend.stopCapture());
    unawaited(_frames.close());
    super.dispose();
  }

  Future<void> _loadDevices() async {
    if (_loadInFlight) return;
    _loadInFlight = true;
    try {
      var devices = await widget.backend.enumerateDevices();
      // Labels stay empty until the user grants capture permission. Ask for it
      // here, not at app start, and re-enumerate once so the real labels show.
      if (!_hasLabelledDevice(devices) &&
          widget.backend.mediaDevicesAvailable &&
          !_permissionRequested) {
        _permissionRequested = true;
        try {
          if (await widget.backend.requestCapturePermission()) {
            devices = await widget.backend.enumerateDevices();
          }
        } on AudioCaptureException {
          // A denied/blocked permission keeps the unlabelled list; the
          // explicit permission button surfaces the actionable reason.
        }
      }
      if (!mounted) return;
      setState(() {
        _devices = devices;
        _loadingDevices = false;
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _devices = const <AudioDevice>[];
        _loadingDevices = false;
      });
    } finally {
      _loadInFlight = false;
    }
  }

  bool _hasLabelledDevice(List<AudioDevice> devices) =>
      devices.any((device) => device.label.isNotEmpty);

  /// Whether the microphone is not recognized yet and permission can be asked.
  ///
  /// True in a secure context while no capture device has a label, which covers
  /// both "not asked yet" and "denied/blocked".
  bool get _needsPermission =>
      widget.backend.mediaDevicesAvailable &&
      !_loadingDevices &&
      !_ofKind(AudioDeviceKind.capture).any((device) => device.label.isNotEmpty);

  /// Requests microphone permission from a real user gesture.
  ///
  /// The automatic request in [_loadDevices] runs without a gesture and Chrome
  /// may not show a prompt there; the explicit button re-requests after a
  /// denial and reloads the device labels on success.
  Future<void> _requestPermission() async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      final granted = await widget.backend.requestCapturePermission();
      if (!mounted) return;
      if (!granted) {
        setState(() => _error = aiuiL10n(context).chatMicrophoneUnavailable);
        return;
      }
      // The user gesture re-requests even when the automatic attempt already
      // set the flag, so the labels are reloaded regardless.
      _permissionRequested = true;
      await _loadDevices();
    } on AudioCaptureException catch (failure) {
      if (!mounted) return;
      setState(() {
        _error = _captureFailureMessage(aiuiL10n(context), failure.reason);
      });
    } on Object {
      if (!mounted) return;
      setState(() => _error = aiuiL10n(context).chatMicrophoneUnavailable);
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  List<AudioDevice> _ofKind(AudioDeviceKind kind) =>
      _devices.where((device) => device.kind == kind).toList(growable: false);

  Future<void> _select({required bool capture, required String id}) async {
    final previous = capture ? _captureId : _playbackId;
    if (previous == id || _applying) return;
    setState(() {
      _applying = true;
      _error = null;
      if (capture) {
        _captureId = id;
      } else {
        _playbackId = id;
      }
    });
    try {
      await widget.onApply(<String, Object?>{
        capture ? '/audio/capture_device_id' : '/audio/playback_device_id': id,
      });
    } on Object {
      if (mounted) {
        setState(() {
          if (capture) {
            _captureId = previous;
          } else {
            _playbackId = previous;
          }
          _error = aiuiL10n(context).settingsSoundChangeFailed;
        });
      }
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  Future<void> _testSpeaker() async {
    if (_applying) return;
    setState(() {
      _applying = true;
      _error = null;
    });
    try {
      // Apply the selection first so the tone really reaches the chosen output.
      await widget.backend.setPlaybackDevice(
        _playbackId.isEmpty ? null : _playbackId,
      );
      final format = widget.backend.playbackFormat;
      await widget.backend.play(
        PlaybackChunk(
          pcm: _beepPcm(format),
          format: format,
          streamId: 'sound_test_speaker',
          epoch: 0,
          frameTs: 0,
          finalChunk: true,
        ),
      );
    } on Object {
      if (mounted) {
        setState(() => _error = aiuiL10n(context).settingsSoundTestFailed);
      }
    } finally {
      if (mounted) setState(() => _applying = false);
    }
  }

  Future<void> _toggleMicrophoneTest() async {
    if (_testMicActive) {
      setState(() => _testMicActive = false);
      if (_ownCapture) {
        _ownCapture = false;
        try {
          await widget.backend.stopCapture();
        } on Object {
          // Stopping an already stopped capture is harmless.
        }
      }
      return;
    }
    setState(() {
      _testMicActive = true;
      _error = null;
    });
    if (widget.liveFrames != null) return;
    try {
      await widget.backend.startCapture(
        request: AudioCaptureRequest(
          format: PcmFormat(sampleRate: 16000),
          processing: const AudioProcessingSettings(),
          frameMs: 20,
        ),
        onFrame: _onOwnFrame,
        onGap: (_) {},
        onError: (_) {},
      );
      _ownCapture = true;
    } on AudioCaptureException catch (failure) {
      if (!mounted) return;
      setState(() {
        _testMicActive = false;
        _error = _captureFailureMessage(aiuiL10n(context), failure.reason);
      });
    } on Object {
      if (!mounted) return;
      setState(() {
        _testMicActive = false;
        _error = aiuiL10n(context).chatMicrophoneUnavailable;
      });
    }
  }

  /// Localized, actionable text for a classified capture-open failure.
  String _captureFailureMessage(
    AppLocalizations l10n,
    AudioCaptureFailure reason,
  ) => switch (reason) {
    AudioCaptureFailure.insecureContext => l10n.settingsSoundSecureContext,
    AudioCaptureFailure.permissionDenied => l10n.settingsSoundPermissionDenied,
    AudioCaptureFailure.noDevice => l10n.settingsNoDevices,
    AudioCaptureFailure.unknown => l10n.chatMicrophoneUnavailable,
  };

  void _onOwnFrame(CapturedFrame frame) {
    if (!_testMicActive || _frames.isClosed) return;
    _frames.add(
      CaptureAudioFrame(
        samples: normalizedSamples(frame.pcm, frame.format),
        sampleRate: frame.format.sampleRate,
        sampleOffset: frame.sampleOffset,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l10n = aiuiL10n(context);
    final tokens = Theme.of(context).textTheme;
    final playback = _ofKind(AudioDeviceKind.playback);
    final capture = _ofKind(AudioDeviceKind.capture);
    final frames = widget.liveFrames ?? _localFrames;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: <Widget>[
        Text(l10n.settingsPlaybackDevice, style: tokens.titleSmall),
        if (_loadingDevices)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(),
          ),
        if (!_loadingDevices && playback.isEmpty && capture.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              widget.backend.mediaDevicesAvailable
                  ? l10n.settingsNoDevices
                  : l10n.settingsSoundSecureContext,
            ),
          ),
        _deviceList(
          keyValue: const Key('sound-playback-list'),
          tiles: <Widget>[
            _deviceTile(
              keyValue: const Key('sound-playback-default'),
              label: l10n.settingsDefaultDevice,
              selected: _playbackId.isEmpty,
              onTap: () => _select(capture: false, id: ''),
            ),
            // Device ids may be empty or repeated before permission is granted,
            // so the row index, not the id, keeps the keys unique.
            for (final (index, device) in playback.indexed)
              _deviceTile(
                keyValue: Key('sound-playback-$index'),
                label: device.label.isEmpty
                    ? l10n.settingsUnknownDevice
                    : device.label,
                selected: _playbackId == device.id,
                onTap: () => _select(capture: false, id: device.id),
              ),
          ],
        ),
        OutlinedButton.icon(
          key: const Key('sound-test-speaker'),
          onPressed: _applying ? null : _testSpeaker,
          icon: const Icon(Icons.volume_up),
          label: Text(l10n.settingsTestSpeaker),
        ),
        const SizedBox(height: 16),
        Text(l10n.settingsRecordingDevice, style: tokens.titleSmall),
        _deviceList(
          keyValue: const Key('sound-capture-list'),
          tiles: <Widget>[
            _deviceTile(
              keyValue: const Key('sound-capture-default'),
              label: l10n.settingsDefaultDevice,
              selected: _captureId.isEmpty,
              onTap: () => _select(capture: true, id: ''),
            ),
            for (final (index, device) in capture.indexed)
              _deviceTile(
                keyValue: Key('sound-capture-$index'),
                label: device.label.isEmpty
                    ? l10n.settingsUnknownDevice
                    : device.label,
                selected: _captureId == device.id,
                onTap: () => _select(capture: true, id: device.id),
              ),
          ],
        ),
        if (_needsPermission) ...<Widget>[
          OutlinedButton.icon(
            key: const Key('sound-request-permission'),
            onPressed: _applying ? null : _requestPermission,
            icon: const Icon(Icons.mic),
            label: Text(l10n.settingsSoundRequestPermission),
          ),
          const SizedBox(height: 8),
        ],
        OutlinedButton.icon(
          key: const Key('sound-test-microphone'),
          onPressed: _toggleMicrophoneTest,
          icon: Icon(_testMicActive ? Icons.stop : Icons.mic),
          label: Text(
            _testMicActive
                ? l10n.settingsStopTestMicrophone
                : l10n.settingsTestMicrophone,
          ),
        ),
        if (_testMicActive) ...<Widget>[
          const SizedBox(height: 8),
          Text(l10n.settingsMicrophoneLevel, style: tokens.labelMedium),
          const SizedBox(height: 4),
          LiveAudioIndicators(frames: frames, recording: true, height: 40),
        ],
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              key: const Key('sound-test-error'),
              style: TextStyle(color: Theme.of(context).colorScheme.error),
            ),
          ),
      ],
    );
  }

  /// A device list bounded to [_deviceListMaxHeight] and scrolled internally.
  ///
  /// The scroll view sizes to its content while short, and scrolls once the
  /// content is taller than the cap, so the test buttons and level indicator
  /// below stay visible. A `ListView` is not used because [AlertDialog] measures
  /// its content's intrinsic dimensions, which a lazy viewport cannot report.
  Widget _deviceList({required Key keyValue, required List<Widget> tiles}) =>
      ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: _deviceListMaxHeight),
        child: SingleChildScrollView(
          key: keyValue,
          primary: false,
          padding: EdgeInsets.zero,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: tiles,
          ),
        ),
      );

  Widget _deviceTile({
    required Key keyValue,
    required String label,
    required bool selected,
    required VoidCallback onTap,
  }) => ListTile(
    key: keyValue,
    dense: true,
    contentPadding: EdgeInsets.zero,
    leading: Icon(
      selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
    ),
    title: Text(label),
    onTap: _applying ? null : onTap,
  );
}

/// A short synthesized beep in [format] for the speaker test.
Uint8List _beepPcm(PcmFormat format) {
  const durationMs = 220;
  const frequency = 880.0;
  final count = format.sampleRate * durationMs ~/ 1000;
  final bytes = Uint8List(count * format.bytesPerSample);
  final data = ByteData.sublistView(bytes);
  final fadeSamples = math.max(1, count ~/ 20);
  for (var index = 0; index < count; index++) {
    // Short fades avoid a click at the edges of the tone.
    final edge = index < fadeSamples
        ? index / fadeSamples
        : index > count - fadeSamples
        ? (count - index) / fadeSamples
        : 1.0;
    final value =
        0.3 *
        edge *
        math.sin(2 * math.pi * frequency * index / format.sampleRate);
    switch (format.sampleFormat) {
      case PcmSampleFormat.s16le:
        data.setInt16(
          index * 2,
          (value * 32767).round().clamp(-32768, 32767),
          Endian.little,
        );
      case PcmSampleFormat.f32le:
        data.setFloat32(index * 4, value, Endian.little);
    }
  }
  return bytes;
}
