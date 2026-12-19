/// Chat presentation state and typed commands (SPEC §17.1, SEP-01).
///
/// The model adapts the runtime's typed packets to immutable view state and
/// exposes user intentions as typed commands ([sendText], [attach], [cancel],
/// [respondConfirmation]). It contains no widget, network, audio, agent-loop or
/// permission logic: widgets read this model and call its commands.
library;

import 'dart:async';

import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter/foundation.dart';

import 'chat_backend.dart';

/// Kinds of entries in the dialog view.
enum ChatItemKind {
  /// Text the user typed or an attachment-only user message.
  userMessage,

  /// An assistant answer, streaming or final.
  assistantMessage,

  /// A user speech transcript (partial or final).
  transcript,

  /// Tool progress or result.
  toolStatus,

  /// A long-running task.
  task,

  /// A tool call awaiting the user's decision.
  confirmation,

  /// A session error.
  error,

  /// A display-only note pinned to the top of the conversation.
  note,
}

/// One immutable dialog entry.
sealed class ChatItem {
  /// Creates an entry with a stable [id] and a [createdAt] timestamp.
  const ChatItem({
    required this.id,
    required this.kind,
    required this.createdAt,
  });

  /// Stable id used as a list key.
  final String id;

  /// Entry kind for view selection.
  final ChatItemKind kind;

  /// When the entry was created.
  final DateTime createdAt;
}

/// A message from the user.
final class ChatUserMessageItem extends ChatItem {
  /// Creates a user message.
  const ChatUserMessageItem({
    required super.id,
    required super.createdAt,
    required this.text,
    this.attachments = const <Attachment>[],
    this.fileNames = const <String>[],
  }) : super(kind: ChatItemKind.userMessage);

  /// Message text.
  final String text;

  /// Wire attachments carried with the message.
  final List<Attachment> attachments;

  /// Display names of [attachments], parallel to the wire list when known.
  final List<String> fileNames;
}

/// A model answer.
final class ChatAssistantMessageItem extends ChatItem {
  /// Creates an assistant message.
  const ChatAssistantMessageItem({
    required super.id,
    required super.createdAt,
    required this.text,
    this.complete = false,
    this.cancelled = false,
  }) : super(kind: ChatItemKind.assistantMessage);

  /// Answer text received so far.
  final String text;

  /// Whether the producer marked the answer final.
  final bool complete;

  /// Whether the response was cancelled (barge-in or stop button).
  final bool cancelled;

  /// Returns a copy with selected fields replaced.
  ChatAssistantMessageItem copyWith({
    String? text,
    bool? complete,
    bool? cancelled,
  }) => ChatAssistantMessageItem(
    id: id,
    createdAt: createdAt,
    text: text ?? this.text,
    complete: complete ?? this.complete,
    cancelled: cancelled ?? this.cancelled,
  );
}

/// A partial or final user speech transcript.
final class ChatTranscriptItem extends ChatItem {
  /// Creates a transcript entry.
  const ChatTranscriptItem({
    required super.id,
    required super.createdAt,
    required this.text,
    this.isFinal = false,
  }) : super(kind: ChatItemKind.transcript);

  /// Transcribed text.
  final String text;

  /// Whether this is the final transcript of the segment.
  final bool isFinal;

  /// Returns a copy with selected fields replaced.
  ChatTranscriptItem copyWith({String? text, bool? isFinal}) =>
      ChatTranscriptItem(
        id: id,
        createdAt: createdAt,
        text: text ?? this.text,
        isFinal: isFinal ?? this.isFinal,
      );
}

/// Tool progress or result shown in the dialog.
final class ChatToolStatusItem extends ChatItem {
  /// Creates a tool status entry.
  const ChatToolStatusItem({
    required super.id,
    required super.createdAt,
    required this.tool,
    required this.state,
    this.callId,
    this.text,
    this.isError = false,
  }) : super(kind: ChatItemKind.toolStatus);

  /// Tool name.
  final String tool;

  /// Runtime state (`started`, `running`, `awaiting_confirmation`,
  /// `complete`, `cancelled`, `error`).
  final String state;

  /// Tool call id when present.
  final String? callId;

  /// Optional human-readable detail (for example the tool description).
  final String? text;

  /// Whether the state represents a failure.
  final bool isError;

  /// Returns a copy with selected fields replaced.
  ChatToolStatusItem copyWith({String? state, String? text, bool? isError}) =>
      ChatToolStatusItem(
        id: id,
        createdAt: createdAt,
        tool: tool,
        state: state ?? this.state,
        callId: callId,
        text: text ?? this.text,
        isError: isError ?? this.isError,
      );
}

/// A long-running task entry.
final class ChatTaskItem extends ChatItem {
  /// Creates a task entry.
  const ChatTaskItem({
    required super.id,
    required super.createdAt,
    required this.taskId,
    required this.state,
    this.tool,
  }) : super(kind: ChatItemKind.task);

  /// Task id assigned by the router.
  final String taskId;

  /// Task state (`started`, `completed`, `failed`).
  final String state;

  /// Tool that created the task.
  final String? tool;

  /// Returns a copy with selected fields replaced.
  ChatTaskItem copyWith({String? state, String? tool}) => ChatTaskItem(
    id: id,
    createdAt: createdAt,
    taskId: taskId,
    state: state ?? this.state,
    tool: tool ?? this.tool,
  );
}

/// A dangerous tool call awaiting the user's decision.
final class ChatConfirmationItem extends ChatItem {
  /// Creates a confirmation entry.
  const ChatConfirmationItem({
    required super.id,
    required super.createdAt,
    required this.callId,
    required this.tool,
    required this.target,
    this.resolved = false,
  }) : super(kind: ChatItemKind.confirmation);

  /// Tool call id used to answer.
  final String callId;

  /// Tool name.
  final String tool;

  /// Exact action the user is confirming.
  final String target;

  /// Whether the user already answered.
  final bool resolved;

  /// Returns a copy with the resolved flag replaced.
  ChatConfirmationItem copyWith({bool? resolved}) => ChatConfirmationItem(
    id: id,
    createdAt: createdAt,
    callId: callId,
    tool: tool,
    target: target,
    resolved: resolved ?? this.resolved,
  );
}

/// A display-only note shown in the dialog and pinned at the top.
final class ChatNoteItem extends ChatItem {
  /// Creates a note entry.
  const ChatNoteItem({
    required super.id,
    required super.createdAt,
    required this.text,
  }) : super(kind: ChatItemKind.note);

  /// Note text.
  final String text;
}

/// A session error shown in the dialog.
final class ChatErrorItem extends ChatItem {
  /// Creates an error entry.
  const ChatErrorItem({
    required super.id,
    required super.createdAt,
    required this.code,
    required this.text,
  }) : super(kind: ChatItemKind.error);

  /// Stable error code from the runtime.
  final String code;

  /// Human-readable error summary.
  final String text;
}

/// A confirmation the user still has to answer.
final class PendingChatConfirmation {
  /// Creates a pending confirmation snapshot.
  const PendingChatConfirmation({
    required this.callId,
    required this.tool,
    required this.target,
  });

  /// Tool call id used to answer.
  final String callId;

  /// Tool name.
  final String tool;

  /// Exact action being confirmed.
  final String target;
}

/// An attachment staged for the next message.
final class StagedAttachment {
  /// Creates a staged attachment.
  const StagedAttachment({
    required this.id,
    required this.name,
    required this.attachment,
  });

  /// Stable staged id.
  final String id;

  /// Display name of the picked file.
  final String name;

  /// Wire attachment built from the picked file.
  final Attachment attachment;
}

/// Presentation model of the chat page.
///
/// Immutable view state is published through [ChangeNotifier]; user actions are
/// typed commands delegated to [ChatCommandSink]. [preparedEvents] seed the
/// model for prepared-state demos and tests without a microphone or model
/// connection (SPEC §13).
final class ChatPresentationModel extends ChangeNotifier {
  /// Creates the model over [backend] and applies [preparedEvents] first.
  ChatPresentationModel({
    required ChatBackend backend,
    Iterable<EventPacket> preparedEvents = const <EventPacket>[],
  }) : _backend = backend {
    for (final event in preparedEvents) {
      _apply(event);
    }
    _subscription = backend.displayEvents.listen(_apply);
  }

  final ChatBackend _backend;
  final List<ChatItem> _items = <ChatItem>[];
  final List<StagedAttachment> _staged = <StagedAttachment>[];
  final List<PendingChatConfirmation> _pending = <PendingChatConfirmation>[];
  final Map<String, int> _assistantIndex = <String, int>{};
  final Map<String, int> _transcriptIndex = <String, int>{};
  final Map<String, int> _toolIndex = <String, int>{};
  final Map<String, int> _taskIndex = <String, int>{};

  late final StreamSubscription<EventPacket> _subscription;
  int _created = 0;
  int _stagedCounter = 0;
  String? _activeResponseId;
  bool _streaming = false;

  /// Dialog entries in display order.
  List<ChatItem> get items => List<ChatItem>.unmodifiable(_items);

  /// The most recent note, pinned above the conversation; `null` when none.
  ChatNoteItem? get pinnedNote {
    for (final item in _items.reversed) {
      if (item is ChatNoteItem) return item;
    }
    return null;
  }

  /// Attachments staged for the next message.
  List<StagedAttachment> get stagedAttachments =>
      List<StagedAttachment>.unmodifiable(_staged);

  /// The confirmation the UI must ask about, or `null`.
  PendingChatConfirmation? get pendingConfirmation =>
      _pending.isEmpty ? null : _pending.first;

  /// Whether an assistant response is currently streaming (stop is useful).
  bool get isResponseStreaming => _streaming;

  /// Sends [text], carrying the staged attachments inside `text.input`.
  ///
  /// With empty text and staged attachments, each attachment is emitted as
  /// `attachment.added` instead (SPEC §5). A fully empty message is ignored.
  void sendText(String text) {
    final trimmed = text.trim();
    final staged = List<StagedAttachment>.of(_staged);
    if (trimmed.isEmpty && staged.isEmpty) return;
    if (trimmed.isEmpty) {
      final sent = <StagedAttachment>[];
      for (final entry in staged) {
        if (_backend.attach(entry.attachment)) sent.add(entry);
      }
      if (sent.isEmpty) return;
      _staged.removeWhere(sent.contains);
      _add(
        ChatUserMessageItem(
          id: _nextId('user'),
          createdAt: _now(),
          text: '',
          attachments: <Attachment>[for (final e in sent) e.attachment],
          fileNames: <String>[for (final e in sent) e.name],
        ),
      );
      notifyListeners();
      return;
    }
    final attachments = <Attachment>[for (final e in staged) e.attachment];
    if (!_backend.sendText(trimmed, attachments: attachments)) return;
    _staged.removeWhere(staged.contains);
    _add(
      ChatUserMessageItem(
        id: _nextId('user'),
        createdAt: _now(),
        text: trimmed,
        attachments: attachments,
        fileNames: <String>[for (final e in staged) e.name],
      ),
    );
    notifyListeners();
  }

  /// Stages [file] for the next message (a local view action, not a wire send).
  StagedAttachment attach(PickedFile file) {
    final id = 'staged-${++_stagedCounter}';
    final staged = StagedAttachment(
      id: id,
      name: file.name,
      attachment: attachmentFromPickedFile(id, file),
    );
    _staged.add(staged);
    notifyListeners();
    return staged;
  }

  /// Removes a staged attachment before it is sent.
  void removeStaged(String stagedId) {
    final before = _staged.length;
    _staged.removeWhere((entry) => entry.id == stagedId);
    if (_staged.length != before) notifyListeners();
  }

  /// Issues the `cancel` command (stop button / barge-in request).
  void cancel() {
    if (!_backend.cancel()) return;
    _streaming = false;
    notifyListeners();
  }

  /// Answers the confirmation [callId]; returns whether it was accepted.
  bool respondConfirmation(String callId, {required bool allow}) {
    if (!_backend.respondConfirmation(callId, allow: allow)) return false;
    final pendingIndex = _pending.indexWhere((p) => p.callId == callId);
    if (pendingIndex >= 0) _pending.removeAt(pendingIndex);
    final itemIndex = _items.indexWhere(
      (item) => item is ChatConfirmationItem && item.callId == callId,
    );
    if (itemIndex >= 0) {
      final item = _items[itemIndex] as ChatConfirmationItem;
      _items[itemIndex] = item.copyWith(resolved: true);
    }
    notifyListeners();
    return true;
  }

  /// Applies one runtime event to the view state.
  void _apply(EventPacket event) {
    final payload = event.payload ?? const <String, Object?>{};
    switch (event.kind) {
      case EventKinds.textInput:
        _add(
          ChatUserMessageItem(
            id: _nextId('user'),
            createdAt: _now(),
            text: _stringValue(payload['text']),
            attachments: event.attachments ?? const <Attachment>[],
          ),
        );
      case EventKinds.textDelta:
        _applyAssistantDelta(event, payload);
      case EventKinds.textFinal:
        _applyAssistantFinal(event, payload);
      case EventKinds.textNote:
        _add(
          ChatNoteItem(
            id: _nextId('note'),
            createdAt: _now(),
            text: _stringValue(payload['text']),
          ),
        );
      case EventKinds.responseStarted:
        _streaming = true;
        _activeResponseId = event.responseId;
      case EventKinds.responseCompleted:
      case EventKinds.responseCancelled:
        _markResponseFinished(
          event,
          cancelled: event.kind == EventKinds.responseCancelled,
        );
      case EventKinds.transcriptPartial:
        _applyTranscript(event, payload, isFinal: false);
      case EventKinds.transcriptFinal:
        _applyTranscript(event, payload, isFinal: true);
      case EventKinds.toolStatus:
        _applyToolStatus(event, payload);
      case EventKinds.toolResult:
        _applyToolResult(event, payload);
      case EventKinds.taskStarted:
        _applyTask(event, payload, state: 'started');
      case EventKinds.taskProgress:
        _applyTask(event, payload, state: 'progress');
      case EventKinds.taskCompleted:
        _applyTask(event, payload, state: 'completed');
      case EventKinds.taskFailed:
        _applyTask(event, payload, state: 'failed');
      case EventKinds.confirmationRequired:
        _applyConfirmation(event, payload);
      case EventKinds.sessionError:
        _add(
          ChatErrorItem(
            id: _nextId('error'),
            createdAt: _now(),
            code: _stringValue(payload['code'], fallback: 'session_error'),
            text: _stringValue(
              payload['text'] ?? payload['message'],
              fallback: 'session error',
            ),
          ),
        );
      default:
        // Unknown or non-display events are ignored (SPEC §5 tolerance).
        return;
    }
    notifyListeners();
  }

  void _applyAssistantDelta(EventPacket event, Map<String, Object?> payload) {
    final text = _stringValue(payload['text']);
    final key = _responseKey(event);
    final index = _assistantIndex[key];
    if (index == null) {
      _assistantIndex[key] = _items.length;
      _add(
        ChatAssistantMessageItem(
          id: _nextId('assistant'),
          createdAt: _now(),
          text: text,
          complete: event.finalValue ?? false,
        ),
      );
    } else {
      final item = _items[index] as ChatAssistantMessageItem;
      _items[index] = item.copyWith(text: item.text + text);
    }
    _streaming = true;
    _activeResponseId = event.responseId;
  }

  void _applyAssistantFinal(EventPacket event, Map<String, Object?> payload) {
    final text = _stringValue(payload['text']);
    final key = _responseKey(event);
    final index = _assistantIndex[key];
    if (index == null) {
      _assistantIndex[key] = _items.length;
      _add(
        ChatAssistantMessageItem(
          id: _nextId('assistant'),
          createdAt: _now(),
          text: text,
          complete: true,
        ),
      );
    } else {
      final item = _items[index] as ChatAssistantMessageItem;
      _items[index] = item.copyWith(
        text: text.isEmpty ? item.text : text,
        complete: true,
      );
    }
    _markResponseFinished(event, cancelled: false);
  }

  void _markResponseFinished(EventPacket event, {required bool cancelled}) {
    final key = _responseKey(event);
    final index = _assistantIndex[key];
    if (index != null) {
      final item = _items[index] as ChatAssistantMessageItem;
      if (cancelled) {
        _items[index] = item.copyWith(cancelled: true, complete: false);
      }
    }
    if (_activeResponseId == null ||
        event.responseId == null ||
        event.responseId == _activeResponseId) {
      _streaming = false;
      _activeResponseId = null;
    }
  }

  void _applyTranscript(
    EventPacket event,
    Map<String, Object?> payload, {
    required bool isFinal,
  }) {
    final text = _stringValue(payload['text']);
    final key =
        event.segmentId ??
        event.turnId ??
        event.eventId ??
        'transcript-default';
    final index = _transcriptIndex[key];
    if (index == null) {
      _transcriptIndex[key] = _items.length;
      _add(
        ChatTranscriptItem(
          id: _nextId('transcript'),
          createdAt: _now(),
          text: text,
          isFinal: isFinal,
        ),
      );
    } else {
      final item = _items[index] as ChatTranscriptItem;
      _items[index] = item.copyWith(
        text: text.isEmpty ? item.text : text,
        isFinal: isFinal,
      );
    }
  }

  void _applyToolStatus(EventPacket event, Map<String, Object?> payload) {
    final tool = _stringValue(payload['tool'], fallback: 'tool');
    final state = _stringValue(payload['state'], fallback: 'running');
    final key = _stringValue(payload['call_id'], fallback: tool);
    final index = _toolIndex[key];
    if (index == null) {
      _toolIndex[key] = _items.length;
      _add(
        ChatToolStatusItem(
          id: _nextId('tool'),
          createdAt: _now(),
          tool: tool,
          state: state,
          callId: _optionalString(payload['call_id']),
          text: _optionalString(payload['description']),
          isError: state == 'error',
        ),
      );
    } else {
      final item = _items[index] as ChatToolStatusItem;
      _items[index] = item.copyWith(
        state: state,
        text: _optionalString(payload['description']) ?? item.text,
        isError: state == 'error',
      );
    }
  }

  void _applyToolResult(EventPacket event, Map<String, Object?> payload) {
    final error = payload['error'];
    final callId = _optionalString(payload['call_id']);
    final key = callId ?? _stringValue(payload['tool'], fallback: 'tool');
    final index = _toolIndex[key];
    final state = error == null ? 'complete' : 'error';
    if (index == null) {
      _toolIndex[key] = _items.length;
      _add(
        ChatToolStatusItem(
          id: _nextId('tool'),
          createdAt: _now(),
          tool: _stringValue(payload['tool'], fallback: 'tool'),
          state: state,
          callId: callId,
          isError: error != null,
        ),
      );
    } else {
      final item = _items[index] as ChatToolStatusItem;
      _items[index] = item.copyWith(state: state, isError: error != null);
    }
  }

  void _applyTask(
    EventPacket event,
    Map<String, Object?> payload, {
    required String state,
  }) {
    final taskId = _stringValue(
      payload['task_id'],
      fallback: event.eventId ?? '',
    );
    if (taskId.isEmpty) return;
    final index = _taskIndex[taskId];
    if (index == null) {
      _taskIndex[taskId] = _items.length;
      _add(
        ChatTaskItem(
          id: _nextId('task'),
          createdAt: _now(),
          taskId: taskId,
          state: state,
          tool: _optionalString(payload['tool']),
        ),
      );
    } else {
      final item = _items[index] as ChatTaskItem;
      _items[index] = item.copyWith(
        state: state,
        tool: _optionalString(payload['tool']) ?? item.tool,
      );
    }
  }

  void _applyConfirmation(EventPacket event, Map<String, Object?> payload) {
    final callId = _optionalString(payload['call_id']);
    if (callId == null || callId.isEmpty) return;
    if (_items.any(
      (item) => item is ChatConfirmationItem && item.callId == callId,
    )) {
      return;
    }
    final tool = _stringValue(payload['tool'], fallback: 'tool');
    final target = _stringValue(payload['target'], fallback: tool);
    _add(
      ChatConfirmationItem(
        id: _nextId('confirmation'),
        createdAt: _now(),
        callId: callId,
        tool: tool,
        target: target,
      ),
    );
    _pending.add(
      PendingChatConfirmation(callId: callId, tool: tool, target: target),
    );
  }

  void _add(ChatItem item) => _items.add(item);

  String _responseKey(EventPacket event) =>
      event.responseId ?? event.segmentId ?? 'response-default';

  String _nextId(String prefix) => '$prefix-${++_created}';

  DateTime _now() => DateTime.now();

  /// Clears the displayed conversation when a fresh connection starts.
  ///
  /// The server restarts its per-connection transcript `segment_id` counter on
  /// reconnect, so the index maps must be cleared too or a new transcript
  /// would merge into a stale item (the "transcript in the wrong place" bug).
  /// Hang-up deliberately does NOT clear, so the history stays visible.
  void clearConversation() {
    _items.clear();
    _transcriptIndex.clear();
    _assistantIndex.clear();
    _toolIndex.clear();
    _taskIndex.clear();
    _activeResponseId = null;
    _streaming = false;
    notifyListeners();
  }

  @override
  void dispose() {
    unawaited(_subscription.cancel());
    super.dispose();
  }
}

String _stringValue(Object? value, {String fallback = ''}) =>
    value is String && value.isNotEmpty ? value : fallback;

String? _optionalString(Object? value) =>
    value is String && value.isNotEmpty ? value : null;
