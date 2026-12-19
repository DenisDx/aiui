import 'dart:async';

import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/chat_conversation.dart';
import 'package:aiui/presentation/chat_page.dart';
import 'package:aiui/presentation/chat_presentation_model.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter/services.dart';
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

  /// Pushes a display event to the presentation model.
  void emit(EventPacket event) => _events.add(event);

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
    int widthPercent = 100,
  }) async {
    model = ChatPresentationModel(backend: backend, preparedEvents: prepared);
    await tester.pumpWidget(
      MaterialApp(
        home: ChatPage(
          model: model,
          filePicker: filePicker,
          widthPercent: widthPercent,
        ),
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

  testWidgets('the message column is capped and centred at a 100% share', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpChat(tester, prepared: _prepared(), widthPercent: 100);
    await tester.pumpAndSettle();

    // The working area spans the viewport, but the messages keep the readable
    // conversation width (SPEC §16.1) and are centred in it.
    final messages = find.byKey(const Key('chat-message-list'));
    final listRect = tester.getRect(messages);
    expect(listRect.width, 800);
    expect(listRect.center.dx, closeTo(500, 1));
  });

  testWidgets('the message column stays capped below a 100% share', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpChat(tester, prepared: _prepared(), widthPercent: 50);
    await tester.pumpAndSettle();

    final messages = find.byKey(const Key('chat-message-list'));
    // 1000 px viewport at a 50% share puts the working area at its 600 px
    // pixel floor, so the conversation is narrower than the viewport.
    expect(tester.getSize(messages).width, 600);
  });

  testWidgets('a short conversation sits on the composer', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpChat(
      tester,
      prepared: <EventPacket>[
        _event(
          EventKinds.textInput,
          payload: const <String, Object?>{'text': 'only message'},
        ),
      ],
    );
    await tester.pumpAndSettle();

    final listRect = tester.getRect(find.byKey(const Key('chat-message-list')));
    final bubbleRect = tester.getRect(find.text('only message'));
    // A top-aligned list would leave the message just below the app bar; the
    // dead space belongs below it, next to the composer instead.
    expect(listRect.bottom - bubbleRect.bottom, lessThan(40));
  });

  testWidgets('a resolved confirmation keeps its status next to the content', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpChat(tester, prepared: _prepared());
    await tester.pumpAndSettle();

    // Rejecting resolves the row; its status then sits next to the content.
    await tester.tap(find.byKey(const Key('chat-confirm-reject')));
    await tester.pumpAndSettle();
    expect(find.text('answered'), findsOneWidget);

    final answered = tester.getRect(find.text('answered'));
    final confirmation = tester.getRect(
      find.text('Confirmation: memory_write'),
    );
    // A `trailing` status would sit at the tile's far edge (~800 px away at
    // this width); it must instead follow the confirmation text.
    expect(answered.left - confirmation.right, inInclusiveRange(0, 16));
  });

  testWidgets('the secondary panel hugs its content in the expanded layout', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1300, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await pumpChat(tester, prepared: _prepared());
    await tester.pumpAndSettle();

    final panel = find.byKey(const Key('chat-secondary-panel'));
    expect(panel, findsOneWidget);
    // The panel is a 1300x800 layout child; a short details list must not
    // stretch it to the full window height.
    expect(tester.getSize(panel).height, lessThan(400));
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

  Future<void> pumpConversation(
    WidgetTester tester, {
    double height = 400,
  }) async {
    model = ChatPresentationModel(backend: backend);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 500,
              height: height,
              child: ChatConversation(model: model),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('a text.note pins the latest note above the list', (
    tester,
  ) async {
    await pumpChat(
      tester,
      prepared: <EventPacket>[
        _event(
          EventKinds.textNote,
          payload: const <String, Object?>{'text': 'first note'},
        ),
      ],
    );
    await tester.pumpAndSettle();

    final banner = find.byKey(const Key('chat-pinned-note'));
    expect(banner, findsOneWidget);
    expect(
      find.descendant(of: banner, matching: find.text('first note')),
      findsOneWidget,
    );

    backend.emit(
      _event(
        EventKinds.textNote,
        payload: const <String, Object?>{'text': 'second note'},
      ),
    );
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: banner, matching: find.text('second note')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: banner, matching: find.text('first note')),
      findsNothing,
    );
    // The older note remains as a normal history item; the newer one is shown
    // in both the banner and the history.
    expect(find.text('first note'), findsOneWidget);
    expect(find.text('second note'), findsNWidgets(2));

    model.clearConversation();
    await tester.pump();
    expect(banner, findsNothing);
  });

  testWidgets('no pinned banner appears without notes', (tester) async {
    await pumpChat(tester, prepared: _prepared());
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('chat-pinned-note')), findsNothing);
  });

  testWidgets('the composer input aligns text to the top', (tester) async {
    await pumpChat(tester);

    final field = tester.widget<TextField>(find.byKey(const Key('chat-input')));
    expect(field.textAlignVertical, TextAlignVertical.top);
  });

  testWidgets('Enter sends and does not insert a newline', (tester) async {
    await pumpChat(tester);
    final input = find.byKey(const Key('chat-input'));
    await tester.tap(input);
    await tester.enterText(input, 'hello');
    final controller = tester.widget<TextField>(input).controller!;
    controller.selection = const TextSelection.collapsed(offset: 2);

    await tester.sendKeyEvent(LogicalKeyboardKey.enter);
    await tester.pump();

    expect(backend.calls, <String>['send:hello:0']);
    expect(controller.text, isEmpty);
  });

  testWidgets('Alt+Enter and Shift+Enter insert a newline without sending', (
    tester,
  ) async {
    await pumpChat(tester);
    final input = find.byKey(const Key('chat-input'));
    await tester.tap(input);
    await tester.enterText(input, 'ab');
    final controller = tester.widget<TextField>(input).controller!;
    controller.selection = const TextSelection.collapsed(offset: 1);

    await tester.sendKeyDownEvent(LogicalKeyboardKey.altLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.altLeft);
    await tester.pump();

    expect(controller.text, 'a\nb');
    expect(controller.selection, const TextSelection.collapsed(offset: 2));
    expect(backend.calls, isEmpty);

    await tester.enterText(input, 'hello');
    controller.selection = const TextSelection(baseOffset: 1, extentOffset: 4);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
    await tester.pump();

    expect(controller.text, 'h\no');
    expect(controller.selection, const TextSelection.collapsed(offset: 2));
    expect(backend.calls, isEmpty);
  });

  testWidgets('Ctrl+Enter and Cmd+Enter send the message', (tester) async {
    await pumpChat(tester);
    final input = find.byKey(const Key('chat-input'));
    await tester.tap(input);
    await tester.enterText(input, 'ctrl send');

    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();

    expect(backend.calls, <String>['send:ctrl send:0']);
    expect(
      tester.widget<TextField>(input).controller!.text,
      isEmpty,
    );

    await tester.enterText(input, 'cmd send');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.metaLeft);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.enter);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.metaLeft);
    await tester.pump();

    expect(
      backend.calls,
      <String>['send:ctrl send:0', 'send:cmd send:0'],
    );
    expect(tester.widget<TextField>(input).controller!.text, isEmpty);
  });

  testWidgets('the send button is separated from the message field', (
    tester,
  ) async {
    await pumpChat(tester);
    final fieldRect = tester.getRect(find.byKey(const Key('chat-input')));
    final sendRect = tester.getRect(find.byKey(const Key('chat-send')));
    expect(sendRect.left - fieldRect.right, greaterThan(0));
  });

  testWidgets('the composer stops growing at 30% of the panel height', (
    tester,
  ) async {
    await pumpConversation(tester);

    await tester.enterText(
      find.byKey(const Key('chat-input')),
      List<String>.generate(30, (index) => 'line $index').join('\n'),
    );
    await tester.pumpAndSettle();

    final height = tester.getSize(find.byKey(const Key('chat-input'))).height;
    expect(height, lessThanOrEqualTo(120.5));
    expect(
      tester.widget<TextField>(find.byKey(const Key('chat-input'))).maxLines,
      isNull,
    );
  });

  testWidgets('attach and send stay vertically centered as the input grows', (
    tester,
  ) async {
    await pumpConversation(tester);
    await tester.enterText(find.byKey(const Key('chat-input')), 'a\nb\nc\nd');
    await tester.pumpAndSettle();

    final inputCenter = tester
        .getCenter(find.byKey(const Key('chat-input')))
        .dy;
    expect(
      tester.getCenter(find.byKey(const Key('chat-attach'))).dy,
      closeTo(inputCenter, 1),
    );
    expect(
      tester.getCenter(find.byKey(const Key('chat-send'))).dy,
      closeTo(inputCenter, 1),
    );
  });

  testWidgets('dragging the handle grows and clamps the composer', (
    tester,
  ) async {
    await pumpConversation(tester);
    await tester.enterText(find.byKey(const Key('chat-input')), 'a\nb\nc');
    await tester.pumpAndSettle();

    final autoHeight = tester
        .getSize(find.byKey(const Key('chat-input')))
        .height;
    // Auto mode grows a line per wrapped line; it does not fill.
    expect(
      tester.widget<TextField>(find.byKey(const Key('chat-input'))).expands,
      isFalse,
    );
    await tester.drag(
      find.byKey(const Key('chat-composer-resize')),
      const Offset(0, -100),
    );
    await tester.pumpAndSettle();
    // A manual drag makes the field fill the chosen composer height.
    expect(
      tester.widget<TextField>(find.byKey(const Key('chat-input'))).expands,
      isTrue,
    );
    final expanded = tester.getSize(find.byKey(const Key('chat-input'))).height;
    expect(expanded, greaterThan(autoHeight));

    await tester.drag(
      find.byKey(const Key('chat-composer-resize')),
      const Offset(0, 400),
    );
    await tester.pumpAndSettle();
    final clamped = tester.getSize(find.byKey(const Key('chat-input'))).height;
    expect(clamped, lessThan(expanded));
    expect(clamped, greaterThanOrEqualTo(autoHeight - 1));

    // A further downward drag cannot go below the content floor.
    await tester.drag(
      find.byKey(const Key('chat-composer-resize')),
      const Offset(0, 200),
    );
    await tester.pumpAndSettle();
    expect(
      tester.getSize(find.byKey(const Key('chat-input'))).height,
      closeTo(clamped, 1),
    );
  });

  testWidgets('send issues the command and stop appears while streaming', (
    tester,
  ) async {
    await pumpChat(tester);

    // Nothing is generating yet, so the composer gives the space to the input.
    expect(find.byKey(const Key('chat-stop')), findsNothing);

    await tester.enterText(find.byKey(const Key('chat-input')), 'hello');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();

    expect(backend.calls, <String>['send:hello:0']);
    expect(find.text('hello'), findsOneWidget);

    backend.emit(_event(EventKinds.responseStarted, responseId: 'r2'));
    await tester.pump();
    expect(find.byKey(const Key('chat-stop')), findsOneWidget);

    await tester.tap(find.byKey(const Key('chat-stop')));
    await tester.pump();
    expect(backend.calls.last, 'cancel');
    expect(find.byKey(const Key('chat-stop')), findsNothing);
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
