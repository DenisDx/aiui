/// Pure logic shared by the Web audio backend and its unit tests.
///
/// The `dart:js_interop` adapter in `platform_audio_backend_web.dart` owns the
/// browser objects; this library owns the decisions that can be tested without
/// a browser: effective-processing honesty, backend-state derivation, capture
/// framing/conversion/offset accounting, playback-position accounting, and the
/// [WebAudioBackend] state machine through an injectable [WebAudioDriver].
library;

import 'dart:async';
import 'dart:typed_data';

import 'pcm_converter.dart';
import 'platform_audio_backend.dart';

/// Lifecycle of a browser `AudioContext`, as far as the backend needs it.
enum WebAudioContextStatus {
  /// The context is delivering audio.
  running,

  /// The browser or OS suspended the context.
  suspended,

  /// The context was closed.
  closed,

  /// The context could not be created.
  unavailable,
}

/// Capture pipeline status of the Web backend.
enum WebAudioCaptureStatus {
  /// No capture session is open.
  inactive,

  /// `getUserMedia` is pending.
  starting,

  /// Capture is open and delivering frames.
  active,

  /// Capture failed or the device was lost.
  failed,
}

/// Sample rates the audio descriptor contract accepts (SPEC §4.2).
const Set<int> supportedCaptureSampleRates = <int>{8000, 16000, 24000, 48000};

/// Returns [requested] when the descriptor contract supports it, else 48 kHz.
///
/// A browser may capture at 44.1 kHz, which `AudioDescriptor` rejects. The Web
/// backend resamples capture to a supported rate so the forwarded stream keeps
/// a valid descriptor.
int supportedCaptureSampleRate(int requested) =>
    supportedCaptureSampleRates.contains(requested) ? requested : 48000;

/// Maps a JavaScript `AudioContext.state` string to [WebAudioContextStatus].
WebAudioContextStatus webAudioContextStatus(String state) => switch (state) {
  'running' => WebAudioContextStatus.running,
  // Safari reports a temporarily interrupted context as `interrupted`.
  'suspended' || 'interrupted' => WebAudioContextStatus.suspended,
  'closed' => WebAudioContextStatus.closed,
  _ => WebAudioContextStatus.unavailable,
};

/// Derives the honest [AudioBackendState] from browser context/capture status.
///
/// A suspended playback context is only reported while playback is active: an
/// idle context is often suspended until the first user gesture and does not
/// mean that capture has stopped. Active capture on an unavailable capture
/// context is a lost device, never a false `ready`; the pre-context `starting`
/// case stays distinct because no context exists yet during the permission
/// prompt (SPEC §9.1, §13).
AudioBackendState resolveWebAudioBackendState({
  required WebAudioContextStatus playbackContext,
  required WebAudioContextStatus captureContext,
  required WebAudioCaptureStatus capture,
  required bool deviceFailure,
  bool playbackActive = false,
}) {
  if (deviceFailure || capture == WebAudioCaptureStatus.failed) {
    return AudioBackendState.deviceUnavailable;
  }
  if (playbackContext == WebAudioContextStatus.unavailable ||
      playbackContext == WebAudioContextStatus.closed) {
    return AudioBackendState.deviceUnavailable;
  }
  final capturing =
      capture == WebAudioCaptureStatus.active ||
      capture == WebAudioCaptureStatus.starting;
  if (capture == WebAudioCaptureStatus.active &&
      captureContext == WebAudioContextStatus.unavailable) {
    return AudioBackendState.deviceUnavailable;
  }
  if (capturing && captureContext == WebAudioContextStatus.closed) {
    return AudioBackendState.deviceUnavailable;
  }
  if (capturing && captureContext == WebAudioContextStatus.suspended) {
    return AudioBackendState.suspended;
  }
  if (playbackActive && playbackContext == WebAudioContextStatus.suspended) {
    return AudioBackendState.suspended;
  }
  return AudioBackendState.ready;
}

/// Builds the processing description of a browser `getUserMedia` session.
///
/// The browser does not expose whether AEC, noise suppression or AGC were
/// applied. Echo cancellation is therefore **never** asserted as effective
/// (F7B1-03); NS/AGC are reported as requested but marked inferred through
/// [AudioProcessingInfo.effectiveInferred]. The signal is never described as
/// raw when any processing was requested (SPEC §4.2).
AudioProcessingInfo browserCaptureProcessing(
  AudioProcessingSettings requested,
) {
  final effective = AudioProcessingSettings(
    echoCancellation: false,
    noiseSuppression: requested.noiseSuppression,
    autoGainControl: requested.autoGainControl,
  );
  return AudioProcessingInfo(
    requested: requested,
    effective: effective,
    source: 'browser_media_capture',
    effectiveInferred: !requested.isRaw,
  );
}

/// Converts browser float capture into mono PCM16LE frames of fixed duration.
///
/// `getUserMedia` delivers at the device rate, usually 44.1 or 48 kHz. The
/// framer keeps the leftover samples between audio callbacks so every emitted
/// [CapturedFrame] has exactly [samplesPerFrame] samples and its
/// [CapturedFrame.sampleOffset] continues the source timeline.
final class BrowserCaptureFramer {
  /// Creates a framer for [sampleRate] and [frameMs].
  ///
  /// Throws [ArgumentError] when a value is not positive or when the frame
  /// duration rounds to less than one sample.
  BrowserCaptureFramer({required this.sampleRate, required this.frameMs})
    : format = PcmFormat(sampleRate: sampleRate),
      samplesPerFrame = sampleRate * frameMs ~/ 1000 {
    if (sampleRate <= 0) {
      throw ArgumentError.value(
        sampleRate,
        'sampleRate',
        'a capture sample rate must be positive',
      );
    }
    if (frameMs <= 0) {
      throw ArgumentError.value(
        frameMs,
        'frameMs',
        'a capture frame duration must be positive',
      );
    }
    if (samplesPerFrame <= 0) {
      throw ArgumentError.value(
        frameMs,
        'frameMs',
        'the frame duration is shorter than one sample',
      );
    }
    _bytes = Uint8List(samplesPerFrame * format.bytesPerSample);
    _data = ByteData.sublistView(_bytes);
  }

  /// Device sample rate.
  final int sampleRate;

  /// Requested frame duration in milliseconds.
  final int frameMs;

  /// Format of every emitted frame.
  final PcmFormat format;

  /// Samples in one frame.
  final int samplesPerFrame;

  late final Uint8List _bytes;
  late final ByteData _data;
  int _filled = 0;
  int _sampleOffset = 0;

  /// Samples buffered for the next frame.
  int get bufferedSamples => _filled;

  /// Appends [samples] and returns every frame completed by them.
  List<CapturedFrame> add(Float32List samples, {required int timestampMs}) {
    final frames = <CapturedFrame>[];
    for (var index = 0; index < samples.length; index++) {
      final value = samples[index];
      final clamped = value.isNaN ? 0.0 : value.clamp(-1.0, 1.0).toDouble();
      var encoded = (clamped * 32767.0).round();
      if (encoded > 32767) encoded = 32767;
      if (encoded < -32768) encoded = -32768;
      _data.setInt16(_filled * 2, encoded, Endian.little);
      _filled++;
      if (_filled == samplesPerFrame) {
        frames.add(
          CapturedFrame(
            pcm: Uint8List.fromList(_bytes),
            format: format,
            sampleOffset: _sampleOffset,
            timestampMs: timestampMs,
          ),
        );
        _sampleOffset += samplesPerFrame;
        _filled = 0;
      }
    }
    return frames;
  }

  /// Discards buffered samples and restarts the source timeline at zero.
  void reset() {
    _filled = 0;
    _sampleOffset = 0;
  }
}

/// Frames and resamples device-rate float capture into descriptor-rate PCM.
///
/// Every emitted [CapturedFrame.sampleOffset] is the cumulative count of output
/// samples, so it stays continuous even when the resampler buffers input and a
/// callback produces no output yet. An incomplete frame or an empty converter
/// result therefore never advances the offset (SPEC §4.2).
final class BrowserCapturePipeline {
  /// Creates a pipeline from [deviceRate] to [outputRate] for [frameMs].
  BrowserCapturePipeline({
    required int deviceRate,
    required int outputRate,
    required int frameMs,
  }) : outputFormat = PcmFormat(sampleRate: outputRate),
       _deviceRate = deviceRate,
       _framer = BrowserCaptureFramer(
         sampleRate: deviceRate,
         frameMs: frameMs,
       ) {
    _converter = deviceRate == outputRate
        ? null
        : const DefaultAudioConverterFactory().converterFor(
            PcmFormat(sampleRate: deviceRate),
            outputFormat,
          );
  }

  /// Device sample rate.
  final int _deviceRate;

  /// Format of every emitted frame (descriptor contract).
  final PcmFormat outputFormat;

  final BrowserCaptureFramer _framer;
  AudioConverter? _converter;
  int _outputOffset = 0;

  /// Device rate the pipeline was created for.
  int get deviceRate => _deviceRate;

  /// Appends device-rate [samples] and returns the completed output frames.
  List<CapturedFrame> add(Float32List samples, {required int timestampMs}) {
    final result = <CapturedFrame>[];
    for (final frame in _framer.add(samples, timestampMs: timestampMs)) {
      var pcm = frame.pcm;
      final converter = _converter;
      if (converter != null) {
        pcm = converter.convert(pcm);
        // The converter buffers input until its kernel has enough support.
        if (pcm.isEmpty) continue;
      }
      result.add(
        CapturedFrame(
          pcm: pcm,
          format: outputFormat,
          sampleOffset: _outputOffset,
          timestampMs: frame.timestampMs,
        ),
      );
      _outputOffset += pcm.length ~/ outputFormat.bytesPerSample;
    }
    return result;
  }

  /// Discards buffered input and restarts the output timeline at zero.
  void reset() {
    _framer.reset();
    _converter?.reset();
    _outputOffset = 0;
  }
}

/// Tracks the actually played part of the playback timeline.
///
/// The adapter schedules one `AudioBufferSourceNode` per chunk at a context
/// time; this class accounts for the samples that time has really reached. It
/// never counts scheduled-but-unplayed audio as played, so a stop or barge-in
/// reports only the voiced part (SPEC §5 `playback.progress`, §6.4).
final class WebPlaybackTimeline {
  /// Creates a timeline for a context at [sampleRate].
  WebPlaybackTimeline({required this.sampleRate}) {
    if (sampleRate <= 0) {
      throw ArgumentError.value(
        sampleRate,
        'sampleRate',
        'a playback sample rate must be positive',
      );
    }
  }

  /// Context sample rate.
  final int sampleRate;

  double _nextStart = 0;
  final Map<String, _TimelineStream> _streams = <String, _TimelineStream>{};

  /// Whether no stream timeline is retained.
  bool get isEmpty => _streams.isEmpty;

  /// Whether any chunk is still scheduled but not fully played.
  bool get hasScheduled =>
      _streams.values.any((stream) => stream.chunks.isNotEmpty);

  /// Samples still scheduled but not yet voiced at [now].
  ///
  /// Used to expose the backend's accepted-but-unplayed backlog so the caller
  /// can keep it bounded together with its own pending buffer (SPEC §13).
  int scheduledUnplayed(double now) {
    var total = 0;
    for (final stream in _streams.values) {
      for (final chunk in stream.chunks) {
        if (now >= chunk.end) continue;
        if (now <= chunk.start) {
          total += chunk.sampleCount;
          continue;
        }
        final played = ((now - chunk.start) * sampleRate).floor().clamp(
          0,
          chunk.sampleCount,
        );
        total += chunk.sampleCount - played;
      }
    }
    return total;
  }

  /// Marks [streamId] complete without scheduling audio.
  ///
  /// Every stream end must release its timeline even when the model sent an
  /// empty `end` packet or the final tail was dropped at the playback bound. A
  /// zero-sample final chunk reaches the backend in both cases and calls this;
  /// the timeline is released once the chunks already accepted for it have
  /// played. An unknown stream is a no-op because there is no state to release.
  void markFinal({required String streamId, required int epoch}) {
    final stream = _streams[_key(epoch, streamId)];
    if (stream != null) stream.finalSeen = true;
  }

  /// Removes a reservation the platform rejected before it was scheduled.
  ///
  /// [start] must be the value returned by [schedule]. The removed chunk is
  /// never counted as scheduled or played, and the cursor is restored so the
  /// next valid chunk is admitted at the current time (SPEC §13).
  void rollback({
    required String streamId,
    required int epoch,
    required double start,
  }) {
    final key = _key(epoch, streamId);
    final stream = _streams[key];
    if (stream == null || stream.chunks.isEmpty) return;
    if (stream.chunks.last.start != start) return;
    stream.chunks.removeLast();
    _nextStart = start;
    if (stream.chunks.isEmpty &&
        stream.retiredSamples == 0 &&
        stream.reportedSamples == 0 &&
        !stream.finalSeen) {
      // The failed reservation was the only state for this stream.
      _streams.remove(key);
    }
  }

  /// Reserves [sampleCount] samples at or after [now] and returns the start.
  ///
  /// [finalChunk] marks the end of [streamId] so the timeline is released once
  /// the chunk has played out. The returned value is the `AudioContext` time at
  /// which the adapter must start the source.
  double schedule({
    required String streamId,
    required int epoch,
    required int sampleCount,
    required double now,
    bool finalChunk = false,
  }) {
    if (sampleCount <= 0) {
      throw ArgumentError.value(
        sampleCount,
        'sampleCount',
        'a playback chunk must contain at least one sample',
      );
    }
    final start = now > _nextStart ? now : _nextStart;
    final end = start + sampleCount / sampleRate;
    final key = _key(epoch, streamId);
    final stream = _streams.putIfAbsent(
      key,
      () => _TimelineStream(streamId: streamId, epoch: epoch),
    );
    stream.chunks.add(
      _ScheduledChunk(sampleCount: sampleCount, start: start, end: end),
    );
    if (finalChunk) stream.finalSeen = true;
    _nextStart = end;
    return start;
  }

  /// Returns monotonic progress for every stream that advanced by [now].
  List<PlaybackProgress> collect(double now) {
    final result = <PlaybackProgress>[];
    for (final key in _streams.keys.toList(growable: false)) {
      final stream = _streams[key]!;
      final played = _playedAt(stream, now);
      while (stream.chunks.isNotEmpty && now >= stream.chunks.first.end) {
        stream.retiredSamples += stream.chunks.removeAt(0).sampleCount;
      }
      if (played > stream.reportedSamples) {
        stream.reportedSamples = played;
        result.add(_progress(stream, played));
      }
      if (stream.finalSeen && stream.chunks.isEmpty) {
        _streams.remove(key);
      }
    }
    return result;
  }

  /// Reports the final played position and discards every pending chunk.
  List<PlaybackProgress> stop(double now) {
    final result = <PlaybackProgress>[];
    for (final stream in _streams.values) {
      final played = _playedAt(stream, now);
      if (played > stream.reportedSamples) {
        stream.reportedSamples = played;
        result.add(_progress(stream, played));
      }
    }
    clear();
    return result;
  }

  /// Discards every timeline and restarts scheduling at the next `now`.
  void clear() {
    _streams.clear();
    _nextStart = 0;
  }

  int _playedAt(_TimelineStream stream, double now) {
    var played = stream.retiredSamples;
    for (final chunk in stream.chunks) {
      if (now >= chunk.end) {
        played += chunk.sampleCount;
        continue;
      }
      if (now > chunk.start) {
        final partial = ((now - chunk.start) * sampleRate).floor();
        played += partial.clamp(0, chunk.sampleCount);
      }
      break;
    }
    return played;
  }

  PlaybackProgress _progress(_TimelineStream stream, int played) =>
      PlaybackProgress(
        streamId: stream.streamId,
        epoch: stream.epoch,
        playedSamples: played,
      );

  String _key(int epoch, String streamId) => '$epoch/$streamId';
}

final class _TimelineStream {
  _TimelineStream({required this.streamId, required this.epoch});

  final String streamId;
  final int epoch;
  final List<_ScheduledChunk> chunks = <_ScheduledChunk>[];
  int retiredSamples = 0;
  int reportedSamples = 0;
  bool finalSeen = false;
}

final class _ScheduledChunk {
  const _ScheduledChunk({
    required this.sampleCount,
    required this.start,
    required this.end,
  });

  final int sampleCount;
  final double start;
  final double end;
}

// ---------------------------------------------------------------------------
// Driver seam: browser operations the pure backend depends on.
// ---------------------------------------------------------------------------

/// A microphone stream acquired by [WebAudioDriver.openCapture].
abstract interface class WebCaptureStream {
  /// Number of audio tracks; zero is an explicit start failure.
  int get trackCount;

  /// Stops every track and releases the stream.
  Future<void> stop();
}

/// A started capture graph returned by [WebAudioDriver.buildCapture].
abstract interface class WebCaptureGraph {
  /// Rate of the device-rate samples the graph delivers.
  int get deviceRate;

  /// Current capture context lifecycle status.
  WebAudioContextStatus get contextStatus;

  /// Detaches handlers and closes the capture context.
  Future<void> close();
}

/// A scheduled playback source returned by [WebAudioDriver.schedulePlayback].
abstract interface class WebPlaybackSource {
  /// Stops the source immediately.
  void stop();

  /// Disconnects the source from the graph.
  void disconnect();
}

/// Browser audio operations used by [WebAudioBackend].
///
/// Implemented over `dart:js_interop` in `platform_audio_backend_web.dart`;
/// unit tests substitute a fake. Methods are synchronous except where the
/// browser is inherently asynchronous (permission prompt, context close). A
/// [buildCapture] that throws must release the browser objects it created so
/// only the [WebCaptureStream] remains for the backend to stop.
abstract interface class WebAudioDriver {
  /// Format the playback context accepts (mono f32 at its sample rate).
  PcmFormat get playbackFormat;

  /// Whether a usable playback context exists.
  bool get outputAvailable;

  /// Current playback context lifecycle status.
  WebAudioContextStatus get playbackContextStatus;

  /// Monotonic playback context time in seconds.
  double get playbackCurrentTime;

  /// Registers the playback context state-change callback.
  set onPlaybackContextChanged(void Function()? callback);

  /// Asks a suspended playback context to resume.
  void resumePlayback();

  /// Whether `navigator.mediaDevices` exists (a secure context on Web).
  bool get mediaDevicesAvailable;

  /// Device add/remove notifications from the platform.
  Stream<void> get deviceChanges;

  /// Enumerates the browser's capture and playback devices.
  Future<List<AudioDevice>> enumerateDevices();

  /// Requests capture permission and stops the acquired stream immediately.
  ///
  /// Needed before enumeration can return device labels. Returns whether
  /// permission was granted.
  Future<bool> requestCapturePermission();

  /// Selects the playback output device, or the default for `null`/empty.
  Future<void> setPlaybackDevice(String? deviceId);

  /// Schedules [samples] (mono f32) to start at [startSeconds].
  WebPlaybackSource schedulePlayback(Float32List samples, double startSeconds);

  /// Closes the playback context.
  Future<void> closePlayback();

  /// Requests the microphone stream; may wait for a permission prompt.
  Future<WebCaptureStream> openCapture(AudioCaptureRequest request);

  /// Builds and starts the capture graph for [stream].
  ///
  /// Delivers device-rate mono float chunks to [onSamples], reports a lost
  /// device/context through [onLost], and context lifecycle changes through
  /// [onContextChanged].
  WebCaptureGraph buildCapture({
    required WebCaptureStream stream,
    required AudioCaptureRequest request,
    required void Function(Float32List samples, int timestampMs) onSamples,
    required void Function(String code) onLost,
    required void Function() onContextChanged,
  });
}

// ---------------------------------------------------------------------------
// Pure backend state machine.
// ---------------------------------------------------------------------------

/// Periodic timer seam used for playback-progress polling.
abstract interface class WebAudioTimer {
  /// Cancels the timer.
  void cancel();
}

/// Creates a repeating timer that calls `tick` every [interval].
typedef WebAudioTimerFactory = WebAudioTimer Function(
  Duration interval,
  void Function() tick,
);

/// Default [WebAudioTimerFactory] backed by [Timer.periodic].
WebAudioTimer defaultWebAudioTimer(Duration interval, void Function() tick) =>
    _DartWebAudioTimer(Timer.periodic(interval, (_) => tick()));

final class _DartWebAudioTimer implements WebAudioTimer {
  _DartWebAudioTimer(this._timer);

  final Timer _timer;

  @override
  void cancel() => _timer.cancel();
}

/// Web implementation of [PlatformAudioBackend].
///
/// This class is pure Dart: all browser access goes through [WebAudioDriver].
/// It owns the capture generation fence, fail-closed setup, bounded playback
/// scheduling and terminal context cleanup (SPEC §9.1, §4.2, §13).
final class WebAudioBackend implements PlatformAudioBackend {
  /// Creates a Web backend over [driver].
  ///
  /// The driver eagerly owns the playback context so [playbackFormat] is known
  /// synchronously. [timerFactory] is injectable for tests.
  WebAudioBackend({
    required WebAudioDriver driver,
    WebAudioTimerFactory timerFactory = defaultWebAudioTimer,
  }) : _driver = driver,
       // ignore: prefer_initializing_formals
       _timerFactory = timerFactory {
    _playbackFormat = driver.playbackFormat;
    _timeline = WebPlaybackTimeline(sampleRate: _playbackFormat.sampleRate);
    if (!driver.outputAvailable) _deviceFailure = true;
    driver.onPlaybackContextChanged = _onPlaybackContextChanged;
    _refreshState();
  }

  static const Duration _progressInterval = Duration(milliseconds: 40);

  final WebAudioDriver _driver;
  final WebAudioTimerFactory _timerFactory;

  final StreamController<AudioBackendState> _states =
      StreamController<AudioBackendState>.broadcast();

  late final PcmFormat _playbackFormat;
  late final WebPlaybackTimeline _timeline;

  final List<_ScheduledSource> _sources = <_ScheduledSource>[];
  final Map<String, AudioConverter> _playbackConverters =
      <String, AudioConverter>{};
  WebAudioTimer? _progressTimer;

  void Function(CapturedFrame frame)? _onFrame;
  void Function(AudioBackendGap gap)? _onGap;
  void Function(AudioBackendError error)? _onError;
  void Function(PlaybackProgress progress)? _onProgress;

  // Capture state.
  int _captureGeneration = 0;
  WebAudioCaptureStatus _captureStatus = WebAudioCaptureStatus.inactive;
  WebCaptureGraph? _captureGraph;
  WebCaptureStream? _captureStream;
  BrowserCapturePipeline? _capturePipeline;

  WebAudioContextStatus _captureContextStatus =
      WebAudioContextStatus.unavailable;

  AudioBackendState _state = AudioBackendState.ready;
  bool _deviceFailure = false;
  bool _disposed = false;

  @override
  PcmFormat get playbackFormat => _playbackFormat;

  @override
  int get scheduledUnplayedSamples {
    if (_disposed) return 0;
    final now = _driver.outputAvailable ? _driver.playbackCurrentTime : 0.0;
    return _timeline.scheduledUnplayed(now);
  }

  @override
  AudioBackendState get state => _state;

  @override
  Stream<AudioBackendState> get stateChanges => _states.stream;

  @override
  bool get mediaDevicesAvailable => !_disposed && _driver.mediaDevicesAvailable;

  @override
  Stream<void> get deviceChanges => _driver.deviceChanges;

  @override
  Future<List<AudioDevice>> enumerateDevices() => _driver.enumerateDevices();

  @override
  Future<bool> requestCapturePermission() async {
    if (_disposed || !_driver.mediaDevicesAvailable) return false;
    return _driver.requestCapturePermission();
  }

  @override
  Future<void> setPlaybackDevice(String? deviceId) =>
      _driver.setPlaybackDevice(deviceId);

  @override
  Future<AudioCaptureSession> startCapture({
    required AudioCaptureRequest request,
    required void Function(CapturedFrame frame) onFrame,
    required void Function(AudioBackendGap gap) onGap,
    required void Function(AudioBackendError error) onError,
  }) async {
    if (_disposed) throw StateError('the Web audio backend is disposed');
    // A new start supersedes any in-flight start and any live session.
    final generation = ++_captureGeneration;
    _clearCaptureCallbacks();
    _captureStatus = WebAudioCaptureStatus.inactive;
    await _teardownCapture();
    if (_superseded(generation)) {
      throw const CaptureSupersededException(
        'a newer capture start, stop or dispose superseded this start',
      );
    }

    _onFrame = onFrame;
    _onGap = onGap;
    _onError = onError;
    _deviceFailure = false;
    _captureStatus = WebAudioCaptureStatus.starting;
    _refreshState();

    final WebCaptureStream stream;
    try {
      stream = await _driver.openCapture(request);
    } on Object catch (error, stack) {
      if (_superseded(generation)) {
        // Cleanup has already happened: the operation that won reports its own
        // outcome, and the browser error is not the caller's result (N7B2-03).
        throw const CaptureSupersededException(
          'a newer capture start, stop or dispose superseded this start',
        );
      }
      _captureStatus = WebAudioCaptureStatus.failed;
      _deviceFailure = true;
      _clearCaptureCallbacks();
      _refreshState();
      Error.throwWithStackTrace(error, stack);
    }
    if (_superseded(generation)) {
      await _stopStream(stream);
      throw const CaptureSupersededException(
        'a newer capture start, stop or dispose superseded this start',
      );
    }
    _captureStream = stream;

    try {
      if (stream.trackCount == 0) {
        throw StateError('the microphone stream has no audio track');
      }
      final graph = _driver.buildCapture(
        stream: stream,
        request: request,
        onSamples: (samples, timestampMs) =>
            _onCaptureSamples(generation, samples, timestampMs),
        onLost: (code) => _onCaptureLost(generation, code),
        onContextChanged: () => _onCaptureContextChanged(generation),
      );
      _captureGraph = graph;
      _captureContextStatus = graph.contextStatus;
      _capturePipeline = BrowserCapturePipeline(
        deviceRate: graph.deviceRate,
        outputRate: supportedCaptureSampleRate(request.format.sampleRate),
        frameMs: request.frameMs,
      );
    } on Object catch (error, stack) {
      // Fail closed: release the graph, stream and pipeline, mark the device
      // unavailable, then rethrow so the caller never sees a false success.
      final failedGraph = _captureGraph;
      _captureGraph = null;
      _captureStream = null;
      _capturePipeline = null;
      _captureContextStatus = WebAudioContextStatus.unavailable;
      if (!_superseded(generation)) {
        _captureStatus = WebAudioCaptureStatus.failed;
        _deviceFailure = true;
        _clearCaptureCallbacks();
      }
      if (failedGraph != null) {
        try {
          await failedGraph.close();
        } on Object {
          // Closing an already closed graph is harmless.
        }
      }
      await _stopStream(stream);
      if (_superseded(generation)) {
        // A stop or dispose may have won while cleanup was awaiting; surface
        // the supersession instead of the setup error (N7B2-03).
        throw const CaptureSupersededException(
          'a newer capture start, stop or dispose superseded this start',
        );
      }
      _refreshState();
      Error.throwWithStackTrace(error, stack);
    }

    _captureStatus = WebAudioCaptureStatus.active;
    _refreshState();
    return AudioCaptureSession(
      format: _capturePipeline!.outputFormat,
      processing: browserCaptureProcessing(request.processing),
    );
  }

  @override
  Future<void> stopCapture() async {
    _captureGeneration++;
    _clearCaptureCallbacks();
    _captureStatus = WebAudioCaptureStatus.inactive;
    _capturePipeline = null;
    await _teardownCapture();
    _refreshState();
  }

  @override
  Future<void> play(PlaybackChunk chunk) async {
    if (_disposed) throw StateError('the Web audio backend is disposed');
    if (!_driver.outputAvailable) {
      _deviceFailure = true;
      _refreshState();
      throw StateError('the audio output device is unavailable');
    }
    final samples = _samplesFor(chunk);
    if (samples.isEmpty) {
      // A zero-sample final chunk is the stream-end marker: it finalizes the
      // timeline independently of any audio tail, including an empty model end
      // or a tail dropped at the playback bound (SPEC §4.2, §13).
      if (chunk.finalChunk) {
        _timeline.markFinal(streamId: chunk.streamId, epoch: chunk.epoch);
      }
      return;
    }
    final start = _timeline.schedule(
      streamId: chunk.streamId,
      epoch: chunk.epoch,
      sampleCount: samples.length,
      now: _driver.playbackCurrentTime,
      finalChunk: chunk.finalChunk,
    );
    final WebPlaybackSource source;
    try {
      source = _driver.schedulePlayback(samples, start);
    } on Object {
      // The platform rejected the source: undo the reservation so it is never
      // counted as scheduled or played and the next chunk starts at the current
      // time (N7B2-02).
      _timeline.rollback(
        streamId: chunk.streamId,
        epoch: chunk.epoch,
        start: start,
      );
      rethrow;
    }
    _sources.add(
      _ScheduledSource(
        source: source,
        endSeconds: start + samples.length / _playbackFormat.sampleRate,
      ),
    );
    _driver.resumePlayback();
    _ensureProgressTimer();
  }

  @override
  Future<void> stopPlayback() async {
    _stopProgressTimer();
    final now = _driver.outputAvailable ? _driver.playbackCurrentTime : 0.0;
    for (final progress in _timeline.stop(now)) {
      _onProgress?.call(progress);
    }
    _stopSources();
    _playbackConverters.clear();
    _refreshState();
  }

  @override
  void setPlaybackProgressCallback(
    void Function(PlaybackProgress progress)? callback,
  ) {
    _onProgress = callback;
  }

  /// Releases the microphone, playback context and state stream.
  ///
  /// Not part of [PlatformAudioBackend]; provided for the composition root's
  /// shutdown path.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _captureGeneration++;
    _clearCaptureCallbacks();
    _captureStatus = WebAudioCaptureStatus.inactive;
    _stopProgressTimer();
    _timeline.clear();
    _stopSources();
    _playbackConverters.clear();
    await _teardownCapture();
    _driver.onPlaybackContextChanged = null;
    try {
      await _driver.closePlayback();
    } on Object {
      // Closing an already closed context is harmless.
    }
    if (!_states.isClosed) await _states.close();
  }

  // -------------------------------------------------------------------------
  // Capture internals
  // -------------------------------------------------------------------------

  bool _superseded(int generation) =>
      _disposed || generation != _captureGeneration;

  void _clearCaptureCallbacks() {
    _onFrame = null;
    _onGap = null;
    _onError = null;
  }

  void _onCaptureSamples(int generation, Float32List samples, int timestampMs) {
    if (_disposed || generation != _captureGeneration) return;
    if (_captureStatus != WebAudioCaptureStatus.active) {
      // The session is not bound yet or is being torn down; only report a real
      // pause, not the first callback racing the return of startCapture.
      if (_captureStatus == WebAudioCaptureStatus.starting) return;
      final rate = _capturePipeline?.deviceRate;
      if (rate != null) {
        final outputRate = _capturePipeline!.outputFormat.sampleRate;
        final dropped = (samples.length * outputRate / rate).round();
        if (dropped > 0) {
          _onGap?.call(
            AudioBackendGap(droppedSamples: dropped, reason: 'capture_paused'),
          );
        }
      }
      return;
    }
    final pipeline = _capturePipeline;
    if (pipeline == null) return;
    for (final frame in pipeline.add(samples, timestampMs: timestampMs)) {
      _onFrame?.call(frame);
    }
  }

  void _onCaptureContextChanged(int generation) {
    if (_disposed || generation != _captureGeneration) return;
    _captureContextStatus =
        _captureGraph?.contextStatus ?? WebAudioContextStatus.unavailable;
    _refreshState();
  }

  void _onCaptureLost(int generation, String code) {
    if (_disposed ||
        generation != _captureGeneration ||
        _captureStatus != WebAudioCaptureStatus.active) {
      return;
    }
    final errorCallback = _onError;
    _captureStatus = WebAudioCaptureStatus.failed;
    _deviceFailure = true;
    _clearCaptureCallbacks();
    _capturePipeline = null;
    _captureContextStatus = WebAudioContextStatus.unavailable;
    unawaited(_teardownCapture());
    _refreshState();
    errorCallback?.call(
      AudioBackendError(
        code: code,
        message: 'the microphone device was lost',
        recoverable: false,
      ),
    );
  }

  Future<void> _teardownCapture() async {
    final graph = _captureGraph;
    _captureGraph = null;
    final stream = _captureStream;
    _captureStream = null;
    _capturePipeline = null;
    _captureContextStatus = WebAudioContextStatus.unavailable;
    if (graph != null) {
      try {
        await graph.close();
      } on Object {
        // The graph may already be closed.
      }
    }
    if (stream != null) await _stopStream(stream);
  }

  Future<void> _stopStream(WebCaptureStream stream) async {
    try {
      await stream.stop();
    } on Object {
      // Stopping an already stopped stream is harmless.
    }
  }

  // -------------------------------------------------------------------------
  // Playback internals
  // -------------------------------------------------------------------------

  Float32List _samplesFor(PlaybackChunk chunk) {
    var pcm = chunk.pcm;
    if (chunk.format == _playbackFormat) return _decodeFloat32(pcm);
    final key = '${chunk.epoch}/${chunk.streamId}';
    final converter = _playbackConverters.putIfAbsent(
      key,
      () => const DefaultAudioConverterFactory().converterFor(
        chunk.format,
        _playbackFormat,
      ),
    );
    pcm = converter.convert(pcm);
    if (!chunk.finalChunk) return _decodeFloat32(pcm);
    // The node normally converts to [playbackFormat] itself; this fallback path
    // flushes the resampler tail so a stream passed in another format is not
    // truncated (SPEC §4.2 streaming converters).
    final tail = converter.flush();
    _playbackConverters.remove(key);
    if (tail.isEmpty) return _decodeFloat32(pcm);
    final head = _decodeFloat32(pcm);
    final tailSamples = _decodeFloat32(tail);
    if (head.isEmpty) return tailSamples;
    final combined = Float32List(head.length + tailSamples.length)
      ..setAll(0, head)
      ..setAll(head.length, tailSamples);
    return combined;
  }

  void _ensureProgressTimer() {
    _progressTimer ??= _timerFactory(_progressInterval, _onProgressTick);
  }

  void _stopProgressTimer() {
    _progressTimer?.cancel();
    _progressTimer = null;
  }

  void _onProgressTick() {
    if (_disposed) {
      _stopProgressTimer();
      return;
    }
    final status = _driver.playbackContextStatus;
    if (status == WebAudioContextStatus.closed ||
        status == WebAudioContextStatus.unavailable) {
      // Clean up even if the context's state callback arrived late or not at
      // all, so the timer/sources/timeline cannot outlive the context.
      _handlePlaybackTerminated();
      return;
    }
    if (!_driver.outputAvailable) {
      _stopProgressTimer();
      return;
    }
    final now = _driver.playbackCurrentTime;
    for (final progress in _timeline.collect(now)) {
      _onProgress?.call(progress);
    }
    _retireSources(now);
    if (!_timeline.hasScheduled && _sources.isEmpty) {
      _stopProgressTimer();
    }
    _refreshState();
  }

  void _retireSources(double now) {
    for (var index = _sources.length - 1; index >= 0; index--) {
      if (_sources[index].endSeconds > now) continue;
      final source = _sources.removeAt(index);
      source.source.disconnect();
    }
  }

  void _stopSources() {
    for (final source in _sources) {
      source.source.stop();
      source.source.disconnect();
    }
    _sources.clear();
  }

  /// Handles a playback context that closed or became unavailable.
  ///
  /// Reports the final voiced position, cancels the progress timer, stops and
  /// disconnects scheduled sources, clears the timeline and converters, then
  /// publishes [AudioBackendState.deviceUnavailable].
  void _handlePlaybackTerminated() {
    _stopProgressTimer();
    final now = _driver.outputAvailable ? _driver.playbackCurrentTime : 0.0;
    for (final progress in _timeline.stop(now)) {
      _onProgress?.call(progress);
    }
    _stopSources();
    _playbackConverters.clear();
    _deviceFailure = true;
    _refreshState();
  }

  void _onPlaybackContextChanged() {
    if (_disposed) return;
    final status = _driver.playbackContextStatus;
    if (status == WebAudioContextStatus.closed ||
        status == WebAudioContextStatus.unavailable) {
      _handlePlaybackTerminated();
    } else {
      _refreshState();
    }
  }

  // -------------------------------------------------------------------------
  // State
  // -------------------------------------------------------------------------

  void _refreshState() {
    if (_disposed) return;
    final next = resolveWebAudioBackendState(
      playbackContext: _driver.playbackContextStatus,
      captureContext: _captureContextStatus,
      capture: _captureStatus,
      deviceFailure: _deviceFailure,
      playbackActive: _timeline.hasScheduled || _sources.isNotEmpty,
    );
    _setState(next);
  }

  void _setState(AudioBackendState next) {
    if (_state == next) return;
    _state = next;
    if (!_states.isClosed) _states.add(next);
  }
}

final class _ScheduledSource {
  const _ScheduledSource({required this.source, required this.endSeconds});

  final WebPlaybackSource source;
  final double endSeconds;
}

Float32List _decodeFloat32(Uint8List pcm) {
  final count = pcm.length ~/ 4;
  final data = ByteData.sublistView(pcm);
  final samples = Float32List(count);
  for (var index = 0; index < count; index++) {
    samples[index] = data.getFloat32(index * 4, Endian.little);
  }
  return samples;
}
