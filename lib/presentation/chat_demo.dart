/// Prepared-state chat demo (SPEC §13 UI testability).
///
/// A fake dialog backend and page that exercise the whole presentation layer
/// with prepared messages, statuses and a pending confirmation, and no
/// microphone or model connection. Text is answered by a scripted fake model
/// node seam, so the demo is interactive without the `qwenaudio` node
/// (SPEC §15 step 6c).
library;

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';

// The app keeps flutter/material for aiset_flutter type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../nodes/local_chat_node.dart';
import 'chat_backend.dart';
import 'chat_page.dart';
import 'chat_presentation_model.dart';
import 'l10n/l10n.dart';

/// A scripted stand-in for the model node used by the demo and tests.
///
/// Commands are handled by a real [LocalChatNode] (so `src` stamping and
/// confirmation ownership are exercised), while the "model" side turns
/// `text.input` into `text.delta`/`text.final` and answers `cancel` with
/// `response.cancelled`. No network or model is involved.
final class ChatDemoBackend implements ChatBackend {
  ChatDemoBackend._(this._node, this._session, this.initialEvents);

  /// Creates the demo backend with a prepared conversation in [l10n].
  factory ChatDemoBackend.prepared({AppLocalizations? l10n}) {
    final strings = l10n ?? lookupAppLocalizations(const Locale('en'));
    late ChatDemoBackend backend;
    final node = LocalChatNode(id: 'chat');
    node.bindHost(_DemoNodeHost((event) => backend._handleCommand(event)));
    backend = ChatDemoBackend._(node, _DemoSession(), _preparedEvents(strings));
    backend._l10n = strings;
    node.bindSession(backend._session);
    for (final event in backend.initialEvents) {
      unawaited(node.onPacket(event, backend._session));
    }
    return backend;
  }

  late AppLocalizations _l10n;
  final LocalChatNode _node;
  final _DemoSession _session;

  /// Events that seed the prepared conversation.
  final List<EventPacket> initialEvents;

  int _responses = 0;
  int _seq = 0;
  String? _activeResponse;

  @override
  Stream<EventPacket> get displayEvents => _node.displayEvents;

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) =>
      _node.sendText(text, attachments: attachments);

  @override
  bool attach(Attachment attachment) => _node.attach(attachment);

  @override
  bool cancel() => _node.cancel();

  @override
  bool respondConfirmation(String callId, {required bool allow}) =>
      _node.respondConfirmation(callId, allow: allow);

  /// Closes the display stream.
  void dispose() => _node.dispose();

  void _handleCommand(EventPacket command) {
    switch (command.kind) {
      case EventKinds.textInput:
        final text = command.payload?['text'];
        final answer = text is String && text.isNotEmpty
            ? _l10n.demoAnswer(text)
            : _l10n.demoAnswerEmpty;
        final responseId = 'demo-response-${++_responses}';
        _activeResponse = responseId;
        _later(() {
          _deliver(EventKinds.responseStarted, responseId: responseId);
          _deliver(
            EventKinds.textDelta,
            responseId: responseId,
            payload: <String, Object?>{'text': answer},
          );
          _deliver(
            EventKinds.textFinal,
            responseId: responseId,
            payload: <String, Object?>{'text': answer},
          );
          _deliver(EventKinds.responseCompleted, responseId: responseId);
        });
      case EventKinds.attachmentAdded:
        final attachments = command.attachments;
        final attachment = (attachments == null || attachments.isEmpty)
            ? null
            : attachments.first;
        if (attachment == null) return;
        _later(() {
          _deliver(
            EventKinds.toolStatus,
            payload: <String, Object?>{
              'call_id': 'demo-attachment',
              'tool': 'attachment',
              'state': 'complete',
              'description': _l10n.demoAttachmentReceived(attachment.size),
            },
          );
        });
      case EventKinds.cancel:
        final responseId = _activeResponse;
        if (responseId == null) return;
        _activeResponse = null;
        _later(() {
          _deliver(
            EventKinds.responseCancelled,
            responseId: responseId,
            payload: const <String, Object?>{'reason': 'user_stop'},
          );
        });
      case EventKinds.confirmationResponse:
        final callId = command.payload?['call_id'];
        if (callId is! String) return;
        _later(() {
          _deliver(
            EventKinds.toolStatus,
            payload: <String, Object?>{
              'call_id': callId,
              'tool': 'memory_write',
              'state': 'complete',
              'description': _l10n.demoConfirmationAnswered,
            },
          );
        });
    }
  }

  void _later(void Function() action) {
    Future<void>.microtask(action);
  }

  void _deliver(
    String kind, {
    String? responseId,
    Map<String, Object?>? payload,
  }) {
    final event = EventPacket(
      sid: _session.sid,
      ttl: 16,
      epoch: _session.epoch,
      seq: ++_seq,
      ts: DateTime.now().millisecondsSinceEpoch,
      src: 'demo_model',
      kind: kind,
      responseId: responseId,
      payload: payload,
    );
    unawaited(_node.onPacket(event, _session));
  }
}

/// A prepared chat screen for demos and prepared-state widget tests.
class ChatPreparedDemoPage extends StatefulWidget {
  /// Creates the demo screen.
  const ChatPreparedDemoPage({
    super.key,
    this.filePicker,
    this.usePreparedFilePicker = true,
    this.actions = const <Widget>[],
    this.secondaryPanel,
    this.maxWidthPx = 600,
    this.widthPercent = 100,
  });

  /// Optional file picker.
  final ChatFilePicker? filePicker;

  /// Whether to substitute a prepared attachment picker when [filePicker] is
  /// `null`. The embedded application shell sets this to `false` so the attach
  /// button is disabled when the platform dialog is unavailable.
  final bool usePreparedFilePicker;

  /// Extra app-bar actions (the application menu).
  final List<Widget> actions;

  /// Navigation shown in the expanded secondary panel.
  final Widget? secondaryPanel;

  /// Pixel threshold of the adaptive working area (`ui.layout.max_width_px`).
  final int maxWidthPx;

  /// Viewport share of the adaptive working area (`ui.layout.width_percent`).
  final int widthPercent;

  @override
  State<ChatPreparedDemoPage> createState() => _ChatPreparedDemoPageState();
}

class _ChatPreparedDemoPageState extends State<ChatPreparedDemoPage> {
  ChatDemoBackend? _backend;
  ChatPresentationModel? _model;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // The prepared conversation is created once: switching the UI language
    // updates chrome and labels live but never rewrites saved messages
    // (SPEC §16.5).
    if (_backend != null) return;
    final l10n = aiuiL10n(context);
    final backend = ChatDemoBackend.prepared(l10n: l10n);
    _backend = backend;
    _model = ChatPresentationModel(
      backend: backend,
      preparedEvents: backend.initialEvents,
    );
  }

  @override
  void dispose() {
    _model?.dispose();
    _backend?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final model = _model;
    if (model == null) return const SizedBox.shrink();
    final l10n = aiuiL10n(context);
    return ChatPage(
      model: model,
      filePicker:
          widget.filePicker ??
          (widget.usePreparedFilePicker
              ? () => _preparedFilePicker(l10n)
              : null),
      title: l10n.chatDemoTitle,
      actions: widget.actions,
      secondaryPanel: widget.secondaryPanel,
      maxWidthPx: widget.maxWidthPx,
      widthPercent: widget.widthPercent,
    );
  }
}

/// Returns a small in-memory text file instead of opening a platform dialog.
Future<PickedFile?> _preparedFilePicker(AppLocalizations l10n) async {
  return PickedFile(
    name: 'demo-notes.txt',
    mime: 'text/plain',
    bytes: Uint8List.fromList(utf8.encode(l10n.demoAttachmentText)),
  );
}

/// The prepared conversation shown before the user types anything.
List<EventPacket> _preparedEvents(AppLocalizations l10n) {
  var seq = 0;
  EventPacket event(
    String kind, {
    String? responseId,
    String? turnId,
    String? segmentId,
    Map<String, Object?>? payload,
  }) => EventPacket(
    sid: 'demo',
    ttl: 16,
    epoch: 0,
    seq: ++seq,
    ts: DateTime.now().millisecondsSinceEpoch,
    src: 'demo_model',
    kind: kind,
    responseId: responseId,
    turnId: turnId,
    segmentId: segmentId,
    payload: payload,
  );

  return <EventPacket>[
    event(
      EventKinds.textInput,
      payload: <String, Object?>{'text': l10n.demoPreparedUser},
    ),
    event(
      EventKinds.textFinal,
      responseId: 'prepared-1',
      payload: <String, Object?>{'text': l10n.demoPreparedAssistant},
    ),
    event(
      EventKinds.transcriptFinal,
      turnId: 'prepared-turn',
      segmentId: 'prepared-segment',
      payload: <String, Object?>{'text': l10n.demoPreparedTranscript},
    ),
    event(
      EventKinds.toolStatus,
      payload: <String, Object?>{
        'call_id': 'prepared-tool',
        'tool': 'web_search',
        'state': 'complete',
        'description': l10n.demoSearchedWeb,
      },
    ),
    event(
      EventKinds.taskStarted,
      payload: const <String, Object?>{
        'task_id': 'prepared-task',
        'tool': 'web_fetch',
      },
    ),
    event(
      EventKinds.taskCompleted,
      payload: const <String, Object?>{
        'task_id': 'prepared-task',
        'tool': 'web_fetch',
      },
    ),
    event(
      EventKinds.confirmationRequired,
      payload: <String, Object?>{
        'call_id': 'prepared-confirmation',
        'tool': 'memory_write',
        'target': 'memory_write: key=name',
        'mode': 'execute',
        'description': l10n.demoStoreMemory,
      },
    ),
  ];
}

/// Minimal session handle for the demo backend and prepared events.
final class _DemoSession implements SessionHandle {
  @override
  String get sid => 'demo';

  @override
  int get epoch => 0;
}

/// Routes the demo node's outbound commands to the scripted fake model.
final class _DemoNodeHost implements NodeHost {
  _DemoNodeHost(this._onEmit);

  final void Function(EventPacket event) _onEmit;

  @override
  void emit(Packet packet, {String? fromPort}) {
    if (packet is! EventPacket) {
      throw ArgumentError.value(packet, 'packet', 'the demo node emits events');
    }
    _onEmit(packet);
  }
}
