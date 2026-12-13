/// Native stand-in for the platform audio backend (step 7b-2).
///
/// Real Android/desktop capture and WebRTC APM playback are a later platform
/// task. This implementation compiles on every non-Web target and fails
/// explicitly: the device is reported unavailable and opening capture/playback
/// throws instead of silently pretending to listen (SPEC §9.1, §13).
library;

import 'dart:async';

import 'pcm_converter.dart';
import 'platform_audio_backend.dart';

/// A backend for platforms without a real audio implementation.
final class UnavailablePlatformAudioBackend implements PlatformAudioBackend {
  /// Creates the unavailable backend.
  const UnavailablePlatformAudioBackend();

  static final PcmFormat _format = PcmFormat(sampleRate: 24000);

  /// Format used for format negotiation; nothing is ever played.
  @override
  PcmFormat get playbackFormat => _format;

  /// Nothing is ever played, so there is never scheduled audio.
  @override
  int get scheduledUnplayedSamples => 0;

  @override
  AudioBackendState get state => AudioBackendState.deviceUnavailable;

  @override
  Stream<AudioBackendState> get stateChanges =>
      Stream<AudioBackendState>.value(AudioBackendState.deviceUnavailable);

  /// Native capture has no insecure-context restriction.
  @override
  bool get mediaDevicesAvailable => true;

  /// Native device changes are not reported yet.
  @override
  Stream<void> get deviceChanges => const Stream<void>.empty();

  /// No native device enumeration is implemented, so the list stays empty.
  @override
  Future<List<AudioDevice>> enumerateDevices() async => const <AudioDevice>[];

  /// Native capture cannot unlock enumeration labels; report no grant.
  @override
  Future<bool> requestCapturePermission() async => false;

  /// Native playback selection is not implemented; the value is ignored.
  @override
  Future<void> setPlaybackDevice(String? deviceId) async {}

  @override
  Future<AudioCaptureSession> startCapture({
    required AudioCaptureRequest request,
    required void Function(CapturedFrame frame) onFrame,
    required void Function(AudioBackendGap gap) onGap,
    required void Function(AudioBackendError error) onError,
  }) => Future<AudioCaptureSession>.error(
    UnsupportedError(
      'native platform audio is not implemented; browser capture is available '
      'on Web only',
    ),
  );

  @override
  Future<void> stopCapture() async {}

  @override
  Future<void> play(PlaybackChunk chunk) => Future<void>.error(
    UnsupportedError('native platform audio playback is not implemented'),
  );

  @override
  Future<void> stopPlayback() async {}

  @override
  void setPlaybackProgressCallback(
    void Function(PlaybackProgress progress)? callback,
  ) {}
}
