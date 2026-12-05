/// Typed hook points and their immutable payloads (SPEC 11.5, 11.8).
///
/// Every hook input is an immutable object with `copyWith`, so a plugin can
/// change one parameter without losing the others and new parameters can be
/// added without breaking existing plugins (SPEC 11.5).
library;

import 'dart:async';

import 'contracts.dart';
import 'generated/packets.g.dart' show EventPacket;

/// Sentinel for an omitted `copyWith` parameter.
///
/// A private class cannot be constructed by callers, so unlike
/// `const Object()` its canonical instance can never collide with a value a
/// plugin passes explicitly (N3-03).
final class _Unset {
  const _Unset();
}

/// A typed hook point (SPEC 11.5).
///
/// The [name] is stable across SDK versions. [timeout] bounds one hook
/// invocation *including an awaited `next`*; the default is 5 seconds and can
/// be configured per point. A timeout caused by downstream work is attributed
/// downstream, not to the pass-through hook (P3-05, H3-01).
final class HookPoint<I, O> {
  /// Creates a hook point with a stable [name].
  const HookPoint(this.name, {this.timeout = const Duration(seconds: 5)})
    : assert(name != '', 'hook point name must not be empty');

  /// Stable point name, for example `context.build`.
  final String name;

  /// Timeout of one hook invocation.
  final Duration timeout;

  @override
  String toString() => 'HookPoint($name)';
}

/// A hook function: it receives the current input and the continuation.
///
/// * observe: call `next(input)` and return its result;
/// * change the input: call `next(input.copyWith(...))`;
/// * change the result: modify what `next` returns;
/// * replace completely: do not call `next` and return a result.
typedef HookFn<I, O> = FutureOr<O> Function(
  I input,
  Future<O> Function(I input) next,
);

/// Context modes of SPEC 8.
///
/// Stage 1 uses [continuousSession] because the Qwen Audio model manages its
/// own context. [turnBased] and [speculative] are defined for text models and
/// future providers; selecting another mode is configuration only and adds no
/// Stage-1 behaviour yet.
enum ContextMode {
  /// Build after the user utterance is committed (text LLM default).
  turnBased('turn_based'),

  /// Generate from a stable partial and restart on significant corrections.
  speculative('speculative'),

  /// The provider keeps its own running session (Stage 1 default).
  continuousSession('continuous_session');

  const ContextMode(this.wireName);

  /// Name used in configuration and diagnostics.
  final String wireName;
}

/// A task completion notification included in the initial context (SPEC 7.4).
///
/// The ContextBuilder consumes pending records from the task store; [state] is
/// the persisted wire name (`complete` or `error`).
final class ContextTaskNotification {
  /// Creates a task notification.
  const ContextTaskNotification({
    required this.taskId,
    required this.tool,
    required this.state,
    required this.epoch,
    required this.createdAt,
    required this.updatedAt,
    this.result,
    this.error,
  });

  /// Task id.
  final String taskId;

  /// Tool that owned the task.
  final String tool;

  /// Persisted task state (`complete` or `error`).
  final String state;

  /// Original epoch of the task call (SPEC 7.3).
  final int epoch;

  /// Creation time in milliseconds.
  final int createdAt;

  /// Completion time in milliseconds.
  final int updatedAt;

  /// Stored result on success.
  final Object? result;

  /// Error description on failure.
  final String? error;

  /// Whether this notification reports a failed task.
  bool get isError => state == 'error';

  /// Returns a copy with selected fields replaced.
  ///
  /// Pass `result: null` or `error: null` to clear the corresponding field.
  ContextTaskNotification copyWith({
    Object? result = _unset,
    Object? error = _unset,
  }) => ContextTaskNotification(
    taskId: taskId,
    tool: tool,
    state: state,
    epoch: epoch,
    createdAt: createdAt,
    updatedAt: updatedAt,
    result: identical(result, _unset) ? this.result : result,
    error: identical(error, _unset) ? this.error : error as String?,
  );

  static const _Unset _unset = _Unset();
}

/// Input of `context.build` (SPEC 8, 11.8).
final class ContextInput {
  /// Creates the build parameters.
  ContextInput({
    this.codex,
    this.systemPrompt = '',
    List<ToolSpec> tools = const <ToolSpec>[],
    List<Object?> memory = const <Object?>[],
    List<Object?> history = const <Object?>[],
    List<ContextTaskNotification> notifications =
        const <ContextTaskNotification>[],
    this.sessionId,
    this.epoch = 0,
    this.mode = ContextMode.continuousSession,
    Map<String, Object?> extra = const <String, Object?>{},
  }) : tools = List<ToolSpec>.unmodifiable(tools),
       memory = List<Object?>.unmodifiable(memory),
       history = List<Object?>.unmodifiable(history),
       notifications = List<ContextTaskNotification>.unmodifiable(
         notifications,
       ),
       extra = Map<String, Object?>.unmodifiable(extra);

  /// Selected codex, when one is configured.
  final CodexSpec? codex;

  /// System prompt assembled so far.
  final String systemPrompt;

  /// Tools to offer to the model.
  final List<ToolSpec> tools;

  /// Memory entries to include. The core fills this with memory records; the
  /// type stays opaque because the SDK cannot import the store implementation.
  final List<Object?> memory;

  /// Conversation history to include.
  final List<Object?> history;

  /// Pending task notifications consumed from the task store (SPEC 7.4).
  final List<ContextTaskNotification> notifications;

  /// Session the context is built for.
  final String? sessionId;

  /// Session epoch at build time.
  final int epoch;

  /// Context mode (SPEC 8).
  final ContextMode mode;

  /// Forward-compatible parameters not yet typed by the SDK.
  final Map<String, Object?> extra;

  static const _Unset _unset = _Unset();

  /// Returns a copy with selected parameters replaced; all others are kept.
  ///
  /// Pass `codex: null` or `sessionId: null` to clear the corresponding
  /// nullable field. Other fields are non-nullable and cannot be cleared.
  ContextInput copyWith({
    Object? codex = _unset,
    String? systemPrompt,
    List<ToolSpec>? tools,
    List<Object?>? memory,
    List<Object?>? history,
    List<ContextTaskNotification>? notifications,
    Object? sessionId = _unset,
    int? epoch,
    ContextMode? mode,
    Map<String, Object?>? extra,
  }) => ContextInput(
    codex: identical(codex, _unset) ? this.codex : codex as CodexSpec?,
    systemPrompt: systemPrompt ?? this.systemPrompt,
    tools: tools ?? this.tools,
    memory: memory ?? this.memory,
    history: history ?? this.history,
    notifications: notifications ?? this.notifications,
    sessionId: identical(sessionId, _unset)
        ? this.sessionId
        : sessionId as String?,
    epoch: epoch ?? this.epoch,
    mode: mode ?? this.mode,
    extra: extra ?? this.extra,
  );
}

/// Result of `context.build`.
///
/// The model-facing parts are separate, as SPEC 8 requires: [systemInstructions]
/// (the codex), [tools], [memory], [history] and [notifications]. [system] is
/// the final system-request text assembled from them. [userTranscript] and
/// [audioContext] are placeholders for the real transcript/audio parts that
/// arrive with the Stage-1 nodes (SPEC 15 step 6).
final class ContextResult {
  /// Creates a context result.
  ContextResult({
    required this.system,
    this.systemInstructions = '',
    List<ToolSpec> tools = const <ToolSpec>[],
    List<Object?> memory = const <Object?>[],
    List<Object?> history = const <Object?>[],
    List<ContextTaskNotification> notifications =
        const <ContextTaskNotification>[],
    this.userTranscript,
    this.audioContext,
    this.mode = ContextMode.continuousSession,
    this.selectedCodex,
    Map<String, Object?> extra = const <String, Object?>{},
  }) : tools = List<ToolSpec>.unmodifiable(tools),
       memory = List<Object?>.unmodifiable(memory),
       history = List<Object?>.unmodifiable(history),
       notifications = List<ContextTaskNotification>.unmodifiable(
         notifications,
       ),
       extra = Map<String, Object?>.unmodifiable(extra);

  /// Final system request text.
  final String system;

  /// Codex system instructions as a separate model-facing part (SPEC 8).
  final String systemInstructions;

  /// The selected codex with all its SPEC 8 metadata (role, response style,
  /// language and policy refs, kind), or `null` when no codex was selected.
  ///
  /// [systemInstructions] carries only the prompt text. A consumer that applies
  /// the codex to a model needs the full spec, so the standard assembly
  /// preserves it here and a hook that changes the codex with `copyWith`
  /// automatically updates it. The field is additive and optional.
  final CodexSpec? selectedCodex;

  /// Tools included in the request.
  final List<ToolSpec> tools;

  /// Memory entries included in the request.
  final List<Object?> memory;

  /// History included in the request.
  final List<Object?> history;

  /// Task notifications included in the initial request (SPEC 7.4).
  final List<ContextTaskNotification> notifications;

  /// User transcript part; `null` until the Stage-1 nodes populate it.
  final String? userTranscript;

  /// Audio-context part; `null` until the Stage-1 nodes populate it.
  final Object? audioContext;

  /// Context mode this result was built for (SPEC 8).
  final ContextMode mode;

  /// Forward-compatible result parameters.
  final Map<String, Object?> extra;

  static const _Unset _unset = _Unset();

  /// Returns a copy with selected parameters replaced.
  ///
  /// Pass `userTranscript: null`, `audioContext: null` or `selectedCodex: null`
  /// to clear the corresponding nullable field.
  ContextResult copyWith({
    String? system,
    String? systemInstructions,
    List<ToolSpec>? tools,
    List<Object?>? memory,
    List<Object?>? history,
    List<ContextTaskNotification>? notifications,
    Object? userTranscript = _unset,
    Object? audioContext = _unset,
    ContextMode? mode,
    Object? selectedCodex = _unset,
    Map<String, Object?>? extra,
  }) => ContextResult(
    system: system ?? this.system,
    systemInstructions: systemInstructions ?? this.systemInstructions,
    tools: tools ?? this.tools,
    memory: memory ?? this.memory,
    history: history ?? this.history,
    notifications: notifications ?? this.notifications,
    userTranscript: identical(userTranscript, _unset)
        ? this.userTranscript
        : userTranscript as String?,
    audioContext: identical(audioContext, _unset)
        ? this.audioContext
        : audioContext,
    mode: mode ?? this.mode,
    selectedCodex: identical(selectedCodex, _unset)
        ? this.selectedCodex
        : selectedCodex as CodexSpec?,
    extra: extra ?? this.extra,
  );
}

/// Input of the reserved `context.update` point (SPEC 8, 11.8).
final class ContextUpdateInput {
  /// Creates an update input.
  const ContextUpdateInput({required this.context, required this.event});

  /// Context before the update.
  final ContextResult context;

  /// Event that triggers the update.
  final EventPacket event;

  /// Returns a copy with selected fields replaced.
  ContextUpdateInput copyWith({ContextResult? context, EventPacket? event}) =>
      ContextUpdateInput(
        context: context ?? this.context,
        event: event ?? this.event,
      );
}

/// Result of the reserved `context.update` point.
final class ContextUpdateResult {
  /// Creates an update result.
  const ContextUpdateResult(this.context);

  /// Context after the update.
  final ContextResult context;

  /// Returns a copy with the context replaced.
  ContextUpdateResult copyWith({ContextResult? context}) =>
      ContextUpdateResult(context ?? this.context);
}

/// Input of `tool.beforeCall` (SPEC 11.8).
final class ToolCallInput {
  /// Creates a call input.
  const ToolCallInput({required this.call, this.sessionId});

  /// The call the model requested.
  final ToolCall call;

  /// Session that requested the call.
  final String? sessionId;

  /// Returns a copy with selected fields replaced.
  ///
  /// Pass `sessionId: null` to clear the session id.
  ToolCallInput copyWith({ToolCall? call, Object? sessionId = _unset}) =>
      ToolCallInput(
        call: call ?? this.call,
        sessionId: identical(sessionId, _unset)
            ? this.sessionId
            : sessionId as String?,
      );

  static const _Unset _unset = _Unset();
}

/// Result of `tool.beforeCall`: an allowed call or a refusal.
///
/// The type is sealed: [ToolCallAllowed] and [ToolCallRefused] are the only
/// states, so a result can never be simultaneously refused and carry a call,
/// and an allowed result can never lack one. Pattern matching with `switch`
/// is exhaustive over the two variants.
sealed class ToolCallResult {
  const ToolCallResult._();

  /// Allows [call].
  const factory ToolCallResult.allow(ToolCall call) = ToolCallAllowed;

  /// Refuses the call with an optional [reason].
  const factory ToolCallResult.refuse({String? reason}) = ToolCallRefused;

  /// The call to execute, or `null` when refused.
  ToolCall? get call;

  /// Whether the call is refused.
  bool get refused;

  /// Human-readable refusal reason, or `null`.
  String? get reason;
}

/// An allowed tool call (SPEC 11.8).
final class ToolCallAllowed extends ToolCallResult {
  /// Allows [call].
  const ToolCallAllowed(this.call) : super._();

  @override
  final ToolCall call;

  @override
  bool get refused => false;

  @override
  String? get reason => null;

  /// Returns a copy with the call replaced.
  ToolCallAllowed copyWith({ToolCall? call}) =>
      ToolCallAllowed(call ?? this.call);
}

/// A refused tool call (SPEC 11.8).
final class ToolCallRefused extends ToolCallResult {
  /// Refuses the call, optionally explaining why.
  const ToolCallRefused({this.reason}) : super._();

  @override
  ToolCall? get call => null;

  @override
  bool get refused => true;

  @override
  final String? reason;

  static const _Unset _unset = _Unset();

  /// Returns a copy with the reason replaced; pass `reason: null` to clear it.
  ToolCallRefused copyWith({Object? reason = _unset}) => ToolCallRefused(
    reason: identical(reason, _unset) ? this.reason : reason as String?,
  );
}

/// Input of `tool.afterCall`.
final class ToolResultInput {
  /// Creates a result input.
  const ToolResultInput({
    required this.call,
    required this.result,
    this.isError = false,
  });

  /// The call that produced [result].
  final ToolCall call;

  /// The raw result value.
  final Object? result;

  /// Whether the tool reported an error.
  final bool isError;

  /// Returns a copy with selected fields replaced.
  ///
  /// Pass `result: null` to clear the result value.
  ToolResultInput copyWith({
    ToolCall? call,
    Object? result = _unset,
    bool? isError,
  }) => ToolResultInput(
    call: call ?? this.call,
    result: identical(result, _unset) ? this.result : result,
    isError: isError ?? this.isError,
  );

  static const _Unset _unset = _Unset();
}

/// Result of `tool.afterCall`.
final class ToolResultOutput {
  /// Creates a result output.
  const ToolResultOutput({required this.result, this.isError = false});

  /// The possibly modified result.
  final Object? result;

  /// Whether the result is an error.
  final bool isError;

  /// Returns a copy with selected fields replaced.
  ///
  /// Pass `result: null` to clear the result value.
  ToolResultOutput copyWith({Object? result = _unset, bool? isError}) =>
      ToolResultOutput(
        result: identical(result, _unset) ? this.result : result,
        isError: isError ?? this.isError,
      );

  static const _Unset _unset = _Unset();
}

/// Input of `event.route` (SPEC 11.8).
final class EventRouteInput {
  /// Creates an event routing input.
  const EventRouteInput(this.event);

  /// The event before delivery. Audio never enters this hook.
  final EventPacket event;

  /// Returns a copy with the event replaced.
  EventRouteInput copyWith({EventPacket? event}) =>
      EventRouteInput(event ?? this.event);
}

/// Result of `event.route`.
final class EventRouteResult {
  /// Creates an event routing result.
  const EventRouteResult(this.event);

  /// The event to deliver.
  final EventPacket event;

  /// Returns a copy with the event replaced.
  EventRouteResult copyWith({EventPacket? event}) =>
      EventRouteResult(event ?? this.event);
}

/// Input of `session.start` and `session.end` (SPEC 11.8).
final class SessionLifecycleInput {
  /// Creates a session lifecycle input.
  const SessionLifecycleInput({required this.sid, required this.epoch});

  /// Session id.
  final String sid;

  /// Session epoch at the lifecycle moment.
  final int epoch;

  /// Returns a copy with selected fields replaced.
  SessionLifecycleInput copyWith({String? sid, int? epoch}) =>
      SessionLifecycleInput(sid: sid ?? this.sid, epoch: epoch ?? this.epoch);
}

/// An immutable set of design tokens (SPEC 16.3).
final class ThemeTokens {
  /// Creates a token set.
  ThemeTokens(Map<String, Object?> values)
    : values = Map<String, Object?>.unmodifiable(values);

  /// Token names and values.
  final Map<String, Object?> values;

  /// Returns the token value for [name], or `null` when absent.
  Object? operator [](String name) => values[name];

  /// Returns a copy with [values] merged over the existing tokens.
  ThemeTokens merge(Map<String, Object?> values) =>
      ThemeTokens(<String, Object?>{...this.values, ...values});

  /// Returns a copy with one token replaced.
  ThemeTokens withToken(String name, Object? value) =>
      ThemeTokens(<String, Object?>{...values, name: value});
}

/// Brightness a theme is resolved for (SPEC 16.3).
enum ThemeBrightness {
  /// Light palette.
  light,

  /// Dark palette.
  dark,
}

/// Input of `ui.theme` (SPEC 16.3).
final class ThemeInput {
  /// Creates a theme input.
  const ThemeInput({required this.tokens, required this.brightness});

  /// Tokens after configuration and presets were applied.
  final ThemeTokens tokens;

  /// Brightness being resolved.
  final ThemeBrightness brightness;

  /// Returns a copy with selected fields replaced.
  ThemeInput copyWith({ThemeTokens? tokens, ThemeBrightness? brightness}) =>
      ThemeInput(
        tokens: tokens ?? this.tokens,
        brightness: brightness ?? this.brightness,
      );
}

/// Result of `ui.theme`.
final class ThemeResult {
  /// Creates a theme result.
  const ThemeResult({required this.tokens});

  /// Final tokens.
  final ThemeTokens tokens;

  /// Returns a copy with the tokens replaced.
  ThemeResult copyWith({ThemeTokens? tokens}) =>
      ThemeResult(tokens: tokens ?? this.tokens);
}

/// Resolves design tokens into the final token set for one brightness
/// (SPEC §16.3, §11.8 `ThemeProvider`).
///
/// The core standard implementation runs the `ui.theme` hook last. A plugin
/// may replace this service with [AiuiRegistry.overrideService] to change the
/// resolution mechanism itself (for deeper branding than a preset or the hook);
/// the presentation layer obtains the provider from the registry and never
/// constructs one directly (PLG-08). The SDK keeps the contract Flutter-free:
/// [tokens] are the same opaque token map the `ui.theme` hook receives.
abstract interface class ThemeProvider {
  /// Resolves [tokens] for [brightness] and returns the final token set.
  Future<ThemeTokens> resolve(ThemeTokens tokens, ThemeBrightness brightness);
}

/// The hook points available in SDK API version 1 (SPEC 11.8).
abstract final class HookPoints {
  /// Final assembly of the initial context (SPEC 8).
  static const HookPoint<ContextInput, ContextResult> contextBuild =
      HookPoint<ContextInput, ContextResult>('context.build');

  /// Context update; reserved in v1.
  static const HookPoint<ContextUpdateInput, ContextUpdateResult>
  contextUpdate = HookPoint<ContextUpdateInput, ContextUpdateResult>(
    'context.update',
  );

  /// Before a tool call is executed: inspect, modify or refuse it.
  static const HookPoint<ToolCallInput, ToolCallResult> toolBeforeCall =
      HookPoint<ToolCallInput, ToolCallResult>('tool.beforeCall');

  /// After a tool call: modify its result.
  static const HookPoint<ToolResultInput, ToolResultOutput> toolAfterCall =
      HookPoint<ToolResultInput, ToolResultOutput>('tool.afterCall');

  /// Before an event is delivered; audio is never routed through hooks.
  static const HookPoint<EventRouteInput, EventRouteResult> eventRoute =
      HookPoint<EventRouteInput, EventRouteResult>('event.route');

  /// Session start.
  static const HookPoint<SessionLifecycleInput, void> sessionStart =
      HookPoint<SessionLifecycleInput, void>('session.start');

  /// Session end.
  static const HookPoint<SessionLifecycleInput, void> sessionEnd =
      HookPoint<SessionLifecycleInput, void>('session.end');

  /// Programmatic theme adjustment after configuration (SPEC 16.3).
  static const HookPoint<ThemeInput, ThemeResult> uiTheme =
      HookPoint<ThemeInput, ThemeResult>('ui.theme');
}
