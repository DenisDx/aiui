// Regression test for SPEC §16.4: chat message text must be selectable and
// copyable on web (and native) without breaking the composer.

import 'dart:async';

import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/chat_page.dart';
import 'package:aiui/presentation/chat_presentation_model.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Backend implements ChatBackend {
  final List<String> calls = <String>[];
  final StreamController<EventPacket> _events =
      StreamController<EventPacket>.broadcast();

  @override
  Stream<EventPacket> get displayEvents => _events.stream;

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) {
    calls.add('send:$text');
    return true;
  }

  @override
  bool attach(Attachment attachment) => true;

  @override
  bool cancel() => true;

  @override
  bool respondConfirmation(String callId, {required bool allow}) => true;

  Future<void> close() => _events.close();
}

EventPacket _event(String kind, Map<String, Object?> payload) => EventPacket(
  sid: 's1',
  ttl: 16,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'model',
  kind: kind,
  payload: payload,
);

void main() {
  late _Backend backend;
  late ChatPresentationModel model;

  setUp(() => backend = _Backend());

  tearDown(() async {
    model.dispose();
    await backend.close();
  });

  Future<void> pump(WidgetTester tester) async {
    model = ChatPresentationModel(
      backend: backend,
      preparedEvents: <EventPacket>[
        _event(EventKinds.textInput, const <String, Object?>{
          'text': 'Prepared question',
        }),
        _event(EventKinds.textFinal, const <String, Object?>{
          'text': 'Prepared answer',
        }),
        _event(EventKinds.transcriptFinal, const <String, Object?>{
          'text': 'prepared speech',
        }),
        _event(EventKinds.toolStatus, const <String, Object?>{
          'call_id': 'tool1',
          'tool': 'web_search',
          'state': 'complete',
        }),
      ],
    );
    await tester.pumpWidget(MaterialApp(home: ChatPage(model: model)));
    await tester.pumpAndSettle();
  }

  testWidgets('message bodies live inside a SelectionArea', (tester) async {
    await pump(tester);

    final selection = find.byType(SelectionArea);
    expect(selection, findsOneWidget);

    for (final text in <String>[
      'Prepared question',
      'Prepared answer',
      'web_search: complete',
    ]) {
      expect(
        find.descendant(of: selection, matching: find.text(text)),
        findsOneWidget,
        reason: '"$text" must be selectable',
      );
    }
    expect(
      find.descendant(
        of: selection,
        matching: find.textContaining('prepared speech'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('the composer remains editable inside and outside selection', (
    tester,
  ) async {
    await pump(tester);

    await tester.enterText(find.byKey(const Key('chat-input')), 'hello');
    await tester.tap(find.byKey(const Key('chat-send')));
    await tester.pump();

    expect(backend.calls, <String>['send:hello']);
  });
}
