/// The `qwen_live_sound_llm` graph node (SPEC §9.3, stage-1 step 6c).
///
/// The node wraps a [QwenRealtimeAdapter] and owns all aiui translation:
///
/// * builds the initial `session.update` from the bound session context
///   (codex, enabled tools, memory, canonical task-notification merge);
/// * resamples mono PCM16LE input to the model-required 16 kHz and streams it,
///   receiving 24 kHz voice back;
/// * maps input/output transcript deltas to `transcript.*` / `text.*`. The
///   Realtime dialect reports final transcripts and response boundaries; the
///   Live dialect has neither, so the node derives finals from local silence
///   heuristics;
/// * maps frontend function calls to `tool.call` and returns `tool.result`
///   through the dialect's item-create event with the original `call_id`;
/// * stops playback locally on cancel (`response.cancelled` comes from the
///   router; neither dialect has a cancellation event the node relies on);
/// * injects task completion as `session.commentary.append` (Live) or a system
///   conversation item (Realtime).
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
import 'node_llm.dart';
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

/// Default wait for a model farewell after `end_call` before disconnecting.
const Duration qwenConversationTerminationDelay = Duration(seconds: 10);

/// Default deadline for `session.updated`.
const Duration qwenReadyTimeout = Duration(seconds: 10);

/// Flush interval for high-rate inbound server events in the debug log.
///
/// The Live dialect streams `session.output_audio.delta` roughly 50 times per
/// second. Emitting one log entry per frame floods the UI (a `setState` and
/// list rebuild on the Web main isolate) and can starve audio playback, so the
/// node coalesces them into one entry twice per second.
const Duration qwenServerEventFlushInterval = Duration(milliseconds: 500);

/// Connection state of the model session, for the voice control panel.
///
/// [disconnected] also covers a session the user explicitly hung up; the next
/// explicit reconnect (or microphone start after a reconnect) opens a fresh
/// WebSocket session. [error] means the last connection attempt or an
/// established session failed; the panel offers reconnect.
enum QwenConnectionState {
  /// No model session is open.
  disconnected,

  /// A connection is being established.
  connecting,

  /// The session is established and ready for audio.
  connected,

  /// The connection attempt or the established session failed.
  error,
}

/// Latest per-session model usage snapshot.
///
/// [values] holds every numeric field reported by the provider. Live reports
/// cumulative `seconds` from `session.usage.updated`; Realtime reports tokens
/// from `response.done.usage` (`total_tokens`, `input_tokens`,
/// `output_tokens`, `input_*_tokens`, `output_*_tokens`), which the adapter
/// accumulates across responses. Each field keeps the last reported value; the
/// node clears the snapshot on disconnect and reconnect.
final class QwenUsageTotals {
  /// Creates a usage snapshot.
  const QwenUsageTotals(this.values);

  /// Latest reported cumulative value per numeric usage field.
  final Map<String, num> values;

  /// Latest reported cumulative session seconds, or zero before the first
  /// report.
  int get seconds => (values['seconds'] ?? 0).toInt();
}

/// The `qwen_live_sound_llm` node.
final class NodeQwenLiveSoundLLM implements NodeLLM, HostedNode {
  /// Creates the node.
  ///
  /// [contextProvider] supplies the session context at connection time.
  /// [adapter] is injectable for tests; without it a [QwenLiveAdapter] uses
  /// [transportFactory] and the platform transport. [audioConverterFactory]
  /// selects the PCM conversion path; the default resamples non-16 kHz mono
  /// PCM16LE input to 16 kHz (SPEC §4.2).
  NodeQwenLiveSoundLLM({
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
    this.conversationTerminationDelay = qwenConversationTerminationDelay,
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
  ///
  /// The Live dialect has no response boundary, so the node derives one from
  /// silence. The Realtime dialect reports `response.done`, which is used
  /// instead.
  final Duration responseIdleTimeout;

  /// Deadline for `session.updated`.
  final Duration readyTimeout;

  /// Delay before the single connection retry.
  final Duration retryDelay;

  /// Delay before a deferred `end_call` disconnects when the model's farewell
  /// response does not arrive.
  final Duration conversationTerminationDelay;

  @override
  String get type => 'qwen_live_sound_llm';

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

  /// The Qwen Live/Realtime models consume text and microphone audio; they
  /// have no image input.
  @override
  final Set<NodeLLMMedia> acceptedMedia = const <NodeLLMMedia>{
    NodeLLMMedia.text,
    NodeLLMMedia.audio,
  };

  @override
  bool accepts(NodeLLMMedia kind) => acceptedMedia.contains(kind);

  /// Returns the Qwen codex.
  ///
  /// The base codex is passed through unchanged today; future Qwen-specific
  /// shaping (response style, language policy) belongs here.
  @override
  CodexSpec buildCodex(NodeLLMContext context) => context.baseCodex;

  /// Selects the tools this model offers: enabled tools, deduplicated by name.
  ///
  /// The Qwen wire conversion (flat JSON parameters and its validation) stays
  /// inside this node.
  @override
  List<ToolSpec> buildTools(NodeLLMContext context) {
    final tools = <ToolSpec>[];
    final seenNames = <String>{};
    for (final spec in context.availableTools) {
      if (!spec.enabled) continue;
      if (!seenNames.add(spec.name)) continue;
      tools.add(spec);
    }
    return tools;
  }

  @override
  final SettingsRef settings = SettingsRef('nodes.qwen_live_sound_llm');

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
      'text.note',
      'response.started',
      'response.completed',
      'response.cancelled',
      'tool.call',
      'thinking',
      'session.error',
      'session.ended',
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
  bool _userDisconnected = false;
  QwenConnectionState _connection = QwenConnectionState.disconnected;
  final StreamController<QwenConnectionState> _connectionChanges =
      StreamController<QwenConnectionState>.broadcast();
  final StreamController<QwenServerEvent> _serverEvents =
      StreamController<QwenServerEvent>.broadcast();
  final StreamController<QwenUsageTotals> _usageChanges =
      StreamController<QwenUsageTotals>.broadcast();
  final Map<String, num> _usageTotals = <String, num>{};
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
  bool _terminating = false;
  String? _endCallResponseId;
  QwenTimerHandle? _terminationTimer;

  /// Provider `conversation.item.id` of the input utterance being accumulated
  /// (Realtime ASR), or `null` for the Live append stream.
  String? _inputItemId;

  /// Input item ids whose final transcript was already emitted, so a
  /// re-delivered or late `.completed` cannot duplicate the user message.
  final List<String> _finalizedInputItems = <String>[];

  static const int _maxFinalizedInputItems = 32;
  bool _formatErrorReported = false;
  bool _oddByteReported = false;
  final Map<String, AudioDescriptor> _inputDescriptors =
      <String, AudioDescriptor>{};
  final Map<String, String> _delegationByTask = <String, String>{};

  /// Pending coalesced audio log entries and their flush timer.
  QwenTimerHandle? _serverEventFlushTimer;
  int _pendingAudioLogCount = 0;
  int _pendingAudioLogBytes = 0;
  String? _pendingAudioLogEventId;
  String _pendingAudioLogType = 'session.output_audio.delta';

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

  /// Current model-connection state shown in the voice panel.
  QwenConnectionState get connectionState => _connection;

  /// Connection-state transitions (connecting, connected, disconnected, error).
  Stream<QwenConnectionState> get connectionChanges =>
      _connectionChanges.stream;

  /// Every inbound server event, summarized for the debug event log.
  ///
  /// The stream is broadcast and carries no audio bodies (the adapter replaces
  /// them with length markers). It is wired regardless of the debug setting.
  Stream<QwenServerEvent> get serverEvents => _serverEvents.stream;

  /// Latest reported cumulative model usage per field, refreshed on every
  /// usage report.
  QwenUsageTotals get usage =>
      QwenUsageTotals(Map<String, num>.unmodifiable(_usageTotals));

  /// Usage snapshots for the voice panel (empty after a disconnect/reconnect).
  Stream<QwenUsageTotals> get usageChanges => _usageChanges.stream;

  /// Binds [session] and starts the model connection unless the user hung up.
  ///
  /// The connection is normally opened by the first captured audio frame; the
  /// explicit [reconnect] control uses this seam too. It never opens the
  /// microphone and is idempotent while an attempt is running or established.
  Future<void> ensureConnected(SessionHandle session) async {
    if (_disposed) return;
    _session = session;
    if (_userDisconnected || _initFuture != null) return;
    final init = _initFuture = _initialize(session);
    try {
      await init;
    } on Object {
      _failInitialization(
        'initialization_failed',
        'the Qwen Audio session could not be initialized',
      );
    }
  }

  /// Closes the current model session and opens a fresh one for [session].
  ///
  /// The router session is unchanged: only the provider WebSocket session is
  /// terminated (SPEC §9.3). Microphone capture is deliberately not touched.
  Future<void> reconnect(SessionHandle session) async {
    if (_disposed) return;
    await disconnect();
    if (_disposed) return;
    _userDisconnected = false;
    await ensureConnected(session);
  }

  /// Terminates the provider model session without stopping the microphone.
  ///
  /// After this call audio and model events are ignored until an explicit
  /// [reconnect] (or [ensureConnected] with a cleared hang-up flag). Pending
  /// transcripts are flushed to the chat as finals so nothing the user already
  /// said is lost. Safe to call before any session was opened.
  Future<void> disconnect() async {
    if (_disposed) return;
    _userDisconnected = true;
    _resetTermination();
    final init = _initFuture;
    _initFuture = null;
    if (init != null) {
      try {
        await init;
      } on Object {
        // The connect failure was already reported by the initializer.
      }
    }
    _cancelTimer(_inputFinalTimer);
    _inputFinalTimer = null;
    _cancelTimer(_responseIdleTimer);
    _responseIdleTimer = null;
    if (_host != null && _session != null) {
      _finalizeInputTranscript();
      _finishResponse('disconnected');
    }
    _inputText = null;
    _inputSegmentId = null;
    _inputTurnId = null;
    _inputItemId = null;
    _finalizedInputItems.clear();
    _transcriptRevision = 0;
    _inputFrames.clear();
    _inputConverters.clear();
    _inputDescriptors.clear();
    _cancelledProviderResponses.clear();
    _clearResponseState();
    _resetUsage();
    _resetServerEventLog();
    _initFailed = false;
    _available = true;
    _unavailableReported = false;
    _formatErrorReported = false;
    _oddByteReported = false;
    final qwen = _qwen;
    _qwen = null;
    if (qwen != null) {
      try {
        await qwen.close();
      } on Object {
        // The session object may already be closed; disconnect still wins.
      }
    }
    if (!_disposed) _setConnection(QwenConnectionState.disconnected);
  }

  void _setConnection(QwenConnectionState next) {
    if (_connection == next) return;
    _connection = next;
    if (!_connectionChanges.isClosed) _connectionChanges.add(next);
  }

  /// Closes the model session and cancels local timers.
  ///
  /// The router has no node-disposal hook in Stage 1; the composition owner
  /// calls this on shutdown.
  Future<void> dispose() async {
    if (_disposed) return;
    _disposed = true;
    _resetTermination();
    _cancelTimer(_inputFinalTimer);
    _cancelTimer(_responseIdleTimer);
    _resetServerEventLog();
    final init = _initFuture;
    if (init != null) {
      try {
        await init;
      } on Object {
        // The connect failure is already reported by the initializer.
      }
    }
    await _qwen?.close();
    _setConnection(QwenConnectionState.disconnected);
    await _connectionChanges.close();
    await _serverEvents.close();
    await _usageChanges.close();
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (_disposed) return;
    _session = session;
    if (_userDisconnected) {
      // The user hung up: never reopen the model implicitly. Only an explicit
      // reconnect may do that, while an unsolicited command is reported.
      if (packet is EventPacket &&
          (packet.kind == EventKinds.textInput ||
              packet.kind == EventKinds.toolResult ||
              packet.kind == EventKinds.taskCompleted ||
              packet.kind == EventKinds.taskFailed)) {
        _reportUnavailable();
      }
      return;
    }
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
    if (_disposed || _userDisconnected) return;
    _setConnection(QwenConnectionState.connecting);
    // Usage belongs to one provider session; a reconnect starts fresh.
    _resetUsage();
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
    final context = snapshot.toContext();
    final initialSession = buildQwenInitialSession(
      this,
      context,
      model: config.model,
      voice: config.voice,
    );
    for (final warning in initialSession.warnings) {
      _emitError('invalid_tool_declaration', warning);
    }
    final sessionConfig = initialSession.config;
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
    if (_disposed || _userDisconnected) {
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
    if (_disposed || _userDisconnected) {
      await qwen.close();
      return;
    }
    _setConnection(QwenConnectionState.connected);
  }

  Future<QwenRealtimeSession> _connectWithRetry(
    QwenSessionConfig sessionConfig,
  ) async {
    final callbacks = QwenRealtimeCallbacks(
      onAudio: _onAudioOut,
      onInputTranscript: _onInputTranscript,
      onInputTranscriptDone: _onInputTranscriptDone,
      onOutputText: _onOutputText,
      onOutputTextDone: _onOutputTextDone,
      onFunctionCall: _onFunctionCall,
      onDelegation: _onDelegation,
      onSessionEnded: _onSessionEnded,
      onError: _onAdapterError,
      onServerEvent: _onServerEvent,
      onUsage: _onUsage,
      onResponseStarted: _onResponseStarted,
      onResponseDone: _onResponseDone,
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
    _setConnection(QwenConnectionState.error);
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
    _resetTermination();
    final itemId = delta.itemId;
    if (itemId != null && _finalizedInputItems.contains(itemId)) return;
    if (itemId != null && itemId != _inputItemId) {
      // A new provider conversation item starts a new utterance. Finalize an
      // unfinalized previous preview so its text is not merged into this one.
      if (_inputItemId != null && _inputText != null) {
        _finalizeInputTranscript();
      }
      _inputItemId = itemId;
    }
    if (_suppressOutput) {
      // A fresh user utterance is the strongest available new-turn signal in a
      // duplex session with no remote response boundary.
      _suppressOutput = false;
      _resetResponseIdle();
    }
    if (delta.delta.isEmpty) return;
    _inputText ??= StringBuffer();
    _inputSegmentId ??= 'qwen_in_${++_inputSegmentCounter}';
    _inputTurnId ??= _inputSegmentId;
    if (delta.snapshot) {
      // Realtime ASR sends the complete current preview (text + stash), not an
      // increment; replace instead of appending or the text would duplicate.
      _inputText = StringBuffer(delta.delta);
    } else {
      _inputText!.write(delta.delta);
    }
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

  /// Final user transcription from `conversation.item.input_audio_transcription.
  /// completed` (Realtime only).
  ///
  /// The completed transcript is authoritative: it replaces any streamed
  /// preview and finalizes immediately. A late/re-delivered completion for an
  /// item already finalized is ignored.
  void _onInputTranscriptDone(QwenInputTranscriptFinal transcript) {
    if (_disposed) return;
    _resetTermination();
    final itemId = transcript.itemId;
    if (itemId != null && _finalizedInputItems.contains(itemId)) return;
    final text = transcript.transcript;
    if (text.trim().isEmpty) {
      _finalizeInputTranscript();
      return;
    }
    if (_suppressOutput) {
      // A confirmed user utterance lifts the post-barge-in suppression.
      _suppressOutput = false;
      _resetResponseIdle();
    }
    _inputItemId = itemId;
    _inputText = StringBuffer(text);
    _inputSegmentId ??= 'qwen_in_${++_inputSegmentCounter}';
    _inputTurnId ??= _inputSegmentId;
    _finalizeInputTranscript();
  }

  void _finalizeInputTranscript() {
    _cancelTimer(_inputFinalTimer);
    _inputFinalTimer = null;
    final text = _inputText?.toString() ?? '';
    final itemId = _inputItemId;
    _inputItemId = null;
    if (text.isEmpty) {
      _inputText = null;
      _inputSegmentId = null;
      _inputTurnId = null;
      return;
    }
    if (itemId != null) _rememberFinalizedInputItem(itemId);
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

  void _rememberFinalizedInputItem(String itemId) {
    if (_finalizedInputItems.contains(itemId)) return;
    _finalizedInputItems.add(itemId);
    while (_finalizedInputItems.length > _maxFinalizedInputItems) {
      _finalizedInputItems.removeAt(0);
    }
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

  /// Replaces the accumulated answer text with the complete transcript reported
  /// by `response.audio_transcript.done` (Realtime only), before the response
  /// completion emits `text.final`.
  void _onOutputTextDone(String transcript) {
    if (_disposed || transcript.isEmpty) return;
    if (_suppressOutput) return;
    if (_outputText == null) return;
    _outputText = StringBuffer(transcript);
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

  /// `response.created` (Realtime): start the response before its first audio
  /// or text delta arrives.
  void _onResponseStarted(String? providerResponseId) {
    if (_disposed) return;
    if (_blocksModelEvent(<String?>[providerResponseId])) return;
    if (_activeResponse) return;
    _resetResponseIdle();
    _ensureResponseStarted();
  }

  /// `response.done` (Realtime): finish the answer without waiting for the
  /// local idle heuristic.
  ///
  /// A completion for a response invalidated by a barge-in is ignored: the
  /// suppression must survive until a new user utterance (R6C-02). A stale
  /// completion of an already replaced response is ignored too.
  void _onResponseDone(String? providerResponseId) {
    if (_disposed) return;
    if (_suppressOutput) return;
    if (!_activeResponse) return;
    final current = _providerResponseId;
    if (providerResponseId != null &&
        current != null &&
        providerResponseId != current) {
      return;
    }
    _finishResponse('response_done');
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
    // Realtime reports an explicit `response.done`; a silence heuristic could
    // split one provider response into several node responses at a long pause.
    if (config.dialect != QwenDialect.live) return;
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
    final completedId = _responseId;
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
    if (_terminating && completedId != _endCallResponseId) {
      unawaited(_endSessionByEndCall());
    }
  }

  void _stopPlaybackLocally() {
    _resetTermination();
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

  /// Arms deferred termination after a successful `end_call`.
  ///
  /// The model may still speak its farewell in a follow-up response. The
  /// session ends when that response completes, or after [delay] if the model
  /// stays silent.
  void _markTerminating(Duration delay) {
    if (_terminating) return;
    _terminating = true;
    _endCallResponseId = _responseId;
    _cancelTimer(_terminationTimer);
    _terminationTimer = _timers.schedule(delay, _onTerminationTimeout);
  }

  void _onTerminationTimeout() {
    _terminationTimer = null;
    if (_terminating) unawaited(_endSessionByEndCall());
  }

  /// Cancels a pending `end_call` termination (new user turn or teardown).
  void _resetTermination() {
    _terminating = false;
    _endCallResponseId = null;
    _cancelTimer(_terminationTimer);
    _terminationTimer = null;
  }

  /// Delay requested by an `end_call` result, falling back to the configured
  /// default when the result carries no valid non-negative `seconds` value.
  Duration _endCallDelayFrom(Object? result) {
    if (result is Map) {
      final seconds = result['seconds'];
      if (seconds is num && seconds.isFinite && seconds >= 0) {
        return Duration(milliseconds: (seconds * 1000).round());
      }
    }
    return conversationTerminationDelay;
  }

  Future<void> _endSessionByEndCall() async {
    _resetTermination();
    if (_host != null && _session != null) {
      _emitEvent(
        EventKinds.sessionEnded,
        payload: <String, Object?>{'reason': 'end_call'},
      );
    }
    await disconnect();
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
    _resetTermination();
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
    if (payload['tool'] == 'end_call' &&
        payload['error'] == null &&
        payload['stale'] != true) {
      _markTerminating(_endCallDelayFrom(payload['result']));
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
    if (_disposed || _userDisconnected) return;
    _available = false;
    // A transport loss is a failure; any other reason (user close, upstream
    // `session.closed` such as `closed`/`expired`) is a graceful end.
    final graceful = end.reason != 'connection_lost';
    _setConnection(
      graceful ? QwenConnectionState.disconnected : QwenConnectionState.error,
    );
    _finishResponse('session_closed');
    _finalizeInputTranscript();
    _emitError('session_closed', 'the model session ended (${end.reason})');
  }

  /// Re-emits an inbound server event for the optional debug log.
  ///
  /// Low-rate events are forwarded immediately. The reply audio delta
  /// (`session.output_audio.delta` for Live, `response.audio.delta` for
  /// Realtime) arrives about 50 times per second, so it is coalesced into one
  /// entry per [qwenServerEventFlushInterval]; a flood of audio frames
  /// therefore never drives a matching flood of widget rebuilds.
  void _onServerEvent(QwenServerEvent event) {
    // The log is optional: with no listener (setting off) nothing is retained
    // or scheduled, so inbound events stay on the audio path only.
    if (_disposed || _serverEvents.isClosed || !_serverEvents.hasListener) {
      return;
    }
    if (event.type == 'session.output_audio.delta' ||
        event.type == 'response.audio.delta') {
      _pendingAudioLogCount += event.repeatCount;
      _pendingAudioLogBytes += event.payloadBytes ?? 0;
      _pendingAudioLogEventId = event.eventId;
      _pendingAudioLogType = event.type;
      _serverEventFlushTimer ??= _timers.schedule(
        qwenServerEventFlushInterval,
        _flushServerEvents,
      );
      return;
    }
    _serverEvents.add(event);
  }

  /// Emits the audio events accumulated since the previous flush as one entry.
  void _flushServerEvents() {
    _serverEventFlushTimer = null;
    final count = _pendingAudioLogCount;
    if (count == 0) return;
    final bytes = _pendingAudioLogBytes;
    final eventId = _pendingAudioLogEventId;
    final type = _pendingAudioLogType;
    _pendingAudioLogCount = 0;
    _pendingAudioLogBytes = 0;
    _pendingAudioLogEventId = null;
    _pendingAudioLogType = 'session.output_audio.delta';
    if (_disposed || _serverEvents.isClosed || !_serverEvents.hasListener) {
      return;
    }
    _serverEvents.add(
      QwenServerEvent(
        type: type,
        eventId: eventId,
        repeatCount: count,
        payloadBytes: bytes,
      ),
    );
  }

  /// Cancels the coalescing timer and drops pending audio log state.
  void _resetServerEventLog() {
    _cancelTimer(_serverEventFlushTimer);
    _serverEventFlushTimer = null;
    _pendingAudioLogCount = 0;
    _pendingAudioLogBytes = 0;
    _pendingAudioLogEventId = null;
    _pendingAudioLogType = 'session.output_audio.delta';
  }

  /// Records a usage report and publishes the snapshot.
  ///
  /// The adapter reports cumulative session totals for both dialects (Live
  /// seconds, Realtime accumulated tokens), so each field keeps the latest
  /// value instead of being summed; fields absent from a report retain their
  /// previous value.
  void _onUsage(QwenUsageUpdate update) {
    if (_disposed) return;
    for (final entry in update.values.entries) {
      _usageTotals[entry.key] = entry.value;
    }
    _publishUsage();
  }

  void _resetUsage() {
    _usageTotals.clear();
    _publishUsage();
  }

  void _publishUsage() {
    if (_disposed || _usageChanges.isClosed) return;
    _usageChanges.add(usage);
  }

  void _onAdapterError(QwenAdapterError error) {
    if (_disposed || _userDisconnected) return;
    if (error.code == 'transport_error' || error.code == 'connection_lost') {
      _available = false;
      _setConnection(QwenConnectionState.error);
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
        'source': 'qwen_live_sound_llm',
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
      throw StateError(
        'qwen_live_sound_llm node "$id" is not bound to a host/session',
      );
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
      throw StateError(
        'qwen_live_sound_llm node "$id" is not bound to a session',
      );
    }
    return session;
  }
}

/// Convenience accessor for the configured secret name.
///
/// Kept here so callers wiring the node do not duplicate the literal; the value
/// itself is never logged.
const String qwenApiKeySecretName = SecretNames.dashscopeApiKey;
