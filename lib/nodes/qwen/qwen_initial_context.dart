/// Canonical initial model-facing context for the Qwen node (SPEC §8, §9.3).
///
/// Stage 1 builds the context once at session start. The router stores pending
/// task notifications in both `ContextResult.notifications` and the initial
/// session-log entries; feeding both to the model would duplicate them. This
/// builder merges the two sources into ONE instructions text, deduplicated by
/// task id (reviewer finding on step 6c).
library;

import 'dart:convert';

import 'package:aiui_sdk/aiui_sdk.dart';

import 'qwen_adapter.dart';

/// One initial session-log entry, projected to the fields the model needs.
final class QwenSessionLogEntry {
  /// Creates a projected log entry.
  const QwenSessionLogEntry({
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
    this.systemInstructions,
    this.memoryNotes = const <String>[],
    this.tools = const <ToolSpec>[],
    this.notifications = const <ContextTaskNotification>[],
    this.sessionLog = const <QwenSessionLogEntry>[],
    this.contextError,
  });

  /// Selected codex instructions (SPEC §8).
  final String? systemInstructions;

  /// Memory notes rendered by the application layer.
  final List<String> memoryNotes;

  /// Enabled tool declarations.
  final List<ToolSpec> tools;

  /// Pending task notifications from `ContextResult`.
  final List<ContextTaskNotification> notifications;

  /// Initial session-log entries from the router session.
  final List<QwenSessionLogEntry> sessionLog;

  /// The context build failed; the node must not connect with an empty codex.
  final String? contextError;
}

/// The merged initial prompt.
final class QwenInitialPrompt {
  /// Creates a merged prompt.
  const QwenInitialPrompt({
    required this.instructions,
    required this.tools,
    this.warnings = const <String>[],
  });

  /// One instructions text containing the codex, memory and initial task
  /// notifications.
  final String instructions;

  /// Flat, application-validated tool declarations.
  final List<QwenToolDefinition> tools;

  /// Non-fatal declaration problems (a tool with an unserializable schema is
  /// omitted and reported, never sent incorrectly).
  final List<String> warnings;
}

/// Builds the canonical initial prompt from a context snapshot.
QwenInitialPrompt buildQwenInitialPrompt(QwenInitialContextSnapshot snapshot) {
  final buffer = StringBuffer();
  final system = snapshot.systemInstructions?.trim() ?? '';
  if (system.isNotEmpty) buffer.write(system);

  if (snapshot.memoryNotes.isNotEmpty) {
    _appendSection(buffer, 'Memory notes');
    for (final note in snapshot.memoryNotes) {
      final text = note.trim();
      if (text.isNotEmpty) buffer.writeln('- $text');
    }
  }

  final taskLines = <String>[];
  final seenTasks = <String>{};
  for (final notification in snapshot.notifications) {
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
  for (final entry in snapshot.sessionLog) {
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
  for (final entry in snapshot.sessionLog) {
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

  final tools = <QwenToolDefinition>[];
  final warnings = <String>[];
  final seenNames = <String>{};
  for (final spec in snapshot.tools) {
    if (!spec.enabled) continue;
    if (!seenNames.add(spec.name)) continue;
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

  return QwenInitialPrompt(
    instructions: buffer.toString().trim(),
    tools: tools,
    warnings: warnings,
  );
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
