/// Browser `dart:js_interop` driver for the pure [WebAudioBackend].
///
/// No hosted dependency is used. Capture opens the microphone through
/// `navigator.mediaDevices.getUserMedia` with the node's requested
/// `echoCancellation`/`noiseSuppression`/`autoGainControl` constraints and reads
/// mono float samples from a `ScriptProcessorNode`. Playback schedules
/// `AudioBufferSourceNode`s on an `AudioContext`. All lifecycle decisions
/// (generation fence, fail-closed setup, bounded playback, terminal cleanup)
/// live in `web_audio_support.dart`; this file only wraps browser objects.
///
/// **Effective processing.** The browser does not expose whether AEC, NS or AGC
/// were actually applied. [browserCaptureProcessing] therefore never asserts
/// echo cancellation (F7B1-03); NS/AGC are marked inferred. When any processing
/// was requested the signal is never described as raw (SPEC §4.2).
///
/// **Echo reference.** Browser echo cancellation works on the real speaker
/// output, so the `AudioBufferSourceNode` playback below is itself the render
/// reference the platform AEC subtracts; no separate reference stream is
/// required.
///
/// **Stage 1 capture caveat.** `ScriptProcessorNode` is deprecated and runs on
/// the main thread. It is accepted for Stage 1 because it is universally
/// available and the node's VAD work is small; an `AudioWorklet` is the planned
/// replacement (TODO: move capture to an AudioWorklet module when the browser
/// runtime is validated).
///
/// Browser runtime verification is deferred to the UI test step.
library;

import 'dart:async';
import 'dart:js_interop';
import 'dart:typed_data';

import 'pcm_converter.dart';
import 'platform_audio_backend.dart';
import 'web_audio_support.dart';

const int _fallbackSampleRate = 24000;
const int _captureBufferSize = 1024;

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external _MediaDevices get mediaDevices;
}

extension type _MediaDevices._(JSObject _) implements JSObject {
  external JSPromise<_MediaStream> getUserMedia(
    _MediaStreamConstraints constraints,
  );
  external set ondevicechange(JSFunction? value);
}

@JS('Object')
extension type _MediaStreamConstraints._(JSObject _) implements JSObject {
  external factory _MediaStreamConstraints();
  external set audio(_AudioConstraints value);
}

@JS('Object')
extension type _AudioConstraints._(JSObject _) implements JSObject {
  external factory _AudioConstraints();
  external set echoCancellation(bool value);
  external set noiseSuppression(bool value);
  external set autoGainControl(bool value);
  external set sampleRate(JSAny value);
}

extension type _MediaStream._(JSObject _) implements JSObject {
  external JSArray<_MediaStreamTrack> getAudioTracks();
  external JSArray<_MediaStreamTrack> getTracks();
}

extension type _MediaStreamTrack._(JSObject _) implements JSObject {
  external String get readyState;
  external void stop();
  external _MediaTrackSettings getSettings();
  external set onended(JSFunction? value);
}

extension type _MediaTrackSettings._(JSObject _) implements JSObject {
  external JSAny? get sampleRate;
}

@JS('AudioContext')
extension type _AudioContext._(JSObject _) implements JSObject {
  external factory _AudioContext();
  external double get sampleRate;
  external String get state;
  external double get currentTime;
  external _AudioDestinationNode get destination;
  external _AudioBuffer createBuffer(
    int numberOfChannels,
    int length,
    int sampleRate,
  );
  external _AudioBufferSourceNode createBufferSource();
  external _MediaStreamAudioSourceNode createMediaStreamSource(
    _MediaStream stream,
  );
  external _ScriptProcessorNode createScriptProcessor(
    int bufferSize,
    int inputChannels,
    int outputChannels,
  );
  external JSPromise<JSAny?> resume();
  external JSPromise<JSAny?> close();
  external set onstatechange(JSFunction? value);
}

extension type _AudioDestinationNode._(JSObject _) implements JSObject {}

extension type _MediaStreamAudioSourceNode._(JSObject _) implements JSObject {
  external void connect(JSObject destination);
  external void disconnect();
}

extension type _ScriptProcessorNode._(JSObject _) implements JSObject {
  external set onaudioprocess(JSFunction? value);
  external void connect(JSObject destination);
  external void disconnect();
}

extension type _AudioProcessingEvent._(JSObject _) implements JSObject {
  external _AudioBuffer get inputBuffer;
}

extension type _AudioBuffer._(JSObject _) implements JSObject {
  external int get length;
  external JSFloat32Array getChannelData(int channel);
  external void copyToChannel(JSFloat32Array source, int channelNumber);
}

extension type _AudioBufferSourceNode._(JSObject _) implements JSObject {
  external set buffer(_AudioBuffer? value);
  external void connect(JSObject destination);
  external void disconnect();
  external void start([double when]);
  external void stop([double when]);
}

/// Browser implementation of [WebAudioDriver].
final class _BrowserWebAudioDriver implements WebAudioDriver {
  _BrowserWebAudioDriver() {
    _AudioContext? context;
    var rate = _fallbackSampleRate;
    try {
      context = _AudioContext();
      final contextRate = context.sampleRate;
      if (contextRate.isFinite && contextRate > 0) rate = contextRate.round();
    } on Object {
      context = null;
    }
    _playbackContext = context;
    _playbackFormat = PcmFormat(
      sampleRate: rate,
      sampleFormat: PcmSampleFormat.f32le,
    );
    if (context != null) {
      context.onstatechange = ((JSAny? _) {
        _onPlaybackContextChanged?.call();
      }).toJS;
    }
  }

  late final PcmFormat _playbackFormat;
  _AudioContext? _playbackContext;
  void Function()? _onPlaybackContextChanged;

  @override
  PcmFormat get playbackFormat => _playbackFormat;

  @override
  bool get outputAvailable => _playbackContext != null;

  @override
  WebAudioContextStatus get playbackContextStatus {
    final context = _playbackContext;
    if (context == null) return WebAudioContextStatus.unavailable;
    return _contextStatus(context);
  }

  @override
  double get playbackCurrentTime {
    final context = _playbackContext;
    if (context == null) return 0;
    try {
      return context.currentTime;
    } on Object {
      return 0;
    }
  }

  @override
  set onPlaybackContextChanged(void Function()? callback) {
    _onPlaybackContextChanged = callback;
  }

  @override
  void resumePlayback() {
    final context = _playbackContext;
    if (context == null) return;
    unawaited(_resume(context));
  }

  @override
  WebPlaybackSource schedulePlayback(Float32List samples, double startSeconds) {
    final context = _playbackContext;
    if (context == null) {
      throw StateError('the audio output device is unavailable');
    }
    _AudioBufferSourceNode? node;
    try {
      final buffer = context.createBuffer(
        1,
        samples.length,
        _playbackFormat.sampleRate,
      );
      buffer.copyToChannel(samples.toJS, 0);
      node = context.createBufferSource();
      node.buffer = buffer;
      node.connect(context.destination);
      node.start(startSeconds);
      return _JsPlaybackSource(node);
    } on Object {
      // Disconnect a source that was partially wired before the throw so the
      // rejected chunk leaves no platform node behind (N7B2-02).
      try {
        node?.disconnect();
      } on Object {
        // The node may already be disconnected.
      }
      rethrow;
    }
  }

  @override
  Future<void> closePlayback() async {
    final context = _playbackContext;
    _playbackContext = null;
    if (context == null) return;
    try {
      context.onstatechange = null;
    } on Object {
      // The context may already be closed.
    }
    try {
      await context.close().toDart;
    } on Object {
      // Closing an already closed context is harmless.
    }
  }

  @override
  Future<WebCaptureStream> openCapture(AudioCaptureRequest request) async {
    final devices = _navigator.mediaDevices;
    final stream = await devices.getUserMedia(_constraintsFor(request)).toDart;
    return _JsCaptureStream(stream);
  }

  @override
  WebCaptureGraph buildCapture({
    required WebCaptureStream stream,
    required AudioCaptureRequest request,
    required void Function(Float32List samples, int timestampMs) onSamples,
    required void Function(String code) onLost,
    required void Function() onContextChanged,
  }) {
    final mediaStream = (stream as _JsCaptureStream)._stream;
    _AudioContext? context;
    _MediaStreamAudioSourceNode? source;
    _ScriptProcessorNode? processor;
    _MediaStreamTrack? track;
    try {
      context = _AudioContext();
      final tracks = mediaStream.getAudioTracks().toDart;
      if (tracks.isEmpty) {
        throw StateError('the microphone stream has no audio track');
      }
      track = tracks.first;
      final deviceRate = _captureSampleRate(context, track);
      final clock = Stopwatch()..start();
      source = context.createMediaStreamSource(mediaStream);
      processor = context.createScriptProcessor(_captureBufferSize, 1, 1);
      source.connect(processor);
      // The processor output stays silent: only its input is read, so
      // connecting it keeps the graph pulled without routing the microphone to
      // speakers.
      processor.connect(context.destination);

      final currentContext = context;
      final currentTrack = track;
      processor.onaudioprocess = ((JSAny? event) {
        if (event == null) return;
        try {
          final input = _AudioProcessingEvent._(event as JSObject).inputBuffer
              .getChannelData(0)
              .toDart;
          onSamples(input, clock.elapsedMilliseconds);
        } on Object {
          // Never throw into the audio callback: drop this malformed event.
        }
      }).toJS;

      context.onstatechange = ((JSAny? _) {
        onContextChanged();
        if (_contextStatus(currentContext) == WebAudioContextStatus.closed) {
          onLost('capture_context_closed');
        }
      }).toJS;

      track.onended = ((JSAny? _) {
        onLost('device_lost');
      }).toJS;

      _navigator.mediaDevices.ondevicechange = ((JSAny? _) {
        if (_trackReadyState(currentTrack) == 'ended') {
          onLost('device_changed');
        }
      }).toJS;

      final graph = _JsCaptureGraph(
        context: context,
        source: source,
        processor: processor,
        track: track,
        deviceRate: deviceRate,
      );
      // Ownership transferred to the graph.
      context = null;
      source = null;
      processor = null;
      track = null;
      return graph;
    } on Object {
      // Fail closed inside the driver too: detach and close every object created
      // before the throw. The backend additionally stops the stream.
      try {
        processor?.onaudioprocess = null;
      } on Object {
        // The node may already be detached.
      }
      try {
        processor?.disconnect();
      } on Object {
        // The node may already be disconnected.
      }
      try {
        source?.disconnect();
      } on Object {
        // The node may already be disconnected.
      }
      final failedTrack = track;
      if (failedTrack != null) {
        try {
          failedTrack.onended = null;
        } on Object {
          // The track may already be ended.
        }
      }
      final failedContext = context;
      if (failedContext != null) {
        try {
          failedContext.onstatechange = null;
        } on Object {
          // The context may already be closed.
        }
        unawaited(_closeContext(failedContext));
      }
      rethrow;
    }
  }

  /// Builds constraints from the node's request.
  ///
  /// The flags are not forced on: requesting AGC the node did not ask for
  /// would risk the accidental double processing SPEC §9.1 forbids. `sampleRate`
  /// is a hint; capture is resampled to a supported descriptor rate afterwards.
  _MediaStreamConstraints _constraintsFor(AudioCaptureRequest request) {
    final processing = request.processing;
    final audio = _AudioConstraints()
      ..echoCancellation = processing.echoCancellation
      ..noiseSuppression = processing.noiseSuppression
      ..autoGainControl = processing.autoGainControl
      ..sampleRate = supportedCaptureSampleRate(request.format.sampleRate).toJS;
    return _MediaStreamConstraints()..audio = audio;
  }

  /// Rate of the samples a `MediaStreamAudioSourceNode` delivers.
  ///
  /// The browser resamples the microphone stream to the capture context, so the
  /// context rate is authoritative; the track's reported device rate may
  /// differ. The track setting is only a fallback.
  int _captureSampleRate(
    _AudioContext captureContext,
    _MediaStreamTrack track,
  ) {
    try {
      final rate = captureContext.sampleRate;
      if (rate.isFinite && rate > 0) return rate.round();
    } on Object {
      // Fall back to the reported device rate.
    }
    try {
      final reported = _numberOrNull(track.getSettings().sampleRate);
      if (reported != null && reported.isFinite && reported > 0) {
        return reported.round();
      }
    } on Object {
      // Fall back to the default.
    }
    return _fallbackSampleRate;
  }

  Future<void> _resume(_AudioContext context) async {
    try {
      final state = context.state;
      if (state == 'running' || state == 'closed') return;
      await context.resume().toDart;
    } on Object {
      // A suspended context stays suspended; the state stream reports it.
    }
  }

  Future<void> _closeContext(_AudioContext context) async {
    try {
      await context.close().toDart;
    } on Object {
      // Closing an already closed context is harmless.
    }
  }
}

final class _JsCaptureStream implements WebCaptureStream {
  _JsCaptureStream(this._stream);

  final _MediaStream _stream;

  @override
  int get trackCount {
    try {
      return _stream.getAudioTracks().toDart.length;
    } on Object {
      return 0;
    }
  }

  @override
  Future<void> stop() async {
    try {
      for (final track in _stream.getTracks().toDart) {
        try {
          track.stop();
        } on Object {
          // Stopping an ended track is harmless.
        }
      }
    } on Object {
      // The stream may already be detached.
    }
  }
}

final class _JsCaptureGraph implements WebCaptureGraph {
  _JsCaptureGraph({
    required this._context,
    required this._source,
    required this._processor,
    required this._track,
    required this.deviceRate,
  });

  final _AudioContext _context;
  final _MediaStreamAudioSourceNode _source;
  final _ScriptProcessorNode _processor;
  final _MediaStreamTrack _track;

  @override
  final int deviceRate;

  @override
  WebAudioContextStatus get contextStatus => _contextStatus(_context);

  @override
  Future<void> close() async {
    try {
      _processor.onaudioprocess = null;
    } on Object {
      // The node may already be detached.
    }
    try {
      _processor.disconnect();
    } on Object {
      // The node may already be disconnected.
    }
    try {
      _source.disconnect();
    } on Object {
      // The node may already be disconnected.
    }
    try {
      _track.onended = null;
    } on Object {
      // The track may already be ended.
    }
    try {
      _navigator.mediaDevices.ondevicechange = null;
    } on Object {
      // mediaDevices may be unavailable in this context.
    }
    try {
      _context.onstatechange = null;
    } on Object {
      // The context may already be closed.
    }
    try {
      await _context.close().toDart;
    } on Object {
      // Closing an already closed context is harmless.
    }
  }
}

final class _JsPlaybackSource implements WebPlaybackSource {
  _JsPlaybackSource(this._node);

  final _AudioBufferSourceNode _node;

  @override
  void stop() {
    try {
      _node.stop();
    } on Object {
      // An already stopped or ended source is harmless.
    }
  }

  @override
  void disconnect() {
    try {
      _node.disconnect();
    } on Object {
      // A finished source may already be disconnected.
    }
  }
}

WebAudioContextStatus _contextStatus(_AudioContext context) {
  try {
    return webAudioContextStatus(context.state);
  } on Object {
    return WebAudioContextStatus.unavailable;
  }
}

double? _numberOrNull(JSAny? value) {
  if (value == null || value.isUndefinedOrNull) return null;
  try {
    return (value as JSNumber).toDartDouble;
  } on Object {
    return null;
  }
}

String _trackReadyState(_MediaStreamTrack track) {
  try {
    return track.readyState;
  } on Object {
    return '';
  }
}

/// Creates the Web backend.
PlatformAudioBackend createPlatformAudioBackend() =>
    WebAudioBackend(driver: _BrowserWebAudioDriver());
