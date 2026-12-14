// The composer's "change codex" button.

import 'dart:async';

import 'package:aiui/presentation/chat_backend.dart';
import 'package:aiui/presentation/chat_conversation.dart';
import 'package:aiui/presentation/chat_presentation_model.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _Backend implements ChatBackend {
  final StreamController<EventPacket> _events =
      StreamController<EventPacket>.broadcast();

  @override
  Stream<EventPacket> get displayEvents => _events.stream;

  @override
  bool sendText(String text, {List<Attachment> attachments = const []}) => true;

  @override
  bool attach(Attachment attachment) => true;

  @override
  bool cancel() => true;

  @override
  bool respondConfirmation(String callId, {required bool allow}) => true;

  Future<void> close() => _events.close();
}

void main() {
  late _Backend backend;
  late ChatPresentationModel model;

  setUp(() {
    backend = _Backend();
    model = ChatPresentationModel(backend: backend);
  });

  tearDown(() async {
    model.dispose();
    await backend.close();
  });

  Future<void> pumpConversation(
    WidgetTester tester, {
    required List<({String id, String description})> choices,
    String? selectedCodexId,
    Future<void> Function(String codexId)? onCodexSelected,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ChatConversation(
            model: model,
            codexChoices: choices,
            selectedCodexId: selectedCodexId,
            onCodexSelected: onCodexSelected,
          ),
        ),
      ),
    );
    await tester.pump();
  }

  testWidgets('the button sits before attach and selects a codex', (
    tester,
  ) async {
    final selected = <String>[];
    await pumpConversation(
      tester,
      choices: const <({String id, String description})>[
        (id: '1', description: 'First'),
        (id: '2', description: ''),
      ],
      selectedCodexId: '1',
      onCodexSelected: (id) async => selected.add(id),
    );

    final button = find.byKey(const Key('chat-codex'));
    expect(button, findsOneWidget);
    // It is the leftmost control of the input row.
    expect(
      tester.getTopLeft(button).dx,
      lessThan(tester.getTopLeft(find.byKey(const Key('chat-attach'))).dx),
    );

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.text('1 — First'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    // The radio group marks the persisted selection, not every entry.
    expect(
      tester
          .widget<CheckedPopupMenuItem<String>>(
            find.widgetWithText(CheckedPopupMenuItem<String>, '1 — First'),
          )
          .checked,
      isTrue,
    );
    expect(
      tester
          .widget<CheckedPopupMenuItem<String>>(
            find.widgetWithText(CheckedPopupMenuItem<String>, '2'),
          )
          .checked,
      isFalse,
    );

    await tester.tap(find.text('1 — First'));
    await tester.pumpAndSettle();
    expect(selected, <String>['1']);
  });

  testWidgets('the button is hidden without choices', (tester) async {
    await pumpConversation(
      tester,
      choices: const <({String id, String description})>[],
      onCodexSelected: (_) async {},
    );

    expect(find.byKey(const Key('chat-codex')), findsNothing);
    expect(find.byKey(const Key('chat-attach')), findsOneWidget);
  });

  testWidgets('the button is hidden without a selection callback', (
    tester,
  ) async {
    await pumpConversation(
      tester,
      choices: const <({String id, String description})>[
        (id: '1', description: 'First'),
      ],
    );

    expect(find.byKey(const Key('chat-codex')), findsNothing);
  });
}
