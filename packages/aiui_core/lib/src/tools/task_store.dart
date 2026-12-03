/// Task records and the task store contract (SPEC 7.4).
///
/// A task is a long-running tool call whose result is stored and survives an
/// application restart. This file defines the contract and the in-memory
/// implementation used until the persistent platform store lands (SPEC 15
/// steps 4b/8). The artifact store is a separate, later component and is not
/// merged with this one (SPEC 7.4).
library;

/// State of a task (SPEC 7.4).
enum TaskState {
  /// Created but not started yet.
  newTask('new'),

  /// Running.
  running('running'),

  /// Finished successfully.
  complete('complete'),

  /// Failed or was cancelled.
  error('error');

  const TaskState(this.wireName);

  /// Name used in persistence and events.
  final String wireName;
}

/// One task record.
final class TaskRecord {
  /// Creates a task record.
  const TaskRecord({
    required this.taskId,
    required this.tool,
    required this.state,
    required this.createdAt,
    required this.updatedAt,
    this.parent,
    this.sid,
    this.result,
    this.error,
    this.archived = false,
    this.notificationPending = false,
  });

  /// Opaque task id, returned to the model immediately.
  final String taskId;

  /// Tool that owns the task.
  final String tool;

  /// Current state.
  final TaskState state;

  /// Creation time in milliseconds.
  final int createdAt;

  /// Last state change in milliseconds.
  final int updatedAt;

  /// Parent task id, when this task is a child (SPEC 7.4).
  ///
  /// A task without a parent notifies the ContextBuilder of its session on
  /// completion; a child task does not.
  final String? parent;

  /// Session that requested the task.
  final String? sid;

  /// Stored result on success.
  final Object? result;

  /// Error description on failure.
  final String? error;

  /// Whether the ContextBuilder consumed the result (SPEC 7.4).
  final bool archived;

  /// Whether the completion notification still has to reach the ContextBuilder
  /// (SPEC 7.4). Cleared by [TaskStore.markNotificationDelivered].
  final bool notificationPending;

  static const _Unset _unset = _Unset();

  /// Returns a copy with selected fields replaced.
  ///
  /// Pass `parent: null`, `sid: null`, `result: null` or `error: null` to clear
  /// the field.
  TaskRecord copyWith({
    TaskState? state,
    int? updatedAt,
    Object? parent = _unset,
    Object? sid = _unset,
    Object? result = _unset,
    Object? error = _unset,
    bool? archived,
    bool? notificationPending,
  }) => TaskRecord(
    taskId: taskId,
    tool: tool,
    state: state ?? this.state,
    createdAt: createdAt,
    updatedAt: updatedAt ?? this.updatedAt,
    parent: identical(parent, _unset) ? this.parent : parent as String?,
    sid: identical(sid, _unset) ? this.sid : sid as String?,
    result: identical(result, _unset) ? this.result : result,
    error: identical(error, _unset) ? this.error : error as String?,
    archived: archived ?? this.archived,
    notificationPending: notificationPending ?? this.notificationPending,
  );
}

/// Sentinel for an omitted `copyWith` parameter.
final class _Unset {
  const _Unset();
}

/// Persistent task store contract (SPEC 7.4, 11.7).
///
/// The store is an application-scope replaceable service. The interface is
/// asynchronous because the persistent platform adapter (SPEC 15 step 4b)
/// performs I/O; [InMemoryTaskStore] is the Stage 1 development implementation.
///
/// **Errors are explicit.** A failing [save] or [find] is propagated to the
/// caller. The task runtime turns a failed running-record save into a
/// correlated `tool.result` error (the model is never left unresolved) and a
/// failed completion save into the `task.failed` path (step4a-review C4-02).
///
/// Lifecycle: call [init] once before the first use; [flush] completes pending
/// writes before shutdown. Both are no-ops for the in-memory store.
abstract interface class TaskStore {
  /// Initializes the backing storage. Safe to await more than once.
  Future<void> init();

  /// Inserts or replaces [record] by task id.
  Future<void> save(TaskRecord record);

  /// Returns the record with [taskId], or `null`.
  Future<TaskRecord?> find(String taskId);

  /// All records, in insertion order.
  Future<List<TaskRecord>> records();

  /// Completed or failed tasks whose notification is still pending, optionally
  /// filtered by [sid] (SPEC 7.4).
  Future<List<TaskRecord>> pendingNotifications({String? sid});

  /// Marks a task archived when its result was consumed by the ContextBuilder.
  ///
  /// Returns `false` when the task is unknown.
  Future<bool> markArchived(String taskId);

  /// Clears the pending-notification flag after the ContextBuilder consumed
  /// the completion notice. Returns `false` when the task is unknown.
  Future<bool> markNotificationDelivered(String taskId);

  /// Completes pending writes. Safe to call when nothing is pending.
  Future<void> flush();
}

/// In-memory [TaskStore] used until the persistent store lands (SPEC 15 4b/8).
final class InMemoryTaskStore implements TaskStore {
  final Map<String, TaskRecord> _records = <String, TaskRecord>{};

  @override
  Future<void> init() async {}

  @override
  Future<void> save(TaskRecord record) async {
    _records[record.taskId] = record;
  }

  @override
  Future<TaskRecord?> find(String taskId) async => _records[taskId];

  @override
  Future<List<TaskRecord>> records() async =>
      List<TaskRecord>.unmodifiable(_records.values);

  @override
  Future<List<TaskRecord>> pendingNotifications({String? sid}) async =>
      List<TaskRecord>.unmodifiable(
        _records.values.where(
          (record) =>
              record.notificationPending &&
              !record.archived &&
              (sid == null || record.sid == sid),
        ),
      );

  @override
  Future<bool> markArchived(String taskId) async {
    final record = _records[taskId];
    if (record == null) return false;
    _records[taskId] = record.copyWith(
      archived: true,
      notificationPending: false,
    );
    return true;
  }

  @override
  Future<bool> markNotificationDelivered(String taskId) async {
    final record = _records[taskId];
    if (record == null) return false;
    _records[taskId] = record.copyWith(notificationPending: false);
    return true;
  }

  @override
  Future<void> flush() async {}
}
