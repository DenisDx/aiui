// Server-panel retry action test (T5c F8).

import 'package:aiui/presentation/status_panels.dart';
import 'package:aiui/server/server_stats_controller.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../server/fake_server_http.dart';

const String _token = 'server-secret-token';
final Uri _origin = Uri.parse('https://server.test');

void main() {
  testWidgets('the error block offers Retry and reloads the stats', (
    tester,
  ) async {
    var failing = true;
    final http = FakeHttpClient((request) {
      if (failing) {
        return errorResponse(
          'SERVER_ERROR',
          'temporarily unavailable',
          status: 503,
        );
      }
      return switch (request.url.path) {
        '/info' => jsonResponse(sampleInfo),
        '/api/v1/account' => jsonResponse(sampleAccount),
        _ => jsonResponse(sampleLedger),
      };
    });
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: _token,
      httpClient: http,
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 330,
              height: 180,
              child: ServerPanel(stats: controller),
            ),
          ),
        ),
      ),
    );

    expect(find.byKey(const Key('server-error')), findsOneWidget);
    expect(find.byKey(const Key('server-error-retry')), findsOneWidget);

    failing = false;
    await tester.tap(find.byKey(const Key('server-error-retry')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('server-error')), findsNothing);
    expect(find.text('Status: active'), findsOneWidget);
    expect(http.requests.length, greaterThan(1));
  });

  testWidgets('the account block offers a refresh action that reloads stats', (
    tester,
  ) async {
    final http = FakeHttpClient((request) {
      return switch (request.url.path) {
        '/info' => jsonResponse(sampleInfo),
        '/api/v1/account' => jsonResponse(sampleAccount),
        _ => jsonResponse(sampleLedger),
      };
    });
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: _token,
      httpClient: http,
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Center(
            child: SizedBox(
              width: 330,
              height: 180,
              child: ServerPanel(stats: controller),
            ),
          ),
        ),
      ),
    );

    final refresh = find.byKey(const Key('server-refresh'));
    expect(refresh, findsOneWidget);
    expect(find.byTooltip('Refresh'), findsOneWidget);
    final before = http.requests.length;

    await tester.tap(refresh);
    await tester.pumpAndSettle();

    expect(http.requests.length, greaterThan(before));
    expect(tester.takeException(), isNull);
  });
}
