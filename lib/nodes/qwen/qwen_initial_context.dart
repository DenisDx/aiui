/// Canonical initial model-facing context for the Qwen node (SPEC §8, §9.3).
///
/// Stage 1 builds the context once at session start. The router stores pending
/// task notifications in both `ContextResult.notifications` and the initial
/// session-log entries; feeding both to the model would duplicate them. The
/// shared instruction assembly [buildNodeLLMInstructions] merges the two sources
/// into ONE instructions text, deduplicated by task id.
///
/// The memory / task-notification / tool-result sections are model-agnostic and
/// live in `node_llm.dart`. The Qwen-specific codex and tool shaping comes from
/// `NodeQwenLiveSoundLLM.buildCodex` / `buildTools` through the [NodeLLM]
/// interface; [buildQwenInitialSession] turns that description into the Qwen
/// wire config.
library;

import 'dart:convert';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../node_llm.dart';
import 'qwen_adapter.dart';

/// Historical Qwen-facing name for the shared session-log entry type.
typedef QwenSessionLogEntry = NodeLLMContextEntry;

/// Loads the session context used for the initial `session.update`.
///
/// Implementations read the router session by [sid]; the node never imports the
/// router. The bootstrap provider maps `ContextResult` and the session log into
/// this neutral snapshot.
typedef QwenSessionContextProvider =
    Future<QwenInitialContextSnapshot> Function(String sid);

/// A snapshot of the session context at Qwen connection time.
final class QwenInitialContextSnapshot {
  /// Creates a snapshot.
  const QwenInitialContextSnapshot({
    this.baseCodex = const CodexSpec(id: 'base', systemInstructions: ''),
    this.memoryNotes = const <String>[],
    this.tools = const <ToolSpec>[],
    this.notifications = const <ContextTaskNotification>[],
    this.sessionLog = const <NodeLLMContextEntry>[],
    this.contextError,
  });

  /// The base codex selected for the session (SPEC §8).
  final CodexSpec baseCodex;

  /// Memory notes rendered by the application layer.
  final List<String> memoryNotes;

  /// Enabled tool declarations.
  final List<ToolSpec> tools;

  /// Pending task notifications from `ContextResult`.
  final List<ContextTaskNotification> notifications;

  /// Initial session-log entries from the router session.
  final List<NodeLLMContextEntry> sessionLog;

  /// The context build failed; the node must not connect with an empty codex.
  final String? contextError;

  /// Returns the read-only view handed to the model wrapper.
  NodeLLMContext toContext() => NodeLLMContext(
    baseCodex: baseCodex,
    memory: memoryNotes,
    availableTools: tools,
    notifications: notifications,
    sessionLog: sessionLog,
  );
}

/// The Qwen wire config assembled from a wrapper's self-description.
final class QwenInitialSession {
  /// Creates an assembled initial session config.
  const QwenInitialSession({
    required this.config,
    this.warnings = const <String>[],
  });

  /// The `session.update` configuration passed to the adapter.
  final QwenSessionConfig config;

  /// Non-fatal declaration problems (a tool with an unserializable schema is
  /// omitted and reported, never sent incorrectly).
  final List<String> warnings;
}

/// Builds the initial Qwen `session.update` config from [wrapper]'s
/// self-description of [context].
///
/// [wrapper] supplies the model-specific codex and tool list; the instructions
/// assembly is model-agnostic. Each selected tool is converted to the flat Live
/// wire shape, and an unserializable parameter schema is omitted with a warning.
QwenInitialSession buildQwenInitialSession(
  NodeLLM wrapper,
  NodeLLMContext context, {
  required String model,
  String? voice,
}) {
  final codex = wrapper.buildCodex(context);
  final instructions = buildNodeLLMInstructions(context, codex);
  final tools = <QwenToolDefinition>[];
  final warnings = <String>[];
  for (final spec in wrapper.buildTools(context)) {
    final parameters = _jsonCompatibleMap(spec.parameters);
    if (parameters == null) {
      warnings.add(
        'tool "${spec.name}" was omitted: its parameter schema is not '
        'JSON-serializable',
      );
      continue;
    }
    tools.add(
      QwenToolDefinition(
        name: spec.name,
        description: spec.description,
        parameters: parameters,
      ),
    );
  }
  return QwenInitialSession(
    config: QwenSessionConfig(
      model: model,
      instructions: instructions,
      tools: tools,
      voice: voice,
    ),
    warnings: warnings,
  );
}

/// Returns a JSON-round-tripped copy of [value], or `null` when it cannot be
/// serialized to JSON (the Qwen wire format requires flat JSON parameters).
Map<String, Object?>? _jsonCompatibleMap(Map<String, Object?> value) {
  try {
    final encoded = jsonEncode(value);
    final decoded = jsonDecode(encoded);
    if (decoded is Map) {
      return Map<String, Object?>.from(decoded);
    }
    return null;
  } on Object {
    return null;
  }
}
