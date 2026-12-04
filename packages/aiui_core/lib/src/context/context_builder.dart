/// Session-scoped context assembly (SPEC 8, SPEC 15 step 5).
///
/// [ContextBuilder] is the session-scoped replaceable service of SPEC 11.7:
/// one instance per session, created by the router through the registry and
/// disposed with the session (PLG-09). Stage 1 implements the initial context
/// only (SPEC §8, decision 4): [buildInitial] runs once at session start and
/// assembles the codex, the enabled tool declarations and the memory records.
/// [update] and [compress] exist so the interface is stable from the beginning;
/// invoking them in Stage 1 fails explicitly with [UnsupportedError] because the
/// Qwen Audio model manages its own context. The `context.update` hook point
/// remains reserved.
///
/// Task notifications are consumed from the [TaskStore] during the build: they
/// are part of the initial request. The router acknowledges the records only
/// after the initial context and the session log are finalized, with one atomic
/// [TaskStore.markArchived] per record (SPEC 7.4). Later tool results and task
/// notifications are appended to the session log; the initial part is never
/// rebuilt (cache preservation).
library;

import 'package:aiui_sdk/aiui_sdk.dart';

import '../memory/memory_store.dart';
import '../tools/task_store.dart';
import '../tools/tool_registry.dart';

/// Supplies the codex selected for a new session (SPEC 8).
///
/// Stage 1 has no aiset-backed codex configuration yet (SPEC 15 step 8); the
/// bootstrap injects [DefaultCodexProvider]. The seam exists so the settings
/// layer can select a user or plugin codex without changing the ContextBuilder.
abstract interface class CodexProvider {
  /// Returns the codex for a new session.
  CodexSpec codex();
}

/// The Stage-1 default assistant codex.
///
/// It is a documented placeholder, not final product content: the codex will be
/// selected from the aiset configuration and plugin registrations at SPEC 15
/// step 8. The instructions are English-only because Stage 1 content is
/// English-only (SPEC 1.5 decision 20); the UI language policy is a separate
/// setting.
const CodexSpec defaultAssistantCodex = CodexSpec(
  id: 'default_assistant',
  version: '1',
  systemInstructions:
      'You are aiui, a helpful voice assistant. Answer naturally and '
      'concisely. Use the provided tools when they are needed, and say when a '
      'request cannot be completed.',
  role: 'assistant',
  responseStyle: 'concise_spoken',
  languagePolicy: 'follow_user_language',
  toolPolicyRef: 'default',
  contextPolicyRef: 'continuous_session',
  kind: CodexKind.assistant,
);

/// Returns [defaultAssistantCodex] (the bootstrap default).
final class DefaultCodexProvider implements CodexProvider {
  /// Creates the default provider.
  const DefaultCodexProvider();

  @override
  CodexSpec codex() => defaultAssistantCodex;
}

/// Session context assembly contract (SPEC 8, 11.7).
///
/// The router creates one instance per session through the registry, so a
/// plugin `overrideService<ContextBuilder>` replaces the standard builder per
/// session. [buildInitial] is invoked once at session start; [update] and
/// [compress] are reserved in Stage 1 and must fail explicitly when called.
abstract interface class ContextBuilder implements AiuiDisposable {
  /// Context mode this builder works in (SPEC 8).
  ContextMode get mode;

  /// The initial context, or `null` before [buildInitial] completed.
  ContextResult? get current;

  /// Whether [buildInitial] completed.
  bool get isInitialized;

  /// Builds the initial system request for the session.
  ///
  /// [epoch] is the session epoch at build time and is carried as hook
  /// metadata. Calling it a second time throws [StateError]: Stage 1 builds
  /// exactly once (A-14).
  Future<ContextResult> buildInitial({int epoch = 0});

  /// Reserved context update (SPEC 8, 11.8 `context.update`).
  ///
  /// Not implemented in Stage 1 and fails explicitly with [UnsupportedError].
  Future<ContextResult> update(ContextResult context, EventPacket event);

  /// Reserved context compression (SPEC 8).
  ///
  /// Not implemented in Stage 1 and fails explicitly with [UnsupportedError].
  Future<ContextResult> compress(ContextResult context);
}

/// Standard [ContextBuilder] implementation (SPEC 8, decision 4).
final class ContextBuilderImpl implements ContextBuilder {
  /// Creates a builder for session [sid].
  ///
  /// [hooks] runs the `context.build` chain so a plugin can change the codex
  /// with `copyWith` or replace the result completely. [memoryEnabled] is
  /// injected by the settings seam; Stage 1 defaults to `true` (memory is on
  /// unless the configuration turns it off). [mode] defaults to
  /// [ContextMode.continuousSession], the Stage-1 mode.
  ContextBuilderImpl({
    required this._hooks,
    required String sid,
    required this._toolRegistry,
    required this._taskStore,
    required this._memoryStore,
    CodexProvider? codexProvider,
    this._memoryEnabled = true,
    this._mode = ContextMode.continuousSession,
  }) : _sid = sid,
       _codexProvider = codexProvider ?? const DefaultCodexProvider() {
    if (sid.isEmpty) {
      throw ArgumentError.value(sid, 'sid', 'session id must not be empty');
    }
  }

  final AiuiRegistryImpl _hooks;
  final String _sid;
  final ToolRegistry _toolRegistry;
  final TaskStore _taskStore;
  final MemoryStore _memoryStore;
  final CodexProvider _codexProvider;
  final bool _memoryEnabled;
  final ContextMode _mode;

  ContextResult? _current;
  bool _started = false;
  bool _disposed = false;

  @override
  ContextMode get mode => _mode;

  @override
  ContextResult? get current => _current;

  @override
  bool get isInitialized => _current != null;

  /// Whether the session scope disposed this builder.
  bool get isDisposed => _disposed;

  /// Builds the codex + enabled tools + memory + pending task notifications.
  ///
  /// The `context.build` hook runs with `sid` and [epoch] metadata. A hook
  /// error or timeout is reported by the registry and the chain continues
  /// (PLG-07). When a plugin replaces the codex field with `copyWith`, the
  /// standard function still assembles tools, memory and notifications, and the
  /// full selected codex is carried in [ContextResult.selectedCodex].
  ///
  /// This method does not acknowledge consumed notifications. The router
  /// finalizes the session log and only then archives the records that reached
  /// the final result, so a crash or a later failure leaves them pending for
  /// the next session instead of losing a completion (R5-01).
  @override
  Future<ContextResult> buildInitial({int epoch = 0}) async {
    if (_disposed) {
      throw StateError(
        'the ContextBuilder of session "$_sid" is disposed; the initial '
        'context cannot be built',
      );
    }
    if (_started) {
      throw StateError(
        'the initial context of session "$_sid" was already built; Stage 1 '
        'builds it exactly once (A-14)',
      );
    }
    _started = true;

    final codex = _codexProvider.codex();
    final tools = _toolRegistry.specs;
    final memory = _memoryEnabled
        ? List<Object?>.unmodifiable(await _memoryStore.records())
        : const <Object?>[];
    final pending = await _taskStore.pendingNotifications(sid: _sid);
    final notifications = List<ContextTaskNotification>.unmodifiable(
      pending.map(_notificationOf),
    );

    final input = ContextInput(
      codex: codex,
      systemPrompt: codex.systemInstructions,
      tools: tools,
      memory: memory,
      notifications: notifications,
      sessionId: _sid,
      epoch: epoch,
      mode: _mode,
    );
    final result = await _hooks.runHook(
      HookPoints.contextBuild,
      input,
      (current) => _standardBuild(current, codex),
      sid: _sid,
      epoch: epoch,
    );

    // Consumption is acknowledged by the router after the session log is
    // finalized; a plugin that drops a notification therefore leaves it pending
    // for the next session (R5-01). `pending` is still read so the hook input
    // reflects the durable notification state at build time.
    if (_disposed) {
      throw StateError(
        'the ContextBuilder of session "$_sid" was disposed while its initial '
        'context was being built',
      );
    }
    _current = result;
    return result;
  }

  /// Reserved in Stage 1: fails explicitly instead of simulating an update.
  @override
  Future<ContextResult> update(ContextResult context, EventPacket event) {
    throw UnsupportedError(
      'ContextBuilder.update is reserved in Stage 1: the Qwen Audio model '
      'manages its own context (SPEC §8, decision 4); the context.update hook '
      'is not invoked',
    );
  }

  /// Reserved in Stage 1: fails explicitly instead of simulating compression.
  @override
  Future<ContextResult> compress(ContextResult context) {
    throw UnsupportedError(
      'ContextBuilder.compress is reserved in Stage 1: the Qwen Audio model '
      'manages its own context (SPEC §8, decision 4)',
    );
  }

  /// Marks the builder disposed; the session scope calls this on close.
  @override
  void dispose() {
    _disposed = true;
  }

  ContextResult _standardBuild(ContextInput input, CodexSpec initialCodex) {
    final instructions = input.codex?.systemInstructions ?? '';
    final prompt = input.systemPrompt;
    // A plugin that changed only the codex with copyWith leaves systemPrompt at
    // the original codex text; reflect the new codex instead of the stale copy.
    final system = prompt.isEmpty || prompt == initialCodex.systemInstructions
        ? instructions
        : prompt;
    return ContextResult(
      system: system,
      systemInstructions: instructions,
      tools: input.tools,
      memory: input.memory,
      history: input.history,
      notifications: input.notifications,
      mode: input.mode,
      selectedCodex: input.codex,
    );
  }

  ContextTaskNotification _notificationOf(TaskRecord record) =>
      ContextTaskNotification(
        taskId: record.taskId,
        tool: record.tool,
        state: record.state.wireName,
        epoch: record.epoch,
        createdAt: record.createdAt,
        updatedAt: record.updatedAt,
        result: record.result,
        error: record.error,
      );
}
