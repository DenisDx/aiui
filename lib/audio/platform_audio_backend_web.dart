/// Browser `dart:js_interop` driver for the pure [WebAudioBackend].
///
/// No hosted dependency is used. Capture opens the microphone through
/// `navigator.mediaDevices.getUserMedia` with the node's requested
/// `echoCancellation`/`noiseSuppression`/`autoGainControl` constraints and reads
/// mono float samples from an `AudioWorkletNode` (or a `ScriptProcessorNode`
/// fallback). Playback schedules `AudioBufferSourceNode`s on an `AudioContext`.
/// All lifecycle decisions (generation fence, fail-closed setup, bounded
/// playback, terminal cleanup) live in `web_audio_support.dart`; this file only
/// wraps browser objects.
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
/// **Capture.** Samples are read on the audio render thread through an
/// `AudioWorkletNode`; its processor module is an inline `Blob` URL, so no
/// external asset is loaded. When `AudioWorklet` is unavailable the driver falls
/// back to the deprecated main-thread `ScriptProcessorNode`. Either way the same
/// mono float chunks reach `WebAudioBackend` through `onSamples`.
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

/// Processor name the worklet module registers and the node requests.
const String _captureProcessorName = 'aiui-capture-processor';

/// Worklet processor source loaded through an inline `Blob` URL.
///
/// `process` copies the mono input block and posts it; `postMessage` structured
/// clones the copy before the render quantum is reused, so no external asset is
/// needed.
const String _captureProcessorSource =
    '''
class AiuiCaptureProcessor extends AudioWorkletProcessor {
  process(inputs) {
    const input = inputs[0];
    if (input && input.length > 0) {
      const channel = input[0];
      if (channel && channel.length > 0) {
        this.port.postMessage(channel.slice(0));
      }
    }
    return true;
  }
}
registerProcessor('$_captureProcessorName', AiuiCaptureProcessor);
''';

@JS('navigator')
external _Navigator get _navigator;

extension type _Navigator._(JSObject _) implements JSObject {
  external _MediaDevices get mediaDevices;
}

extension type _MediaDevices._(JSObject _) implements JSObject {
  external JSPromise<_MediaStream> getUserMedia(
    _MediaStreamConstraints constraints,
  );
  external JSPromise<JSArray<_MediaDeviceInfo>> enumerateDevices();
  external set ondevicechange(JSFunction? value);
}

extension type _MediaDeviceInfo._(JSObject _) implements JSObject {
  external String get deviceId;
  external String get kind;
  external String get label;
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
  external set deviceId(JSObject value);
}

@JS('Object')
extension type _DeviceIdConstraint._(JSObject _) implements JSObject {
  external factory _DeviceIdConstraint();
  external set exact(String value);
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
  external _AudioWorklet get audioWorklet;
  external JSPromise<JSAny?> resume();
  external JSPromise<JSAny?> close();
  external JSPromise<JSAny?> setSinkId(String sinkId);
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

/// Module registry of one `AudioContext`.
extension type _AudioWorklet._(JSObject _) implements JSObject {
  external JSPromise<JSAny?> addModule(JSString moduleUrl);
}

/// Message channel of an `AudioWorkletNode`, used to receive sample batches.
extension type _MessagePort._(JSObject _) implements JSObject {
  external set onmessage(JSFunction? value);
  external void start();
  external void close();
}

/// Pins the worklet to one mono input and one silent output.
@JS('Object')
extension type _AudioWorkletNodeOptions._(JSObject _) implements JSObject {
  external factory _AudioWorkletNodeOptions();
  external set numberOfInputs(int value);
  external set numberOfOutputs(int value);
  external set channelCount(int value);
  external set channelCountMode(JSString value);
}

/// An `AudioWorkletNode` running the capture processor in the render thread.
@JS('AudioWorkletNode')
extension type _AudioWorkletNode._(JSObject _) implements JSObject {
  external factory _AudioWorkletNode(
    _AudioContext context,
    JSString name,
    _AudioWorkletNodeOptions options,
  );
  external _MessagePort get port;
  external void connect(JSObject destination);
  external void disconnect();
}

/// A batch posted from the worklet processor to the main thread.
extension type _WorkletMessageEvent._(JSObject _) implements JSObject {
  external JSAny? get data;
}

/// A JavaScript `DOMException`, as thrown by `getUserMedia`.
@JS('DOMException')
extension type _DomException._(JSObject _) implements JSObject {
  external String get name;
}

/// Maps a rejected `getUserMedia` error to a capture failure reason.
AudioCaptureFailure _classifyCaptureError(Object error) {
  var name = '';
  try {
    name = _DomException._(error as JSObject).name;
  } on Object {
    name = '';
  }
  return switch (name) {
    'NotAllowedError' => AudioCaptureFailure.permissionDenied,
    'NotFoundError' || 'NotSupportedError' => AudioCaptureFailure.noDevice,
    _ => AudioCaptureFailure.unknown,
  };
}

/// `Blob` used to build the in-memory worklet module URL.
@JS('Blob')
extension type _WorkletBlob._(JSObject _) implements JSObject {
  external factory _WorkletBlob(
    JSArray<JSString> parts,
    _WorkletBlobOptions options,
  );
}

@JS('Object')
extension type _WorkletBlobOptions._(JSObject _) implements JSObject {
  external factory _WorkletBlobOptions();
  external set type(JSString value);
}

/// Static `URL` helpers for the module object URL.
@JS('URL')
extension type _Url._(JSObject _) implements JSObject {
  external static JSString createObjectURL(JSAny object);
  external static void revokeObjectURL(JSString url);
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
    _installDeviceChangeHandler();
  }

  late final PcmFormat _playbackFormat;
  _AudioContext? _playbackContext;
  void Function()? _onPlaybackContextChanged;

  final StreamController<void> _deviceChanges =
      StreamController<void>.broadcast();
  _MediaStreamTrack? _captureTrack;
  void Function(String code)? _onCaptureLost;

  @override
  PcmFormat get playbackFormat => _playbackFormat;

  @override
  bool get mediaDevicesAvailable {
    try {
      // In an insecure context `navigator.mediaDevices` is undefined.
      return !_navigator.mediaDevices.isUndefinedOrNull;
    } on Object {
      return false;
    }
  }

  @override
  Stream<void> get deviceChanges => _deviceChanges.stream;

  /// Listens once for device set changes and forwards them to [deviceChanges].
  ///
  /// The handler also reports a lost capture when the active track has ended,
  /// which is the same signal the previous per-graph handler used.
  void _installDeviceChangeHandler() {
    if (!mediaDevicesAvailable) return;
    try {
      _navigator.mediaDevices.ondevicechange = ((JSAny? _) {
        _deviceChanges.add(null);
        final track = _captureTrack;
        if (track != null && _trackReadyState(track) == 'ended') {
          _onCaptureLost?.call('device_changed');
        }
      }).toJS;
    } on Object {
      // Device-change notifications are optional; enumeration still works.
    }
  }

  @override
  Future<bool> requestCapturePermission() async {
    final stream = await _getUserMedia(
      _MediaStreamConstraints()..audio = _AudioConstraints(),
    );
    // Labels are unlocked as soon as the stream exists; stop it at once so the
    // microphone indicator does not stay on after the settings refresh.
    for (final track in stream.getTracks().toDart) {
      try {
        track.stop();
      } on Object {
        // An already ended track needs no release.
      }
    }
    return true;
  }

  /// Requests a media stream, classifying the missing API, a blocked
  /// permission and a missing device instead of flattening them.
  Future<_MediaStream> _getUserMedia(
    _MediaStreamConstraints constraints,
  ) async {
    if (!mediaDevicesAvailable) {
      throw const AudioCaptureException(
        AudioCaptureFailure.insecureContext,
        'navigator.mediaDevices is unavailable',
      );
    }
    try {
      return await _navigator.mediaDevices.getUserMedia(constraints).toDart;
    } on Object catch (error) {
      throw AudioCaptureException(
        _classifyCaptureError(error),
        'getUserMedia failed',
      );
    }
  }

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
  Future<List<AudioDevice>> enumerateDevices() async {
    if (!mediaDevicesAvailable) return const <AudioDevice>[];
    try {
      final infos = await _navigator.mediaDevices.enumerateDevices().toDart;
      final devices = <AudioDevice>[];
      var sawCapture = false;
      var sawPlayback = false;
      for (final info in infos.toDart) {
        final kind = switch (info.kind) {
          'audioinput' => AudioDeviceKind.capture,
          'audiooutput' => AudioDeviceKind.playback,
          _ => null,
        };
        if (kind == null) continue;
        final isDefault = kind == AudioDeviceKind.capture
            ? !sawCapture
            : !sawPlayback;
        if (kind == AudioDeviceKind.capture) {
          sawCapture = true;
        } else {
          sawPlayback = true;
        }
        devices.add(
          AudioDevice(
            id: info.deviceId,
            label: info.label,
            kind: kind,
            isDefault: isDefault,
          ),
        );
      }
      return devices;
    } on Object {
      // Enumeration is unavailable (insecure context, missing API): report
      // no devices instead of failing the whole sound settings surface.
      return const <AudioDevice>[];
    }
  }

  @override
  Future<void> setPlaybackDevice(String? deviceId) async {
    final context = _playbackContext;
    if (context == null) return;
    try {
      await context.setSinkId(deviceId ?? '').toDart;
    } on Object {
      // `setSinkId` is not supported by every browser (for example Safari);
      // the default destination stays in use.
    }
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
    final stream = await _getUserMedia(_constraintsFor(request));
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
    _JsCaptureGraph? graph;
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

      final currentContext = context;
      final currentSource = source;
      final currentTrack = track;
      context.onstatechange = ((JSAny? _) {
        onContextChanged();
        if (_contextStatus(currentContext) == WebAudioContextStatus.closed) {
          onLost('capture_context_closed');
        }
      }).toJS;

      track.onended = ((JSAny? _) {
        onLost('device_lost');
      }).toJS;

      // The driver-wide device-change handler reports a lost capture when this
      // track has ended; the graph release clears the registration.
      _captureTrack = currentTrack;
      _onCaptureLost = onLost;

      final captureGraph = _JsCaptureGraph(
        context: currentContext,
        source: currentSource,
        track: currentTrack,
        deviceRate: deviceRate,
        onClose: () {
          if (identical(_captureTrack, currentTrack)) {
            _captureTrack = null;
            _onCaptureLost = null;
          }
        },
      );
      graph = captureGraph;

      if (_supportsAudioWorklet(currentContext)) {
        // The module registry is asynchronous. Run the setup after the backend
        // has bound the session so an asynchronous fallback failure can still
        // report a lost capture instead of leaving a silent graph.
        unawaited(
          Future<void>.microtask(
            () => _startWorkletCapture(
              graph: captureGraph,
              context: currentContext,
              source: currentSource,
              clock: clock,
              onSamples: onSamples,
              onLost: onLost,
            ),
          ),
        );
      } else {
        processor = currentContext.createScriptProcessor(
          _captureBufferSize,
          1,
          1,
        );
        currentSource.connect(processor);
        // The processor output stays silent: only its input is read, so
        // connecting it keeps the graph pulled without routing the microphone
        // to speakers.
        processor.connect(currentContext.destination);
        processor.onaudioprocess = _scriptProcessorCallback(
          captureGraph,
          onSamples,
          clock,
        );
        captureGraph.attachProcessor(processor);
        processor = null;
      }

      // Ownership transferred to the graph.
      final result = captureGraph;
      graph = null;
      context = null;
      source = null;
      track = null;
      return result;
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
      final failedGraph = graph;
      if (failedGraph != null) {
        // Releases the source, track handler and context, and clears the
        // driver-wide lost-track registration through `onClose`.
        unawaited(failedGraph.close());
      } else {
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
        if (failedTrack != null && identical(_captureTrack, failedTrack)) {
          _captureTrack = null;
          _onCaptureLost = null;
        }
      }
      rethrow;
    }
  }

  /// Whether [context] exposes the `AudioWorklet` API.
  bool _supportsAudioWorklet(_AudioContext context) {
    try {
      return !context.audioWorklet.isUndefinedOrNull;
    } on Object {
      return false;
    }
  }

  /// Loads the capture processor and starts delivering samples for [graph].
  ///
  /// `addModule` is asynchronous, so this runs after [buildCapture] returns. On
  /// failure it falls back to the deprecated `ScriptProcessorNode`; if neither
  /// path can start it reports [onLost] with `capture_setup_failed` so the
  /// backend fails closed instead of treating a silent graph as success.
  Future<void> _startWorkletCapture({
    required _JsCaptureGraph graph,
    required _AudioContext context,
    required _MediaStreamAudioSourceNode source,
    required Stopwatch clock,
    required void Function(Float32List samples, int timestampMs) onSamples,
    required void Function(String code) onLost,
  }) async {
    if (graph.isClosed) return;
    final JSString moduleUrl;
    try {
      moduleUrl = _createWorkletModuleUrl();
    } on Object {
      _fallBackToScriptProcessor(
        graph: graph,
        context: context,
        source: source,
        clock: clock,
        onSamples: onSamples,
        onLost: onLost,
      );
      return;
    }
    try {
      await context.audioWorklet.addModule(moduleUrl).toDart;
    } on Object {
      _revokeWorkletModuleUrl(moduleUrl);
      if (graph.isClosed) return;
      _fallBackToScriptProcessor(
        graph: graph,
        context: context,
        source: source,
        clock: clock,
        onSamples: onSamples,
        onLost: onLost,
      );
      return;
    }
    _revokeWorkletModuleUrl(moduleUrl);
    if (graph.isClosed) return;

    _AudioWorkletNode? node;
    try {
      node = _AudioWorkletNode(
        context,
        _captureProcessorName.toJS,
        _AudioWorkletNodeOptions()
          ..numberOfInputs = 1
          ..numberOfOutputs = 1
          ..channelCount = 1
          ..channelCountMode = 'explicit'.toJS,
      );
      node.port.onmessage = ((JSObject event) {
        if (graph.isClosed) return;
        try {
          final data = _WorkletMessageEvent._(event).data;
          if (data == null || data.isUndefinedOrNull) return;
          final samples = (data as JSFloat32Array).toDart;
          if (samples.isEmpty) return;
          onSamples(samples, clock.elapsedMilliseconds);
        } on Object {
          // Never throw into the message handler: drop this malformed batch.
        }
      }).toJS;
      node.port.start();
      source.connect(node);
      // A silent output keeps the node in the active graph so the processor
      // runs without routing the microphone to the speakers.
      node.connect(context.destination);
      graph.attachWorklet(node);
      node = null; // Ownership transferred to the graph.
    } on Object {
      if (node != null) _releaseWorkletNode(node);
      if (graph.isClosed) return;
      // Drop a partially wired source before the fallback reconnects it.
      try {
        source.disconnect();
      } on Object {
        // The source may not be connected yet.
      }
      _fallBackToScriptProcessor(
        graph: graph,
        context: context,
        source: source,
        clock: clock,
        onSamples: onSamples,
        onLost: onLost,
      );
    }
  }

  /// Starts the deprecated main-thread processor when the worklet cannot run.
  ///
  /// Reports [onLost] with `capture_setup_failed` when this path also fails, so
  /// the backend never treats a silent graph as a successful capture.
  void _fallBackToScriptProcessor({
    required _JsCaptureGraph graph,
    required _AudioContext context,
    required _MediaStreamAudioSourceNode source,
    required Stopwatch clock,
    required void Function(Float32List samples, int timestampMs) onSamples,
    required void Function(String code) onLost,
  }) {
    if (graph.isClosed) return;
    _ScriptProcessorNode? processor;
    try {
      processor = context.createScriptProcessor(_captureBufferSize, 1, 1);
      source.connect(processor);
      processor.connect(context.destination);
      processor.onaudioprocess = _scriptProcessorCallback(
        graph,
        onSamples,
        clock,
      );
      graph.attachProcessor(processor);
      processor = null; // Ownership transferred to the graph.
    } on Object {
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
      if (!graph.isClosed) onLost('capture_setup_failed');
    }
  }

  /// Main-thread fallback audio callback forwarding one input block.
  JSFunction _scriptProcessorCallback(
    _JsCaptureGraph graph,
    void Function(Float32List samples, int timestampMs) onSamples,
    Stopwatch clock,
  ) => ((JSAny? event) {
    if (graph.isClosed || event == null) return;
    try {
      final input = _AudioProcessingEvent._(event as JSObject).inputBuffer
          .getChannelData(0)
          .toDart;
      onSamples(input, clock.elapsedMilliseconds);
    } on Object {
      // Never throw into the audio callback: drop this malformed event.
    }
  }).toJS;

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
    final deviceId = request.deviceId;
    if (deviceId != null && deviceId.isNotEmpty) {
      // `exact` keeps the choice honest: an unavailable persisted device makes
      // capture fail instead of silently falling back to another microphone.
      audio.deviceId = _DeviceIdConstraint()..exact = deviceId;
    }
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
    required this._track,
    required this.deviceRate,
    required this._onClose,
  });

  final _AudioContext _context;
  final _MediaStreamAudioSourceNode _source;
  final _MediaStreamTrack _track;
  final void Function() _onClose;

  _ScriptProcessorNode? _processor;
  _AudioWorkletNode? _worklet;
  bool _closed = false;

  /// Whether the graph has been released.
  bool get isClosed => _closed;

  @override
  final int deviceRate;

  /// Takes ownership of a started main-thread processor node.
  void attachProcessor(_ScriptProcessorNode node) {
    _processor = node;
  }

  /// Takes ownership of a started worklet node.
  void attachWorklet(_AudioWorkletNode node) {
    _worklet = node;
  }

  @override
  WebAudioContextStatus get contextStatus => _contextStatus(_context);

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;

    final processor = _processor;
    _processor = null;
    if (processor != null) {
      try {
        processor.onaudioprocess = null;
      } on Object {
        // The node may already be detached.
      }
      try {
        processor.disconnect();
      } on Object {
        // The node may already be disconnected.
      }
    }

    final worklet = _worklet;
    _worklet = null;
    if (worklet != null) _releaseWorkletNode(worklet);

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
    _onClose();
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

/// Creates an object URL for [_captureProcessorSource].
JSString _createWorkletModuleUrl() {
  final blob = _WorkletBlob(
    <JSString>[_captureProcessorSource.toJS].toJS,
    _WorkletBlobOptions()..type = 'application/javascript'.toJS,
  );
  return _Url.createObjectURL(blob);
}

/// Releases a module URL created by [_createWorkletModuleUrl].
void _revokeWorkletModuleUrl(JSString url) {
  try {
    _Url.revokeObjectURL(url);
  } on Object {
    // Revoking an already released URL is harmless.
  }
}

/// Detaches and releases a worklet node and its message port.
void _releaseWorkletNode(_AudioWorkletNode node) {
  try {
    node.port.onmessage = null;
  } on Object {
    // The port may already be detached.
  }
  try {
    node.port.close();
  } on Object {
    // The port may already be closed.
  }
  try {
    node.disconnect();
  } on Object {
    // The node may already be disconnected.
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
