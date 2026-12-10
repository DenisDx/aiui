/// The `NodeLLM` interface of model-wrapper nodes (spec_graph §4.7).
///
/// The rest of the graph talks to a model only through this interface and never
/// through model-specific knowledge, so a new model type adds a wrapper
/// implementation without changing the builder or router.
///
/// A wrapper describes itself: it accepts a read-only [NodeLLMContext] and
/// builds its codex and tool list from it. Model-specific prompt shaping and
/// tool selection live in the wrapper implementation; the shared section
/// assembly stays model-agnostic.
library;

import 'dart:convert';

import 'package:aiui_sdk/aiui_sdk.dart';

/// Media kinds a model wrapper can consume as input.
enum NodeLLMMedia {
  /// Typed text.
  text,

  /// Microphone or recorded audio.
  audio,

  /// Still images or video frames.
  image,
}

/// One initial session-log entry projected for a model wrapper.
///
/// The wrapper uses task and tool-result entries when assembling its initial
/// instructions; other kinds are ignored.
final class NodeLLMContextEntry {
  /// Creates a projected log entry.
  const NodeLLMContextEntry({
    required this.kind,
    this.taskId,
    this.callId,
    this.tool,
    this.data,
    this.isError = false,
    this.stale = false,
  });

  /// Entry kind (`task.completed`, `task.failed`, `tool.result`, ...).
  final String kind;

  /// Task id for task entries.
  final String? taskId;

  /// Tool call id for tool results.
  final String? callId;

  /// Tool name, when known.
  final String? tool;

  /// Result or error data.
  final Object? data;

  /// Whether the entry reports an error.
  final bool isError;

  /// Whether the producing call belonged to an older epoch.
  final bool stale;
}

/// The read-only context a model wrapper uses to describe itself.
///
/// It carries the neutral data the graph already knows: the base codex, memory,
/// the tools available in the registry, and the pending task notifications and
/// session-log entries the wrapper may render into its instructions.
/// Conversation history is absent because the Stage-1 model keeps its own
/// running session context.
///
/// The list fields are shallow-unmodifiable: the lists themselves reject
/// mutation, but the objects they hold (for example [ToolSpec]) may still be
/// mutable.
final class NodeLLMContext {
  /// Creates a read-only context view.
  NodeLLMContext({
    required this.baseCodex,
    List<String> memory = const <String>[],
    List<ToolSpec> availableTools = const <ToolSpec>[],
    List<ContextTaskNotification> notifications =
        const <ContextTaskNotification>[],
    List<NodeLLMContextEntry> sessionLog = const <NodeLLMContextEntry>[],
  }) : memory = List<String>.unmodifiable(memory),
       availableTools = List<ToolSpec>.unmodifiable(availableTools),
       notifications = List<ContextTaskNotification>.unmodifiable(
         notifications,
       ),
       sessionLog = List<NodeLLMContextEntry>.unmodifiable(sessionLog);

  /// The base (global) codex selected for the session.
  ///
  /// A wrapper may shape it model-specifically in [NodeLLM.buildCodex]; this is
  /// always the model-neutral starting point.
  final CodexSpec baseCodex;

  /// Memory notes rendered by the application layer.
  final List<String> memory;

  /// Tools registered in the registry, for the wrapper to choose from.
  final List<ToolSpec> availableTools;

  /// Pending task notifications from `ContextResult`.
  final List<ContextTaskNotification> notifications;

  /// Initial session-log entries from the router session.
  final List<NodeLLMContextEntry> sessionLog;
}

/// Builds the model-agnostic section of the initial instructions.
///
/// [codex] is the wrapper-built codex (its system instructions lead the text);
/// [context] supplies memory, task notifications and tool results. The result
/// is trimmed and ready to become the model's initial instructions.
String buildNodeLLMInstructions(NodeLLMContext context, CodexSpec codex) {
  final buffer = StringBuffer();
  final system = codex.systemInstructions.trim();
  if (system.isNotEmpty) buffer.write(system);

  if (context.memory.isNotEmpty) {
    _appendSection(buffer, 'Memory notes');
    for (final note in context.memory) {
      final text = note.trim();
      if (text.isNotEmpty) buffer.writeln('- $text');
    }
  }

  final taskLines = <String>[];
  final seenTasks = <String>{};
  for (final notification in context.notifications) {
    if (!seenTasks.add(notification.taskId)) continue;
    taskLines.add(
      _notificationLine(
        taskId: notification.taskId,
        tool: notification.tool,
        isError: notification.isError,
        data: notification.isError ? notification.error : notification.result,
      ),
    );
  }
  for (final entry in context.sessionLog) {
    if (entry.kind != EventKinds.taskCompleted &&
        entry.kind != EventKinds.taskFailed) {
      continue;
    }
    final taskId = entry.taskId;
    if (taskId == null || taskId.isEmpty || !seenTasks.add(taskId)) continue;
    taskLines.add(
      _notificationLine(
        taskId: taskId,
        tool: entry.tool,
        isError: entry.isError || entry.kind == EventKinds.taskFailed,
        data: entry.data,
      ),
    );
  }
  if (taskLines.isNotEmpty) {
    _appendSection(buffer, 'Task notifications');
    for (final line in taskLines) {
      buffer.writeln(line);
    }
  }

  final toolResultLines = <String>[];
  for (final entry in context.sessionLog) {
    if (entry.kind != EventKinds.toolResult) continue;
    final call = entry.callId == null ? '' : ' (call ${entry.callId})';
    final tool = entry.tool == null ? 'tool' : 'tool "${entry.tool}"';
    final stale = entry.stale ? ' [stale]' : '';
    toolResultLines.add('- $tool result$call$stale: ${_valueText(entry.data)}');
  }
  if (toolResultLines.isNotEmpty) {
    _appendSection(buffer, 'Tool results');
    for (final line in toolResultLines) {
      buffer.writeln(line);
    }
  }

  return buffer.toString().trim();
}

void _appendSection(StringBuffer buffer, String title) {
  if (buffer.isNotEmpty) buffer.writeln();
  buffer.writeln('$title:');
}

String _notificationLine({
  required String taskId,
  required String? tool,
  required bool isError,
  required Object? data,
}) {
  final owner = tool == null ? '' : ' ($tool)';
  final status = isError ? 'failed' : 'completed';
  return '- Task "$taskId"$owner $status: ${_valueText(data)}';
}

String _valueText(Object? value) {
  if (value == null) return '';
  if (value is String) return value;
  try {
    return jsonEncode(value);
  } on Object {
    return value.toString();
  }
}

/// The interface of every model-wrapper node (spec_graph §4.0, §4.7).
///
/// A model wrapper implements [Node] and describes itself: the wrapper answers
/// what it accepts and what codex and tools it wants instead of the graph
/// enumerating model types.
abstract interface class NodeLLM implements Node {
  /// Media kinds the wrapped model accepts as input.
  Set<NodeLLMMedia> get acceptedMedia;

  /// Whether the wrapped model accepts [kind] as input.
  ///
  /// Convenience for `acceptedMedia.contains(kind)` ("can you accept an
  /// image?").
  bool accepts(NodeLLMMedia kind);

  /// Builds the model-specific codex (system instructions, response style,
  /// language policy) from [context].
  ///
  /// The base codex is [NodeLLMContext.baseCodex]; a wrapper applies its own
  /// shaping here. Model-specific prompt logic never lives in the graph.
  ///
  /// Stage 1 consumes only [CodexSpec.systemInstructions]; [CodexSpec.role],
  /// [CodexSpec.responseStyle] and [CodexSpec.languagePolicy] are not
  /// transmitted to the model yet.
  CodexSpec buildCodex(NodeLLMContext context);

  /// Returns the tools this model wants offered, chosen from
  /// [NodeLLMContext.availableTools].
  ///
  /// The wrapper may filter or deduplicate the registry's tools
  /// model-specifically; wire-format conversion stays inside the wrapper.
  List<ToolSpec> buildTools(NodeLLMContext context);
}
