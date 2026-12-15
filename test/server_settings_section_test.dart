// T17: the Server settings section of the Settings screen, the address in the
// network error, and the "Open server settings" action on the server panel.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/presentation/status_panels.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

Future<AiuiRuntime> _bootstrap() => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: const AppConfigBootstrapOptions.memory(),
);

void _disposeRuntime(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pumpSettings(
  WidgetTester tester,
  AiuiRuntime runtime, {
  AccountSession? session,
  RecoveryKeyStore? recoveryKeyStore,
  SettingsMode initialMode = SettingsMode.basic,
  bool expandServer = false,
  Size size = const Size(1000, 1000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
        appConfig: runtime.appConfig,
        registry: runtime.registry,
        filePicker: runtime.configFilePicker,
        accountSession: session,
        recoveryKeyStore: recoveryKeyStore,
        initialMode: initialMode,
        expandServer: expandServer,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enterAdvanced(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('settings-advanced-mode')));
  await tester.pumpAndSettle();
}

/// Expands the server card when the adaptive default left it collapsed.
Future<void> _openServer(WidgetTester tester) async {
  if (find.byKey(const Key('settings-server-address')).evaluate().isNotEmpty) {
    return;
  }
  await tester.tap(find.text('Server configuration'));
  await tester.pumpAndSettle();
}

AccountSession _keyOnlySession() => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(
      (_) async => authError('NOT_FOUND', 'No transport in this test.'),
    ),
  ),
  keys: AuthKeySet.fromMnemonic(referencePhrase),
);

void main() {
  testWidgets('advanced shows the server section and writes the address', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final session = _keyOnlySession();
    addTearDown(session.dispose);

    await _pumpSettings(tester, runtime, session: session);
    await _enterAdvanced(tester);
    await _openServer(tester);

    final address = find.byKey(const Key('settings-server-address'));
    expect(address, findsOneWidget);

    await tester.enterText(address, 'https://example.test:8443');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      runtime.appConfig.values.serverEndpoint,
      'https://example.test:8443',
    );
  });

  testWidgets('an unregistered key offers Register and Get token', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final session = _keyOnlySession();
    addTearDown(session.dispose);

    await _pumpSettings(tester, runtime, session: session);
    await _enterAdvanced(tester);
    await _openServer(tester);

    expect(find.byKey(const Key('settings-server-no-token')), findsOneWidget);
    expect(find.byKey(const Key('settings-server-register')), findsOneWidget);
    expect(find.byKey(const Key('settings-server-get-token')), findsOneWidget);
    expect(find.byKey(const Key('settings-server-token-mask')), findsNothing);
  });

  testWidgets('a held token shows only the mask and offers refresh', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final session = AccountSession(
      client: AuthClient(
        origin: Uri.parse('https://server.test'),
        httpClient: FakeAuthHttpClient(
          (_) async => authError('NOT_FOUND', 'No transport in this test.'),
        ),
      ),
      keys: AuthKeySet.fromMnemonic(referencePhrase),
      apiToken: 'super-secret-token',
    );
    addTearDown(session.dispose);

    await _pumpSettings(tester, runtime, session: session);
    await _enterAdvanced(tester);
    await _openServer(tester);

    expect(find.byKey(const Key('settings-server-token-mask')), findsOneWidget);
    expect(
      find.byKey(const Key('settings-server-refresh-token')),
      findsOneWidget,
    );
    expect(find.byKey(const Key('settings-server-get-token')), findsNothing);
    // The plain token never appears in the widget tree.
    expect(find.text('super-secret-token'), findsNothing);
  });

  testWidgets('register opens the registration dialog', (tester) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final session = _keyOnlySession();
    addTearDown(session.dispose);

    await _pumpSettings(tester, runtime, session: session);
    await _enterAdvanced(tester);
    await _openServer(tester);

    await tester.tap(find.byKey(const Key('settings-server-register')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
  });

  testWidgets('the registration dialog recovery-key link opens entry', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final session = _keyOnlySession();
    addTearDown(session.dispose);
    final store = RecoveryKeyStore(FakeRecoveryKeyBackend());

    await _pumpSettings(
      tester,
      runtime,
      session: session,
      recoveryKeyStore: store,
    );
    await _enterAdvanced(tester);
    await _openServer(tester);

    // The account block above the sections can push the server card's actions
    // below the viewport; scroll them into view before tapping.
    final register = find.byKey(const Key('settings-server-register'));
    await tester.ensureVisible(register);
    await tester.pumpAndSettle();
    await tester.tap(register);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('registration-dialog')), findsOneWidget);

    await tester.tapOnText(
      find.textRange.ofSubstring('enter your recovery key'),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recovery-key-entry')), findsOneWidget);

    // Closing the entry returns to the registration dialog it was opened from.
    await tester.tap(find.byKey(const Key('recovery-key-entry-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('recovery-key-entry')), findsNothing);
    expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
  });

  testWidgets('a completed entry closes the dialog and reports on settings', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final session = _keyOnlySession();
    addTearDown(session.dispose);
    final backend = FakeRecoveryKeyBackend();
    final store = RecoveryKeyStore(backend);

    await _pumpSettings(
      tester,
      runtime,
      session: session,
      recoveryKeyStore: store,
    );
    await _enterAdvanced(tester);
    await _openServer(tester);

    final register = find.byKey(const Key('settings-server-register'));
    await tester.ensureVisible(register);
    await tester.pumpAndSettle();
    await tester.tap(register);
    await tester.pumpAndSettle();
    await tester.tapOnText(
      find.textRange.ofSubstring('enter your recovery key'),
    );
    await tester.pumpAndSettle();

    for (var i = 0; i < referenceWords.length; i++) {
      await tester.enterText(
        find.byKey(ValueKey<String>('recovery-key-word-$i')),
        referenceWords[i],
      );
    }
    await tester.pumpAndSettle();
    // Clear "has account" so the save does not contact a server.
    await tester.ensureVisible(
      find.byKey(const Key('recovery-key-entry-has-account')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recovery-key-entry-has-account')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('recovery-key-entry-save')));
    await tester.pumpAndSettle();

    expect(backend.writes, 1);
    expect(find.byKey(const Key('recovery-key-entry')), findsNothing);
    // The message belongs to the settings route: the route owns its messenger,
    // so a lookup from the page state would have reached the root (chat).
    expect(
      find.descendant(
        of: find.byType(SettingsScreen),
        matching: find.byType(SnackBar),
      ),
      findsOneWidget,
    );
    expect(
      find.text('The recovery key was saved on this device.'),
      findsOneWidget,
    );
  });

  testWidgets('Get token exchanges the key for an API token', (tester) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final server = FakeAuthServer(
      supportedAlgorithms: const <String>[authAlgEcdsaP384, authAlgMlDsa65],
    );
    final session = sessionForServer(server, withReferenceKey: true);
    addTearDown(session.dispose);

    await _pumpSettings(tester, runtime, session: session);
    await _enterAdvanced(tester);
    await _openServer(tester);

    await tester.tap(find.byKey(const Key('settings-server-get-token')));
    await tester.pumpAndSettle();

    expect(session.apiToken, 'issued-api-token');
    expect(
      find.byKey(const Key('settings-server-refresh-token')),
      findsOneWidget,
    );
  });

  testWidgets('expandServer opens the section on a narrow screen', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeRuntime(tester, runtime);
    final session = _keyOnlySession();
    addTearDown(session.dispose);

    await _pumpSettings(
      tester,
      runtime,
      session: session,
      initialMode: SettingsMode.advanced,
      expandServer: true,
      size: const Size(400, 900),
    );

    // The advanced mode is active and the server card is already open.
    expect(find.byKey(const Key('settings-switch-simple')), findsOneWidget);
    expect(find.byKey(const Key('settings-server-address')), findsOneWidget);
  });

  testWidgets('the server error shows the address and opens settings', (
    tester,
  ) async {
    var opened = 0;
    final http = FakeHttpClient(
      (_) => throw const HttpTransportException('offline'),
    );
    final controller = ServerStatsController(
      origin: Uri.parse('https://server.test'),
      apiToken: 'server-secret-token',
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
              height: 260,
              child: ServerPanel(
                stats: controller,
                showConnection: false,
                onOpenServerSettings: () => opened++,
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('server-error')), findsOneWidget);
    expect(find.byKey(const Key('server-error-address')), findsOneWidget);
    expect(find.textContaining('https://server.test'), findsOneWidget);
    expect(find.byKey(const Key('server-error-open-settings')), findsOneWidget);

    await tester.tap(find.byKey(const Key('server-error-open-settings')));
    await tester.pumpAndSettle();
    expect(opened, 1);
  });
}
