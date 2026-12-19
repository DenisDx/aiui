/// The `sound_device` graph node (SPEC §9.1, stage-1 step 7b-1).
///
/// The node owns the device-independent audio logic:
///
/// * captures microphone frames through an injected [PlatformAudioBackend] and
///   forwards them, after the backend's AEC/VAD pipeline, on `audio_out`;
/// * confirms speech with a [Vad] and emits `speech.started`/`speech.stopped`;
/// * plays `audio_in` streams full-duplex and reports the part that was really
///   voiced as `playback.progress`;
/// * on confirmed speech during playback emits `cancel` (the router performs
///   the epoch change), stops playback immediately and clears its buffer by
///   `epoch` (SPEC §6.4);
/// * reports device loss/suspension honestly instead of claiming to listen.
///
/// The real browser/native backend is step 7b-2; this node is pure Dart and is
/// tested with a fake backend, a scripted VAD and a fake clock. The node emits
/// only through the router-bound [NodeHost] and always stamps its own id as
/// `src`.
library;

import 'dart:async';
import 'dart:collection';
import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../audio/audio_level.dart';
import '../audio/live_audio_analysis.dart';
import '../audio/pcm_converter.dart';
import '../audio/platform_audio_backend.dart';
import '../audio/vad.dart';
import '../diarization/speaker_recognizer.dart';

/// Lifecycle/visibility state of the local audio node.
///
/// `active` means sound is being played; `listening` means capture is open but
/// nothing is voiced. `suspended` and `deviceUnavailable` are honest states: the
/// UI must not keep showing "listening" while capture is not delivering
/// (SPEC §9.1, §13 privacy states).
enum LocalSoundState {
  /// Not started.
  idle,

  /// Capture is being opened.
  starting,

  /// Capture is open, nothing is playing.
  listening,

  /// Capture is open and playback is active (full-duplex).
  active,

  /// The platform suspended the audio context.
  suspended,

  /// No usable audio device.
  deviceUnavailable,

  /// Capture permission was denied or blocked by the browser/policy.
  permissionDenied,

  /// Capture needs a secure context (Web over plain HTTP: no media API).
  secureContextRequired,

  /// Disposed.
  stopped,
}

/// Immutable diagnostics snapshot of the node (SPEC §13).
final class LocalSoundMetrics {
  /// Creates a metrics snapshot.
  const LocalSoundMetrics({
    this.capturedFrames = 0,
    this.forwardedFrames = 0,
    this.droppedCaptureFrames = 0,
    this.droppedStaleInputFrames = 0,
    this.droppedUnsupportedInputFrames = 0,
    this.playbackChunksScheduled = 0,
    this.playbackProgressReports = 0,
    this.playbackOverruns = 0,
    this.droppedPlaybackChunks = 0,
    this.bargeIns = 0,
    this.gaps = 0,
    this.captureErrors = 0,
    this.playbackErrors = 0,
    this.deviceChanges = 0,
  });

  /// Captured frames received from the backend.
  final int capturedFrames;

  /// Captured frames emitted on `audio_out`.
  final int forwardedFrames;

  /// Captured frames dropped because the node was not listening.
  final int droppedCaptureFrames;

  /// `audio_in` frames dropped as stale (older than the session epoch).
  final int droppedStaleInputFrames;

  /// `audio_in` frames dropped for an unsupported format.
  final int droppedUnsupportedInputFrames;

  /// Playback chunks handed to the backend.
  final int playbackChunksScheduled;

  /// Actual-playback progress reports received.
  final int playbackProgressReports;

  /// Times the bounded playback buffer overflowed.
  final int playbackOverruns;

  /// Playback chunks dropped at the bound.
  final int droppedPlaybackChunks;

  /// Barge-ins detected.
  final int bargeIns;

  /// Gaps reported by the backend or caused by a playback overrun.
  final int gaps;

  /// Capture errors reported by the backend.
  final int captureErrors;

  /// Playback failures reported by the backend.
  final int playbackErrors;

  /// Device availability transitions.
  final int deviceChanges;
}

/// Configuration of the `sound_device` node.
final class LocalSoundConfig {
  /// Creates a configuration.
  const LocalSoundConfig({
    this.captureSampleRate = 48000,
    this.captureFrameMs = 20,
    this.requestEchoCancellation = true,
    this.requestNoiseSuppression = true,
    this.requestAutoGainControl = false,
    this.bargeInEnabled = true,
    this.minSpeech = const Duration(milliseconds: 120),
    this.minSilence = const Duration(milliseconds: 300),
    this.vadThreshold = 0.02,
    this.maxPlaybackBufferMs = 300000,
    this.captureDeviceId = '',
    this.playbackDeviceId = '',
  });

  /// Requested capture sample rate.
  final int captureSampleRate;

  /// Requested capture frame duration (10, 20, 40 or 60 ms).
  final int captureFrameMs;

  /// Request platform echo cancellation (the effective result is recorded).
  final bool requestEchoCancellation;

  /// Request platform noise suppression.
  final bool requestNoiseSuppression;

  /// Request platform automatic gain control.
  final bool requestAutoGainControl;

  /// Whether confirmed speech during playback triggers a barge-in.
  final bool bargeInEnabled;

  /// Confirmation duration for a VAD start edge (SPEC §6.4
  /// `barge_in.min_speech_ms`).
  final Duration minSpeech;

  /// Confirmation duration for a VAD stop edge.
  final Duration minSilence;

  /// Normalized RMS threshold of the default [EnergyVad].
  final double vadThreshold;

  /// Bound of the per-epoch playback buffer.
  final int maxPlaybackBufferMs;

  /// Requested capture device id; empty means the platform default.
  final String captureDeviceId;

  /// Requested playback device id; empty means the platform default.
  final String playbackDeviceId;
}

/// The `sound_device` node.
final class NodeSoundDevice implements Node, HostedNode {
  /// Creates the node.
  ///
  /// [backend] is the platform seam (a fake in tests, the browser/native
  /// implementation in step 7b-2). [vad] defaults to an [EnergyVad] tuned by
  /// [config]; passing one lets tests script decisions. [clock] returns
  /// milliseconds for the packet `ts` field.
  NodeSoundDevice({
    required this.id,
    required this.backend,
    this.config = const LocalSoundConfig(),
    Vad? vad,
    AudioConverterFactory? audioConverterFactory,
    int Function()? clock,
    this.speakerRecognizer,
  }) : _vad =
           vad ??
           EnergyVad(
             VadConfig(
               threshold: config.vadThreshold,
               minSpeech: config.minSpeech,
               minSilence: config.minSilence,
             ),
           ),
       _audioConverters =
           audioConverterFactory ?? const DefaultAudioConverterFactory(),
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if (!const <int>{10, 20, 40, 60}.contains(config.captureFrameMs)) {
      throw ArgumentError.value(
        config.captureFrameMs,
        'config.captureFrameMs',
        'captureFrameMs must be 10, 20, 40 or 60',
      );
    }
    if (config.maxPlaybackBufferMs <= 0) {
      throw ArgumentError.value(
        config.maxPlaybackBufferMs,
        'config.maxPlaybackBufferMs',
        'the playback buffer must be bounded and positive',
      );
    }
  }

  @override
  final String id;

  @override
  String get type => 'sound_device';

  @override
  final List<PortSpec> inputs = <PortSpec>[
    PortSpec('audio_in', PortType.audio),
  ];

  @override
  final List<PortSpec> outputs = <PortSpec>[
    PortSpec('audio_out', PortType.audio),
    PortSpec('event_out', PortType.event),
  ];

  /// Events the node can process defensively when delivered.
  ///
  /// `sound_device` has no `event_in` port (SPEC §9.1); a composition owner may
  /// still call [handleCancel] or deliver a `cancel`/`response.cancelled`
  /// packet directly, for example for a stop button.
  @override
  final Set<String> supportedEvents = const <String>{
    EventKinds.cancel,
    EventKinds.responseCancelled,
  };

  @override
  final SettingsRef settings = SettingsRef('nodes.sound_device');

  @override
  final NodeCapabilities capabilities = NodeCapabilities(
    audioCodecs: const <String>{'pcm_s16le', 'pcm_f32le'},
    sampleRates: const <int>{8000, 16000, 24000, 48000},
    channels: const <int>{1},
    streamingInput: true,
    streamingOutput: true,
    timestamps: true,
    cancellation: true,
    location: ExecutionLocation.local,
    resultTypes: const <String>{
      'speech.started',
      'speech.stopped',
      'playback.progress',
      'cancel',
      'audio.gap',
      'session.error',
      'audio',
    },
  );

  @override
  final NodeExecution execution = NodeExecution(queueSize: 64);

  /// Injected platform seam.
  final PlatformAudioBackend backend;

  /// Node configuration.
  final LocalSoundConfig config;

  /// Optional local speaker recognizer.
  ///
  /// When enabled, the first speech utterance is buffered and recognized
  /// once; its result is attached to later audio packets as
  /// `extraFields['speaker']`. `null` attaches no speaker.
  final SpeakerRecognizer? speakerRecognizer;

  final Vad _vad;
  final AudioConverterFactory _audioConverters;
  final int Function() _clock;

  NodeHost? _host;
  SessionHandle? _session;
  Future<void>? _startFuture;
  int _startGeneration = 0;
  bool _disposed = false;

  LocalSoundState _state = LocalSoundState.idle;
  final StreamController<LocalSoundState> _stateChanges =
      StreamController<LocalSoundState>.broadcast();
  final StreamController<double> _captureLevels =
      StreamController<double>.broadcast();
  final StreamController<CaptureAudioFrame> _captureFrames =
      StreamController<CaptureAudioFrame>.broadcast();
  StreamSubscription<AudioBackendState>? _backendStateSubscription;

  AudioCaptureSession? _captureSession;
  int _seq = 0;
  int _micStreamCounter = 0;
  String? _micStreamId;
  bool _micStreamOpen = false;

  /// Per-stream input converters for playback, keyed by `epoch/stream_id`.
  final Map<String, AudioConverter> _playbackConverters =
      <String, AudioConverter>{};

  /// Stream descriptors seen on `audio_in`, keyed by `stream_id`.
  final Map<String, AudioDescriptor> _inputDescriptors =
      <String, AudioDescriptor>{};

  /// Bounded playback buffers, keyed by epoch and then stream id.
  final Map<int, Map<String, _PlaybackStream>> _playback =
      <int, Map<String, _PlaybackStream>>{};

  /// Playback device already selected on the backend, or `null`.
  String? _appliedPlaybackDeviceId;
  bool _playbackDeviceErrorReported = false;

  /// Invalidates an in-flight playback pump after a stop.
  int _playbackGeneration = 0;
  bool _pumpScheduled = false;
  bool _pumping = false;

  LocalSpeakerResult? _speakerResult;
  bool _speakerStarted = false;
  bool _speakerFinished = false;
  bool _speakerBuffering = false;
  int _speakerGeneration = 0;

  bool _formatErrorReported = false;
  bool _oddByteReported = false;
  bool _processingErrorReported = false;

  final _Metrics _metrics = _Metrics();

  /// Binds the router host that routes this node's outbound packets.
  @override
  void bindHost(NodeHost host) => _host = host;

  /// Current node state.
  LocalSoundState get state => _state;

  /// State transitions for the UI.
  Stream<LocalSoundState> get stateChanges => _stateChanges.stream;

  /// Live normalized RMS amplitude (`0..1`) of each captured frame.
  ///
  /// The voice-chat recording panel subscribes to this to draw the microphone
  /// level. It is a broadcast stream fed with one RMS value per captured frame;
  /// it never carries audio samples itself.
  Stream<double> get captureLevel => _captureLevels.stream;

  /// Live normalized mono samples of each captured frame.
  ///
  /// The spectrum and waveform indicators subscribe here so both read the same
  /// PCM instead of only the scalar RMS. The stream is broadcast, carries
  /// `Float32List` samples in `-1..1` and is fed before the VAD/forwarding path,
  /// so it reflects what the microphone really delivered.
  Stream<CaptureAudioFrame> get captureFrames => _captureFrames.stream;

  /// Diagnostics snapshot.
  LocalSoundMetrics get metrics => _metrics.snapshot();

  /// Requested platform processing of the current capture session.
  AudioProcessingSettings? get requestedProcessing =>
      _captureSession?.processing.requested;

  /// Processing the platform actually applied.
  AudioProcessingSettings? get effectiveProcessing =>
      _captureSession?.processing.effective;

  /// Backend description of the capture path.
  String? get processingSource => _captureSession?.processing.source;

  /// Whether the forwarded capture signal carries platform processing.
  bool get captureIsRaw => _captureSession?.processing.raw ?? true;

  /// `audio_variant` declared on forwarded capture frames.
  String get audioVariant => _audioVariant;

  /// Opens capture once and binds [session] for outbound envelopes.
  ///
  /// Capture is opened only by an explicit composition action (the talk
  /// control); [onPacket] binds the session for playback but never starts
  /// capture itself. Repeated calls share one start future.
  Future<void> start(SessionHandle session) {
    if (_disposed) return Future<void>.value();
    _session = session;
    final existing = _startFuture;
    if (existing != null) return existing;
    final generation = ++_startGeneration;
    return _startFuture = _startCapture(generation);
  }

  Future<void> _startCapture(int generation) async {
    _setState(LocalSoundState.starting);
    final requested = AudioProcessingSettings(
      echoCancellation: config.requestEchoCancellation,
      noiseSuppression: config.requestNoiseSuppression,
      autoGainControl: config.requestAutoGainControl,
    );
    final request = AudioCaptureRequest(
      format: PcmFormat(sampleRate: config.captureSampleRate),
      processing: requested,
      frameMs: config.captureFrameMs,
      deviceId: config.captureDeviceId.isEmpty ? null : config.captureDeviceId,
    );
    try {
      final capture = await backend.startCapture(
        request: request,
        onFrame: _onCaptureFrame,
        onGap: _onCaptureGap,
        onError: _onBackendError,
      );
      if (_disposed || generation != _startGeneration) {
        // A stop, a newer start or disposal superseded this open. Release the
        // device and never report success (SPEC §9.1).
        await backend.stopCapture();
        return;
      }
      _captureSession = capture;
      await _applyPlaybackDevice();
      backend.setPlaybackProgressCallback(_onPlaybackProgress);
      _backendStateSubscription ??= backend.stateChanges.listen(
        _onBackendState,
      );
      if (!capture.processing.requestSatisfied && !_processingErrorReported) {
        _processingErrorReported = true;
        _emitError(
          'audio_processing_not_effective',
          'the platform did not apply every requested capture processing '
              'setting; the effective result is used',
        );
      }
      _applyBackendState(backend.state);
    } on AudioCaptureException catch (failure) {
      if (_disposed || generation != _startGeneration) return;
      // Allow a later start to retry after a failed open.
      _startFuture = null;
      _setState(_stateForCaptureFailure(failure.reason));
      _emitError(
        _captureFailureCode(failure.reason),
        failure.message.isEmpty
            ? 'microphone capture could not be started'
            : failure.message,
      );
    } on Object {
      if (_disposed || generation != _startGeneration) return;
      // Allow a later start to retry after a failed open.
      _startFuture = null;
      _setState(LocalSoundState.deviceUnavailable);
      _emitError(
        'audio_start_failed',
        'microphone capture could not be started',
      );
    }
  }

  /// Honest node state for a classified capture-open failure.
  LocalSoundState _stateForCaptureFailure(AudioCaptureFailure reason) =>
      switch (reason) {
        AudioCaptureFailure.permissionDenied =>
          LocalSoundState.permissionDenied,
        AudioCaptureFailure.insecureContext =>
          LocalSoundState.secureContextRequired,
        AudioCaptureFailure.noDevice ||
        AudioCaptureFailure.unknown => LocalSoundState.deviceUnavailable,
      };

  /// Stable `session.error` code for a classified capture-open failure.
  String _captureFailureCode(AudioCaptureFailure reason) => switch (reason) {
    AudioCaptureFailure.permissionDenied => 'audio_permission_denied',
    AudioCaptureFailure.insecureContext => 'audio_secure_context_required',
    AudioCaptureFailure.noDevice => 'audio_no_input_device',
    AudioCaptureFailure.unknown => 'audio_start_failed',
  };

  /// Selects the configured playback device on the backend once.
  ///
  /// An empty `playbackDeviceId` selects the platform default. A backend that
  /// cannot select outputs accepts and ignores the value; a failure is reported
  /// but never prevents playback on the default destination.
  Future<void> _applyPlaybackDevice() async {
    final desired = config.playbackDeviceId.isEmpty
        ? null
        : config.playbackDeviceId;
    if (desired == _appliedPlaybackDeviceId) return;
    try {
      await backend.setPlaybackDevice(desired);
      _appliedPlaybackDeviceId = desired;
    } on Object {
      if (_playbackDeviceErrorReported) return;
      _playbackDeviceErrorReported = true;
      _emitError(
        'playback_device_failed',
        'the selected playback device could not be applied',
      );
    }
  }

  /// Closes microphone capture and returns the node to [LocalSoundState.idle].
  ///
  /// This is the explicit stop seam for the recording toggle. A pending
  /// [start] is invalidated so it cannot reopen capture after the stop; the
  /// node can be started again afterwards. Playback is not affected.
  Future<void> stopCapture() async {
    if (_disposed) return;
    _startGeneration++;
    _startFuture = null;
    _closeMicStream('stopped');
    // The backend-state subscription is kept for the node's lifetime; a
    // lingering `ready` event must not resurrect listening while capture is
    // closed (see [_applyBackendState]).
    _vad.reset();
    _resetSpeakerRecognition();
    _captureSession = null;
    try {
      await backend.stopCapture();
    } on Object {
      _emitError(
        'audio_stop_failed',
        'microphone capture could not be stopped',
      );
    }
    if (!_disposed) _setState(LocalSoundState.idle);
  }

  /// Stops local playback without emitting `cancel`.
  ///
  /// A composition owner uses this for a stop button or device loss. The final
  /// actually-played position is still reported as `playback.progress`.
  Future<void> stopPlayback({String reason = 'stop'}) async {
    final epochs = _playback.keys.toList(growable: false);
    for (final epoch in epochs) {
      await _stopEpochPlayback(epoch, emitCancel: false, reason: reason);
    }
  }

  /// Handles a cancel command delivered directly (stop button).
  ///
  /// The router normally handles `cancel`; `sound_device` has no `event_in`
  /// port, so this method exists for a composition owner and for defensive
  /// handling when an event packet is passed to [onPacket].
  Future<void> handleCancel(EventPacket packet) async {
    final epoch = packet.payload?['cancelled_epoch'];
    final targets = epoch is int
        ? <int>[epoch]
        : _playback.keys.toList(growable: false);
    for (final target in targets) {
      await _stopEpochPlayback(
        target,
        emitCancel: false,
        reason: 'cancel_command',
      );
    }
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (_disposed) return;
    _session = session;
    if (packet is AudioPacket) {
      _onAudioIn(packet);
      return;
    }
    if (packet is EventPacket &&
        (packet.kind == EventKinds.cancel ||
            packet.kind == EventKinds.responseCancelled)) {
      await handleCancel(packet);
    }
  }

  /// Stops capture, playback and the state stream.
  Future<void> dispose() async {
    if (_disposed) return;
    _startGeneration++;
    _closeMicStream('disposed');
    _disposed = true;
    _resetSpeakerRecognition();
    _playback.clear();
    _captureSession = null;
    _setState(LocalSoundState.stopped);
    await _backendStateSubscription?.cancel();
    _backendStateSubscription = null;
    backend.setPlaybackProgressCallback(null);
    try {
      await backend.stopPlayback();
    } on Object {
      // Disposal must continue even when the platform call fails.
    }
    try {
      await backend.stopCapture();
    } on Object {
      // Disposal must continue even when the platform call fails.
    }
    await _captureLevels.close();
    await _captureFrames.close();
    await _stateChanges.close();
  }

  // ---------------------------------------------------------------------------
  // Capture
  // ---------------------------------------------------------------------------

  void _onCaptureFrame(CapturedFrame frame) {
    final session = _session;
    if (_disposed || session == null) return;
    final samples = _publishCaptureAudio(frame);
    if (_state != LocalSoundState.listening &&
        _state != LocalSoundState.active) {
      _metrics.droppedCaptureFrames++;
      return;
    }
    _metrics.capturedFrames++;
    final decision = _vad.update(
      VadFrame(pcm: frame.pcm, format: frame.format, duration: frame.duration),
    );
    if (decision.started) _onSpeechStarted(decision);
    if (_speakerBuffering) {
      speakerRecognizer?.addAudio(samples, frame.format.sampleRate);
    }
    if (decision.stopped) _onSpeechStopped(decision);
    _forwardCapture(frame, speech: decision.speech);
  }

  /// Publishes the captured samples and their RMS to the recording panel.
  ///
  /// Both values come from the same normalized sample array, so the level
  /// graph and the waveform can never disagree about a frame. Publishing never
  /// blocks capture.
  Float32List _publishCaptureAudio(CapturedFrame frame) {
    final samples = normalizedSamples(frame.pcm, frame.format);
    if (!_captureLevels.isClosed) _captureLevels.add(rmsOfSamples(samples));
    if (!_captureFrames.isClosed) {
      _captureFrames.add(
        CaptureAudioFrame(
          samples: samples,
          sampleRate: frame.format.sampleRate,
          sampleOffset: frame.sampleOffset,
        ),
      );
    }
    return samples;
  }

  void _onSpeechStarted(VadDecision decision) {
    _beginSpeakerUtterance();
    _emitEvent(
      EventKinds.speechStarted,
      payload: <String, Object?>{
        'energy': decision.energy,
        'min_speech_ms': config.minSpeech.inMilliseconds,
      },
    );
    if (!config.bargeInEnabled) return;
    final session = _session;
    if (session == null) return;
    final epoch = _activePlaybackEpoch(session);
    if (epoch == null) return;
    unawaited(_bargeIn(epoch));
  }

  void _onSpeechStopped(VadDecision decision) {
    _finishSpeakerUtterance();
    _emitEvent(
      EventKinds.speechStopped,
      payload: <String, Object?>{'energy': decision.energy},
    );
  }

  void _beginSpeakerUtterance() {
    final recognizer = speakerRecognizer;
    if (recognizer == null ||
        !recognizer.enabled ||
        _speakerStarted ||
        _speakerFinished) {
      return;
    }
    _speakerStarted = true;
    _speakerBuffering = true;
    recognizer.beginUtterance();
  }

  void _finishSpeakerUtterance() {
    if (!_speakerBuffering) return;
    _speakerBuffering = false;
    _speakerFinished = true;
    final recognizer = speakerRecognizer;
    if (recognizer == null) return;
    final generation = _speakerGeneration;
    unawaited(_recognizeSpeaker(recognizer, generation));
  }

  Future<void> _recognizeSpeaker(
    SpeakerRecognizer recognizer,
    int generation,
  ) async {
    LocalSpeakerResult? result;
    try {
      result = await recognizer.endUtterance();
    } on Object {
      result = null;
    }
    if (_disposed || generation != _speakerGeneration) return;
    _speakerResult = result;
  }

  void _resetSpeakerRecognition() {
    _speakerGeneration++;
    _speakerStarted = false;
    _speakerFinished = false;
    _speakerBuffering = false;
    _speakerResult = null;
    speakerRecognizer?.reset();
  }

  Future<void> _bargeIn(int epoch) async {
    final session = _session;
    final streams = _playback[epoch];
    if (session == null || streams == null) return;
    _metrics.bargeIns++;
    _playbackGeneration++;
    // Clear the local buffer immediately; the platform buffer is stopped below.
    for (final stream in streams.values) {
      stream.pending.clear();
      stream.pendingSamples = 0;
      stream.inFlight = 0;
      stream.stopped = true;
    }
    String? responseId;
    for (final stream in streams.values) {
      responseId ??= stream.responseId;
    }
    _emitEvent(
      EventKinds.cancel,
      payload: <String, Object?>{'reason': 'barge_in', 'epoch': epoch},
      responseId: responseId,
    );
    _setState(LocalSoundState.listening);
    // The router advanced the epoch synchronously inside emit(); report the
    // voiced part in the new epoch so it is not dropped as stale.
    await _stopPlaybackAndReport(epoch, streams);
  }

  Future<void> _stopPlaybackAndReport(
    int epoch,
    Map<String, _PlaybackStream> streams,
  ) async {
    try {
      await backend.stopPlayback();
    } on Object {
      _metrics.playbackErrors++;
      _emitError(
        'playback_stop_failed',
        'the platform could not stop playback immediately',
      );
    }
    _playback.remove(epoch);
    _playbackConverters.removeWhere((key, _) => key.startsWith('$epoch/'));
    final envelopeEpoch = _session?.epoch;
    for (final stream in streams.values) {
      _emitPlaybackProgress(
        stream,
        finalValue: true,
        envelopeEpoch: envelopeEpoch,
      );
    }
  }

  void _forwardCapture(CapturedFrame frame, {required bool speech}) {
    final format = frame.format;
    final streamId = _micStreamId;
    if (!_micStreamOpen || streamId == null) {
      _openMicStream(frame);
    } else if (format != _captureSession?.format) {
      // A device/format change starts a new stream (SPEC §4.2).
      _closeMicStream('format_change');
      _openMicStream(frame);
    }
    final activeStreamId = _micStreamId;
    if (activeStreamId == null) return;
    final frameTs = frame.sampleOffset * 1000 ~/ format.sampleRate;
    final speaker = _speakerResult;
    _host?.emit(
      AudioPacket(
        sid: _requireSession().sid,
        ttl: 16,
        epoch: _session!.epoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        kind: 'data',
        streamId: activeStreamId,
        frameTs: frameTs,
        // The backend may reuse its capture buffer after the callback returns;
        // the queued packet must own its bytes.
        data: Uint8List.fromList(frame.pcm),
        speech: speech,
        extraFields: <String, Object?>{
          'audio_variant': _audioVariant,
          'source_sample_offset': frame.sampleOffset,
          if (speaker != null) 'speaker': speaker.toPayload(),
        },
      ),
      fromPort: 'audio_out',
    );
    _metrics.forwardedFrames++;
  }

  void _openMicStream(CapturedFrame frame) {
    final format = frame.format;
    final actualFrameMs = frame.duration.inMilliseconds;
    final frameMs = const <int>{10, 20, 40, 60}.contains(actualFrameMs)
        ? actualFrameMs
        : config.captureFrameMs;
    final streamId = _micStreamCounter == 0
        ? '${id}_mic'
        : '${id}_mic_$_micStreamCounter';
    _micStreamCounter++;
    _micStreamId = streamId;
    _micStreamOpen = true;
    _host?.emit(
      AudioPacket(
        sid: _requireSession().sid,
        ttl: 16,
        epoch: _session!.epoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        kind: 'start',
        streamId: streamId,
        frameTs: 0,
        descriptor: AudioDescriptor(
          streamId: streamId,
          role: 'mic',
          codec: 'pcm_${format.sampleFormat.name}',
          sampleRate: format.sampleRate,
          channels: format.channels,
          frameMs: frameMs,
          framing: 'raw',
          extraFields: <String, Object?>{
            'audio_variant': _audioVariant,
            'processing_source': processingSource ?? 'unknown',
            'echo_cancellation': effectiveProcessing?.echoCancellation ?? false,
            'noise_suppression': effectiveProcessing?.noiseSuppression ?? false,
            'auto_gain_control': effectiveProcessing?.autoGainControl ?? false,
          },
        ),
      ),
      fromPort: 'audio_out',
    );
  }

  void _closeMicStream(String reason) {
    final streamId = _micStreamId;
    if (!_micStreamOpen || streamId == null) return;
    if (_session == null) {
      _micStreamOpen = false;
      _micStreamId = null;
      return;
    }
    _host?.emit(
      AudioPacket(
        sid: _requireSession().sid,
        ttl: 16,
        epoch: _session!.epoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        kind: 'end',
        streamId: streamId,
        frameTs: 0,
        finalValue: true,
        extraFields: <String, Object?>{'end_reason': reason},
      ),
      fromPort: 'audio_out',
    );
    _micStreamOpen = false;
    _micStreamId = null;
  }

  String get _audioVariant {
    final processing = _captureSession?.processing;
    if (processing == null) return 'raw';
    // An inferred effective description is not read back from the platform, so
    // it is neither verified raw nor a verified processed mix (SPEC §4.2).
    if (processing.effectiveInferred) return 'inferred';
    if (processing.raw) return 'raw';
    final effective = processing.effective;
    final parts = <String>[
      if (effective.echoCancellation) 'aec',
      if (effective.noiseSuppression) 'ns',
      if (effective.autoGainControl) 'agc',
    ];
    return parts.join('_');
  }

  // ---------------------------------------------------------------------------
  // Playback
  // ---------------------------------------------------------------------------

  void _onAudioIn(AudioPacket packet) {
    final session = _session;
    if (session == null) return;
    if (_disposed ||
        _state == LocalSoundState.deviceUnavailable ||
        _state == LocalSoundState.stopped) {
      return;
    }
    if (packet.epoch < session.epoch) {
      // A queued old-generation frame must never be played after a cancel
      // (SPEC §6.3.4, §6.4).
      _metrics.droppedStaleInputFrames++;
      return;
    }
    final descriptor =
        packet.descriptor ??
        (packet.streamId == null ? null : _inputDescriptors[packet.streamId]);
    if (packet.kind == 'start') {
      if (descriptor == null) {
        _reportFormatError(
          'audio_descriptor_missing',
          'audio input has no stream descriptor; the stream was dropped',
        );
        return;
      }
      _inputDescriptors[descriptor.streamId] = descriptor;
      _playbackConverters
          .remove('${packet.epoch}/${descriptor.streamId}')
          ?.reset();
      _ensurePlaybackStream(
        packet.epoch,
        descriptor.streamId,
        responseId: packet.responseId,
      );
    }
    final streamId = packet.streamId ?? descriptor?.streamId;
    if (streamId == null) return;
    if (descriptor == null) {
      _reportFormatError(
        'audio_descriptor_missing',
        'audio input has no stream descriptor; the frame was dropped',
      );
      return;
    }
    if (descriptor.codec != 'pcm_s16le' || descriptor.channels != 1) {
      _metrics.droppedUnsupportedInputFrames++;
      _reportFormatError(
        'unsupported_audio_format',
        'audio input must be mono PCM16LE; the frame was dropped',
      );
      return;
    }
    final data = packet.data;
    final isEnd = packet.kind == 'end' || packet.finalValue == true;
    if (data != null && data.isNotEmpty) {
      _appendPlayback(packet, descriptor, streamId, data, finalChunk: isEnd);
    }
    if (isEnd) {
      _flushPlaybackConverter(packet, streamId);
      // The end is decoupled from the audio tail: an empty model end (identity
      // conversion flushes nothing) or a tail dropped at the bound still needs
      // an explicit finalization marker (N7B2-01).
      _enqueueFinalMarker(packet, streamId);
      _finishPlaybackStream(packet.epoch, streamId);
    }
  }

  /// Enqueues a zero-sample `finalChunk` marker for an ending stream.
  ///
  /// The marker carries no audio and is never dropped at the playback bound, so
  /// the backend always learns that the stream ended and can release its
  /// timeline (SPEC §4.2, §13).
  void _enqueueFinalMarker(AudioPacket packet, String streamId) {
    final stream = _ensurePlaybackStream(
      packet.epoch,
      streamId,
      responseId: packet.responseId,
    );
    _enqueue(
      stream,
      PlaybackChunk(
        pcm: Uint8List(0),
        format: backend.playbackFormat,
        streamId: streamId,
        epoch: packet.epoch,
        frameTs: packet.frameTs,
        finalChunk: true,
      ),
    );
  }

  void _flushPlaybackConverter(AudioPacket packet, String streamId) {
    final converter = _playbackConverters.remove('${packet.epoch}/$streamId');
    if (converter == null) return;
    final tail = converter.flush();
    if (tail.isEmpty) return;
    final stream = _ensurePlaybackStream(
      packet.epoch,
      streamId,
      responseId: packet.responseId,
    );
    _enqueue(
      stream,
      PlaybackChunk(
        pcm: tail,
        format: backend.playbackFormat,
        streamId: streamId,
        epoch: packet.epoch,
        frameTs: packet.frameTs,
        finalChunk: true,
      ),
    );
  }

  void _appendPlayback(
    AudioPacket packet,
    AudioDescriptor descriptor,
    String streamId,
    Uint8List data, {
    required bool finalChunk,
  }) {
    var pcm = data;
    if (pcm.length.isOdd) {
      if (!_oddByteReported) {
        _oddByteReported = true;
        _emitError(
          'invalid_pcm',
          'an odd PCM16LE byte length was truncated to whole samples',
        );
      }
      pcm = Uint8List.sublistView(pcm, 0, pcm.length - 1);
    }
    Uint8List converted;
    try {
      converted = _playbackConverter(
        packet.epoch,
        streamId,
        descriptor,
      ).convert(pcm);
    } on UnsupportedError {
      _metrics.droppedUnsupportedInputFrames++;
      _reportFormatError(
        'unsupported_audio_format',
        'audio input must be mono PCM at a supported rate; the stream was '
            'dropped',
      );
      return;
    }
    if (converted.isEmpty) return;
    final stream = _ensurePlaybackStream(
      packet.epoch,
      streamId,
      responseId: packet.responseId,
    );
    _enqueue(
      stream,
      PlaybackChunk(
        pcm: converted,
        format: backend.playbackFormat,
        streamId: streamId,
        epoch: packet.epoch,
        frameTs: packet.frameTs,
        finalChunk: finalChunk,
      ),
    );
  }

  AudioConverter _playbackConverter(
    int epoch,
    String streamId,
    AudioDescriptor descriptor,
  ) {
    final key = '$epoch/$streamId';
    return _playbackConverters.putIfAbsent(
      key,
      () => _audioConverters.converterFor(
        PcmFormat(sampleRate: descriptor.sampleRate),
        backend.playbackFormat,
      ),
    );
  }

  _PlaybackStream _ensurePlaybackStream(
    int epoch,
    String streamId, {
    String? responseId,
  }) {
    final streams = _playback.putIfAbsent(
      epoch,
      () => <String, _PlaybackStream>{},
    );
    final stream = streams.putIfAbsent(
      streamId,
      () => _PlaybackStream(streamId: streamId, epoch: epoch),
    );
    if (responseId != null) stream.responseId = responseId;
    return stream;
  }

  void _enqueue(_PlaybackStream stream, PlaybackChunk chunk) {
    final streams = _playback[stream.epoch];
    if (streams == null) return;
    final maxSamples =
        config.maxPlaybackBufferMs * backend.playbackFormat.sampleRate ~/ 1000;
    final chunkSamples = chunk.sampleCount;
    if (chunkSamples == 0) {
      if (!chunk.finalChunk) return;
      // A zero-sample final marker only carries the stream end. It is never
      // dropped at the bound: otherwise a stream whose audio tail overflowed
      // (or that had no audio at all) would never be finalized (N7B2-01).
      stream.pending.add(chunk);
      _schedulePump();
      return;
    }
    if (chunkSamples > maxSamples) {
      _metrics.playbackOverruns++;
      _metrics.droppedPlaybackChunks++;
      _emitGap(chunkSamples, 'playback_overrun', stream.streamId);
      return;
    }
    // Bound the audio the node has not heard yet: its own pending chunks plus
    // every chunk the backend accepted but has not voiced. The sum stays at or
    // below the cap, so a fast producer can never grow an unbounded queue
    // (SPEC §13). Overflow drops the oldest pending audio, then the incoming
    // chunk if the backend backlog alone already fills the bound.
    var buffered = backend.scheduledUnplayedSamples + _totalPendingSamples();
    var dropped = 0;
    while (buffered + chunkSamples > maxSamples) {
      final victim = _oldestPending();
      if (victim == null) break;
      final droppedChunk = victim.pending.removeFirst();
      victim.pendingSamples -= droppedChunk.sampleCount;
      buffered -= droppedChunk.sampleCount;
      dropped += droppedChunk.sampleCount;
      _metrics.droppedPlaybackChunks++;
    }
    if (dropped > 0) {
      _metrics.playbackOverruns++;
      _emitGap(dropped, 'playback_overrun', stream.streamId);
    }
    if (buffered + chunkSamples > maxSamples) {
      // The backend already holds too much scheduled audio; dropping this chunk
      // keeps the dormant queue bounded.
      _metrics.playbackOverruns++;
      _metrics.droppedPlaybackChunks++;
      _emitGap(chunkSamples, 'playback_overrun', stream.streamId);
      return;
    }
    stream.pending.add(chunk);
    stream.pendingSamples += chunkSamples;
    if (_state == LocalSoundState.listening) {
      _setState(LocalSoundState.active);
    }
    _schedulePump();
  }

  /// Samples buffered in the node across every epoch and stream.
  int _totalPendingSamples() {
    var total = 0;
    for (final streams in _playback.values) {
      for (final stream in streams.values) {
        total += stream.pendingSamples;
      }
    }
    return total;
  }

  _PlaybackStream? _oldestPending() {
    for (final streams in _playback.values) {
      for (final stream in streams.values) {
        if (stream.pending.isNotEmpty) return stream;
      }
    }
    return null;
  }

  void _finishPlaybackStream(int epoch, String streamId) {
    final stream = _playback[epoch]?[streamId];
    if (stream == null) return;
    stream.ended = true;
    _schedulePump();
    _maybeFinishEpoch(epoch);
  }

  void _schedulePump() {
    if (_pumpScheduled || _pumping || _disposed) return;
    _pumpScheduled = true;
    scheduleMicrotask(() {
      _pumpScheduled = false;
      unawaited(_pumpPlayback());
    });
  }

  Future<void> _pumpPlayback() async {
    if (_pumping) return;
    _pumping = true;
    try {
      while (!_disposed) {
        final next = _takePending();
        if (next == null) break;
        final stream = next.$1;
        final chunk = next.$2;
        final generation = _playbackGeneration;
        await _applyPlaybackDevice();
        try {
          await backend.play(chunk);
        } on Object {
          _metrics.playbackErrors++;
          if (stream.inFlight > 0) stream.inFlight--;
          _emitError(
            'playback_failed',
            'a playback frame could not be sent to the platform',
          );
          break;
        }
        if (stream.inFlight > 0) stream.inFlight--;
        if (generation != _playbackGeneration || stream.stopped) break;
        if (chunk.sampleCount > 0) {
          stream.scheduledSamples += chunk.sampleCount;
          _metrics.playbackChunksScheduled++;
        }
      }
    } finally {
      _pumping = false;
      if (_hasPendingPlayback()) _schedulePump();
    }
    _maybeFinishAllEpochs();
    _maybeSetListening();
  }

  (_PlaybackStream, PlaybackChunk)? _takePending() {
    for (final streams in _playback.values) {
      for (final stream in streams.values) {
        if (stream.pending.isEmpty) continue;
        final chunk = stream.pending.removeFirst();
        stream.pendingSamples -= chunk.sampleCount;
        stream.inFlight++;
        return (stream, chunk);
      }
    }
    return null;
  }

  bool _hasPendingPlayback() {
    for (final streams in _playback.values) {
      for (final stream in streams.values) {
        if (stream.pending.isNotEmpty) return true;
      }
    }
    return false;
  }

  void _onPlaybackProgress(PlaybackProgress progress) {
    final stream = _playback[progress.epoch]?[progress.streamId];
    if (stream == null) return;
    if (progress.playedSamples <= stream.playedSamples) return;
    stream.playedSamples = progress.playedSamples;
    _metrics.playbackProgressReports++;
    if (stream.stopped) return;
    final complete =
        stream.ended &&
        stream.playedSamples >= stream.scheduledSamples &&
        stream.pending.isEmpty &&
        stream.inFlight == 0;
    _emitPlaybackProgress(stream, finalValue: complete);
    if (complete) {
      _playback[progress.epoch]?.remove(progress.streamId);
      _maybeFinishEpoch(progress.epoch);
    }
  }

  void _emitPlaybackProgress(
    _PlaybackStream stream, {
    required bool finalValue,
    int? envelopeEpoch,
  }) {
    final rate = backend.playbackFormat.sampleRate;
    _emitEvent(
      EventKinds.playbackProgress,
      payload: <String, Object?>{
        'stream_id': stream.streamId,
        'epoch': stream.epoch,
        'played_samples': stream.playedSamples,
        'played_ms': stream.playedSamples * 1000 ~/ rate,
        'scheduled_samples': stream.scheduledSamples,
        'scheduled_ms': stream.scheduledSamples * 1000 ~/ rate,
      },
      finalValue: finalValue,
      epoch: envelopeEpoch,
      responseId: stream.responseId,
    );
  }

  int? _activePlaybackEpoch(SessionHandle session) {
    int? result;
    for (final entry in _playback.entries) {
      if (entry.key < session.epoch) continue;
      final active = entry.value.values.any(
        (stream) =>
            !stream.stopped &&
            (stream.pending.isNotEmpty ||
                stream.inFlight > 0 ||
                stream.playedSamples < stream.scheduledSamples),
      );
      if (active) result = entry.key;
    }
    return result;
  }

  void _maybeSetListening() {
    if (_state != LocalSoundState.active) return;
    final session = _session;
    if (session != null && _activePlaybackEpoch(session) != null) return;
    _setState(LocalSoundState.listening);
  }

  void _maybeFinishEpoch(int epoch) {
    final streams = _playback[epoch];
    if (streams == null) return;
    final allDone = streams.values.every(
      (stream) =>
          stream.ended &&
          stream.playedSamples >= stream.scheduledSamples &&
          stream.pending.isEmpty &&
          stream.inFlight == 0,
    );
    if (allDone) {
      _playback.remove(epoch);
      _maybeSetListening();
    }
  }

  void _maybeFinishAllEpochs() {
    for (final epoch in _playback.keys.toList(growable: false)) {
      _maybeFinishEpoch(epoch);
    }
  }

  Future<void> _stopEpochPlayback(
    int epoch, {
    required bool emitCancel,
    required String reason,
  }) async {
    final streams = _playback[epoch];
    if (streams == null) return;
    _playbackGeneration++;
    for (final stream in streams.values) {
      stream.pending.clear();
      stream.pendingSamples = 0;
      stream.inFlight = 0;
      stream.stopped = true;
    }
    if (emitCancel) {
      _emitEvent(
        EventKinds.cancel,
        payload: <String, Object?>{'reason': reason, 'epoch': epoch},
      );
    }
    await _stopPlaybackAndReport(epoch, streams);
    _maybeSetListening();
  }

  // ---------------------------------------------------------------------------
  // Backend state and errors
  // ---------------------------------------------------------------------------

  void _onBackendState(AudioBackendState state) {
    if (_disposed) return;
    _metrics.deviceChanges++;
    _applyBackendState(state);
  }

  void _applyBackendState(AudioBackendState state) {
    // Capture was closed by the user (or never opened): only an explicit start
    // may reopen it. A lingering backend event must not flip the honest idle
    // state to listening or suspended.
    if (_captureSession == null &&
        (_state == LocalSoundState.idle ||
            _state == LocalSoundState.stopped ||
            _state == LocalSoundState.permissionDenied ||
            _state == LocalSoundState.secureContextRequired)) {
      return;
    }
    switch (state) {
      case AudioBackendState.ready:
        if (_state == LocalSoundState.suspended ||
            _state == LocalSoundState.deviceUnavailable ||
            _state == LocalSoundState.starting ||
            _state == LocalSoundState.idle) {
          _vad.reset();
          _setState(LocalSoundState.listening);
        }
      case AudioBackendState.suspended:
        final changed = _state != LocalSoundState.suspended;
        _closeMicStream('suspended');
        _setState(LocalSoundState.suspended);
        if (changed) {
          _emitError(
            'audio_suspended',
            'microphone capture is suspended by the platform',
          );
        }
        unawaited(_stopAllPlayback('suspended'));
      case AudioBackendState.deviceUnavailable:
        final changed = _state != LocalSoundState.deviceUnavailable;
        _closeMicStream('device_unavailable');
        _setState(LocalSoundState.deviceUnavailable);
        if (changed) {
          _emitError(
            'audio_device_unavailable',
            'no usable audio device is available',
          );
        }
        unawaited(_stopAllPlayback('device_unavailable'));
    }
  }

  Future<void> _stopAllPlayback(String reason) async {
    final epochs = _playback.keys.toList(growable: false);
    for (final epoch in epochs) {
      await _stopEpochPlayback(epoch, emitCancel: false, reason: reason);
    }
  }

  void _onCaptureGap(AudioBackendGap gap) {
    _emitGap(
      gap.droppedSamples,
      gap.reason,
      gap.streamId,
      sampleRate: _captureSession?.format.sampleRate,
    );
  }

  void _onBackendError(AudioBackendError error) {
    _metrics.captureErrors++;
    if (!error.recoverable) {
      _setState(LocalSoundState.deviceUnavailable);
      unawaited(_stopAllPlayback('device_error'));
    }
    _emitError(error.code, error.message);
  }

  void _emitGap(
    int droppedSamples,
    String reason,
    String? streamId, {
    int? sampleRate,
  }) {
    _metrics.gaps++;
    final rate =
        sampleRate ??
        _captureSession?.format.sampleRate ??
        backend.playbackFormat.sampleRate;
    _emitEvent(
      EventKinds.audioGap,
      payload: <String, Object?>{
        'stream_id': ?streamId,
        'dropped_samples': droppedSamples,
        'dropped_ms': droppedSamples * 1000 ~/ rate,
        'reason': reason,
      },
    );
  }

  void _reportFormatError(String code, String message) {
    if (_formatErrorReported) return;
    _formatErrorReported = true;
    _emitError(code, message);
  }

  // ---------------------------------------------------------------------------
  // Emission
  // ---------------------------------------------------------------------------

  void _setState(LocalSoundState next) {
    if (_state == next) return;
    _state = next;
    if (!_stateChanges.isClosed) _stateChanges.add(next);
  }

  void _emitError(String code, String message) {
    _emitEvent(
      EventKinds.sessionError,
      payload: <String, Object?>{
        'code': code,
        'message': message,
        'text': message,
        'fatal': false,
        'source': 'sound_device',
      },
    );
  }

  void _emitEvent(
    String kind, {
    Map<String, Object?>? payload,
    String? responseId,
    bool? finalValue,
    int? epoch,
  }) {
    final host = _host;
    final session = _session;
    if (host == null || session == null || _disposed) return;
    host.emit(
      EventPacket(
        sid: session.sid,
        ttl: 16,
        epoch: epoch ?? session.epoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        kind: kind,
        payload: payload,
        responseId: responseId,
        finalValue: finalValue,
      ),
      fromPort: 'event_out',
    );
  }

  SessionHandle _requireSession() {
    final session = _session;
    if (session == null) {
      throw StateError('sound_device node "$id" is not bound to a session');
    }
    return session;
  }
}

/// One playback stream within an epoch.
final class _PlaybackStream {
  _PlaybackStream({required this.streamId, required this.epoch});

  final String streamId;
  final int epoch;
  String? responseId;
  final Queue<PlaybackChunk> pending = Queue<PlaybackChunk>();
  int pendingSamples = 0;
  int inFlight = 0;
  int scheduledSamples = 0;
  int playedSamples = 0;
  bool ended = false;
  bool stopped = false;
}

/// Mutable diagnostics counters with an immutable snapshot.
final class _Metrics {
  int capturedFrames = 0;
  int forwardedFrames = 0;
  int droppedCaptureFrames = 0;
  int droppedStaleInputFrames = 0;
  int droppedUnsupportedInputFrames = 0;
  int playbackChunksScheduled = 0;
  int playbackProgressReports = 0;
  int playbackOverruns = 0;
  int droppedPlaybackChunks = 0;
  int bargeIns = 0;
  int gaps = 0;
  int captureErrors = 0;
  int playbackErrors = 0;
  int deviceChanges = 0;

  LocalSoundMetrics snapshot() => LocalSoundMetrics(
    capturedFrames: capturedFrames,
    forwardedFrames: forwardedFrames,
    droppedCaptureFrames: droppedCaptureFrames,
    droppedStaleInputFrames: droppedStaleInputFrames,
    droppedUnsupportedInputFrames: droppedUnsupportedInputFrames,
    playbackChunksScheduled: playbackChunksScheduled,
    playbackProgressReports: playbackProgressReports,
    playbackOverruns: playbackOverruns,
    droppedPlaybackChunks: droppedPlaybackChunks,
    bargeIns: bargeIns,
    gaps: gaps,
    captureErrors: captureErrors,
    playbackErrors: playbackErrors,
    deviceChanges: deviceChanges,
  );
}
