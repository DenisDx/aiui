/// The `qwenaudio` graph node (SPEC §9.3, stage-1 step 6c).
///
/// The node wraps a [QwenRealtimeAdapter] and owns all aiui translation:
///
/// * builds the initial `session.update` from the bound session context
///   (codex, enabled tools, memory, canonical task-notification merge);
/// * resamples mono PCM16LE input to the model-required 16 kHz and streams it,
///   receiving 24 kHz voice back;
/// * maps input/output transcript deltas to `transcript.*` / `text.*`, with
///   locally derived finals because the Live dialect has no final events;
/// * maps frontend function calls to `tool.call` and returns `tool.result`
///   through `session.item.create` with the original `call_id`;
/// * stops playback locally on cancel (`response.cancelled` comes from the
///   router; the Live dialect has no remote cancellation event);
/// * injects task completion as `session.commentary.append`.
///
/// The node emits only through the router-bound [NodeHost] and always stamps
/// its own id as `src`; a model-supplied source can never become an outbound
/// source (step-6 integration rule).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../audio/pcm_converter.dart';
import '../tools/secrets.dart';
import 'qwen/qwen_adapter.dart';
import 'qwen/qwen_audio.dart';
import 'qwen/qwen_config.dart';
import 'qwen/qwen_initial_context.dart';
import 'qwen/qwen_live_adapter.dart';
import 'qwen/qwen_timers.dart';
import 'qwen/qwen_ws_transport.dart';

/// Default pause after the last input transcript delta before a final is
/// synthesized.
const Duration qwenInputTranscriptFinalDelay = Duration(milliseconds: 800);

/// Default output idle window before a response is considered finished.
const Duration qwenResponseIdleTimeout = Duration(milliseconds: 800);

/// Default deadline for `session.updated`.
const Duration qwenReadyTimeout = Duration(seconds: 10);

/// The `qwenaudio` node.
final class QwenAudioNode implements Node, HostedNode {
  /// Creates the node.
  ///
  /// [contextProvider] supplies the session context at connection time.
  /// [adapter] is injectable for tests; without it a [QwenLiveAdapter] uses
  /// [transportFactory] and the platform transport. [audioConverterFactory]
  /// selects the PCM conversion path; the default resamples non-16 kHz mono
  /// PCM16LE input to 16 kHz (SPEC §4.2).
  QwenAudioNode({
    required this.id,
    required this.config,
    required SecretsProvider secrets,
    required this.contextProvider,
    QwenRealtimeAdapter? adapter,
    QwenWsTransportFactory? transportFactory,
    bool? useWebProxy,
    AudioConverterFactory? audioConverterFactory,
    QwenTimerScheduler? timers,
    int Function()? clock,
    this.inputTranscriptFinalDelay = qwenInputTranscriptFinalDelay,
    this.responseIdleTimeout = qwenResponseIdleTimeout,
    this.readyTimeout = qwenReadyTimeout,
    this.retryDelay = const Duration(milliseconds: 250),
  }) : _audioConverters =
           audioConverterFactory ?? const DefaultAudioConverterFactory(),
       _timers = timers ?? const SystemQwenTimerScheduler(),
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _outputFrames = QwenPcmFrameAccumulator(
      frameBytes: config.outputSampleRate * 2 * qwenFrameMs ~/ 1000,
    );
    _adapter =
        adapter ??
        QwenLiveAdapter(
          config: config,
          secrets: secrets,
          transportFactory: transportFactory,
          useWebProxy: useWebProxy,
        );
  }

  /// Supplies the session context at connection time.
  final QwenSessionContextProvider contextProvider;

  /// Node id, unique within the graph.
  @override
  final String id;

  /// Connection settings.
  final QwenConfig config;

  /// How long a pause finalizes an input transcript.
  final Duration inputTranscriptFinalDelay;

  /// How long output silence finalizes a response.
  final Duration responseIdleTimeout;

  /// Deadline for `session.updated`.
  final Duration readyTimeout;

  /// Delay before the single connection retry.
  final Duration retryDelay;

  @override
  String get kind => 'qwenaudio';

  @override
  final List<PortSpec> inputs = <PortSpec>[
    PortSpec('audio_in', PortType.audio),
    PortSpec('event_in', PortType.event),
  ];

  @override
  final List<PortSpec> outputs = <PortSpec>[
    PortSpec('audio_out', PortType.audio),
    PortSpec('event_out', PortType.event),
  ];

  @override
  final Set<String> supportedEvents = const <String>{
    EventKinds.textInput,
    EventKinds.toolResult,
    EventKinds.cancel,
    EventKinds.responseCancelled,
    EventKinds.taskCompleted,
    EventKinds.taskFailed,
    EventKinds.sessionError,
  };

  @override
  final SettingsRef settings = SettingsRef('nodes.qwenaudio');

  @override
  final NodeCapabilities capabilities = NodeCapabilities(
    audioCodecs: const <String>{'pcm_s16le'},
    sampleRates: const <int>{8000, 16000, 24000, 48000},
    channels: const <int>{1},
    streamingInput: true,
    streamingOutput: true,
    incrementalOutput: true,
    promptSupport: true,
    timestamps: true,
    cancellation: true,
    location: ExecutionLocation.hybrid,
    resultTypes: const <String>{
      'transcript.partial',
      'transcript.final',
      'text.delta',
      'text.final',
      'response.started',
      'response.completed',
      'response.cancelled',
      'tool.call',
      'thinking',
      'session.error',
      'audio',
    },
  );

  @override
  final NodeExecution execution = NodeExecution(queueSize: 64);

  final AudioConverterFactory _audioConverters;
  final QwenTimerScheduler _timers;
  final int Function() _clock;
  late final QwenPcmFrameAccumulator _outputFrames;
  late final QwenRealtimeAdapter _adapter;

  /// Per-input-stream framers, keyed by `stream_id` (R6C-06). Interleaved
  /// streams must not share a byte buffer or reset one another.
  final Map<String, QwenPcmFrameAccumulator> _inputFrames =
      <String, QwenPcmFrameAccumulator>{};

  /// Per-input-stream resamplers, keyed by `stream_id`. A converter is created
  /// only for streams whose rate differs from the model rate, and is flushed
  /// when the stream ends.
  final Map<String, AudioConverter> _inputConverters =
      <String, AudioConverter>{};

  NodeHost? _host;
  SessionHandle? _session;
  QwenRealtimeSession? _qwen;
  Future<void>? _initFuture;
  bool _initFailed = false;
  bool _available = true;
  bool _unavailableReported = false;
  bool _disposed = false;
  int _seq = 0;
  int _responseCounter = 0;
  int _inputSegmentCounter = 0;
  int _turnEpoch = 0;
  String? _responseId;
  String? _outStreamId;
  StringBuffer? _outputText;
  bool _activeResponse = false;
  bool _audioStarted = false;
  bool _suppressOutput = false;
  int _outBytesSent = 0;
  int _outFrameTs = 0;
  int _transcriptRevision = 0;
  String? _inputSegmentId;
  String? _inputTurnId;
  StringBuffer? _inputText;
  QwenTimerHandle? _inputFinalTimer;
  QwenTimerHandle? _responseIdleTimer;
  bool _formatErrorReported = false;
  bool _oddByteReported = false;
  final Map<String, AudioDescriptor> _inputDescriptors =
      <String, AudioDescriptor>{};
  final Map<String, String> _delegationByTask = <String, String>{};

  /// Last non-null provider `response_id` seen from model-originated events.
  String? _providerResponseId;

  /// Provider responses invalidated by a barge-in.
  ///
  /// Every model-originated event seen while [_suppressOutput] is set records
  /// its provider `response_id` here; afterwards any event of a remembered
  /// response is rejected even though the new-utterance heuristic has cleared
  /// the general suppression (R6C-02). The set is retained for the lifetime of
  /// the model session and cleared only on a new connection (N6C-01).
  final Set<String> _cancelledProviderResponses = <String>{};

  /// Provider `event_id` of the most recent output audio delta.
  String? _lastAudioEventId;

  /// Monotonic suffix for outbound audio frame event ids.
  int _audioEventSeq = 0;

  /// Router-bound output seam.
  @override
  void bindHost(NodeHost host) => _host = host;

  /// Closes the model session and cancels local timers.
  ///
  /// The router has no node-disposal hook in Stage 1; the composition owner
  /// calls this on shutdown.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _cancelTimer(_inputFinalTimer);
    _cancelTimer(_responseIdleTimer);
    final init = _initFuture;
    if (init != null) {
      try {
        await init;
      } on Object {
        // The connect failure is already reported by the initializer.
      }
    }
    await _qwen?.close();
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (_disposed) return;
    _session = session;
    final initialized = _initFuture ??= _initialize(session);
    try {
      await initialized;
    } on Object {
      _failInitialization(
        'initialization_failed',
        'the Qwen Audio session could not be initialized',
      );
    }
    if (_initFailed || !_available) {
      if (packet is EventPacket &&
          (packet.kind == EventKinds.textInput ||
              packet.kind == EventKinds.toolResult ||
              packet.kind == EventKinds.taskCompleted ||
              packet.kind == EventKinds.taskFailed)) {
        _reportUnavailable();
      }
      return;
    }
    if (packet is AudioPacket) {
      _onAudioIn(packet);
      return;
    }
    if (packet is! EventPacket) return;
    switch (packet.kind) {
      case EventKinds.textInput:
        _onTextInput(packet);
      case EventKinds.toolResult:
        _onToolResult(packet);
      case EventKinds.cancel:
      case EventKinds.responseCancelled:
        _stopPlaybackLocally();
      case EventKinds.taskCompleted:
      case EventKinds.taskFailed:
        _onTaskNotification(packet);
      case EventKinds.sessionError:
        // Another node's error is display data, not a Qwen command.
        return;
      default:
        // Unknown events are tolerated (SPEC §5).
        return;
    }
  }

  Future<void> _initialize(SessionHandle session) async {
    // A new provider session has its own response-id space (N6C-01).
    _cancelledProviderResponses.clear();
    QwenInitialContextSnapshot snapshot;
    try {
      snapshot = await contextProvider(session.sid);
    } on Object {
      _failInitialization(
        'context_unavailable',
        'the session context could not be loaded',
      );
      return;
    }
    if (snapshot.contextError != null) {
      _failInitialization(
        'context_unavailable',
        'the session context could not be built; the model was not connected',
      );
      return;
    }
    final prompt = buildQwenInitialPrompt(snapshot);
    for (final warning in prompt.warnings) {
      _emitError('invalid_tool_declaration', warning);
    }
    final sessionConfig = QwenSessionConfig(
      model: config.model,
      instructions: prompt.instructions,
      tools: prompt.tools,
      voice: config.voice,
    );
    QwenRealtimeSession? qwen;
    try {
      qwen = await _connectWithRetry(sessionConfig);
    } on QwenAdapterException catch (error) {
      _failInitialization(error.code, error.message);
      return;
    } on Object {
      _failInitialization(
        'connection_failed',
        'the Qwen Audio session could not be established',
      );
      return;
    }
    if (_disposed) {
      await qwen.close();
      return;
    }
    _qwen = qwen;
    try {
      await qwen.ready.timeout(readyTimeout);
    } on TimeoutException {
      await qwen.close();
      _failInitialization(
        'session_not_ready',
        'the session configuration was not confirmed in time',
      );
      return;
    } on QwenAdapterException catch (error) {
      await qwen.close();
      _failInitialization(error.code, error.message);
      return;
    } on Object {
      await qwen.close();
      _failInitialization(
        'session_not_ready',
        'the session configuration was not confirmed',
      );
      return;
    }
  }

  Future<QwenRealtimeSession> _connectWithRetry(
    QwenSessionConfig sessionConfig,
  ) async {
    final callbacks = QwenRealtimeCallbacks(
      onAudio: _onAudioOut,
      onInputTranscript: _onInputTranscript,
      onOutputText: _onOutputText,
      onFunctionCall: _onFunctionCall,
      onDelegation: _onDelegation,
      onSessionEnded: _onSessionEnded,
      onError: _onAdapterError,
    );
    try {
      return await _adapter.connect(sessionConfig, callbacks);
    } on QwenAdapterException catch (error) {
      final retryable =
          error.code == 'transport_error' || error.code == 'connection_lost';
      if (!retryable) rethrow;
      if (retryDelay > Duration.zero) {
        await Future<void>.delayed(retryDelay);
      }
      return _adapter.connect(sessionConfig, callbacks);
    }
  }

  void _failInitialization(String code, String message) {
    if (_initFailed) return;
    _initFailed = true;
    _available = false;
    _emitError(code, message);
  }

  void _onAudioIn(AudioPacket packet) {
    final packetStreamId = packet.streamId;
    final descriptor =
        packet.descriptor ??
        (packetStreamId == null ? null : _inputDescriptors[packetStreamId]);
    final streamId = packetStreamId ?? descriptor?.streamId;
    if (packet.kind == 'start') {
      if (descriptor != null) {
        _inputDescriptors[descriptor.streamId] = descriptor;
        _inputAccumulator(descriptor.streamId).reset();
        _inputConverters.remove(descriptor.streamId)?.reset();
      }
    }
    final data = packet.data;
    if (data != null && data.isNotEmpty) {
      _appendInputAudio(data, descriptor, streamId);
    }
    if (packet.kind == 'end' || packet.finalValue == true) {
      final key = streamId;
      if (key != null) {
        final converter = _inputConverters.remove(key);
        final accumulator = _inputFrames[key];
        if (converter != null && accumulator != null) {
          for (final frame in accumulator.add(converter.flush())) {
            _sendInputFrame(frame);
          }
        }
        final remainder =
            _inputFrames.remove(key)?.takeRemainder() ?? const <int>[];
        if (remainder.isNotEmpty) {
          _sendInputFrame(_padToFrame(remainder));
        }
        _inputDescriptors.remove(key);
      }
    }
  }

  QwenPcmFrameAccumulator _inputAccumulator(String streamId) =>
      _inputFrames.putIfAbsent(
        streamId,
        () => QwenPcmFrameAccumulator(
          frameBytes: config.inputSampleRate * 2 * qwenFrameMs ~/ 1000,
        ),
      );

  /// Returns the stateful converter for [streamId], creating it on first use.
  AudioConverter _inputConverter(String streamId, AudioDescriptor descriptor) =>
      _inputConverters.putIfAbsent(
        streamId,
        () => _audioConverters.converterFor(
          PcmFormat(sampleRate: descriptor.sampleRate),
          PcmFormat(sampleRate: config.inputSampleRate),
        ),
      );

  void _appendInputAudio(
    List<int> bytes,
    AudioDescriptor? descriptor,
    String? streamId,
  ) {
    if (descriptor == null || streamId == null) {
      _reportFormatError(
        'audio_descriptor_missing',
        'audio input has no stream descriptor; the frame was dropped',
      );
      return;
    }
    if (descriptor.codec != 'pcm_s16le' || descriptor.channels != 1) {
      _reportFormatError(
        'unsupported_audio_format',
        'audio input must be mono PCM16LE; the frame was dropped',
      );
      return;
    }
    var pcm = bytes;
    if (pcm.length.isOdd) {
      if (!_oddByteReported) {
        _oddByteReported = true;
        _emitError(
          'invalid_pcm',
          'an odd PCM16LE byte length was truncated to whole samples',
        );
      }
      pcm = pcm.sublist(0, pcm.length - 1);
    }
    List<int> converted;
    try {
      if (descriptor.sampleRate == config.inputSampleRate) {
        converted = pcm;
      } else {
        converted = _inputConverter(
          streamId,
          descriptor,
        ).convert(Uint8List.fromList(pcm));
      }
    } on UnsupportedError {
      _reportFormatError(
        'unsupported_audio_format',
        'audio input must be mono PCM16LE at a supported rate; the stream '
            'was dropped',
      );
      return;
    }
    for (final frame in _inputAccumulator(streamId).add(converted)) {
      _sendInputFrame(frame);
    }
  }

  void _sendInputFrame(List<int> frame) {
    final qwen = _qwen;
    if (qwen == null || _initFailed) return;
    qwen.sendAudio(frame);
  }

  List<int> _padToFrame(List<int> remainder) {
    final padded = List<int>.of(remainder);
    final target = config.inputSampleRate * 2 * qwenFrameMs ~/ 1000;
    while (padded.length < target) {
      padded.add(0);
    }
    return padded;
  }

  void _onInputTranscript(QwenTranscriptDelta delta) {
    if (_disposed) return;
    if (_suppressOutput) {
      // A fresh user utterance is the strongest available new-turn signal in a
      // duplex session with no remote response boundary.
      _suppressOutput = false;
      _resetResponseIdle();
    }
    _inputText ??= StringBuffer();
    _inputSegmentId ??= 'qwen_in_${++_inputSegmentCounter}';
    _inputTurnId ??= _inputSegmentId;
    _inputText!.write(delta.delta);
    _emitEvent(
      EventKinds.transcriptPartial,
      payload: <String, Object?>{'text': _inputText!.toString()},
      segmentId: _inputSegmentId,
      turnId: _inputTurnId,
      revision: ++_transcriptRevision,
      responseId: _responseId,
      eventId: _namespacedEventId(delta.eventId),
    );
    _cancelTimer(_inputFinalTimer);
    _inputFinalTimer = _timers.schedule(
      inputTranscriptFinalDelay,
      _finalizeInputTranscript,
    );
  }

  void _finalizeInputTranscript() {
    _cancelTimer(_inputFinalTimer);
    _inputFinalTimer = null;
    final text = _inputText?.toString() ?? '';
    if (text.isEmpty) {
      _inputText = null;
      _inputSegmentId = null;
      _inputTurnId = null;
      return;
    }
    _emitEvent(
      EventKinds.transcriptFinal,
      payload: <String, Object?>{'text': text},
      segmentId: _inputSegmentId,
      turnId: _inputTurnId,
      revision: ++_transcriptRevision,
      finalValue: true,
      responseId: _responseId,
      eventId: _eventIdFor(<String>[id, 'qwen_in_final_$_inputSegmentCounter']),
    );
    _inputText = null;
    _inputSegmentId = null;
    _inputTurnId = null;
    _transcriptRevision = 0;
  }

  void _onOutputText(QwenTranscriptDelta delta) {
    if (_disposed) return;
    if (_blocksModelEvent(<String?>[delta.responseId])) return;
    _onOutputActivity(() {
      _outputText ??= StringBuffer();
      _outputText!.write(delta.delta);
      _emitEvent(
        EventKinds.textDelta,
        payload: <String, Object?>{'text': delta.delta},
        responseId: _responseId,
        revision: ++_transcriptRevision,
        eventId: _namespacedEventId(delta.eventId),
      );
    });
  }

  void _onAudioOut(QwenAudioChunk chunk) {
    if (_disposed) return;
    if (_blocksModelEvent(<String?>[chunk.responseId])) return;
    _lastAudioEventId = chunk.eventId;
    _onOutputActivity(() => _emitAudioChunk(chunk.pcm16le));
  }

  void _onOutputActivity(void Function() emit) {
    if (_disposed) return;
    // After a barge-in every model-originated event stays suppressed until a
    // new user utterance is confirmed (input transcript or explicit text).
    // Suppressed activity must not arm the idle timer, or the timer would
    // silently end the suppression without a new utterance (R6C-02).
    if (_suppressOutput) return;
    _resetResponseIdle();
    if (!_ensureResponseStarted()) return;
    emit();
  }

  bool _ensureResponseStarted() {
    if (_activeResponse) return true;
    final session = _session;
    if (session == null) return false;
    _finalizeInputTranscript();
    _activeResponse = true;
    _responseId = 'qwen_resp_${++_responseCounter}';
    final next = _turnEpoch + 1;
    _turnEpoch = next > session.epoch ? next : session.epoch + 1;
    _outputText = StringBuffer();
    _outputFrames.reset();
    _audioStarted = false;
    _outStreamId = null;
    _outBytesSent = 0;
    _outFrameTs = 0;
    _emitEvent(
      EventKinds.responseStarted,
      payload: <String, Object?>{'response_id': _responseId},
      responseId: _responseId,
      epoch: _turnEpoch,
    );
    return true;
  }

  void _emitAudioChunk(List<int> pcm24k) {
    if (pcm24k.isEmpty) return;
    if (pcm24k.length.isOdd) {
      if (!_oddByteReported) {
        _oddByteReported = true;
        _emitError(
          'invalid_pcm',
          'an odd PCM16LE byte length was truncated to whole samples',
        );
      }
    }
    final bytes = pcm24k.length.isOdd
        ? pcm24k.sublist(0, pcm24k.length - 1)
        : pcm24k;
    for (final frame in _outputFrames.add(bytes)) {
      if (!_audioStarted) {
        _audioStarted = true;
        _outStreamId = 'qwen_tts_$_responseCounter';
        _emitAudioStart();
      }
      _emitAudioData(frame);
    }
  }

  void _emitAudioStart() {
    final streamId = _outStreamId;
    final epoch = _turnEpoch;
    if (streamId == null || _host == null) return;
    _host!.emit(
      AudioPacket(
        sid: _requireSession().sid,
        ttl: 16,
        epoch: epoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        responseId: _responseId,
        eventId: _eventIdFor(<String>[id, streamId, 'start']),
        kind: 'start',
        streamId: streamId,
        frameTs: 0,
        descriptor: AudioDescriptor(
          streamId: streamId,
          role: 'tts',
          codec: 'pcm_s16le',
          sampleRate: config.outputSampleRate,
          channels: 1,
          frameMs: qwenFrameMs,
          framing: 'raw',
        ),
      ),
      fromPort: 'audio_out',
    );
  }

  void _emitAudioData(List<int> bytes) {
    final streamId = _outStreamId;
    if (streamId == null || _host == null) return;
    _host!.emit(
      AudioPacket(
        sid: _requireSession().sid,
        ttl: 16,
        epoch: _turnEpoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        responseId: _responseId,
        eventId: _eventIdFor(<String>[
          id,
          _lastAudioEventId ?? streamId,
          'data_${++_audioEventSeq}',
        ]),
        kind: 'data',
        streamId: streamId,
        frameTs: _outFrameTs,
        data: Uint8List.fromList(bytes),
      ),
      fromPort: 'audio_out',
    );
    _outBytesSent += bytes.length;
    _outFrameTs = _outBytesSent * 1000 ~/ (config.outputSampleRate * 2);
  }

  void _resetResponseIdle() {
    _cancelTimer(_responseIdleTimer);
    _responseIdleTimer = _timers.schedule(responseIdleTimeout, () {
      _responseIdleTimer = null;
      _finishResponse('idle');
    });
  }

  void _finishResponse(String reason) {
    if (_suppressOutput) {
      _suppressOutput = false;
      _clearResponseState();
      return;
    }
    if (!_activeResponse) return;
    final text = _outputText?.toString() ?? '';
    if (text.isNotEmpty) {
      _emitEvent(
        EventKinds.textFinal,
        payload: <String, Object?>{'text': text},
        responseId: _responseId,
        finalValue: true,
      );
    }
    final remainder = _outputFrames.takeRemainder();
    if (remainder.isNotEmpty) {
      if (!_audioStarted) {
        _audioStarted = true;
        _outStreamId = 'qwen_tts_$_responseCounter';
        _emitAudioStart();
      }
      final frameBytes = config.outputSampleRate * 2 * qwenFrameMs ~/ 1000;
      final padded = List<int>.of(remainder);
      while (padded.length < frameBytes) {
        padded.add(0);
      }
      _emitAudioData(padded);
    }
    if (_audioStarted) {
      final streamId = _outStreamId;
      if (streamId != null && _host != null) {
        _host!.emit(
          AudioPacket(
            sid: _requireSession().sid,
            ttl: 16,
            epoch: _turnEpoch,
            seq: ++_seq,
            ts: _clock(),
            src: id,
            responseId: _responseId,
            eventId: _eventIdFor(<String>[id, streamId, 'end']),
            kind: 'end',
            streamId: streamId,
            frameTs: _outFrameTs,
            finalValue: true,
          ),
          fromPort: 'audio_out',
        );
      }
    }
    _emitEvent(
      EventKinds.responseCompleted,
      payload: <String, Object?>{'response_id': _responseId, 'reason': reason},
      responseId: _responseId,
    );
    _clearResponseState();
  }

  void _stopPlaybackLocally() {
    // The dialect may have a native cancellation event (the Realtime fallback
    // will); Live reports `false`. PLAYBACK STOPS LOCALLY regardless, because
    // the absence of a remote ack must never keep audio playing (SPEC §6.4).
    // Input audio is deliberately not muted: Stage 1 is duplex and the user
    // must be able to continue speaking after a barge-in.
    try {
      _qwen?.cancelResponse();
    } on Object {
      // A transport failure here never prevents the local stop below.
    }
    _cancelTimer(_responseIdleTimer);
    _activeResponse = false;
    final cancelledProviderId = _providerResponseId;
    if (cancelledProviderId != null) {
      _rememberCancelledProviderResponse(cancelledProviderId);
    }
    _suppressOutput = true;
    _clearResponseState(keepSuppressed: true);
    // No timer ends the suppression: only a confirmed new user utterance
    // (provider input transcript) or an explicit text message does (R6C-02).
  }

  void _clearResponseState({bool keepSuppressed = false}) {
    _activeResponse = false;
    _responseId = null;
    _providerResponseId = null;
    _lastAudioEventId = null;
    _outputText = null;
    _outputFrames.reset();
    _audioStarted = false;
    _outStreamId = null;
    _outBytesSent = 0;
    _outFrameTs = 0;
    if (!keepSuppressed) _suppressOutput = false;
  }

  void _onFunctionCall(QwenFunctionCall call) {
    if (_disposed) return;
    if (_blocksModelEvent(<String?>[call.responseId])) return;
    _emitEvent(
      EventKinds.toolCall,
      payload: <String, Object?>{
        'call_id': call.callId,
        'name': call.name,
        'arguments': call.arguments,
      },
      correlationId: call.callId,
      responseId: _responseId,
      eventId: _namespacedEventId(call.eventId),
    );
  }

  void _onDelegation(QwenDelegation delegation) {
    if (_disposed) return;
    if (_blocksModelEvent(<String?>[delegation.responseId])) return;
    final taskKey = delegation.taskId ?? delegation.delegationId;
    _delegationByTask[taskKey] = delegation.delegationId;
    _delegationByTask[delegation.delegationId] = delegation.delegationId;
    final summary = delegation.summary?.trim();
    _emitEvent(
      EventKinds.thinking,
      payload: <String, Object?>{
        'text': (summary == null || summary.isEmpty)
            ? 'The model delegated a task to the application.'
            : summary,
        'delegation_id': delegation.delegationId,
      },
      eventId: _namespacedEventId(delegation.eventId),
    );
  }

  /// Suppression/invalidation gate shared by every model-originated handler.
  ///
  /// [responseIds] lists the provider `response_id` values the event supplied,
  /// most authoritative first. While [_suppressOutput] is set, every supplied
  /// id is remembered as cancelled and the event is dropped. After a confirmed
  /// new user utterance lifts the suppression, any event whose id belongs to a
  /// remembered response is rejected too (SPEC §6.4). Returns `true` when the
  /// caller must drop the event; otherwise the current provider response id is
  /// recorded for the next barge-in.
  bool _blocksModelEvent(List<String?> responseIds) {
    final ids = <String>[
      for (final responseId in responseIds)
        if (responseId != null && responseId.isNotEmpty) responseId,
    ];
    if (_suppressOutput) {
      _cancelledProviderResponses.addAll(ids);
      return true;
    }
    if (ids.any(_cancelledProviderResponses.contains)) return true;
    if (ids.isNotEmpty) _providerResponseId = ids.last;
    return false;
  }

  void _rememberCancelledProviderResponse(String? responseId) {
    if (responseId == null || responseId.isEmpty) return;
    _cancelledProviderResponses.add(responseId);
  }

  String? _namespacedEventId(String? providerEventId) {
    if (providerEventId == null || providerEventId.isEmpty) return null;
    return _eventIdFor(<String>[id, providerEventId]);
  }

  /// Joins event-id [parts] with an injective length-prefixed encoding.
  ///
  /// A plain `:`-join collides for tuples such as `(a, b:c)` and `(a:b, c)`;
  /// prefixing every part with its length makes the encoding injective
  /// (N6C-02).
  String _eventIdFor(List<String> parts) {
    final buffer = StringBuffer();
    for (var index = 0; index < parts.length; index++) {
      if (index > 0) buffer.write(':');
      buffer
        ..write(parts[index].length)
        ..write(':')
        ..write(parts[index]);
    }
    return buffer.toString();
  }

  void _onTextInput(EventPacket packet) {
    final text = packet.payload?['text'];
    if (text is! String || text.trim().isEmpty) return;
    final attachments = packet.attachments ?? const <Attachment>[];
    if (attachments.isNotEmpty) {
      _emitError(
        'attachments_unsupported',
        'the Qwen Audio Live dialect has no attachment channel in Stage 1; '
            'the text part was sent',
      );
    }
    _finalizeInputTranscript();
    // An explicit user text message is a new utterance; it lifts the
    // post-barge-in suppression (R6C-02).
    if (_suppressOutput) {
      _suppressOutput = false;
      _resetResponseIdle();
    }
    final qwen = _qwen;
    if (qwen == null) return;
    try {
      qwen.sendText(text.trim());
    } on Object {
      _emitError(
        'text_input_failed',
        'the text input could not be sent to the model',
      );
    }
  }

  void _onToolResult(EventPacket packet) {
    final payload = packet.payload ?? const <String, Object?>{};
    final callId = payload['call_id'];
    if (callId is! String || callId.isEmpty) {
      _emitError(
        'tool_result_without_call_id',
        'a tool result without a call_id cannot be returned to the model',
      );
      return;
    }
    final qwen = _qwen;
    if (qwen == null) return;
    final error = payload['error'];
    final output = error != null
        ? jsonEncode(<String, Object?>{'error': error})
        : _valueText(payload['result']);
    try {
      qwen.sendFunctionResult(callId: callId, output: output);
    } on Object {
      _emitError(
        'tool_result_failed',
        'the tool result could not be returned to the model',
      );
    }
  }

  String _valueText(Object? result) {
    if (result == null) return 'null';
    if (result is String) return result;
    try {
      return jsonEncode(result);
    } on Object {
      return result.toString();
    }
  }

  void _onTaskNotification(EventPacket packet) {
    final payload = packet.payload ?? const <String, Object?>{};
    final taskId = payload['task_id'];
    if (taskId is! String || taskId.isEmpty) return;
    final tool = payload['tool'];
    final delegationId = _delegationByTask[taskId];
    final content = packet.kind == EventKinds.taskCompleted
        ? 'Task "$taskId"${tool is String ? ' ($tool)' : ''} completed: '
              '${_valueText(payload['result'])}'
        : 'Task "$taskId"${tool is String ? ' ($tool)' : ''} failed: '
              '${_valueText(payload['error'])}';
    final qwen = _qwen;
    if (qwen == null) return;
    try {
      qwen.appendCommentary(delegationId: delegationId, content: content);
    } on Object {
      _emitError(
        'task_notification_failed',
        'the task notification could not be injected into the model session',
      );
    }
  }

  void _onSessionEnded(QwenSessionEnd end) {
    if (_disposed) return;
    _available = false;
    _finishResponse('session_closed');
    _finalizeInputTranscript();
    _emitError('session_closed', 'the model session ended (${end.reason})');
  }

  void _onAdapterError(QwenAdapterError error) {
    if (_disposed) return;
    if (error.code == 'transport_error' || error.code == 'connection_lost') {
      _available = false;
      _finishResponse('connection_lost');
    }
    _emitError(error.code, error.message);
  }

  void _reportUnavailable() {
    if (_unavailableReported) return;
    _unavailableReported = true;
    _emitError(
      'session_unavailable',
      'the Qwen Audio session is unavailable; the input was not sent',
    );
  }

  void _reportFormatError(String code, String message) {
    if (_formatErrorReported) return;
    _formatErrorReported = true;
    _emitError(code, message);
  }

  void _emitError(String code, String message, {bool fatal = false}) {
    if (_host == null || _session == null) return;
    _emitEvent(
      EventKinds.sessionError,
      payload: <String, Object?>{
        'code': code,
        'message': message,
        'text': message,
        'fatal': fatal,
        'source': 'qwenaudio',
      },
    );
  }

  void _emitEvent(
    String kind, {
    Map<String, Object?>? payload,
    String? responseId,
    String? segmentId,
    String? turnId,
    String? correlationId,
    String? eventId,
    int? revision,
    bool? finalValue,
    int? epoch,
  }) {
    final host = _host;
    final session = _session;
    if (host == null || session == null) {
      throw StateError('qwenaudio node "$id" is not bound to a host/session');
    }
    host.emit(
      EventPacket(
        sid: session.sid,
        ttl: 16,
        epoch: epoch ?? _currentEpoch(session),
        seq: ++_seq,
        ts: _clock(),
        src: id,
        eventId: eventId,
        kind: kind,
        payload: payload,
        responseId: responseId,
        segmentId: segmentId,
        turnId: turnId,
        turnIdPresent: turnId != null,
        revision: revision,
        finalValue: finalValue,
        correlationId: correlationId,
      ),
      fromPort: 'event_out',
    );
  }

  int _currentEpoch(SessionHandle session) =>
      _activeResponse ? _turnEpoch : session.epoch;

  void _cancelTimer(QwenTimerHandle? timer) => timer?.cancel();

  SessionHandle _requireSession() {
    final session = _session;
    if (session == null) {
      throw StateError('qwenaudio node "$id" is not bound to a session');
    }
    return session;
  }
}

/// Convenience accessor for the configured secret name.
///
/// Kept here so callers wiring the node do not duplicate the literal; the value
/// itself is never logged.
const String qwenApiKeySecretName = SecretNames.dashscopeApiKey;
