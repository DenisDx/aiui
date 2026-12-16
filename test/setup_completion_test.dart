// Setup-completion visibility gate, finish-setup actions and balance panel.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/presentation/account/key_created_dialog.dart';
import 'package:aiui/presentation/non_voice_panels.dart';
import 'package:aiui/presentation/panel_model.dart';
import 'package:aiui/presentation/panel_workspace.dart';
import 'package:aiui/presentation/setup_panels.dart';
import 'package:aiui/server/server_stats_controller.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart' show AisetMemoryStorage;
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

const String _debugOrigin = 'http://localhost:8081';

/// Boots a shell runtime behind a fake offline server and without a voice graph.
Future<AiuiRuntime> _bootstrap({
  required RecoveryKeyStore store,
  HttpClientPort? httpClient,
  Map<String, String> secrets = const <String, String>{},
  String? initialConfig,
}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(
      initialText:
          initialConfig ??
          '{ schema_version: 1, '
              'debug: { server_base_url: "$_debugOrigin" } }',
    ),
  ),
  recoveryKeyStore: store,
  httpClient:
      httpClient ??
      FakeHttpClient(
        (_) => errorResponse('OFFLINE', 'offline test server', status: 503),
      ),
  secrets: MapSecretsProvider(secrets),
  voiceGraphJson5: 'not a graph',
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  await tester.runAsync(() async {
    for (var attempt = 0; attempt < 500; attempt++) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  });
  expect(condition(), isTrue);
}

AccountSession _activeSession() => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(
      (_) async => authError('NOT_FOUND', 'No transport in this test.'),
    ),
  ),
  apiToken: 'test-token',
);

/// A loaded stats controller with [balanceMicro] and an optional server
/// low-balance threshold.
Future<ServerStatsController> _balanceStats(
  int balanceMicro, {
  int? serverThreshold,
  String? apiToken = 'test-token',
}) async {
  final info = <String, Object?>{
    ...sampleInfo,
    'limits': <String, Object?>{
      'low_balance_threshold_micro': ?serverThreshold,
    },
  };
  final account = <String, Object?>{
    ...sampleAccount,
    'balance': '0',
    'balance_micro': '$balanceMicro',
  };
  final controller = ServerStatsController(
    origin: Uri.parse('https://server.test'),
    apiToken: apiToken,
    httpClient: FakeHttpClient((request) {
      return switch (request.url.path) {
        '/info' => jsonResponse(info),
        '/api/v1/account' => jsonResponse(account),
        _ => jsonResponse(sampleLedger),
      };
    }),
  );
  await controller.refresh();
  return controller;
}

List<String> _ids(List<AiuiPanelDescriptor> panels) => <String>[
  for (final panel in panels) panel.id,
];

Widget _panelHost(Widget child) => MaterialApp(
  home: Scaffold(
    body: Center(child: SizedBox(width: 360, height: 180, child: child)),
  ),
);

void main() {
  group('call-impossible visibility gate', () {
    testWidgets('server and mixed modes show only finish setup without setup', (
      tester,
    ) async {
      for (final mode in const <AiuiWorkingMode>[
        AiuiWorkingMode.serverFull,
        AiuiWorkingMode.localModelServer,
      ]) {
        final session = sessionWithoutKey();
        addTearDown(session.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: PanelWorkspacePage(
              workingMode: mode,
              serverConfigured: true,
              accountSession: session,
            ),
          ),
        );
        await tester.pump();

        expect(
          find.byKey(const Key('panel-finish_setup')),
          findsOneWidget,
          reason: '${mode.name} without token',
        );
        expect(find.byKey(const Key('panel-server')), findsNothing);
        expect(find.byKey(const Key('panel-balance')), findsNothing);
        expect(find.byKey(const Key('panel-chat')), findsNothing);
      }
    });

    testWidgets('an unconfigured server also shows only finish setup', (
      tester,
    ) async {
      final session = _activeSession();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: PanelWorkspacePage(
            workingMode: AiuiWorkingMode.localModelServer,
            serverConfigured: false,
            accountSession: session,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('panel-finish_setup')), findsOneWidget);
      expect(find.byKey(const Key('panel-server')), findsNothing);
      expect(find.byKey(const Key('panel-server_config')), findsNothing);
    });

    testWidgets('a token restores the normal workspace panels', (
      tester,
    ) async {
      final session = _activeSession();
      addTearDown(session.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: PanelWorkspacePage(
            workingMode: AiuiWorkingMode.localModelServer,
            serverConfigured: true,
            accountSession: session,
          ),
        ),
      );
      await tester.pump();

      expect(find.byKey(const Key('panel-finish_setup')), findsNothing);
      expect(find.byKey(const Key('panel-server')), findsOneWidget);
    });

    test('offline mode never gates the panels', () {
      final panels = buildNonVoicePanels(
        serverStats: null,
        accountSession: null,
        serverConfigured: false,
        onSetupServer: () {},
        onGenerateKey: () {},
        onRegister: () {},
        workingMode: AiuiWorkingMode.offline,
      );
      expect(_ids(panels), isNot(contains(AiuiPanelIds.finishSetup)));
      expect(_ids(panels), contains(AiuiPanelIds.server));
    });
  });

  group('FinishSetupPanel', () {
    testWidgets('unconfigured key offers create key', (tester) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var create = 0;
      await pumpAccountWidget(
        tester,
        FinishSetupPanel(
          session: session,
          serverConfigured: true,
          registrationAttempted: false,
          onCreateKey: () => create++,
          onRegister: () {},
          onOtherEmail: () {},
          onSetupServer: () {},
        ),
      );

      expect(find.byKey(const Key('finish-setup-create-key')), findsOneWidget);
      expect(find.text('Create key'), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish-setup-create-key')));
      expect(create, 1);
    });

    testWidgets('unregistered key offers register then check status', (
      tester,
    ) async {
      final session = sessionWithReferenceKey();
      addTearDown(session.dispose);
      var register = 0;

      await pumpAccountWidget(
        tester,
        FinishSetupPanel(
          session: session,
          serverConfigured: true,
          registrationAttempted: false,
          onCreateKey: () {},
          onRegister: () => register++,
          onOtherEmail: () {},
          onSetupServer: () {},
        ),
      );
      expect(find.byKey(const Key('finish-setup-register')), findsOneWidget);
      expect(find.text('Register on the server'), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish-setup-register')));
      expect(register, 1);

      await pumpAccountWidget(
        tester,
        FinishSetupPanel(
          session: session,
          serverConfigured: true,
          registrationAttempted: true,
          onCreateKey: () {},
          onRegister: () => register++,
          onOtherEmail: () {},
          onSetupServer: () {},
        ),
      );
      expect(
        find.byKey(const Key('finish-setup-check-status')),
        findsOneWidget,
      );
      expect(find.text('Check registration status'), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish-setup-check-status')));
      expect(register, 2);
    });

    testWidgets('pending registration shows the letter-sent state and link', (
      tester,
    ) async {
      final server = bothAlgorithmServer(
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'EMAIL_SENT',
        },
      );
      final session = sessionForServer(server, withReferenceKey: true);
      addTearDown(session.dispose);
      await session.register('user@example.com');
      expect(session.state, AccountState.pending);
      var other = 0;
      var register = 0;

      await pumpAccountWidget(
        tester,
        FinishSetupPanel(
          session: session,
          serverConfigured: true,
          registrationAttempted: true,
          onCreateKey: () {},
          onRegister: () => register++,
          onOtherEmail: () => other++,
          onSetupServer: () {},
        ),
      );

      expect(
        find.text('The letter has been sent — check your e-mail.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('finish-setup-other-email')), findsOneWidget);
      await tester.tapOnText(find.textRange.ofSubstring('set another e-mail'));
      expect(other, 1);
      await tester.tap(find.byKey(const Key('finish-setup-check-status')));
      expect(register, 1);
    });

    testWidgets('registered account without a key asks for a new key', (
      tester,
    ) async {
      final session = _activeSession();
      addTearDown(session.dispose);
      var create = 0;
      await pumpAccountWidget(
        tester,
        FinishSetupPanel(
          session: session,
          serverConfigured: true,
          registrationAttempted: false,
          onCreateKey: () => create++,
          onRegister: () {},
          onOtherEmail: () {},
          onSetupServer: () {},
        ),
      );

      expect(find.byKey(const Key('finish-setup-request-key')), findsOneWidget);
      expect(find.text('Request new key'), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish-setup-request-key')));
      expect(create, 1);
    });

    testWidgets('missing server configuration offers the setup action', (
      tester,
    ) async {
      final session = sessionWithoutKey();
      addTearDown(session.dispose);
      var setup = 0;
      await pumpAccountWidget(
        tester,
        FinishSetupPanel(
          session: session,
          serverConfigured: false,
          registrationAttempted: false,
          onCreateKey: () {},
          onRegister: () {},
          onOtherEmail: () {},
          onSetupServer: () => setup++,
        ),
      );

      expect(find.text('Server not configured.'), findsOneWidget);
      expect(find.byKey(const Key('finish-setup-setup-server')), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish-setup-setup-server')));
      expect(setup, 1);
    });
  });

  group('key created flow', () {
    testWidgets('dialog offers continue and the view-key link', (tester) async {
      var closed = 0;
      var view = 0;
      await pumpAccountWidget(
        tester,
        KeyCreatedDialog(
          onClose: () => closed++,
          onViewKey: () => view++,
        ),
      );

      expect(find.byKey(const Key('key-created-dialog')), findsOneWidget);
      expect(find.text('Key created'), findsOneWidget);
      await tester.tapOnText(find.textRange.ofSubstring('view key'));
      expect(view, 1);
      await tester.tap(find.byKey(const Key('key-created-dialog-continue')));
      expect(closed, 1);
    });

    testWidgets('shell creates a key, shows the popup and opens the current key', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
      _disposeAfterTest(tester, runtime);

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      // Close the onboarding start screen so the finish-setup panel is visible.
      await tester.tap(find.byKey(const Key('start-screen-close')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('panel-finish_setup')), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish-setup-create-key')));
      await tester.pumpAndSettle();

      expect(backend.writes, 1);
      expect(runtime.accountSession!.hasRecoveryKey, isTrue);
      expect(find.byKey(const Key('key-created-dialog')), findsOneWidget);

      await tester.tapOnText(find.textRange.ofSubstring('view key'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('new-user-flow')), findsOneWidget);
      expect(find.byKey(const ValueKey<String>('mnemonic-word-0')), findsOneWidget);
      await tester.tap(find.byKey(const Key('new-user-close')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('key-created-dialog-continue')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('key-created-dialog')), findsNothing);
      expect(find.byKey(const Key('finish-setup-register')), findsOneWidget);
    });
  });

  group('shell finish-setup registration flows', () {
    testWidgets('register opens e-mail registration and letter-sent state', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final auth = FakeAuthServer(
        supportedAlgorithms: const <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'REGISTRATION_REQUIRED',
        },
      );
      final runtime = await _bootstrap(
        store: store,
        httpClient: FakeAuthHttpClient(auth.handle),
      );
      _disposeAfterTest(tester, runtime);
      final session = runtime.accountSession!;

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      await _waitFor(
        tester,
        () => session.lastOutcomeCode == AuthOutcomeCode.registrationRequired,
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('finish-setup-register')), findsOneWidget);
      await tester.tap(find.byKey(const Key('finish-setup-register')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);

      auth.proofOutcome = const <String, Object?>{
        'ok': true,
        'code': 'EMAIL_SENT',
      };
      await tester.enterText(
        find.byKey(const Key('registration-dialog-email')),
        'user@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const Key('registration-dialog-submit')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('registration-dialog-submit')));
      await tester.pumpAndSettle();

      expect(session.state, AccountState.pending);
      expect(find.byKey(const Key('registration-dialog')), findsNothing);
      expect(find.byKey(const Key('email-sent-dialog')), findsNothing);
      expect(
        find.text('The letter has been sent — check your e-mail.'),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const Key('finish-setup-other-email')),
      );
      await tester.pumpAndSettle();
      await tester.tapOnText(find.textRange.ofSubstring('set another e-mail'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
    });

    testWidgets('after an attempted registration the action checks status', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final auth = FakeAuthServer(
        supportedAlgorithms: const <String>[authAlgEcdsaP384],
        proofOutcome: const <String, Object?>{
          'ok': true,
          'code': 'REGISTRATION_REQUIRED',
        },
      );
      final runtime = await _bootstrap(
        store: store,
        httpClient: FakeAuthHttpClient(auth.handle),
      );
      _disposeAfterTest(tester, runtime);
      final session = runtime.accountSession!;

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();
      await _waitFor(
        tester,
        () => session.lastOutcomeCode == AuthOutcomeCode.registrationRequired,
      );
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('finish-setup-register')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('registration-dialog-email')),
        'user@example.com',
      );
      await tester.ensureVisible(
        find.byKey(const Key('registration-dialog-submit')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('registration-dialog-submit')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(
        find.byKey(const Key('registration-dialog-cancel')),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('registration-dialog-cancel')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('finish-setup-check-status')), findsOneWidget);
      expect(find.text('Check registration status'), findsOneWidget);

      final before = auth.challengeCount;
      await tester.tap(find.byKey(const Key('finish-setup-check-status')));
      await tester.pumpAndSettle();
      expect(auth.challengeCount, greaterThan(before));
      expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
    });
  });

  group('balance panel', () {
    test('appears below the default threshold and hides at or above it', () async {
        final low = await _balanceStats(499999);
        addTearDown(low.dispose);
        expect(
          _ids(
            buildNonVoicePanels(
              serverStats: low,
              accountSession: null,
              serverConfigured: true,
              onSetupServer: () {},
              onGenerateKey: () {},
              onRegister: () {},
              workingMode: AiuiWorkingMode.serverFull,
            ),
          ),
          contains(AiuiPanelIds.balance),
        );

        final at = await _balanceStats(500000);
        addTearDown(at.dispose);
        expect(
          _ids(
            buildNonVoicePanels(
              serverStats: at,
              accountSession: null,
              serverConfigured: true,
              onSetupServer: () {},
              onGenerateKey: () {},
              onRegister: () {},
              workingMode: AiuiWorkingMode.serverFull,
            ),
          ),
          isNot(contains(AiuiPanelIds.balance)),
        );

        final above = await _balanceStats(500001);
        addTearDown(above.dispose);
        expect(
          _ids(
            buildNonVoicePanels(
              serverStats: above,
              accountSession: null,
              serverConfigured: true,
              onSetupServer: () {},
              onGenerateKey: () {},
              onRegister: () {},
              workingMode: AiuiWorkingMode.serverFull,
            ),
          ),
          isNot(contains(AiuiPanelIds.balance)),
        );
    });

    test('mixed mode shows it; offline mode and missing server hide it', () async {
        final low = await _balanceStats(100000);
        addTearDown(low.dispose);
        expect(
          _ids(
            buildNonVoicePanels(
              serverStats: low,
              accountSession: null,
              serverConfigured: true,
              onSetupServer: () {},
              onGenerateKey: () {},
              onRegister: () {},
              workingMode: AiuiWorkingMode.localModelServer,
            ),
          ),
          contains(AiuiPanelIds.balance),
        );
        expect(
          _ids(
            buildNonVoicePanels(
              serverStats: low,
              accountSession: null,
              serverConfigured: true,
              onSetupServer: () {},
              onGenerateKey: () {},
              onRegister: () {},
              workingMode: AiuiWorkingMode.offline,
            ),
          ),
          isNot(contains(AiuiPanelIds.balance)),
        );
        expect(
          _ids(
            buildNonVoicePanels(
              serverStats: low,
              accountSession: null,
              serverConfigured: false,
              onSetupServer: () {},
              onGenerateKey: () {},
              onRegister: () {},
              workingMode: AiuiWorkingMode.offline,
            ),
          ),
          isNot(contains(AiuiPanelIds.balance)),
        );
    });

    test('threshold override and the server threshold are honored', () async {
      final low = await _balanceStats(100000, serverThreshold: 500000);
      addTearDown(low.dispose);
      expect(
        _ids(
          buildNonVoicePanels(
            serverStats: low,
            accountSession: null,
            serverConfigured: true,
            onSetupServer: () {},
            onGenerateKey: () {},
            onRegister: () {},
            workingMode: AiuiWorkingMode.serverFull,
            lowBalanceThresholdMicro: 50000,
          ),
        ),
        isNot(contains(AiuiPanelIds.balance)),
      );

      final serverThreshold = await _balanceStats(
        100000,
        serverThreshold: 200000,
      );
      addTearDown(serverThreshold.dispose);
      expect(
        _ids(
          buildNonVoicePanels(
            serverStats: serverThreshold,
            accountSession: null,
            serverConfigured: true,
            onSetupServer: () {},
            onGenerateKey: () {},
            onRegister: () {},
            workingMode: AiuiWorkingMode.serverFull,
          ),
        ),
        contains(AiuiPanelIds.balance),
      );
    });

    testWidgets('BalancePanel renders the low, empty and top-up state', (
      tester,
    ) async {
      var topUp = 0;
      await tester.pumpWidget(
        _panelHost(
          BalancePanel(
            state: BalancePanelState.low,
            onTopUp: () => topUp++,
          ),
        ),
      );
      expect(
        find.text(
          'Your balance is low. Top it up to continue using the server.',
        ),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const Key('balance-top-up')));
      expect(topUp, 1);

      await tester.pumpWidget(
        _panelHost(
          BalancePanel(
            state: BalancePanelState.empty,
            onTopUp: () => topUp++,
          ),
        ),
      );
      expect(
        find.text(
          'Your balance is empty. Top it up to continue using the server.',
        ),
        findsOneWidget,
      );
    });

    testWidgets('the shell top-up button shows the debug stub message', (
      tester,
    ) async {
      final backend = FakeRecoveryKeyBackend();
      final store = RecoveryKeyStore(backend);
      await store.save(referenceWords);
      final http = FakeHttpClient((request) {
        return switch (request.url.path) {
          '/info' => jsonResponse(sampleInfo),
          '/api/v1/account' => jsonResponse(<String, Object?>{
            ...sampleAccount,
            'balance': '0',
            'balance_micro': '100000',
          }),
          '/api/v1/account/ledger' => jsonResponse(sampleLedger),
          _ => errorResponse('NOT_FOUND', 'unknown path', status: 404),
        };
      });
      final runtime = await _bootstrap(
        store: store,
        httpClient: http,
        secrets: const <String, String>{
          SecretNames.serverApiToken: 'debug-server-token',
        },
      );
      _disposeAfterTest(tester, runtime);
      await tester.runAsync(() => runtime.serverStats!.refresh());

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('panel-balance')), findsOneWidget);
      await tester.tap(find.byKey(const Key('balance-top-up')));
      await tester.pumpAndSettle();
      expect(
        find.text(
          'The app is currently in debug mode; contact the developer.',
        ),
        findsOneWidget,
      );
    });
  });
}
