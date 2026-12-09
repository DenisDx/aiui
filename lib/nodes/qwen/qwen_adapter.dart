/// Protocol-agnostic Qwen voice adapter contract (SPEC §9.3, step 6c).
///
/// The node talks to a [QwenRealtimeAdapter] and never to a wire protocol. The
/// adapter implementation ([QwenLiveAdapter]) speaks both provider dialects
/// selected by the configuration's dialect:
///
/// * Live (`/api-ws/v1/live`, `session.*` events) — duplex, no response
///   boundaries and no final transcripts;
/// * Realtime (`/api-ws/v1/realtime`, OpenAI-Realtime-shaped events) —
///   `server_vad`, `response.*` boundaries, token usage and built-in ASR.
///
/// Both dialects return the same callbacks. Response-boundary and final
/// transcript callbacks are only delivered by Realtime; a consumer must keep
/// its local heuristics for Live. [QwenRealtimeSession.cancelResponse] reports
/// whether the dialect has a native cancellation event (neither does; the node
/// stops playback locally).
library;

/// One flat function declaration sent in `session.update.session.tools`.
///
/// The Live dialect uses `{type, name, description, parameters}`; it is not
/// the nested OpenAI `{type: "function", function: {...}}` shape.
final class QwenToolDefinition {
  /// Creates a tool declaration.
  const QwenToolDefinition({
    required this.name,
    required this.description,
    this.parameters = const <String, Object?>{},
  });

  /// Function name as registered in the router.
  final String name;

  /// Model-facing description.
  final String description;

  /// JSON Schema of the arguments.
  final Map<String, Object?> parameters;

  /// Serializes to the flat Live tool shape.
  Map<String, Object?> toJson() => <String, Object?>{
    'type': 'function',
    'name': name,
    'description': description,
    'parameters': parameters.isEmpty
        ? const <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{},
          }
        : parameters,
  };
}

/// Model-facing configuration sent once through `session.update`.
final class QwenSessionConfig {
  /// Creates a session configuration.
  const QwenSessionConfig({
    required this.model,
    this.instructions = '',
    this.tools = const <QwenToolDefinition>[],
    this.voice,
  }) : assert(model != '');

  /// Frontend speech model (`session.model`).
  final String model;

  /// Codex, memory and initial notifications merged into one instructions
  /// text (the only initial system channel of the Live dialect).
  final String instructions;

  /// Enabled tool declarations.
  final List<QwenToolDefinition> tools;

  /// Optional voice id.
  final String? voice;
}

/// One 24 kHz PCM16LE mono chunk of the model's voice answer.
final class QwenAudioChunk {
  /// Creates an audio chunk.
  const QwenAudioChunk({
    required this.pcm16le,
    required this.startMs,
    required this.endMs,
    this.eventId,
    this.responseId,
  });

  /// Raw 24 kHz mono PCM16LE bytes.
  final List<int> pcm16le;

  /// Start position on the session timeline (server value).
  final int startMs;

  /// End position on the session timeline (server value).
  final int endMs;

  /// Provider `event_id` of the originating server event, when present.
  final String? eventId;

  /// Provider `response_id` of the originating server event, when present.
  final String? responseId;
}

/// One transcript delta with its session-timeline interval.
///
/// [snapshot] distinguishes the two provider styles. Live sends append deltas:
/// each [delta] extends the transcript stream. Realtime ASR sends snapshots:
/// [delta] is the complete current preview of the utterance (`text` + `stash`)
/// and replaces the previous preview instead of extending it.
final class QwenTranscriptDelta {
  /// Creates a transcript delta.
  const QwenTranscriptDelta({
    required this.delta,
    required this.startMs,
    required this.endMs,
    this.eventId,
    this.responseId,
    this.itemId,
    this.snapshot = false,
  });

  /// Incremental text returned by the service, or the complete current preview
  /// when [snapshot] is `true`.
  final String delta;

  /// Start position on the session timeline.
  final int startMs;

  /// End position on the session timeline.
  final int endMs;

  /// Provider `event_id` of the originating server event, when present.
  final String? eventId;

  /// Provider `response_id` of the originating server event, when present.
  final String? responseId;

  /// Provider `conversation.item.id` of the transcription item, when present.
  ///
  /// Realtime ASR reuses the item id for every delta and the final event of one
  /// utterance; the node uses it to detect a new utterance and to ignore a
  /// duplicate final.
  final String? itemId;

  /// Whether [delta] is the complete current preview instead of an increment.
  final bool snapshot;
}

/// Final user transcription reported by
/// `conversation.item.input_audio_transcription.completed` (Realtime).
final class QwenInputTranscriptFinal {
  /// Creates a final input transcription.
  const QwenInputTranscriptFinal({
    required this.transcript,
    this.itemId,
    this.eventId,
  });

  /// Recognized text of the whole utterance.
  final String transcript;

  /// Provider `conversation.item.id`, when present.
  final String? itemId;

  /// Provider `event_id` of the completed event, when present.
  final String? eventId;
}

/// A frontend function call requested by the model.
final class QwenFunctionCall {
  /// Creates a function call.
  const QwenFunctionCall({
    required this.name,
    required this.callId,
    required this.arguments,
    this.eventId,
    this.responseId,
  });

  /// Function name as sent by the model.
  final String name;

  /// Provider call id used to correlate the result.
  final String callId;

  /// Arguments as a JSON string, exactly as sent by the model.
  final String arguments;

  /// Provider `event_id` of the wrapping `session.event`, when present.
  final String? eventId;

  /// Provider `response_id` carried by the event, when present.
  ///
  /// The Live dialect exposes the response identity only on `session.event`
  /// (`response.output_item.*`). It is preserved so the node can reject calls
  /// that belong to a cancelled response even after a new-utterance heuristic
  /// has cleared the general output suppression (SPEC §6.4).
  final String? responseId;
}

/// A task delegation created by the frontend model.
final class QwenDelegation {
  /// Creates a delegation description.
  const QwenDelegation({
    required this.delegationId,
    this.taskId,
    this.summary,
    this.eventId,
    this.responseId,
  });

  /// Id required when returning the task result.
  final String delegationId;

  /// Optional task id (equal to [delegationId] in the documented example).
  final String? taskId;

  /// Display summary of the delegated task.
  final String? summary;

  /// Provider `event_id` of the originating server event, when present.
  final String? eventId;

  /// Provider `response_id` of the originating server event, when present.
  final String? responseId;
}

/// The service closed the session.
final class QwenSessionEnd {
  /// Creates a session-end description.
  const QwenSessionEnd(this.reason);

  /// Service reason (`close_requested`, `expired`, `connection_lost`, ...).
  final String reason;
}

/// One inbound server event, summarized for the debug event log.
///
/// [summary] is a compact JSON rendering of the event with audio payloads
/// replaced by length markers, so a diagnostic view never stores full base64.
///
/// High-rate events may be coalesced by a consumer (the `qwen_live_sound_llm` node
/// aggregates 50 Hz audio deltas); [repeatCount] and [payloadBytes] then
/// describe how many wire events the single entry represents.
final class QwenServerEvent {
  /// Creates a summarized server event.
  const QwenServerEvent({
    required this.type,
    this.eventId,
    this.summary = '',
    this.fullSummary = '',
    this.repeatCount = 1,
    this.payloadBytes,
  }) : assert(repeatCount > 0);

  /// Wire event type (for example `session.output_transcript.delta`).
  final String type;

  /// Provider `event_id`, when the event carries one.
  ///
  /// For a coalesced entry this is the most recent represented `event_id`.
  final String? eventId;

  /// Compact, audio-elided payload summary.
  ///
  /// Empty for a coalesced entry: its size is carried by [payloadBytes].
  final String summary;

  /// Untruncated variant of [summary], for the "truncate long messages: off"
  /// view. It is still audio-elided and secret-redacted; empty when it would be
  /// identical to [summary] (coalesced entries never carry one).
  final String fullSummary;

  /// Number of wire events represented by this entry.
  ///
  /// A single inbound event has `1`; a coalesced entry lists the count.
  final int repeatCount;

  /// Approximate decoded size of an elided binary payload, in bytes.
  ///
  /// Set by the adapter for audio deltas and accumulated by a coalescing
  /// consumer; `null` when the event has no binary payload.
  final int? payloadBytes;
}

/// One usage report.
///
/// Live reports `{"seconds": N}` (cumulative session time, no tokens).
/// Realtime reports per-response token counts from `response.done.response.
/// usage`; the adapter accumulates them across responses and flattens the
/// nested details into numeric fields:
///
/// * `total_tokens`, `input_tokens`, `output_tokens`;
/// * `input_text_tokens`, `input_audio_tokens`;
/// * `output_text_tokens`, `output_audio_tokens`.
///
/// [values] keeps the generic numeric map so a server that later adds a counter
/// is surfaced without a protocol change.
final class QwenUsageUpdate {
  /// Creates a usage report.
  const QwenUsageUpdate(this.values);

  /// Numeric usage values from the server.
  final Map<String, num> values;

  /// Cumulative total tokens reported by the Realtime dialect, if any.
  int? get totalTokens => values['total_tokens']?.toInt();

  /// Cumulative input tokens reported by the Realtime dialect, if any.
  int? get inputTokens => values['input_tokens']?.toInt();

  /// Cumulative output tokens reported by the Realtime dialect, if any.
  int? get outputTokens => values['output_tokens']?.toInt();
}

/// A non-fatal adapter failure.
///
/// [message] is always secret-free: the adapter never embeds the API key, the
/// authorization header or the proxy token in an error.
final class QwenAdapterError {
  /// Creates an adapter error.
  const QwenAdapterError(this.code, this.message);

  /// Stable machine-readable code.
  final String code;

  /// Human-readable, secret-free description.
  final String message;
}

/// An adapter failure that prevents a session from being established.
final class QwenAdapterException implements Exception {
  /// Creates an exception.
  const QwenAdapterException(this.code, this.message);

  /// Stable machine-readable code.
  final String code;

  /// Secret-free description.
  final String message;

  @override
  String toString() => 'Qwen adapter error ($code): $message';
}

/// Callbacks delivered by an adapter session.
///
/// The node owns the translation to aiui events; an adapter never emits aiui
/// packets and never knows the node.
final class QwenRealtimeCallbacks {
  /// Creates a callback set.
  const QwenRealtimeCallbacks({
    this.onReady,
    this.onAudio,
    this.onInputTranscript,
    this.onInputTranscriptDone,
    this.onOutputText,
    this.onOutputTextDone,
    this.onFunctionCall,
    this.onDelegation,
    this.onSessionEnded,
    this.onError,
    this.onServerEvent,
    this.onUsage,
    this.onResponseStarted,
    this.onResponseDone,
  });

  /// The session configuration took effect; audio may flow.
  final void Function()? onReady;

  /// A chunk of 24 kHz voice output.
  final void Function(QwenAudioChunk chunk)? onAudio;

  /// A user transcript delta or preview.
  final void Function(QwenTranscriptDelta delta)? onInputTranscript;

  /// The final user transcription (Realtime only).
  final void Function(QwenInputTranscriptFinal transcript)?
  onInputTranscriptDone;

  /// An answer subtitle delta.
  final void Function(QwenTranscriptDelta delta)? onOutputText;

  /// The complete answer transcript (Realtime only).
  ///
  /// Delivered by `response.audio_transcript.done` before the response
  /// completes, so the node can replace the accumulated deltas.
  final void Function(String transcript)? onOutputTextDone;

  /// The model requested a frontend function.
  final void Function(QwenFunctionCall call)? onFunctionCall;

  /// The frontend model delegated a task to the application (Live only).
  final void Function(QwenDelegation delegation)? onDelegation;

  /// The service closed the session.
  final void Function(QwenSessionEnd end)? onSessionEnded;

  /// A non-fatal error after the session was established.
  final void Function(QwenAdapterError error)? onError;

  /// Every inbound server event, summarized for diagnostics.
  final void Function(QwenServerEvent event)? onServerEvent;

  /// A usage report (`session.usage.updated` or `response.done.usage`).
  final void Function(QwenUsageUpdate usage)? onUsage;

  /// A response started (`response.created`, Realtime only).
  ///
  /// [responseId] is the provider `response.id` when the event supplied it.
  final void Function(String? responseId)? onResponseStarted;

  /// A response completed (`response.done`, Realtime only).
  ///
  /// [responseId] is the provider `response.id` when the event supplied it.
  final void Function(String? responseId)? onResponseDone;
}

/// Creates a live Qwen session.
abstract interface class QwenRealtimeAdapter {
  /// Opens a session with [config] and delivers events to [callbacks].
  ///
  /// Completes after the transport handshake. Configuration confirmation
  /// (`session.updated`) is reported through [QwenRealtimeCallbacks.onReady]
  /// and [QwenRealtimeSession.ready]. Throws [QwenAdapterException] when the
  /// connection cannot be established.
  Future<QwenRealtimeSession> connect(
    QwenSessionConfig config,
    QwenRealtimeCallbacks callbacks,
  );
}

/// One established model session.
abstract interface class QwenRealtimeSession {
  /// Completes when `session.updated` was received.
  Future<void> get ready;

  /// Whether the session configuration took effect.
  bool get isReady;

  /// Whether the service has closed the session.
  bool get isClosed;

  /// Sends one 16 kHz mono PCM16LE frame.
  ///
  /// Frames received before [ready] are buffered by the adapter (bounded) and
  /// flushed after `session.updated`.
  void sendAudio(List<int> pcm16le);

  /// Sends typed user text (`session.item.create` with a user message).
  void sendText(String text);

  /// Returns a frontend function result.
  ///
  /// [callId] is the provider call id and must be preserved verbatim.
  void sendFunctionResult({required String callId, required String output});

  /// Appends a task result or text (`session.commentary.append`).
  void appendCommentary({String? delegationId, required String content});

  /// Appends task progress (`session.thinking.append`).
  void appendThinking({required String delegationId, required String content});

  /// Appends a question requiring user input
  /// (`session.instruction.append`).
  void appendInstruction({
    required String delegationId,
    required String content,
  });

  /// Asks the service to cancel the current response when the dialect supports
  /// it. Returns `false` for the Live dialect, which has no cancellation event;
  /// the node still stops playback locally (SPEC §6.4).
  bool cancelResponse();

  /// Closes the session and releases the transport.
  Future<void> close();
}
