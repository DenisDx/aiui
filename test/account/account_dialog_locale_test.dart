// Live locale switching from an account dialog header (proposal T9).
//
// Proves the shell's language switcher writes `ui.localization` through the one
// `AppConfig`, and that the root application re-resolves the locale so the open
// start screen switches language without a restart.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../auth/auth_fakes.dart';
import '../server/fake_server_http.dart';

const String _debugOrigin = 'http://localhost:8081';

Future<AiuiRuntime> _bootstrap(RecoveryKeyStore store) async {
  final storage = AisetMemoryStorage(
    initialText:
        '{ schema_version: 1, '
        'debug: { server_base_url: "$_debugOrigin" } }',
  );
  return bootstrapAiui(
    locale: 'en',
    taskStore: InMemoryTaskStore(),
    memoryStore: InMemoryMemoryStore(),
    braveToolsEnabled: false,
    appConfigOptions: AppConfigBootstrapOptions.memory(memoryStorage: storage),
    recoveryKeyStore: store,
    httpClient: FakeHttpClient(
      (_) => errorResponse('OFFLINE', 'offline test server', status: 503),
    ),
    secrets: MapSecretsProvider(const <String, String>{}),
  );
}

Future<void> _dismissPreparedConfirmation(WidgetTester tester) async {
  final reject = find.byKey(const Key('chat-confirm-reject'));
  if (reject.evaluate().isEmpty) return;
  await tester.tap(reject, warnIfMissed: false);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'start-screen switcher writes a manual locale and switches live',
    (tester) async {
      final runtime = await _bootstrap(
        RecoveryKeyStore(FakeRecoveryKeyBackend()),
      );
      addTearDown(() async {
        await tester.pumpWidget(const SizedBox());
        await tester.runAsync(runtime.dispose);
      });

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      await _dismissPreparedConfirmation(tester);

      expect(find.byKey(const Key('start-screen')), findsOneWidget);
      expect(find.text('New user'), findsOneWidget);

      await tester.tap(find.byKey(const Key('start-screen-language')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.ancestor(
          of: find.text('Русский'),
          matching: find.byWidgetPredicate(
            (widget) => widget is PopupMenuItem<String>,
          ),
        ),
      );
      // The aiset write is asynchronous; let it complete under runAsync.
      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 50; attempt++) {
          if (runtime.appConfig.values.uiSelectedLocale == 'ru') break;
          await Future<void>.delayed(const Duration(milliseconds: 2));
        }
      });
      await tester.pumpAndSettle();

      expect(runtime.appConfig.values.uiLocalizationMode, 'manual');
      expect(runtime.appConfig.values.uiSelectedLocale, 'ru');
      // The same start screen now renders in Russian.
      expect(find.text('Новый пользователь'), findsOneWidget);
    },
  );

  testWidgets('configure server now closes onboarding and opens Settings', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      RecoveryKeyStore(FakeRecoveryKeyBackend()),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(runtime.dispose);
    });

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);

    await tester.tap(find.byKey(const Key('start-screen-new-user')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('new-user-flow')), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('new-user-skip')));
    await tester.tap(find.byKey(const Key('new-user-skip')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('no-server-notice')), findsOneWidget);

    await tester.tap(find.byKey(const Key('no-server-configure')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('no-server-notice')), findsNothing);
    expect(find.byKey(const Key('new-user-flow')), findsNothing);
    // Settings opens in the basic mode; the compact controls are the proof.
    expect(find.byKey(const Key('settings-advanced-mode')), findsOneWidget);
  });
}
