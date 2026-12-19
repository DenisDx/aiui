// After a fresh sign-in the shell offers to load settings stored on the server.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

FakeAuthServer _signInServer() => bothAlgorithmServer(
  proofOutcome: const <String, Object?>{
    'ok': true,
    'code': 'TOKEN',
    'token': 'issued-api-token',
    'token_type': 'Bearer',
    'expires_at': '2026-12-07T01:00:00Z',
  },
);

HttpClientPort _transport(FakeAuthServer auth, {String? storedSource}) =>
    FakeAuthHttpClient((request) async {
      if (request.url.path.contains('/auth/')) return auth.handle(request);
      switch (request.url.path) {
        case '/info':
          return jsonResponse(sampleInfo);
        case '/api/v1/account':
          return jsonResponse(sampleAccount);
        case '/api/v1/account/ledger':
          return jsonResponse(sampleLedger);
        case '/api/v1/files/app_settings':
          final source = storedSource;
          if (source == null) {
            return errorResponse('FILE_EMPTY', 'no file', status: 404);
          }
          return jsonResponse(<String, Object?>{
            'ok': true,
            'document': 'file',
            'key': 'app_settings',
            'source': source,
            'revision': 'rev-1',
          });
        default:
          return errorResponse('NOT_FOUND', 'unknown path', status: 404);
      }
    });

Future<AiuiRuntime> _bootstrap(HttpClientPort http) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'server: { endpoint: "" }, '
          'debug: { server_base_url: "http://localhost:8081" } }',
    ),
  ),
  recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
  httpClient: http,
  secrets: MapSecretsProvider(const <String, String>{}),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _signIn(WidgetTester tester, AiuiRuntime runtime) async {
  final session = runtime.accountSession!;
  session.useMnemonic(referencePhrase);
  await tester.pump();
  await tester.runAsync(() async {
    await session.login();
  });
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('an existing server copy offers to load the settings', (
    tester,
  ) async {
    final auth = _signInServer();
    final runtime = await _bootstrap(
      _transport(
        auth,
        storedSource: base64Encode(
          utf8.encode(
            '{ schema_version: 1, revision: 1, timestamp: 10, '
            'ui: { theme_mode: "dark" } }',
          ),
        ),
      ),
    );
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    // Close the start screen without creating a key.
    await tester.tap(find.byKey(const Key('start-screen-close')));
    await tester.pumpAndSettle();

    await _signIn(tester, runtime);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-restore-offer')), findsOneWidget);
    expect(find.text('Load settings from server?'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-restore-offer-apply')));
    await tester.pumpAndSettle();
    for (var cycle = 0; cycle < 5; cycle++) {
      await tester.pumpAndSettle();
      if (runtime.appConfig.values.uiThemeMode == 'dark') break;
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 100; attempt++) {
          if (runtime.appConfig.values.uiThemeMode == 'dark') return;
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
      });
    }
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-restore-offer')), findsNothing);
    expect(runtime.appConfig.values.uiThemeMode, 'dark');
    expect(runtime.appConfig.values.configRevision, 1);
  });

  testWidgets('no stored copy shows no offer', (tester) async {
    final auth = _signInServer();
    final runtime = await _bootstrap(_transport(auth));
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-screen-close')));
    await tester.pumpAndSettle();

    await _signIn(tester, runtime);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-restore-offer')), findsNothing);
  });

  testWidgets('an older or equal server copy shows no offer', (tester) async {
    final auth = _signInServer();
    final runtime = await _bootstrap(
      _transport(
        auth,
        storedSource: base64Encode(
          utf8.encode(
            '{ schema_version: 1, revision: 0, timestamp: 0, '
            'ui: { theme_mode: "dark" } }',
          ),
        ),
      ),
    );
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-screen-close')));
    await tester.pumpAndSettle();

    await _signIn(tester, runtime);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-restore-offer')), findsNothing);
    expect(runtime.appConfig.values.uiThemeMode, isNot('dark'));
  });

  testWidgets('a newer timestamp with the same revision offers a different '
      'prompt', (tester) async {
    final auth = _signInServer();
    final runtime = await _bootstrap(
      _transport(
        auth,
        storedSource: base64Encode(
          utf8.encode(
            '{ schema_version: 1, revision: 0, timestamp: 100, '
            'ui: { theme_mode: "dark" } }',
          ),
        ),
      ),
    );
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('start-screen-close')));
    await tester.pumpAndSettle();

    await _signIn(tester, runtime);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-restore-offer')), findsOneWidget);
    expect(find.text('Load newer settings from server?'), findsOneWidget);
    expect(
      find.text(
        'The server copy is more recent but has the same version as this '
        'device. Replace the current settings with it?',
      ),
      findsOneWidget,
    );
  });
}
