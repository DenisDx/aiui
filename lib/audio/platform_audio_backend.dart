/// Platform audio capture and playback seam (SPEC §9.1, stage-1 step 7b-1).
///
/// The `sound_device` node owns the audio state machine (VAD, barge-in,
/// playback accounting) and talks to the operating system only through
/// [PlatformAudioBackend]. The Web browser implementation lives in
/// `platform_audio_backend_web.dart`; other targets use the explicit
/// unavailable stub in `platform_audio_backend_stub.dart` until a real native
/// backend lands. Tests exercise the node with a fake backend, so it stays
/// testable without a microphone or speaker.
///
/// **Echo/render reference.** Every frame handed to [PlatformAudioBackend.play]
/// is the render reference the platform AEC must subtract: it is what the
/// application actually asks the device to play, with its source `frame_ts`
/// and stream id. A backend that performs AEC MUST use these frames as its
/// render signal; a backend that cannot MUST declare that echo cancellation is
/// not effective in [AudioProcessingInfo.effective] rather than claiming raw
/// capture (SPEC §4.2, §9.1).
library;

import 'dart:async';
import 'dart:typed_data';

import 'pcm_converter.dart';

/// Availability of the capture/playback device.
enum AudioBackendState {
  /// Capture and playback are available.
  ready,

  /// The browser or OS suspended the audio context (tab hidden, call, sleep).
  suspended,

  /// No usable device, or the device was lost.
  deviceUnavailable,
}

/// Processing the node requests from the platform.
///
/// A request is not a guarantee: the platform may ignore it or apply a
/// different combination. The effective result is reported separately in
/// [AudioProcessingInfo.effective] and must be what diagnostics and
/// `audio_variant` describe.
final class AudioProcessingSettings {
  /// Creates a processing request or result.
  const AudioProcessingSettings({
    this.echoCancellation = false,
    this.noiseSuppression = false,
    this.autoGainControl = false,
  });

  /// Acoustic echo cancellation.
  final bool echoCancellation;

  /// Noise suppression.
  final bool noiseSuppression;

  /// Automatic gain control.
  final bool autoGainControl;

  /// Whether no processing is requested or effective.
  bool get isRaw => !echoCancellation && !noiseSuppression && !autoGainControl;

  @override
  bool operator ==(Object other) =>
      other is AudioProcessingSettings &&
      other.echoCancellation == echoCancellation &&
      other.noiseSuppression == noiseSuppression &&
      other.autoGainControl == autoGainControl;

  @override
  int get hashCode =>
      Object.hash(echoCancellation, noiseSuppression, autoGainControl);
}

/// Requested and effective processing of one capture session.
///
/// SPEC §4.2 requires the application to distinguish what it asked for from
/// what the platform really applied. [effective] describes the signal the node
/// forwards; it is never relabelled "raw" when the platform processed it.
final class AudioProcessingInfo {
  /// Creates a processing description.
  const AudioProcessingInfo({
    required this.requested,
    required this.effective,
    required this.source,
    this.effectiveInferred = false,
  });

  /// Processing requested by the node.
  final AudioProcessingSettings requested;

  /// Processing the backend actually applied.
  ///
  /// A browser does not expose its effective AEC/NS/AGC state. In that case a
  /// backend reports the processing it can honestly attribute and sets
  /// [effectiveInferred] so the signal is never labelled raw on an assumption.
  final AudioProcessingSettings effective;

  /// Human-readable backend description, for example `browser` or
  /// `webrtc_apm`.
  final String source;

  /// Whether [effective] was inferred rather than read back from the platform.
  ///
  /// When true, the flags are a best-effort description and MUST NOT be
  /// presented as verified. In particular an inferred signal is never called
  /// raw ([raw] stays false), because the platform may have applied processing
  /// the application cannot observe (SPEC §4.2).
  final bool effectiveInferred;

  /// Whether every requested flag is verified effective.
  ///
  /// An inferred description ([effectiveInferred]) is a best-effort guess that
  /// was not read back from the platform, so it never verifies satisfaction
  /// (SPEC §4.2). Only a description the backend can honestly attribute counts.
  bool get requestSatisfied =>
      !effectiveInferred &&
      (!requested.echoCancellation || effective.echoCancellation) &&
      (!requested.noiseSuppression || effective.noiseSuppression) &&
      (!requested.autoGainControl || effective.autoGainControl);

  /// Whether the capture signal is unprocessed.
  ///
  /// An inferred effective description never yields `true`: "raw" is a claim
  /// about the signal the application really receives, not a default.
  bool get raw => effective.isRaw && !effectiveInferred;
}

/// Capture configuration requested by the node.
final class AudioCaptureRequest {
  /// Creates a capture request.
  const AudioCaptureRequest({
    required this.format,
    this.processing = const AudioProcessingSettings(),
    this.frameMs = 20,
    this.deviceId,
  });

  /// Requested capture format (mono PCM in Stage 1).
  final PcmFormat format;

  /// Requested platform processing.
  final AudioProcessingSettings processing;

  /// Requested frame duration.
  final int frameMs;

  /// Capture device id, or `null`/empty for the platform default.
  ///
  /// The Web backend passes a non-empty value as an `exact` `deviceId`
  /// constraint to `getUserMedia`; other backends may ignore it.
  final String? deviceId;
}

/// Kind of an enumerated audio device.
enum AudioDeviceKind {
  /// A microphone (media kind `audioinput`).
  capture,

  /// A speaker or headphone output (media kind `audiooutput`).
  playback,
}

/// One audio device reported by the platform.
final class AudioDevice {
  /// Creates a device description.
  const AudioDevice({
    required this.id,
    required this.label,
    required this.kind,
    this.isDefault = false,
  });

  /// Platform device id used to select the device.
  final String id;

  /// Human-readable label; may be empty before permission is granted.
  final String label;

  /// Whether the device captures or plays audio.
  final AudioDeviceKind kind;

  /// Whether the platform reports this device as a default for its kind.
  final bool isDefault;

  @override
  bool operator ==(Object other) =>
      other is AudioDevice &&
      other.id == id &&
      other.label == label &&
      other.kind == kind &&
      other.isDefault == isDefault;

  @override
  int get hashCode => Object.hash(id, label, kind, isDefault);

  @override
  String toString() => 'AudioDevice($kind, $id, $label, default=$isDefault)';
}

/// Thrown by [PlatformAudioBackend.startCapture] when a newer start, a stop or
/// disposal superseded the in-flight start.
///
/// A continuation that observes this must not report success: it releases the
/// stream, track and context it acquired and lets the newer operation win
/// (SPEC §9.1).
final class CaptureSupersededException implements Exception {
  /// Creates the exception with a short, secret-free [reason].
  const CaptureSupersededException(this.reason);

  /// Why the start was superseded.
  final String reason;

  @override
  String toString() => 'CaptureSupersededException: $reason';
}

/// Why [PlatformAudioBackend.startCapture] could not open the microphone.
enum AudioCaptureFailure {
  /// The platform exposes no media-devices API in this context (Web over plain
  /// HTTP on a non-local origin: `navigator.mediaDevices` is undefined).
  insecureContext,

  /// Permission to capture was denied or blocked (`NotAllowedError`).
  permissionDenied,

  /// No usable audio input device exists (`NotFoundError`/`NotSupportedError`).
  noDevice,

  /// Any other platform failure.
  unknown,
}

/// Thrown by [PlatformAudioBackend.startCapture] when the capture device could
/// not be opened for a classified [reason].
final class AudioCaptureException implements Exception {
  /// Creates a classified capture failure with a secret-free [message].
  const AudioCaptureException(this.reason, [this.message = '']);

  /// Why capture could not be opened.
  final AudioCaptureFailure reason;

  /// Short technical description for diagnostics.
  final String message;

  @override
  String toString() => 'AudioCaptureException(${reason.name}): $message';
}

/// Result of opening a capture session.
final class AudioCaptureSession {
  /// Creates a capture session description.
  const AudioCaptureSession({required this.format, required this.processing});

  /// Effective capture format. May differ from the request.
  final PcmFormat format;

  /// Requested and effective processing.
  final AudioProcessingInfo processing;
}

/// One captured PCM frame with its position on the source timeline.
final class CapturedFrame {
  /// Creates a captured frame.
  const CapturedFrame({
    required this.pcm,
    required this.format,
    required this.sampleOffset,
    required this.timestampMs,
  });

  /// Mono PCM samples in [format].
  final Uint8List pcm;

  /// Format of [pcm].
  final PcmFormat format;

  /// Index of the first sample on the source timeline.
  final int sampleOffset;

  /// Monotonic capture time in milliseconds.
  final int timestampMs;

  /// Number of samples in [pcm].
  int get sampleCount => pcm.length ~/ format.bytesPerSample;

  /// Duration of the frame.
  Duration get duration =>
      Duration(microseconds: sampleCount * 1000000 ~/ format.sampleRate);
}

/// One chunk handed to the platform for playback.
///
/// The chunk is also the AEC render reference (see the library comment): the
/// backend must use [pcm] exactly as it plays it, positioned by [frameTs] on
/// the source stream.
///
/// A zero-sample chunk with [finalChunk] set is a stream-end marker, not audio:
/// it exists because a model `end` may carry no samples (empty flush) or the
/// final audio tail may be dropped at the playback bound. A backend must treat
/// it as the end of [streamId] and release its scheduling state without
/// counting it as played audio.
final class PlaybackChunk {
  /// Creates a playback chunk.
  const PlaybackChunk({
    required this.pcm,
    required this.format,
    required this.streamId,
    required this.epoch,
    required this.frameTs,
    this.finalChunk = false,
  });

  /// Mono PCM samples in [format].
  final Uint8List pcm;

  /// Format of [pcm].
  final PcmFormat format;

  /// Stream the chunk belongs to.
  final String streamId;

  /// Response generation the chunk belongs to.
  final int epoch;

  /// Start of the chunk on the source timeline, in milliseconds.
  final int frameTs;

  /// Whether this is the last chunk of the stream.
  final bool finalChunk;

  /// Number of samples in [pcm].
  int get sampleCount => pcm.length ~/ format.bytesPerSample;
}

/// Actual playback position reported by the platform.
///
/// The value is cumulative per `(epoch, stream_id)` and only counts samples the
/// device really voiced; it must never be the scheduled or buffered position
/// (SPEC §5 `playback.progress`).
final class PlaybackProgress {
  /// Creates a progress report.
  const PlaybackProgress({
    required this.streamId,
    required this.epoch,
    required this.playedSamples,
  });

  /// Stream the position belongs to.
  final String streamId;

  /// Response generation the position belongs to.
  final int epoch;

  /// Cumulative samples actually played.
  final int playedSamples;
}

/// A gap or dropped audio reported by the backend.
final class AudioBackendGap {
  /// Creates a gap report.
  const AudioBackendGap({
    required this.droppedSamples,
    required this.reason,
    this.streamId,
  });

  /// Samples lost.
  final int droppedSamples;

  /// Stable reason, for example `capture_overrun`.
  final String reason;

  /// Stream the gap belongs to, when known.
  final String? streamId;
}

/// An audio device or capture failure.
final class AudioBackendError {
  /// Creates an error report.
  const AudioBackendError({
    required this.code,
    required this.message,
    this.recoverable = true,
  });

  /// Stable code, for example `device_lost`.
  final String code;

  /// Human-readable description without secrets or raw audio.
  final String message;

  /// Whether the backend can recover without reopening the device.
  final bool recoverable;
}

/// Platform capture and playback contract used by the `sound_device` node.
///
/// Implementations are injected; the node never imports a browser or native
/// audio API. Callbacks are invoked on the backend's audio/event loop and must
/// not block it.
abstract interface class PlatformAudioBackend {
  /// Format the backend plays. The node converts incoming streams to it.
  PcmFormat get playbackFormat;

  /// Samples accepted by [play] that the device has not voiced yet.
  ///
  /// This is the backend's own scheduling backlog. Callers add it to their
  /// pending buffers so accepted-but-unplayed audio is jointly bounded and no
  /// producer burst can grow an unbounded playback queue (SPEC §13). Backends
  /// without an internal scheduling buffer return 0.
  int get scheduledUnplayedSamples;

  /// Current device availability.
  AudioBackendState get state;

  /// Availability transitions.
  Stream<AudioBackendState> get stateChanges;

  /// Whether the platform exposes a media-devices API in this context.
  ///
  /// On Web this is `false` in an insecure context (plain HTTP on a non-local
  /// origin), where `navigator.mediaDevices` does not exist and enumeration
  /// and capture cannot work at all. It is a cheap synchronous check, so a
  /// settings view can name the real cause instead of reporting "no devices".
  /// Backends without such a context restriction report `true`.
  bool get mediaDevicesAvailable;

  /// Device add/remove notifications.
  ///
  /// Emits after the platform reports a device set change, so a settings view
  /// can re-enumerate. Backends without notifications emit nothing.
  Stream<void> get deviceChanges;

  /// Enumerates the available capture and playback devices.
  ///
  /// The Web backend reads `navigator.mediaDevices.enumerateDevices()`; a
  /// native/stub backend without an implementation returns an empty list. A
  /// label may be empty until the user has granted media permission.
  Future<List<AudioDevice>> enumerateDevices();

  /// Requests capture permission and releases the device immediately.
  ///
  /// Browsers keep device labels empty until capture permission is granted.
  /// Calling this from the settings surface (never at app start) unlocks the
  /// labels for a subsequent [enumerateDevices] and lets the user see the
  /// permission prompt at a moment they asked for it. Returns whether
  /// permission was granted; a backend without a permission mechanism returns
  /// `false`. Throws [AudioCaptureException] with the classified reason when
  /// permission is denied/blocked, the media API is unavailable or no device
  /// exists, so the UI can show an actionable explanation.
  Future<bool> requestCapturePermission();

  /// Selects the playback output device, or the default for `null`/empty.
  ///
  /// The Web backend applies a non-empty id through `AudioContext.setSinkId`
  /// when the browser supports it and otherwise keeps the default destination.
  /// Backends that cannot select an output accept and ignore the value.
  Future<void> setPlaybackDevice(String? deviceId);

  /// Opens capture and starts delivering frames.
  ///
  /// Returns the effective format and processing. The implementation should
  /// return promptly; a permission prompt or a suspended context is reported
  /// through [stateChanges] and [AudioCaptureSession] rather than blocking the
  /// caller indefinitely.
  Future<AudioCaptureSession> startCapture({
    required AudioCaptureRequest request,
    required void Function(CapturedFrame frame) onFrame,
    required void Function(AudioBackendGap gap) onGap,
    required void Function(AudioBackendError error) onError,
  });

  /// Stops capture and releases the capture device.
  Future<void> stopCapture();

  /// Enqueues one chunk for playback.
  ///
  /// The chunk is the echo/render reference for AEC. A backend that owns a
  /// platform buffer may complete this future when the chunk is accepted, not
  /// when it finishes playing; actual positions arrive through
  /// [setPlaybackProgressCallback].
  Future<void> play(PlaybackChunk chunk);

  /// Stops playback immediately and discards platform buffers.
  ///
  /// Implementations SHOULD report the final actually-played position through
  /// the progress callback before completing, so the node can account for the
  /// voiced part (SPEC §6.4).
  Future<void> stopPlayback();

  /// Registers the actual-playback position callback.
  void setPlaybackProgressCallback(
    void Function(PlaybackProgress progress)? callback,
  );
}
