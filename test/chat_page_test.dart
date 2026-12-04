import 'dart:async';
import 'dart:typed_data';

import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/chat_page.dart';
import 'package:aiui/presentation/chat_presentation_model.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _WidgetBackend implements ChatBackend {
  final List<String> calls = <String>[];
  final StreamController<EventPacket> _events =
      StreamController<EventPacket>.broadcast();

  @override
  Stream<EventPacket> get displayEvents => _events.stream;

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) {
    calls.add('send:$text:${attachments.length}');
    return true;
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

  Future<void> close() => _events.close();
}

EventPacket _event(
  String kind, {
  String? responseId,
  Map<String, Object?>? payload,
}) => EventPacket(
  sid: 's1',
  ttl: 16,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'model',
  kind: kind,
  responseId: responseId,
  payload: payload,
);

List<EventPacket> _prepared() => <EventPacket>[
  _event(
    EventKinds.textInput,
    payload: const <String, Object?>{'text': 'Prepared question'},
  ),
  _event(
    EventKinds.textFinal,
    responseId: 'r1',
    payload: const <String, Object?>{'text': 'Prepared answer'},
  ),
  _event(
    EventKinds.transcriptFinal,
    payload: const <String, Object?>{'text': 'prepared speech'},
  ),
  _event(
    EventKinds.toolStatus,
    payload: const <String, Object?>{
      'call_id': 'tool1',
      'tool': 'web_search',
      'state': 'complete',
    },
  ),
  _event(
    EventKinds.taskCompleted,
    payload: const <String, Object?>{'task_id': 'task1', 'tool': 'web_fetch'},
  ),
  _event(
    EventKinds.confirmationRequired,
    payload: const <String, Object?>{
      'call_id': 'prep',
      'tool': 'memory_write',
      'target': 'key=name',
    },
  ),
];

void main() {
  late _WidgetBackend backend;
  late ChatPresentationModel model;

  setUp(() {
    backend = _WidgetBackend();
  });

  tearDown(() async {
    model.dispose();
    await backend.close();
  });

  Future<void> pumpChat(
    WidgetTester tester, {
    List<EventPacket> prepared = const <EventPacket>[],
    ChatFilePicker? filePicker,
  }) async {
    model = ChatPresentationModel(backend: backend, preparedEvents: prepared);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(model: model, filePicker: filePicker),
      ),
    );
    await tester.pump();
  }

  testWidgets('renders prepared messages, statuses and confirmation', (
    tester,
  ) async {
    await pumpChat(tester, prepared: _prepared());
    await tester.pumpAndSettle();

    expect(find.text('Prepared question'), findsOneWidget);
    expect(find.text('Prepared answer'), findsOneWidget);
    expect(find.textContaining('prepared speech'), findsOneWidget);
    expect(find.text('web_search: complete'), findsOneWidget);
    expect(find.textContaining('Task web_fetch: completed'), findsOneWidget);
    expect(find.text('Confirmation: memory_write'), findsOneWidget);
  });

  testWidgets('confirmation dialog answers with the correlated call id', (
    tester,
  ) async {
    await pumpChat(tester, prepared: _prepared());
    await tester.pumpAndSettle();

    expect(find.text('Confirmation required'), findsOneWidget);
    final dialog = find.byType(AlertDialog);
    expect(
      find.descendant(of: dialog, matching: find.text('memory_write')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: dialog, matching: find.text('key=name')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('chat-confirm-allow')));
    await tester.pumpAndSettle();

    expect(backend.calls, <String>['confirm:prep:true']);
    expect(model.pendingConfirmation, isNull);
  });

  testWidgets('reject answers the confirmation with allow=false', (
    tester,
  ) async {
    await pumpChat(tester, prepared: _prepared());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('chat-confirm-reject')));
    await tester.pumpAndSettle();

    expect(backend.calls, <String>['confirm:prep:false']);
  });

  testWidgets('send and stop issue the typed commands', (tester) async {
    await pumpChat(tester);

    await tester.enterText(find.byKey(const Key('chat-input')), 'hello');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();

    expect(backend.calls, <String>['send:hello:0']);
    expect(find.text('hello'), findsOneWidget);

    await tester.tap(find.byKey(const Key('chat-stop')));
    await tester.pump();
    expect(backend.calls.last, 'cancel');
  });

  testWidgets('the attach button is disabled without a picker', (tester) async {
    await pumpChat(tester);

    final button = tester.widget<IconButton>(
      find.byKey(const Key('chat-attach')),
    );
    expect(button.onPressed, isNull);
  });

  testWidgets('the attach button is enabled with a picker', (tester) async {
    await pumpChat(tester, filePicker: () async => null);

    final button = tester.widget<IconButton>(
      find.byKey(const Key('chat-attach')),
    );
    expect(button.onPressed, isNotNull);
  });

  testWidgets('attachment button stages a file and send carries it', (
    tester,
  ) async {
    await pumpChat(
      tester,
      filePicker: () async => PickedFile(
        name: 'note.txt',
        bytes: Uint8List.fromList(<int>[1, 2, 3]),
      ),
    );

    await tester.tap(find.byKey(const Key('chat-attach')));
    await tester.pumpAndSettle();
    expect(find.text('note.txt'), findsOneWidget);

    await tester.enterText(find.byKey(const Key('chat-input')), 'with file');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();

    expect(backend.calls, <String>['send:with file:1']);
    expect(find.text('Attachment: note.txt'), findsOneWidget);
  });
}
