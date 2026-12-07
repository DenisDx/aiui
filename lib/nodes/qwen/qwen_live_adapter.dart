/// Qwen voice adapter (SPEC §9.3, SPEC_.md «Primary voice model»).
///
/// One adapter selects the wire dialect from [QwenConfig.dialect]:
///
/// **Qwen-Audio-Live** (official Model Studio documentation, Nov 2026):
///
/// * URL `wss://{WorkspaceId}.{region}.maas.aliyuncs.com/api-ws/v1/live`
///   with `?model=qwen-audio-3.1-live`;
/// * `session.update` with a flat tool list, duplex turn detection, PCM audio
///   and `delegation: {type: "client"}`; audio only after `session.updated`;
/// * `session.input_audio.append` for 16 kHz PCM16LE input and
///   `session.output_audio.delta` for 24 kHz PCM16LE output;
/// * `session.item.create` for user text and `function_call_output`;
/// * `session.commentary.append` / `session.thinking.append` /
///   `session.instruction.append` for task results and progress;
/// * `session.event` wraps frontend `response.output_item.added` function
///   calls;
/// * no `response.cancel` and no final transcript events: the node derives
///   both boundaries locally (SPEC_.md).
///
/// **Qwen-Omni-Realtime** (OpenAI-Realtime-shaped QwenCloud API):
///
/// * URL `wss://{region}.maas.qwencloudapi.com/api-ws/v1/realtime` with
///   `?model={frontend model}`; no workspace in the host;
/// * `session.update` with `voice` (default `Tina`), `server_vad`
///   (`silence_duration_ms: 800`, `interrupt_response`, `create_response`),
///   PCM formats, `input_audio_transcription` and the same flat tools;
/// * `input_audio_buffer.append` for input; `conversation.item.create` for
///   typed text and function results followed by `response.create`;
/// * `response.audio.delta` / `response.audio_transcript.delta` /
///   `response.audio_transcript.done` / `response.created` / `response.done`
///   for the reply and its boundaries;
/// * `conversation.item.input_audio_transcription.delta` (`text` + `stash`)
///   and `.completed` (`transcript`) for the built-in ASR of the user's speech;
/// * `response.done.response.usage` token accounting;
/// * no `session.close` client event: the socket close ends the session.
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import '../../tools/secrets.dart';
import 'qwen_adapter.dart';
import 'qwen_config.dart';
import 'qwen_ws_transport.dart';

/// Default handshake deadline.
const Duration qwenConnectTimeout = Duration(seconds: 10);

/// Default bounded wait for the server `session.closed` ack on [close].
const Duration qwenCloseHandshakeTimeout = Duration(milliseconds: 300);

/// Default bound of the inbound re-delivery cache keyed by provider `event_id`.
const int qwenMaxSeenServerEvents = 512;

/// Default audio backlog before `session.updated` (about 4 seconds at 16 kHz).
const int qwenMaxPendingAudioBytes = 4 * 16000 * 2;

/// Maximum rendered length of one debug event summary.
const int maxServerEventSummaryLength = 800;

/// Maximum retained length of one text field inside a debug event summary.
const int maxServerEventStringLength = 256;

/// Maximum list entries rendered inside one debug event summary.
const int maxServerEventListItems = 16;

/// Adapter for both Qwen voice WebSocket dialects (Live and Realtime).
///
/// The wire dialect, endpoint, client frames and inbound event mapping are all
/// selected by [QwenConfig.dialect]; the callback contract is shared.
final class QwenLiveAdapter implements QwenRealtimeAdapter {
  /// Creates a Qwen voice adapter.
  ///
  /// [transportFactory] defaults to the platform transport. [useWebProxy]
  /// defaults to the compile-time platform policy: native connects directly,
  /// Web uses the same-origin auth proxy.
  QwenLiveAdapter({
    required this.config,
    required this.secrets,
    QwenWsTransportFactory? transportFactory,
    bool? useWebProxy,
    this.connectTimeout = qwenConnectTimeout,
    this.closeHandshakeTimeout = qwenCloseHandshakeTimeout,
    this.maxPendingAudioBytes = qwenMaxPendingAudioBytes,
    this.maxSeenServerEvents = qwenMaxSeenServerEvents,
  }) : _transportFactory = transportFactory ?? createPlatformQwenWsTransport,
       _useWebProxy = useWebProxy ?? platformQwenUsesProxy {
    if (maxPendingAudioBytes <= 0) {
      throw ArgumentError.value(
        maxPendingAudioBytes,
        'maxPendingAudioBytes',
        'the backlog bound must be positive',
      );
    }
    if (maxSeenServerEvents <= 0) {
      throw ArgumentError.value(
        maxSeenServerEvents,
        'maxSeenServerEvents',
        'the inbound event cache bound must be positive',
      );
    }
  }

  /// Connection settings.
  final QwenConfig config;

  /// Secret lookup; the key is read at connect time.
  final SecretsProvider secrets;

  /// Handshake deadline.
  final Duration connectTimeout;

  /// Bounded wait for the server `session.closed` acknowledgement.
  final Duration closeHandshakeTimeout;

  /// Bound on pre-`session.updated` audio.
  final int maxPendingAudioBytes;

  /// Bound of the inbound provider `event_id` deduplication cache.
  final int maxSeenServerEvents;

  final QwenWsTransportFactory _transportFactory;
  final bool _useWebProxy;

  /// Opens a Live session.
  @override
  Future<QwenRealtimeSession> connect(
    QwenSessionConfig sessionConfig,
    QwenRealtimeCallbacks callbacks,
  ) async {
    final key = secrets.lookup(SecretNames.dashscopeApiKey)?.trim();
    if (key == null || key.isEmpty) {
      throw const QwenAdapterException(
        'missing_api_key',
        'the DashScope API key is not configured; set '
            '`debug_secrets.DASHSCOPE_API_KEY` (or '
            '`providers.qwen.credential_ref`)',
      );
    }
    final serverToken = _useWebProxy
        ? secrets.lookup(SecretNames.serverApiToken)?.trim()
        : null;
    if (_useWebProxy && (serverToken == null || serverToken.isEmpty)) {
      throw const QwenAdapterException(
        'missing_server_token',
        'the aiui server API token is not configured; set '
            '`debug_secrets.AIUI_SERVER_API_TOKEN` (or the secret named by '
            '`debug.server_api_token_ref`)',
      );
    }
    final QwenWsConnectRequest request;
    try {
      request = _buildRequest(key, serverToken);
    } on StateError {
      throw const QwenAdapterException(
        'proxy_not_configured',
        'the Web build requires a provider-proxy origin',
      );
    }
    if (_useWebProxy && config.proxyUsesInsecureTransport) {
      // R6C-03 / SPEC_.md debug-CORS: the only plaintext proxy allowed is the
      // documented local development exception. It is still a
      // credential-bearing path, so warn loudly instead of silently accepting.
      callbacks.onError?.call(
        const QwenAdapterError(
          'insecure_loopback_proxy',
          'The Web provider proxy uses plaintext ws on a local development '
              'origin. Credentials are not protected in transit; use '
              'https/wss outside local development.',
        ),
      );
    }
    final transport = _transportFactory();
    try {
      await transport.connect(request, timeout: connectTimeout);
    } on QwenWsTransportException catch (error) {
      await transport.close();
      throw QwenAdapterException('transport_error', error.message);
    } on Object {
      await transport.close();
      throw const QwenAdapterException(
        'transport_error',
        'the WebSocket connection failed',
      );
    }
    final session = _QwenSession(
      config: config,
      sessionConfig: sessionConfig,
      callbacks: callbacks,
      transport: transport,
      apiKey: key,
      maxPendingAudioBytes: maxPendingAudioBytes,
      maxSeenServerEvents: maxSeenServerEvents,
      closeHandshakeTimeout: closeHandshakeTimeout,
    );
    session.start();
    return session;
  }

  QwenWsConnectRequest _buildRequest(String key, String? serverToken) {
    final upstream = config.upstreamUri;
    if (!_useWebProxy) {
      return QwenWsConnectRequest(
        url: upstream,
        headers: <String, String>{'Authorization': 'Bearer $key'},
      );
    }
    // The proxy is a transparent pipe (`aiui_proxy_contract.md` §4): the
    // browser carries the user token and the provider key as subprotocol
    // tokens. They must never reach the URL, a log or an exception.
    return QwenWsConnectRequest(
      url: config.proxyUri,
      subprotocols: <String>[
        'aiui.v1',
        'aiui.auth.${_encodeSubprotocolToken(serverToken!)}',
        'aiui.key.${_encodeSubprotocolToken(key)}',
      ],
    );
  }

  /// Encodes a credential as a base64url WebSocket subprotocol token.
  ///
  /// Padding is stripped: `=` is not a valid subprotocol token character, so a
  /// browser would reject the WebSocket constructor. The proxy accepts unpadded
  /// base64url (`={0,2}`) and base64url keeps the token free of `+` and `/`.
  static String _encodeSubprotocolToken(String value) =>
      base64UrlEncode(utf8.encode(value)).replaceAll('=', '');
}

final class _QwenSession implements QwenRealtimeSession {
  _QwenSession({
    required this.config,
    required this.sessionConfig,
    required this.callbacks,
    required this.transport,
    required this.apiKey,
    required this.maxPendingAudioBytes,
    required this.maxSeenServerEvents,
    required this.closeHandshakeTimeout,
  }) {
    // A caller may close the session before awaiting `ready`; mark the error as
    // observed so closing never produces an unhandled asynchronous error. An
    // awaiting caller still receives it.
    unawaited(
      _ready.future.then<void>(
        (_) {},
        onError: (Object error, StackTrace stackTrace) {},
      ),
    );
  }

  final QwenConfig config;
  final QwenSessionConfig sessionConfig;
  final QwenRealtimeCallbacks callbacks;
  final QwenWsTransport transport;
  final String apiKey;
  final int maxPendingAudioBytes;
  final int maxSeenServerEvents;
  final Duration closeHandshakeTimeout;
  final Completer<void> _ready = Completer<void>();
  final List<Uint8List> _pendingAudio = <Uint8List>[];
  final Set<String> _seenCalls = <String>{};
  final Set<String> _seenEvents = <String>{};
  final List<String> _seenEventOrder = <String>[];

  /// Cumulative Realtime token usage across responses of this session.
  final Map<String, num> _realtimeUsageTotals = <String, num>{};

  StreamSubscription<String>? _subscription;
  int _eventSeq = 0;
  int _pendingBytes = 0;
  bool _started = false;

  /// Logical terminal state: no further server events are processed and no
  /// further callbacks are delivered. Physical cleanup is [terminate].
  bool _closed = false;
  bool _readyDone = false;
  bool _failed = false;

  /// Proxy refusal envelope received before or after readiness, if any.
  ({String code, String message, String? details})? _proxyError;
  bool _backlogReported = false;
  bool _endReported = false;
  Completer<void>? _closeAck;
  Future<void>? _termination;
  Future<void>? _closeFuture;

  @override
  Future<void> get ready => _ready.future;

  @override
  bool get isReady => _readyDone && !_failed && !_closed;

  @override
  bool get isClosed => _closed;

  /// Starts listening and sends the initial `session.update`.
  void start() {
    if (_started) return;
    _started = true;
    _subscription = transport.messages.listen(
      _onMessage,
      onError: (Object error, StackTrace stackTrace) {
        if (_closed) return;
        if (!_readyDone) {
          unawaited(
            _terminate(
              readyError: const QwenAdapterException(
                'transport_error',
                'the WebSocket connection failed',
              ),
            ),
          );
          return;
        }
        unawaited(
          _terminate(
            error: const QwenAdapterError(
              'transport_error',
              'the WebSocket connection failed',
            ),
            endReason: 'connection_lost',
          ),
        );
      },
      onDone: () {
        if (_closed) return;
        if (!_readyDone) {
          unawaited(_terminate(readyError: _closedBeforeReadyError()));
          return;
        }
        unawaited(_terminate(endReason: 'connection_lost'));
      },
      cancelOnError: false,
    );
    _send(<String, Object?>{
      'type': 'session.update',
      'event_id': _nextEventId('update'),
      'session': _sessionUpdate(),
    });
  }

  /// The dialect-specific `session.update.session` object.
  ///
  /// Live keeps its flat duplex configuration. Realtime is
  /// OpenAI-Realtime-shaped: server VAD with an implicit response, a default
  /// voice, and the built-in ASR that produces the user transcription events.
  Map<String, Object?> _sessionUpdate() {
    final tools = <Map<String, Object?>>[
      for (final tool in sessionConfig.tools) tool.toJson(),
    ];
    return switch (config.dialect) {
      QwenDialect.live => <String, Object?>{
        'model': sessionConfig.model,
        if (sessionConfig.instructions.isNotEmpty)
          'instructions': sessionConfig.instructions,
        'modalities': const <String>['text', 'audio'],
        if (sessionConfig.voice != null) 'voice': sessionConfig.voice,
        'turn_detection': const <String, Object?>{'type': 'duplex'},
        'input_audio_format': 'pcm',
        'output_audio_format': 'pcm',
        'tools': tools,
        'delegation': const <String, Object?>{'type': 'client'},
      },
      QwenDialect.realtime => <String, Object?>{
        // The model is addressed by the URL query; the Realtime session object
        // has no `model` property (unlike Live).
        if (sessionConfig.instructions.isNotEmpty)
          'instructions': sessionConfig.instructions,
        'modalities': const <String>['text', 'audio'],
        'voice': sessionConfig.voice ?? qwenRealtimeDefaultVoice,
        'turn_detection': const <String, Object?>{
          'type': 'server_vad',
          'silence_duration_ms': 800,
          'interrupt_response': true,
          'create_response': true,
        },
        'input_audio_format': 'pcm',
        'output_audio_format': 'pcm',
        // The built-in ASR is opt-in for direct WebSocket clients; without it
        // the user transcription events are never emitted.
        'input_audio_transcription': const <String, Object?>{
          'model': 'qwen3-asr-flash-realtime',
        },
        'tools': tools,
      },
    };
  }

  @override
  void sendAudio(List<int> pcm16le) {
    if (_closed) {
      throw StateError('the Qwen session is closed');
    }
    if (pcm16le.isEmpty) return;
    final bytes = Uint8List.fromList(pcm16le);
    if (!isReady) {
      _pendingAudio.add(bytes);
      _pendingBytes += bytes.length;
      var dropped = false;
      while (_pendingBytes > maxPendingAudioBytes && _pendingAudio.isNotEmpty) {
        _pendingBytes -= _pendingAudio.removeAt(0).length;
        dropped = true;
      }
      if (_pendingBytes > maxPendingAudioBytes) _pendingBytes = 0;
      if (dropped && !_backlogReported) {
        _backlogReported = true;
        _reportError(
          'audio_backlog_overflow',
          'audio was dropped while the session configuration was pending',
        );
      }
      return;
    }
    _appendAudio(bytes);
  }

  @override
  void sendText(String text) {
    _requireReady();
    final item = <String, Object?>{
      'role': 'user',
      'type': 'message',
      'content': <Map<String, Object?>>[
        <String, Object?>{'type': 'input_text', 'text': text},
      ],
    };
    if (config.dialect == QwenDialect.live) {
      _send(<String, Object?>{
        'type': 'session.item.create',
        'event_id': _nextEventId('text'),
        'item': item,
      });
      return;
    }
    _send(<String, Object?>{
      'type': 'conversation.item.create',
      'event_id': _nextEventId('text'),
      'item': item,
    });
    // Server VAD only auto-creates responses for audio; typed text needs an
    // explicit response request.
    _send(<String, Object?>{
      'type': 'response.create',
      'event_id': _nextEventId('response'),
    });
  }

  @override
  void sendFunctionResult({required String callId, required String output}) {
    _requireReady();
    final item = <String, Object?>{
      'type': 'function_call_output',
      'call_id': callId,
      'output': output,
    };
    if (config.dialect == QwenDialect.live) {
      _send(<String, Object?>{
        'type': 'session.item.create',
        'event_id': _nextEventId('function'),
        'item': item,
      });
      return;
    }
    _send(<String, Object?>{
      'type': 'conversation.item.create',
      'event_id': _nextEventId('function'),
      'item': item,
    });
    // The function-call response has already completed; request the follow-up
    // response that consumes the tool output.
    _send(<String, Object?>{
      'type': 'response.create',
      'event_id': _nextEventId('response'),
    });
  }

  /// Injects task results/progress into the model session.
  ///
  /// Live has dedicated `session.*.append` events. Realtime has no delegation
  /// channel, so a task result is delivered as a system conversation item (the
  /// content itself is unchanged); no response is requested.
  @override
  void appendCommentary({String? delegationId, required String content}) {
    _requireReady();
    if (config.dialect == QwenDialect.realtime) {
      _sendRealtimeSystemText(content, prefix: 'commentary');
      return;
    }
    _send(<String, Object?>{
      'type': 'session.commentary.append',
      'event_id': _nextEventId('commentary'),
      'delegation_id': ?delegationId,
      'content': content,
    });
  }

  /// Appends task progress.
  ///
  /// Progress display is a Live delegation feature; the Realtime dialect has
  /// no delegation channel and no equivalent client event, so this is a no-op
  /// there (the node's task-notification path reports failures itself).
  @override
  void appendThinking({required String delegationId, required String content}) {
    _requireReady();
    if (config.dialect == QwenDialect.realtime) return;
    _send(<String, Object?>{
      'type': 'session.thinking.append',
      'event_id': _nextEventId('thinking'),
      'delegation_id': delegationId,
      'content': content,
    });
  }

  /// Appends a question requiring user input.
  ///
  /// Realtime delivers it as a system conversation item, matching
  /// [appendCommentary]; there is no delegation id in that dialect.
  @override
  void appendInstruction({
    required String delegationId,
    required String content,
  }) {
    _requireReady();
    if (config.dialect == QwenDialect.realtime) {
      _sendRealtimeSystemText(content, prefix: 'instruction');
      return;
    }
    _send(<String, Object?>{
      'type': 'session.instruction.append',
      'event_id': _nextEventId('instruction'),
      'delegation_id': delegationId,
      'content': content,
    });
  }

  /// Realtime system text as one `conversation.item.create` message.
  void _sendRealtimeSystemText(String content, {required String prefix}) {
    _send(<String, Object?>{
      'type': 'conversation.item.create',
      'event_id': _nextEventId(prefix),
      'item': <String, Object?>{
        'type': 'message',
        'role': 'system',
        'content': <Map<String, Object?>>[
          <String, Object?>{'type': 'input_text', 'text': content},
        ],
      },
    });
  }

  /// Neither dialect has a `response.cancel` client event the node should rely
  /// on; the node stops playback locally (SPEC §6.4, SPEC_.md).
  ///
  /// Realtime relies on server VAD `interrupt_response` for the remote side;
  /// locally buffered pre-ready audio is dropped so no stale utterance is sent
  /// after a barge-in.
  @override
  bool cancelResponse() {
    if (config.dialect == QwenDialect.realtime) {
      _pendingAudio.clear();
      _pendingBytes = 0;
    }
    return false;
  }

  /// Closes the session.
  ///
  /// Live performs a bounded graceful `session.close` handshake first. Realtime
  /// has no session-close client event, so the transport close is the
  /// termination. Physical cleanup is idempotent and complete (R6C-04).
  @override
  Future<void> close() => _closeFuture ??= _closeGracefully();

  Future<void> _closeGracefully() async {
    if (!_closed && isReady && config.dialect == QwenDialect.live) {
      try {
        _send(<String, Object?>{
          'type': 'session.close',
          'event_id': _nextEventId('close'),
        });
      } on Object {
        // The transport may already be failing; terminate below.
      }
      final ack = _closeAck ??= Completer<void>();
      try {
        // Do not close the socket before the server had a short chance to
        // confirm; the wait is bounded so a silent peer cannot hang shutdown.
        await ack.future.timeout(closeHandshakeTimeout);
      } on TimeoutException {
        // Bounded wait expired; the authoritative teardown follows.
      }
    }
    await _terminate(
      readyError: const QwenAdapterException(
        'session_closed',
        'the Qwen session was closed before it became ready',
      ),
      endReason: _readyDone ? 'close_requested' : null,
    );
  }

  /// Idempotent logical termination followed by physical cleanup.
  ///
  /// Sets the logical terminal state synchronously so a re-entrant event cannot
  /// restart work, completes [ready] on every path, reports closure at most
  /// once, cancels the subscription and always closes the transport.
  Future<void> _terminate({
    QwenAdapterException? readyError,
    QwenAdapterError? error,
    String? endReason,
  }) {
    final existing = _termination;
    if (existing != null) return existing;
    _closed = true;
    // Publish the termination future before running callbacks: a re-entrant
    // terminate from a callback must observe the same cleanup.
    final completer = Completer<void>();
    _termination = completer.future;
    _finishTermination(
      readyError: readyError,
      error: error,
      endReason: endReason,
    ).then(completer.complete, onError: completer.completeError);
    return completer.future;
  }

  Future<void> _finishTermination({
    QwenAdapterException? readyError,
    QwenAdapterError? error,
    String? endReason,
  }) async {
    if (!_ready.isCompleted) {
      if (!_readyDone) {
        _failed = true;
        _ready.completeError(
          readyError ??
              const QwenAdapterException(
                'session_closed',
                'the Qwen session is closed',
              ),
        );
      } else {
        _ready.complete();
      }
    }
    if (error != null) {
      _invoke(() => callbacks.onError?.call(error));
    }
    if (endReason != null) {
      _reportEnd(endReason);
    }
    final subscription = _subscription;
    _subscription = null;
    if (subscription != null) {
      try {
        await subscription.cancel();
      } on Object {
        // A cancel failure must not prevent the transport teardown.
      }
    }
    try {
      await transport.close();
    } on Object {
      // The logical terminal state is already recorded.
    }
  }

  void _completeCloseAck() {
    final ack = _closeAck;
    if (ack != null && !ack.isCompleted) ack.complete();
  }

  /// Builds the pre-ready closure error from the most specific evidence.
  ///
  /// A proxy refusal envelope names the cause; otherwise the peer close code
  /// and reason do. Both are protocol identifiers, never credentials.
  QwenAdapterException _closedBeforeReadyError() {
    const base = 'the WebSocket connection closed before the session was ready';
    final proxy = _proxyError;
    if (proxy != null) {
      final details = proxy.details == null
          ? ''
          : '; details: ${proxy.details}';
      return QwenAdapterException(
        'connection_lost',
        _redact('$base (proxy error ${proxy.code}: ${proxy.message}$details)'),
      );
    }
    final code = transport.closeCode;
    final reason = transport.closeReason?.trim();
    if (code != null || (reason != null && reason.isNotEmpty)) {
      final description = <String>[
        if (code != null) '$code',
        ?reason,
      ].join(' ');
      return QwenAdapterException(
        'connection_lost',
        _redact('$base (close $description)'),
      );
    }
    return const QwenAdapterException(
      'connection_lost',
      'the WebSocket connection closed before the session was ready',
    );
  }

  void _onMessage(String raw) {
    if (_closed) return;
    Object? decoded;
    try {
      decoded = jsonDecode(raw);
    } on FormatException {
      _reportError('invalid_server_event', 'the server sent a malformed event');
      return;
    }
    if (decoded is! Map) {
      _reportError('invalid_server_event', 'the server sent a malformed event');
      return;
    }
    final event = Map<String, Object?>.from(decoded);
    // The proxy is a transparent pipe, so its own refusal is distinguishable
    // only by the aiset error envelope. It is not a Qwen server event.
    final proxyError = event['error'];
    final proxyRefusal = event['ok'] == false && proxyError is Map;
    final type =
        _string(event['type']) ?? (proxyRefusal ? 'proxy.error' : null);
    if (type == null) return;
    _emitServerEvent(type, event);
    if (proxyRefusal) {
      _onProxyRefusal(proxyError);
      return;
    }
    if (!_rememberServerEvent(event)) return;
    if (config.dialect == QwenDialect.realtime) {
      _dispatchRealtime(type, event);
    } else {
      _dispatchLive(type, event);
    }
  }

  /// Dispatches one inbound Live-dialect event.
  void _dispatchLive(String type, Map<String, Object?> event) {
    switch (type) {
      case 'session.created':
        // The defaults are informational; configuration is confirmed by
        // session.updated.
        return;
      case 'session.updated':
        _markReady();
        return;
      case 'session.output_audio.delta':
        _onAudioDelta(event);
        return;
      case 'session.input_transcript.delta':
        _onTranscriptDelta(event, input: true);
        return;
      case 'session.output_transcript.delta':
        _onTranscriptDelta(event, input: false);
        return;
      case 'session.event':
        _onFunctionEvent(event);
        return;
      case 'session.delegation.created':
        _onDelegation(event);
        return;
      case 'session.closed':
        final reason = _string(event['reason']) ?? 'closed';
        _completeCloseAck();
        unawaited(_terminate(endReason: reason));
        return;
      case 'error':
        _onErrorEvent(event);
        return;
      case 'session.input_audio.muted':
      case 'session.input_audio.unmuted':
      case 'session.thinking.appended':
      case 'session.instructions.appended':
      case 'session.commentary.appended':
      case 'response.event':
        // Acknowledgments and backend-mode events carry no Live client-mode
        // data the Stage-1 node consumes.
        return;
      case 'session.usage.updated':
        _onUsageEvent(event);
        return;
      default:
        // Unknown server events are tolerated (SPEC §5): the protocol may add
        // fields and event types.
        return;
    }
  }

  /// Dispatches one inbound OpenAI-Realtime-shaped event.
  void _dispatchRealtime(String type, Map<String, Object?> event) {
    switch (type) {
      case 'session.created':
        // Informational; configuration is confirmed by session.updated.
        return;
      case 'session.updated':
        _markReady();
        return;
      case 'conversation.item.input_audio_transcription.delta':
        _onRealtimeInputDelta(event);
        return;
      case 'conversation.item.input_audio_transcription.completed':
        _onRealtimeInputCompleted(event);
        return;
      case 'response.created':
        _onRealtimeResponseCreated(event);
        return;
      case 'response.audio.delta':
        _onAudioDelta(event);
        return;
      case 'response.audio_transcript.delta':
        _onTranscriptDelta(event, input: false);
        return;
      case 'response.audio_transcript.done':
        _onRealtimeOutputDone(event);
        return;
      case 'response.output_item.done':
        _onRealtimeOutputItem(event);
        return;
      case 'response.done':
        _onRealtimeResponseDone(event);
        return;
      case 'error':
        _onErrorEvent(event);
        return;
      default:
        // Acknowledgment, lifecycle and future events are tolerated; the
        // callback contract only consumes the documented data events.
        return;
    }
  }

  void _markReady() {
    if (_readyDone || _closed || _failed) return;
    _readyDone = true;
    _ready.complete();
    final pending = List<Uint8List>.of(_pendingAudio);
    _pendingAudio.clear();
    _pendingBytes = 0;
    _backlogReported = false;
    for (final frame in pending) {
      _appendAudio(frame);
    }
    _invoke(callbacks.onReady);
  }

  void _appendAudio(Uint8List bytes) {
    _send(<String, Object?>{
      'type': config.dialect == QwenDialect.realtime
          ? 'input_audio_buffer.append'
          : 'session.input_audio.append',
      'event_id': _nextEventId('audio'),
      'audio': base64Encode(bytes),
    });
  }

  void _onAudioDelta(Map<String, Object?> event) {
    final delta = event['delta'];
    if (delta is! String || delta.isEmpty) return;
    Uint8List bytes;
    try {
      bytes = base64Decode(delta);
    } on FormatException {
      _reportError(
        'invalid_audio_delta',
        'the server sent an audio delta that is not valid base64',
      );
      return;
    }
    if (bytes.isEmpty || bytes.length.isOdd) {
      _reportError(
        'invalid_audio_delta',
        'the server sent an audio delta with an invalid byte length',
      );
      return;
    }
    _invoke(
      () => callbacks.onAudio?.call(
        QwenAudioChunk(
          pcm16le: bytes,
          startMs: _int(event['start_ms']) ?? 0,
          endMs: _int(event['end_ms']) ?? 0,
          eventId: _string(event['event_id']),
          responseId: _string(event['response_id']),
        ),
      ),
    );
  }

  void _onTranscriptDelta(Map<String, Object?> event, {required bool input}) {
    final delta = event['delta'];
    if (delta is! String || delta.isEmpty) return;
    final value = QwenTranscriptDelta(
      delta: delta,
      startMs: _int(event['start_ms']) ?? 0,
      endMs: _int(event['end_ms']) ?? 0,
      eventId: _string(event['event_id']),
      responseId: _string(event['response_id']),
    );
    _invoke(
      () => input
          ? callbacks.onInputTranscript?.call(value)
          : callbacks.onOutputText?.call(value),
    );
  }

  void _onFunctionEvent(Map<String, Object?> event) {
    final inner = event['event'];
    if (inner is! Map) return;
    final innerType = inner['type'];
    if (innerType != 'response.output_item.added' &&
        innerType != 'response.output_item.done') {
      return;
    }
    final item = inner['item'];
    if (item is! Map || item['type'] != 'function_call') return;
    final name = _string(item['name']);
    final callId = _string(item['call_id']);
    final arguments = _string(item['arguments']);
    if (name == null || callId == null || arguments == null) {
      _reportError(
        'invalid_function_call',
        'the server sent a function call without a name, call id or arguments',
      );
      return;
    }
    // Both `added` and `done` can arrive for one call; the node must ask the
    // router for the function exactly once.
    if (!_seenCalls.add(callId)) return;
    // The response identity may be supplied at the wrapper, inner or item
    // level; consult all of them so a barge-in can never lose it (R6C-02).
    final responseId =
        _string(event['response_id']) ??
        _string(inner['response_id']) ??
        _string(item['response_id']);
    _invoke(
      () => callbacks.onFunctionCall?.call(
        QwenFunctionCall(
          name: name,
          callId: callId,
          arguments: arguments,
          eventId: _string(event['event_id']),
          responseId: responseId,
        ),
      ),
    );
  }

  void _onDelegation(Map<String, Object?> event) {
    final delegationId = _string(event['delegation_id']);
    if (delegationId == null || delegationId.isEmpty) return;
    _invoke(
      () => callbacks.onDelegation?.call(
        QwenDelegation(
          delegationId: delegationId,
          taskId: _string(event['task_id']),
          summary: _string(event['summary']),
          eventId: _string(event['event_id']),
          responseId: _string(event['response_id']),
        ),
      ),
    );
  }

  /// Realtime ASR preview: `text` is the confirmed prefix, `stash` the pending
  /// suffix. Their concatenation is the complete current sentence preview, so
  /// it is delivered as a snapshot, not as an append delta.
  void _onRealtimeInputDelta(Map<String, Object?> event) {
    final text = _string(event['text']) ?? '';
    final stash = _string(event['stash']) ?? '';
    final preview = '$text$stash';
    if (preview.isEmpty) return;
    _invoke(
      () => callbacks.onInputTranscript?.call(
        QwenTranscriptDelta(
          delta: preview,
          startMs: 0,
          endMs: 0,
          snapshot: true,
          itemId: _string(event['item_id']),
          eventId: _string(event['event_id']),
        ),
      ),
    );
  }

  /// Realtime ASR final transcription of one user utterance.
  void _onRealtimeInputCompleted(Map<String, Object?> event) {
    _invoke(
      () => callbacks.onInputTranscriptDone?.call(
        QwenInputTranscriptFinal(
          transcript: _string(event['transcript']) ?? '',
          itemId: _string(event['item_id']),
          eventId: _string(event['event_id']),
        ),
      ),
    );
  }

  void _onRealtimeResponseCreated(Map<String, Object?> event) {
    final response = event['response'];
    final id =
        (response is Map ? _string(response['id']) : null) ??
        _string(event['response_id']);
    _invoke(() => callbacks.onResponseStarted?.call(id));
  }

  void _onRealtimeOutputDone(Map<String, Object?> event) {
    final transcript = _string(event['transcript']);
    if (transcript == null) return;
    _invoke(() => callbacks.onOutputTextDone?.call(transcript));
  }

  /// Realtime function calls are `response.output_item.done` items.
  void _onRealtimeOutputItem(Map<String, Object?> event) {
    final item = event['item'];
    if (item is! Map || item['type'] != 'function_call') return;
    final name = _string(item['name']);
    final callId = _string(item['call_id']);
    final arguments = _string(item['arguments']);
    if (name == null || callId == null || arguments == null) {
      _reportError(
        'invalid_function_call',
        'the server sent a function call without a name, call id or arguments',
      );
      return;
    }
    if (!_seenCalls.add(callId)) return;
    final responseId =
        _string(event['response_id']) ?? _string(item['response_id']);
    _invoke(
      () => callbacks.onFunctionCall?.call(
        QwenFunctionCall(
          name: name,
          callId: callId,
          arguments: arguments,
          eventId: _string(event['event_id']),
          responseId: responseId,
        ),
      ),
    );
  }

  /// `response.done`: surfaces the accumulated token usage, then the completion
  /// boundary so the node finishes the answer without waiting for its idle
  /// heuristic.
  void _onRealtimeResponseDone(Map<String, Object?> event) {
    final response = event['response'];
    String? id;
    if (response is Map) {
      id = _string(response['id']);
      _onRealtimeUsage(response['usage']);
    }
    id ??= _string(event['response_id']);
    _invoke(() => callbacks.onResponseDone?.call(id));
  }

  /// Cumulative Realtime token usage, flattened from `response.usage`.
  ///
  /// `response.done.usage` is per response, so each report is added to the
  /// session totals. The nested `*_tokens_details` objects are flattened to
  /// `input_text_tokens`, `input_audio_tokens`, `output_text_tokens` and
  /// `output_audio_tokens`.
  void _onRealtimeUsage(Object? raw) {
    if (callbacks.onUsage == null || raw is! Map) return;
    final delta = <String, num>{};
    for (final entry in raw.entries) {
      final key = '${entry.key}';
      final value = entry.value;
      if (value is num && value.isFinite) delta[key] = value;
    }
    _flattenTokenDetails(raw['input_tokens_details'], 'input', delta);
    _flattenTokenDetails(raw['output_tokens_details'], 'output', delta);
    if (delta.isEmpty) return;
    for (final entry in delta.entries) {
      _realtimeUsageTotals[entry.key] =
          (_realtimeUsageTotals[entry.key] ?? 0) + entry.value;
    }
    final totals = Map<String, num>.unmodifiable(
      Map<String, num>.of(_realtimeUsageTotals),
    );
    _invoke(() => callbacks.onUsage?.call(QwenUsageUpdate(totals)));
  }

  static void _flattenTokenDetails(
    Object? details,
    String kind,
    Map<String, num> out,
  ) {
    if (details is! Map) return;
    for (final entry in details.entries) {
      final value = entry.value;
      if (value is! num || !value.isFinite) continue;
      final name = '${entry.key}';
      final key = switch (name) {
        'text_tokens' => '${kind}_text_tokens',
        'audio_tokens' => '${kind}_audio_tokens',
        _ => '${kind}_$name',
      };
      out[key] = value;
    }
  }

  /// Surfaces one inbound event for the debug log before it is dispatched.
  void _emitServerEvent(String type, Map<String, Object?> event) {
    if (callbacks.onServerEvent == null) return;
    final audio =
        type == 'session.output_audio.delta' || type == 'response.audio.delta';
    final summary = _redact(_summarizeServerEvent(type, event));
    // Audio bodies stay elided in both variants. The untruncated variant is
    // only built when the compact summary actually truncated something, so
    // ordinary (and all audio) events pay no extra cost.
    final fullSummary = audio || !summary.contains('…(')
        ? ''
        : _redact(_summarizeServerEvent(type, event, full: true));
    _invoke(
      () => callbacks.onServerEvent?.call(
        QwenServerEvent(
          type: type,
          eventId: _string(event['event_id']),
          summary: summary,
          fullSummary: fullSummary,
          payloadBytes: audio ? _decodedBase64Length(event['delta']) : null,
        ),
      ),
    );
  }

  /// Approximate decoded byte length of a base64 [value], or `null`.
  ///
  /// Only used for coalesced diagnostics: the audio body itself is never
  /// retained. The estimate avoids decoding a payload that is already about to
  /// be decoded for playback.
  static int? _decodedBase64Length(Object? value) {
    if (value is! String || value.isEmpty) return null;
    final padding = value.endsWith('==')
        ? 2
        : value.endsWith('=')
        ? 1
        : 0;
    return (value.length ~/ 4) * 3 - padding;
  }

  /// Extracts the numeric `usage` fields of a `session.usage.updated` event.
  void _onUsageEvent(Map<String, Object?> event) {
    if (callbacks.onUsage == null) return;
    final raw = event['usage'];
    final source = raw is Map ? raw : event;
    final values = <String, num>{};
    for (final entry in source.entries) {
      final value = entry.value;
      if (value is num && value.isFinite) values['${entry.key}'] = value;
    }
    if (values.isEmpty) return;
    _invoke(
      () => callbacks.onUsage?.call(
        QwenUsageUpdate(Map<String, num>.unmodifiable(values)),
      ),
    );
  }

  /// Renders a compact, audio-elided JSON summary of [event].
  ///
  /// Base64 audio bodies are replaced by a length marker and long text is
  /// truncated, so the debug log never stores a full audio payload. With
  /// [full] the text and list limits are lifted for the "truncate long
  /// messages: off" view; audio bodies are still elided.
  static String _summarizeServerEvent(
    String type,
    Map<String, Object?> event, {
    bool full = false,
  }) {
    final sanitized = <String, Object?>{
      for (final entry in event.entries)
        entry.key: _summarizeValue(type, entry.key, entry.value, full: full),
    };
    String text;
    try {
      text = jsonEncode(sanitized);
    } on Object {
      text = sanitized.toString();
    }
    if (!full && text.length > maxServerEventSummaryLength) {
      text =
          '${text.substring(0, maxServerEventSummaryLength)}'
          '…(${text.length} chars)';
    }
    return text;
  }

  static Object? _summarizeValue(
    String type,
    String key,
    Object? value, {
    bool full = false,
  }) {
    if (value is String) {
      final audioField =
          key == 'audio' || (key == 'delta' && type.contains('audio'));
      if (audioField) return '<audio ${value.length} base64 chars>';
      if (!full && value.length > maxServerEventStringLength) {
        return '${value.substring(0, maxServerEventStringLength)}'
            '…(${value.length} chars)';
      }
      return value;
    }
    if (value is Map) {
      return <String, Object?>{
        for (final entry in value.entries)
          '${entry.key}': _summarizeValue(
            type,
            '${entry.key}',
            entry.value,
            full: full,
          ),
      };
    }
    if (value is List) {
      final items = full ? value : value.take(maxServerEventListItems).toList();
      return <Object?>[
        for (var index = 0; index < items.length; index++)
          _summarizeValue(type, '$index', items[index], full: full),
        if (!full && value.length > maxServerEventListItems)
          '…(${value.length} items)',
      ];
    }
    return value;
  }

  /// Records one proxy refusal frame (`{"ok": false, "error": {...}}`).
  ///
  /// The proxy sends this envelope once and then closes with code 1008. Before
  /// readiness it is kept for the ready error; afterwards it is reported as a
  /// non-fatal error. The frame is never dispatched as a Qwen server event.
  void _onProxyRefusal(Map<Object?, Object?> error) {
    final code = _string(error['code']) ?? 'proxy_error';
    final message =
        _string(error['message']) ?? 'the proxy refused the connection';
    final rawDetails = error['details'];
    final details =
        rawDetails is String || rawDetails is num || rawDetails is bool
        ? rawDetails.toString()
        : null;
    _proxyError = (code: code, message: message, details: details);
    if (!_readyDone) return;
    _reportError(
      code,
      details == null ? message : '$message (details: $details)',
    );
  }

  void _onErrorEvent(Map<String, Object?> event) {
    final error = event['error'];
    var code = 'server_error';
    var message = 'the service reported an error';
    if (error is Map) {
      code = _string(error['code']) ?? code;
      final text = _string(error['message']);
      if (text != null && text.isNotEmpty) message = text;
    }
    _reportError(code, _redact(message));
  }

  /// Records a provider `event_id` and reports whether the event is new.
  ///
  /// The cache is FIFO-bounded; events without an id are always processed.
  /// Re-delivery of the same server event must not duplicate a transcript,
  /// audio chunk or delegation (SPEC §5 deduplication, R6C-07).
  bool _rememberServerEvent(Map<String, Object?> event) {
    final id = _string(event['event_id']);
    if (id == null || id.isEmpty) return true;
    if (!_seenEvents.add(id)) return false;
    _seenEventOrder.add(id);
    while (_seenEventOrder.length > maxSeenServerEvents) {
      final evicted = _seenEventOrder.removeAt(0);
      _seenEvents.remove(evicted);
    }
    return true;
  }

  void _reportEnd(String reason) {
    if (_endReported) return;
    _endReported = true;
    _invoke(() => callbacks.onSessionEnded?.call(QwenSessionEnd(reason)));
  }

  void _reportError(String code, String message) {
    if (_closed) return;
    _invoke(
      () => callbacks.onError?.call(QwenAdapterError(code, _redact(message))),
    );
  }

  String _redact(String text) {
    final key = apiKey;
    if (key.isEmpty) return text;
    return text.replaceAll(key, '[redacted]');
  }

  void _requireReady() {
    if (_closed) throw StateError('the Qwen session is closed');
    if (!isReady) {
      throw StateError('the Qwen session is not ready');
    }
  }

  void _send(Map<String, Object?> event) {
    if (_closed) throw StateError('the Qwen session is closed');
    transport.send(jsonEncode(event));
  }

  void _invoke(void Function()? action) {
    if (action == null) return;
    try {
      action();
    } on Object {
      // A node callback failure must not tear down the transport; the node
      // reports its own failures as session.error.
    }
  }

  String _nextEventId(String prefix) => 'aiui_${prefix}_${++_eventSeq}';

  static String? _string(Object? value) => value is String ? value : null;

  static int? _int(Object? value) => value is num ? value.toInt() : null;
}
