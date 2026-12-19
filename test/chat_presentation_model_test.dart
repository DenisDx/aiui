import 'dart:async';
import 'dart:typed_data';

import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/chat_presentation_model.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeBackend implements ChatBackend {
  final List<String> calls = <String>[];
  final StreamController<EventPacket> _events =
      StreamController<EventPacket>.broadcast();

  bool acceptSend = true;

  @override
  Stream<EventPacket> get displayEvents => _events.stream;

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) {
    calls.add('send:$text:${attachments.length}');
    return acceptSend;
  }

  @override
  bool attach(Attachment attachment) {
    calls.add('attach:${attachment.id}');
    return true;
  }

  @override
  bool cancel() {
    calls.add('cancel');
    return true;
  }

  @override
  bool respondConfirmation(String callId, {required bool allow}) {
    calls.add('confirm:$callId:$allow');
    return true;
  }

  void push(EventPacket event) => _events.add(event);

  Future<void> close() => _events.close();
}

var _seq = 0;

EventPacket _event(
  String kind, {
  String? responseId,
  String? turnId,
  String? segmentId,
  Map<String, Object?>? payload,
  List<Attachment>? attachments,
}) => EventPacket(
  sid: 's1',
  ttl: 16,
  epoch: 0,
  seq: ++_seq,
  ts: 1,
  src: 'model',
  kind: kind,
  responseId: responseId,
  turnId: turnId,
  segmentId: segmentId,
  payload: payload,
  attachments: attachments,
);

void main() {
  late _FakeBackend backend;
  late ChatPresentationModel model;

  setUp(() {
    backend = _FakeBackend();
    model = ChatPresentationModel(backend: backend);
  });

  tearDown(() async {
    model.dispose();
    await backend.close();
  });

  test('sendText issues text.input and adds a user message', () {
    model.sendText('  hello  ');

    expect(backend.calls, <String>['send:hello:0']);
    final item = model.items.single as ChatUserMessageItem;
    expect(item.text, 'hello');
    expect(item.attachments, isEmpty);
  });

  test('empty messages are ignored', () {
    model.sendText('   ');
    expect(backend.calls, isEmpty);
    expect(model.items, isEmpty);
  });

  test('staged attachments ride inside text.input and are cleared', () {
    final staged = model.attach(
      PickedFile(name: 'notes.txt', bytes: Uint8List.fromList(<int>[1, 2, 3])),
    );

    expect(model.stagedAttachments.single.name, 'notes.txt');
    model.sendText('see file');

    expect(backend.calls, <String>['send:see file:1']);
    expect(model.stagedAttachments, isEmpty);
    final item = model.items.single as ChatUserMessageItem;
    expect(item.fileNames, <String>['notes.txt']);
    expect(item.attachments.single.size, 3);
    expect(item.attachments.single.mime, 'text/plain');
    expect(staged.attachment.id, staged.id);
  });

  test('attachment-only send issues attachment.added', () {
    model.attach(PickedFile(name: 'a.bin', bytes: Uint8List(2)));
    model.sendText('');

    expect(backend.calls.single, startsWith('attach:'));
    final item = model.items.single as ChatUserMessageItem;
    expect(item.text, isEmpty);
    expect(item.fileNames, <String>['a.bin']);
  });

  test('rejected commands do not change view state', () {
    backend.acceptSend = false;
    model.attach(PickedFile(name: 'x.txt', bytes: Uint8List(1)));
    model.sendText('text');

    expect(model.items, isEmpty);
    expect(model.stagedAttachments, hasLength(1));
  });

  test('cancel issues the cancel command', () {
    model.cancel();
    expect(backend.calls, <String>['cancel']);
  });

  test(
    'confirmation response is correlated and clears the pending dialog',
    () async {
      backend.push(
        _event(
          EventKinds.confirmationRequired,
          payload: const <String, Object?>{
            'call_id': 'c1',
            'tool': 'memory_write',
            'target': 'key=name',
          },
        ),
      );
      await pumpEventQueue();

      expect(model.pendingConfirmation?.callId, 'c1');
      expect(model.pendingConfirmation?.target, 'key=name');
      expect(model.items.whereType<ChatConfirmationItem>(), hasLength(1));

      expect(model.respondConfirmation('c1', allow: true), isTrue);
      expect(backend.calls, <String>['confirm:c1:true']);
      expect(model.pendingConfirmation, isNull);
      expect(
        (model.items.whereType<ChatConfirmationItem>().single).resolved,
        isTrue,
      );
    },
  );

  test(
    'assistant deltas merge into one streaming item and final completes it',
    () async {
      backend.push(_event(EventKinds.responseStarted, responseId: 'r1'));
      await pumpEventQueue();
      expect(model.isResponseStreaming, isTrue);

      backend.push(
        _event(
          EventKinds.textDelta,
          responseId: 'r1',
          payload: const <String, Object?>{'text': 'Hel'},
        ),
      );
      backend.push(
        _event(
          EventKinds.textDelta,
          responseId: 'r1',
          payload: const <String, Object?>{'text': 'lo'},
        ),
      );
      await pumpEventQueue();

      expect(model.items.whereType<ChatAssistantMessageItem>(), hasLength(1));
      expect(
        model.items.whereType<ChatAssistantMessageItem>().single.text,
        'Hello',
      );

      backend.push(
        _event(
          EventKinds.textFinal,
          responseId: 'r1',
          payload: const <String, Object?>{'text': 'Hello!'},
        ),
      );
      await pumpEventQueue();

      final item = model.items.whereType<ChatAssistantMessageItem>().single;
      expect(item.text, 'Hello!');
      expect(item.complete, isTrue);
      expect(model.isResponseStreaming, isFalse);
    },
  );

  test('transcript partial is replaced by the final text', () async {
    backend.push(
      _event(
        EventKinds.transcriptPartial,
        segmentId: 'seg1',
        payload: const <String, Object?>{'text': 'hel'},
      ),
    );
    await pumpEventQueue();
    backend.push(
      _event(
        EventKinds.transcriptFinal,
        segmentId: 'seg1',
        payload: const <String, Object?>{'text': 'hello'},
      ),
    );
    await pumpEventQueue();

    final item = model.items.whereType<ChatTranscriptItem>().single;
    expect(item.text, 'hello');
    expect(item.isFinal, isTrue);
  });

  test('clearConversation drops history so a reused segment id starts fresh',
      () async {
    backend.push(
      _event(
        EventKinds.transcriptFinal,
        segmentId: 'seg1',
        payload: const <String, Object?>{'text': 'old'},
      ),
    );
    await pumpEventQueue();
    expect(model.items.whereType<ChatTranscriptItem>().single.text, 'old');

    model.clearConversation();
    expect(model.items, isEmpty);

    // The server restarts its per-connection segment id on reconnect, so the
    // same id must now become a new item instead of merging into the old one.
    backend.push(
      _event(
        EventKinds.transcriptFinal,
        segmentId: 'seg1',
        payload: const <String, Object?>{'text': 'new'},
      ),
    );
    await pumpEventQueue();

    final items = model.items.whereType<ChatTranscriptItem>().toList();
    expect(items, hasLength(1));
    expect(items.single.text, 'new');
  });

  test('tool, task and error statuses are typed items', () async {
    backend.push(
      _event(
        EventKinds.toolStatus,
        payload: const <String, Object?>{
          'call_id': 'c1',
          'tool': 'web_search',
          'state': 'running',
          'description': 'searching',
        },
      ),
    );
    backend.push(
      _event(
        EventKinds.toolStatus,
        payload: const <String, Object?>{
          'call_id': 'c1',
          'tool': 'web_search',
          'state': 'complete',
        },
      ),
    );
    backend.push(
      _event(
        EventKinds.taskStarted,
        payload: const <String, Object?>{'task_id': 't1', 'tool': 'web_fetch'},
      ),
    );
    backend.push(
      _event(
        EventKinds.taskFailed,
        payload: const <String, Object?>{'task_id': 't1', 'tool': 'web_fetch'},
      ),
    );
    backend.push(
      _event(
        EventKinds.sessionError,
        payload: const <String, Object?>{
          'code': 'provider_error',
          'text': 'down',
        },
      ),
    );
    await pumpEventQueue();

    final tool = model.items.whereType<ChatToolStatusItem>().single;
    expect(tool.state, 'complete');
    expect(tool.isError, isFalse);
    final task = model.items.whereType<ChatTaskItem>().single;
    expect(task.state, 'failed');
    final error = model.items.whereType<ChatErrorItem>().single;
    expect(error.code, 'provider_error');
    expect(error.text, 'down');
  });

  test(
    'unknown events are ignored and display events feed the model',
    () async {
      backend.push(_event('plugin.event', payload: const <String, Object?>{}));
      await pumpEventQueue();
      expect(model.items, isEmpty);
    },
  );

  test('text.note appends notes and pins the latest one', () async {
    backend.push(
      _event(
        EventKinds.textNote,
        payload: const <String, Object?>{'text': 'first note'},
      ),
    );
    await pumpEventQueue();

    final first = model.items.single as ChatNoteItem;
    expect(first.kind, ChatItemKind.note);
    expect(first.text, 'first note');
    expect(model.pinnedNote?.text, 'first note');

    backend.push(
      _event(
        EventKinds.textNote,
        payload: const <String, Object?>{'text': 'second note'},
      ),
    );
    await pumpEventQueue();

    final notes = model.items.whereType<ChatNoteItem>().toList();
    expect(
      notes.map((note) => note.text),
      <String>['first note', 'second note'],
    );
    expect(model.pinnedNote?.text, 'second note');
  });

  test('prepared events seed state before subscription', () {
    final prepared = ChatPresentationModel(
      backend: _FakeBackend(),
      preparedEvents: <EventPacket>[
        _event(
          EventKinds.textFinal,
          responseId: 'prepared',
          payload: const <String, Object?>{'text': 'ready'},
        ),
      ],
    );
    addTearDown(prepared.dispose);

    expect(
      prepared.items.whereType<ChatAssistantMessageItem>().single.text,
      'ready',
    );
  });
}
