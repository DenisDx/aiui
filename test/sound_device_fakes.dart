/// Test doubles for the `sound_device` node (step 7b-1).
library;

import 'dart:async';
import 'dart:typed_data';

import 'package:aiui/audio/pcm_converter.dart';
import 'package:aiui/audio/platform_audio_backend.dart';
import 'package:aiui/audio/vad.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

/// A mutable session handle whose epoch can be advanced by a fake router.
final class FakeLocalSoundSession implements SessionHandle {
  FakeLocalSoundSession(this.sid, {this.epoch = 0});

  @override
  final String sid;

  @override
  int epoch;
}

/// Records packets a node emits and lets a test model the router's reaction.
final class RecordingLocalSoundHost implements NodeHost {
  /// Called after a packet is recorded; a test uses it to advance the epoch on
  /// `cancel`, mirroring the router.
  void Function(Packet packet)? onPacket;

  /// Emitted audio packets.
  final List<AudioPacket> audio = <AudioPacket>[];

  /// Emitted event packets.
  final List<EventPacket> events = <EventPacket>[];

  @override
  void emit(Packet packet, {String? fromPort}) {
    if (packet is AudioPacket) {
      audio.add(packet);
    } else if (packet is EventPacket) {
      events.add(packet);
    }
    onPacket?.call(packet);
  }

  /// Events of [kind], in emission order.
  List<EventPacket> ofKind(String kind) =>
      events.where((event) => event.kind == kind).toList();

  /// The last event of [kind].
  EventPacket lastOfKind(String kind) => ofKind(kind).last;

  /// Audio packets of [kind] (`start`, `data`, `end`).
  List<AudioPacket> audioOfKind(String kind) =>
      audio.where((packet) => packet.kind == kind).toList();
}

/// A fake platform backend: the test drives capture, progress and state.
final class FakePlatformAudioBackend implements PlatformAudioBackend {
  FakePlatformAudioBackend({
    PcmFormat? captureFormat,
    PcmFormat? playbackFormat,
    AudioProcessingInfo? processing,
    AudioBackendState initialState = AudioBackendState.ready,
    this.accumulateScheduled = false,
  }) : captureFormat = captureFormat ?? PcmFormat(sampleRate: 16000),
       playbackFormat = playbackFormat ?? PcmFormat(sampleRate: 16000),
       processing =
           processing ??
           const AudioProcessingInfo(
             requested: AudioProcessingSettings(
               echoCancellation: true,
               noiseSuppression: true,
             ),
             effective: AudioProcessingSettings(
               echoCancellation: true,
               noiseSuppression: true,
             ),
             source: 'fake',
           ),
       _state = initialState;

  /// Format returned by [startCapture].
  final PcmFormat captureFormat;

  @override
  final PcmFormat playbackFormat;

  /// Processing returned by [startCapture].
  final AudioProcessingInfo processing;

  AudioBackendState _state;
  final StreamController<AudioBackendState> _states =
      StreamController<AudioBackendState>.broadcast();

  /// When set, [startCapture] throws it.
  Object? startError;

  /// When set, [startCapture] waits for this gate before reporting the
  /// capture session, modelling an async microphone open in flight.
  Completer<void>? startGate;

  /// When set, [play] waits for it before completing.
  Completer<void>? playGate;

  /// Last capture request.
  AudioCaptureRequest? request;

  /// Whether capture is currently open.
  bool captureStarted = false;

  /// Number of [startCapture] calls.
  int startCaptureCalls = 0;

  /// Number of [stopCapture] calls.
  int stopCaptureCalls = 0;

  /// Number of [stopPlayback] calls.
  int stopPlaybackCalls = 0;

  /// Chunks accepted by [play], in order.
  final List<PlaybackChunk> played = <PlaybackChunk>[];

  /// Devices returned by [enumerateDevices].
  List<AudioDevice> devices = const <AudioDevice>[];

  /// Whether the fake reports a usable media-devices API in this context.
  @override
  bool mediaDevicesAvailable = true;

  /// Devices returned by [enumerateDevices] after a permission grant.
  List<AudioDevice> labelledDevices = const <AudioDevice>[];

  /// Whether [requestCapturePermission] reports a grant.
  bool capturePermissionGranted = true;

  /// When set, [requestCapturePermission] throws it.
  Object? permissionError;

  /// Number of [requestCapturePermission] calls.
  int requestCapturePermissionCalls = 0;

  final StreamController<void> _deviceChanges =
      StreamController<void>.broadcast();

  @override
  Stream<void> get deviceChanges => _deviceChanges.stream;

  @override
  Future<bool> requestCapturePermission() async {
    requestCapturePermissionCalls++;
    final error = permissionError;
    if (error != null) throw error;
    if (!capturePermissionGranted) return false;
    devices = labelledDevices;
    return true;
  }

  /// Emits one device-change notification.
  void emitDeviceChange() => _deviceChanges.add(null);

  /// Last device passed to [setPlaybackDevice].
  String? playbackDeviceId;

  /// Number of [setPlaybackDevice] calls.
  int setPlaybackDeviceCalls = 0;

  /// When true, accepted chunks accumulate as scheduled-unplayed audio that
  /// never drains, modelling a saturated platform buffer for bound tests.
  final bool accumulateScheduled;

  int _scheduledUnplayed = 0;

  /// Overrides the reported scheduled-unplayed sample count when set.
  int? fixedScheduledUnplayed;

  @override
  int get scheduledUnplayedSamples =>
      fixedScheduledUnplayed ??
      (accumulateScheduled ? _scheduledUnplayed : 0);

  void Function(CapturedFrame frame)? _onFrame;
  void Function(AudioBackendGap gap)? _onGap;
  void Function(AudioBackendError error)? _onError;
  void Function(PlaybackProgress progress)? _onProgress;

  @override
  AudioBackendState get state => _state;

  @override
  Stream<AudioBackendState> get stateChanges => _states.stream;

  @override
  Future<List<AudioDevice>> enumerateDevices() async => devices;

  @override
  Future<void> setPlaybackDevice(String? deviceId) async {
    playbackDeviceId = deviceId;
    setPlaybackDeviceCalls++;
  }

  @override
  Future<AudioCaptureSession> startCapture({
    required AudioCaptureRequest request,
    required void Function(CapturedFrame frame) onFrame,
    required void Function(AudioBackendGap gap) onGap,
    required void Function(AudioBackendError error) onError,
  }) async {
    final error = startError;
    if (error != null) throw error;
    this.request = request;
    _onFrame = onFrame;
    _onGap = onGap;
    _onError = onError;
    startCaptureCalls++;
    final gate = startGate;
    if (gate != null) await gate.future;
    captureStarted = true;
    return AudioCaptureSession(format: captureFormat, processing: processing);
  }

  @override
  Future<void> stopCapture() async {
    captureStarted = false;
    stopCaptureCalls++;
  }

  @override
  Future<void> play(PlaybackChunk chunk) async {
    final gate = playGate;
    if (gate != null) await gate.future;
    played.add(chunk);
    if (accumulateScheduled) _scheduledUnplayed += chunk.sampleCount;
  }

  @override
  Future<void> stopPlayback() async {
    stopPlaybackCalls++;
  }

  @override
  void setPlaybackProgressCallback(
    void Function(PlaybackProgress progress)? callback,
  ) {
    _onProgress = callback;
  }

  /// Delivers one capture frame.
  void capture(
    Uint8List pcm, {
    int sampleOffset = 0,
    int timestampMs = 0,
    PcmFormat? format,
  }) {
    _onFrame?.call(
      CapturedFrame(
        pcm: pcm,
        format: format ?? captureFormat,
        sampleOffset: sampleOffset,
        timestampMs: timestampMs,
      ),
    );
  }

  /// Delivers a constant-amplitude mono PCM16LE frame.
  void captureTone({
    int sampleCount = 320,
    double amplitude = 0.8,
    int sampleOffset = 0,
    int timestampMs = 0,
  }) {
    capture(
      pcm16Tone(sampleCount: sampleCount, amplitude: amplitude),
      sampleOffset: sampleOffset,
      timestampMs: timestampMs,
    );
  }

  /// Reports actual playback progress.
  void reportProgress({
    required String streamId,
    required int epoch,
    required int playedSamples,
  }) {
    _onProgress?.call(
      PlaybackProgress(
        streamId: streamId,
        epoch: epoch,
        playedSamples: playedSamples,
      ),
    );
  }

  /// Reports a capture gap.
  void reportGap({
    required int droppedSamples,
    String reason = 'capture_overrun',
    String? streamId,
  }) {
    _onGap?.call(
      AudioBackendGap(
        droppedSamples: droppedSamples,
        reason: reason,
        streamId: streamId,
      ),
    );
  }

  /// Reports a backend error.
  void reportError({
    String code = 'device_lost',
    String message = 'the device was lost',
    bool recoverable = true,
  }) {
    _onError?.call(
      AudioBackendError(
        code: code,
        message: message,
        recoverable: recoverable,
      ),
    );
  }

  /// Changes device availability and notifies the node.
  void setState(AudioBackendState next) {
    _state = next;
    _states.add(next);
  }

  /// Closes the state stream.
  Future<void> dispose() async {
    await _states.close();
    await _deviceChanges.close();
  }
}

/// A VAD whose decisions are scripted by the test.
final class ScriptedVad implements Vad {
  /// Decisions returned in order; after the list is exhausted, silence.
  final List<VadDecision> decisions = <VadDecision>[];

  int _index = 0;

  /// Number of [reset] calls.
  int resets = 0;

  @override
  VadDecision update(VadFrame frame) {
    if (_index >= decisions.length) return VadDecision.silence;
    return decisions[_index++];
  }

  @override
  void reset() {
    resets++;
  }
}

/// Builds mono PCM16LE samples of constant amplitude.
Uint8List pcm16Tone({required int sampleCount, double amplitude = 0.8}) {
  final bytes = Uint8List(sampleCount * 2);
  final data = ByteData.sublistView(bytes);
  final value = (amplitude.clamp(-1.0, 1.0) * 32767).round();
  for (var index = 0; index < sampleCount; index++) {
    data.setInt16(index * 2, value, Endian.little);
  }
  return bytes;
}

/// Pumps the event loop until [condition] is true.
Future<void> pumpUntil(bool Function() condition) async {
  for (var attempt = 0; attempt < 200; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(Duration.zero);
  }
  throw StateError('condition was not met after pumping the event loop');
}
