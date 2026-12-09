// Token-usage accounting and the token/server standard panels.

import 'dart:async';

import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/presentation/panel_usage.dart';
import 'package:aiui/presentation/status_panels.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 330, height: 146, child: child)),
  ),
);

void main() {
  group('PanelUsageController', () {
    test('splits cumulative reports into a turn delta', () {
      final controller = PanelUsageController();
      controller.update(
        const QwenUsageTotals(<String, num>{
          'total_tokens': 100,
          'input_tokens': 60,
          'output_tokens': 40,
        }),
      );
      expect(controller.total.values['total_tokens'], 100);
      expect(controller.turnValues['total_tokens'], 100);

      controller.beginTurn();
      expect(controller.turnValues, isEmpty);

      controller.update(
        const QwenUsageTotals(<String, num>{
          'total_tokens': 150,
          'input_tokens': 90,
          'output_tokens': 60,
        }),
      );
      expect(controller.total.values['total_tokens'], 150);
      expect(controller.turnValues['total_tokens'], 50);
      expect(controller.turnValues['input_tokens'], 30);
      expect(controller.turnValues['output_tokens'], 20);
      controller.dispose();
    });

    test('a reset session does not produce a negative delta', () {
      final controller = PanelUsageController();
      controller.update(
        const QwenUsageTotals(<String, num>{'total_tokens': 100}),
      );
      controller.beginTurn();
      // A disconnect clears the totals, then a fresh session reports again.
      controller.update(const QwenUsageTotals(<String, num>{}));
      controller.update(
        const QwenUsageTotals(<String, num>{'total_tokens': 30}),
      );
      expect(controller.total.values['total_tokens'], 30);
      expect(controller.turnValues['total_tokens'], 30);
      expect(controller.turnValues.values.every((value) => value >= 0), isTrue);
      controller.dispose();
    });
  });

  testWidgets('the total and turn token panels render usage', (tester) async {
    final controller = PanelUsageController();
    addTearDown(controller.dispose);
    await tester.pumpWidget(_host(TokenUsagePanel(controller: controller)));
    expect(find.byKey(const Key('tokens-total-empty')), findsOneWidget);

    controller.update(
      const QwenUsageTotals(<String, num>{
        'total_tokens': 100,
        'input_tokens': 60,
        'output_tokens': 40,
        'input_text_tokens': 50,
        'input_audio_tokens': 10,
        'output_audio_tokens': 40,
      }),
    );
    await tester.pump();
    expect(find.byKey(const Key('tokens-total-total')), findsOneWidget);
    expect(find.text('100'), findsOneWidget);
    expect(find.text('Input: 60'), findsOneWidget);
    expect(find.text('Output: 40'), findsOneWidget);
    expect(find.text('Input text: 50'), findsOneWidget);
    expect(find.text('Input audio: 10'), findsOneWidget);
    expect(find.text('Output audio: 40'), findsOneWidget);

    controller.beginTurn();
    await tester.pumpWidget(
      _host(TokenUsagePanel(controller: controller, turn: true)),
    );
    expect(find.byKey(const Key('tokens-turn-empty')), findsOneWidget);

    controller.update(
      const QwenUsageTotals(<String, num>{
        'total_tokens': 130,
        'input_tokens': 70,
        'output_tokens': 60,
      }),
    );
    await tester.pump();
    expect(find.byKey(const Key('tokens-turn-total')), findsOneWidget);
    expect(find.text('30'), findsOneWidget);
    expect(find.text('Input: 10'), findsOneWidget);
    expect(find.text('Output: 20'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the server panel shows a placeholder without an account', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(const ServerPanel(connectionState: QwenConnectionState.connected)),
    );

    expect(find.text('Model connected'), findsOneWidget);
    expect(find.byKey(const Key('server-balance')), findsOneWidget);
    expect(find.text('Balance unavailable'), findsOneWidget);
    expect(find.byKey(const Key('server-balance-hint')), findsOneWidget);
    expect(find.byKey(const Key('server-spend')), findsNothing);
  });

  testWidgets('the server panel renders an account snapshot when provided', (
    tester,
  ) async {
    await tester.pumpWidget(
      _host(
        const ServerPanel(
          account: ServerAccountSnapshot(
            balance: 12.5,
            spend: 3,
            currency: 'USD',
          ),
        ),
      ),
    );

    expect(find.text('Balance: 12.5 USD'), findsOneWidget);
    expect(find.text('Spend: 3 USD'), findsOneWidget);
  });

  testWidgets('connection changes reach the server panel', (tester) async {
    final connections = StreamController<QwenConnectionState>.broadcast(
      sync: true,
    );
    addTearDown(connections.close);
    await tester.pumpWidget(
      _host(ServerPanel(connectionChanges: connections.stream)),
    );
    expect(find.text('Model disconnected'), findsOneWidget);
    connections.add(QwenConnectionState.connecting);
    await tester.pump();
    expect(find.text('Connecting to model…'), findsOneWidget);
  });
}
