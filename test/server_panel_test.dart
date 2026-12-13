// ServerPanel: real account rendering and explicit placeholder/error states.

import 'dart:async';

import 'package:aiui/presentation/status_panels.dart';
import 'package:aiui/server/server_stats_controller.dart';
// aiset_flutter uses the same Material library; keep type compatibility.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'server/fake_server_http.dart';

const String _token = 'server-secret-token';
final Uri _origin = Uri.parse('https://server.test');

Widget _host(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 330, height: 180, child: child)),
  ),
);

void main() {
  testWidgets('renders identity, status, exact balance and ledger summary', (
    tester,
  ) async {
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: _token,
      httpClient: FakeHttpClient((request) {
        switch (request.url.path) {
          case '/info':
            return jsonResponse(sampleInfo);
          case '/api/v1/account':
            return jsonResponse(sampleAccount);
          default:
            return jsonResponse(sampleLedger);
        }
      }),
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    await tester.pumpWidget(_host(ServerPanel(stats: controller)));

    expect(find.text('Server: Test server · 0.1.0'), findsOneWidget);
    expect(find.text('Status: active'), findsOneWidget);
    expect(find.text('Balance: 1.5'), findsOneWidget);
    expect(find.text('Recent spend: 0.4'), findsOneWidget);
    expect(find.text('2 history entries'), findsOneWidget);
    expect(find.text('Latest charge: -0.4'), findsOneWidget);
    expect(find.byKey(const Key('server-error')), findsNothing);
  });

  testWidgets('shows the missing-token state without faking a balance', (
    tester,
  ) async {
    final http = FakeHttpClient((_) => jsonResponse(sampleAccount));
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: null,
      httpClient: http,
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_host(ServerPanel(stats: controller)));

    expect(find.text('No API key'), findsOneWidget);
    expect(find.byKey(const Key('server-no-key-hint')), findsOneWidget);
    expect(find.byKey(const Key('server-balance')), findsNothing);
    expect(http.requests, isEmpty);
  });

  testWidgets('the no-key state offers the create-key action', (tester) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: null,
      httpClient: FakeHttpClient((_) => jsonResponse(sampleAccount)),
    );
    addTearDown(controller.dispose);
    var createCalls = 0;

    await tester.pumpWidget(
      _host(
        ServerPanel(
          stats: controller,
          accountSession: session,
          onGenerateKey: () => createCalls++,
        ),
      ),
    );

    expect(find.byKey(const Key('server-create-key')), findsOneWidget);
    expect(find.text('Create key'), findsOneWidget);
    await tester.tap(find.byKey(const Key('server-create-key')));
    expect(createCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('an unregistered key offers the registration action', (
    tester,
  ) async {
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: null,
      httpClient: FakeHttpClient((_) => jsonResponse(sampleAccount)),
    );
    addTearDown(controller.dispose);
    var registerCalls = 0;

    await tester.pumpWidget(
      _host(
        ServerPanel(
          stats: controller,
          accountSession: session,
          onRegister: () => registerCalls++,
        ),
      ),
    );

    expect(find.text('Not registered on the server.'), findsOneWidget);
    expect(find.byKey(const Key('server-register')), findsOneWidget);
    await tester.tap(find.byKey(const Key('server-register')));
    expect(registerCalls, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a pending registration explains the e-mail confirmation', (
    tester,
  ) async {
    final server = bothAlgorithmServer(
      proofOutcome: const <String, Object?>{
        'ok': true,
        'code': 'CONFIRM_REGISTRATION',
        'wait_seconds': 30,
      },
    );
    final session = sessionForServer(server, withReferenceKey: true);
    addTearDown(session.dispose);
    await session.login();
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: null,
      httpClient: FakeHttpClient((_) => jsonResponse(sampleAccount)),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _host(ServerPanel(stats: controller, accountSession: session)),
    );

    expect(find.byKey(const Key('server-pending')), findsOneWidget);
    expect(find.byKey(const Key('server-pending-hint')), findsOneWidget);
    expect(
      find.text(
        'This recovery key is already awaiting confirmation. Check your '
        'e-mail.',
      ),
      findsOneWidget,
    );

    // "I've confirmed registration" re-checks the account state.
    expect(
      find.text("I've confirmed registration"),
      findsOneWidget,
    );
    final requestsBefore = server.proofBodies.length;
    await tester.tap(find.byKey(const Key('server-pending-confirm')));
    await tester.pumpAndSettle();
    expect(server.proofBodies.length, requestsBefore + 1);
  });

  testWidgets('a failed account exchange shows the mapped failure', (
    tester,
  ) async {
    final session = sessionWithoutKey();
    addTearDown(session.dispose);
    // Signing in without a key ends in the error state with a typed failure.
    await session.login();
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: null,
      httpClient: FakeHttpClient((_) => jsonResponse(sampleAccount)),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(
      _host(ServerPanel(stats: controller, accountSession: session)),
    );

    expect(find.byKey(const Key('server-account-error')), findsOneWidget);
    expect(
      find.text('No recovery key is configured on this device.'),
      findsOneWidget,
    );
  });

  testWidgets('shows the not-configured state without an origin', (
    tester,
  ) async {
    final controller = ServerStatsController(
      origin: null,
      apiToken: _token,
      httpClient: FakeHttpClient((_) => jsonResponse(sampleAccount)),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_host(ServerPanel(stats: controller)));

    expect(find.text('Not connected to aiui.services'), findsOneWidget);
    expect(find.byKey(const Key('server-not-configured-hint')), findsOneWidget);
  });

  testWidgets('shows an explicit unauthorized reason', (tester) async {
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: _token,
      httpClient: FakeHttpClient((request) {
        if (request.url.path == '/info') return jsonResponse(sampleInfo);
        return errorResponse(
          'UNAUTHORIZED',
          'Invalid or expired token',
          status: 401,
        );
      }),
    );
    addTearDown(controller.dispose);
    await controller.refresh();

    await tester.pumpWidget(_host(ServerPanel(stats: controller)));

    expect(find.text('Invalid or expired API key'), findsOneWidget);
    expect(find.byKey(const Key('server-error-detail')), findsOneWidget);
    expect(find.textContaining('UNAUTHORIZED'), findsOneWidget);
    expect(find.byKey(const Key('server-balance')), findsNothing);
  });

  testWidgets('shows a loading state until the request completes', (
    tester,
  ) async {
    final gate = Completer<void>();
    final controller = ServerStatsController(
      origin: _origin,
      apiToken: _token,
      httpClient: FakeHttpClient((request) async {
        await gate.future;
        return request.url.path == '/info'
            ? jsonResponse(sampleInfo)
            : request.url.path == '/api/v1/account'
            ? jsonResponse(sampleAccount)
            : jsonResponse(sampleLedger);
      }),
    );
    addTearDown(controller.dispose);

    final pending = controller.refresh();
    await tester.pumpWidget(_host(ServerPanel(stats: controller)));
    expect(find.text('Loading server data…'), findsOneWidget);

    gate.complete();
    await pending;
    await tester.pump();

    expect(find.text('Balance: 1.5'), findsOneWidget);
    expect(find.text('Loading server data…'), findsNothing);
  });

  testWidgets('a prepared numeric snapshot still renders (legacy path)', (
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
}
