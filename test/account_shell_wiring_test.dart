// Shell/bootstrap wiring for the account services (proposal T5).
//
// Covers the start-screen gate, the account settings placement and the
// session-token seam into the server stats panel, with no live server.

import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/auth/auth_message.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/settings_file_picker.dart';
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

const String _debugOrigin = 'http://localhost:8081';

/// Records the configuration file dialog use without opening a platform dialog.
final class _RecordingConfigPicker implements AppConfigFilePicker {
  int openCalls = 0;

  @override
  bool get available => true;

  @override
  Future<PickedConfigFile?> openConfig({int? maxBytes}) async {
    openCalls++;
    return null;
  }

  @override
  Future<bool> saveText({
    required String suggestedName,
    required String text,
  }) async => false;
}

/// Bootstraps a runtime whose debug configuration points at a (fake) server.
Future<AiuiRuntime> _bootstrap({
  required RecoveryKeyStore store,
  HttpClientPort? httpClient,
  AppConfigFilePicker? configFilePicker,
  Map<String, String> secrets = const <String, String>{},
  String? initialConfig,
}) async {
  final storage = AisetMemoryStorage(
    initialText:
        initialConfig ??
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
    configFilePicker: configFilePicker,
    httpClient:
        httpClient ??
        FakeHttpClient(
          (_) => errorResponse('OFFLINE', 'offline test server', status: 503),
        ),
    secrets: MapSecretsProvider(secrets),
  );
}

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

/// Dismisses the prepared demo's tool-confirmation dialog when it is on top.
///
/// A tap that lands on the modal barrier of another dialog is harmless and is
/// silenced: the caller then acts on the start screen which is actually on top.
Future<void> _dismissPreparedConfirmation(WidgetTester tester) async {
  final reject = find.byKey(const Key('chat-confirm-reject'));
  if (reject.evaluate().isEmpty) return;
  await tester.tap(reject, warnIfMissed: false);
  await tester.pumpAndSettle();
}

/// Closes the start screen whichever dialog is currently on top.
Future<void> _closeStartScreen(WidgetTester tester) async {
  await _dismissPreparedConfirmation(tester);
  final close = find.byKey(const Key('start-screen-close'));
  if (close.evaluate().isEmpty) return;
  await tester.tap(close);
  await tester.pumpAndSettle();
}

/// Routes auth calls to [auth] and the account endpoints to [accountBody].
HttpClientPort _accountTransport(FakeAuthServer auth, {String? token}) {
  return FakeAuthHttpClient((request) async {
    final path = request.url.path;
    if (path.contains('/auth/')) return auth.handle(request);
    switch (path) {
      case '/info':
        return jsonResponse(sampleInfo);
      case '/api/v1/account':
        if (token != null &&
            request.headers['Authorization'] != 'Bearer $token') {
          return errorResponse('UNAUTHORIZED', 'bad token', status: 401);
        }
        return jsonResponse(sampleAccount);
      case '/api/v1/account/ledger':
        return jsonResponse(sampleLedger);
      default:
        return errorResponse('NOT_FOUND', 'unknown path', status: 404);
    }
  });
}

/// Polls [condition] under real async until it holds or the budget is spent.
Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  await tester.runAsync(() async {
    for (var attempt = 0; attempt < 500; attempt++) {
      if (condition()) return;
      await Future<void>.delayed(const Duration(milliseconds: 2));
    }
  });
  expect(condition(), isTrue);
}

void main() {
  testWidgets(
    'no recovery key shows the start screen; closing writes nothing',
    (tester) async {
      final backend = FakeRecoveryKeyBackend();
      final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
      _disposeAfterTest(tester, runtime);

      expect(runtime.serverOrigin, Uri.parse(_debugOrigin));
      expect(runtime.accountSession, isNotNull);
      expect(runtime.serverStats, isNotNull);

      await tester.pumpWidget(AiuiApp(runtime: runtime));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('start-screen')), findsOneWidget);
      await _closeStartScreen(tester);

      expect(find.byKey(const Key('start-screen')), findsNothing);
      expect(backend.writes, 0);
      expect(backend.text, isNull);
      expect(runtime.accountSession!.hasRecoveryKey, isFalse);
    },
  );

  testWidgets('the main title follows application.name live', (tester) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(
      store: RecoveryKeyStore(backend),
      initialConfig:
          '{ schema_version: 1, application: { name: "Alice" }, '
          'debug: { server_base_url: "$_debugOrigin" } }',
    );
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    expect(find.text('Alice'), findsWidgets);

    final controller = runtime.appConfig.controller!;
    await controller.editor.stageOperations(<AisetOperation>[
      AisetOperation(
        kind: AisetOperationKind.set,
        path: '/application/name',
        valueText: jsonEncode('Bob'),
      ),
    ]);
    await controller.editor.applyPending();
    await tester.pumpAndSettle();

    expect(find.text('Bob'), findsWidgets);
    expect(find.text('Alice'), findsNothing);
  });

  testWidgets('a stored recovery key suppresses the start screen', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final store = RecoveryKeyStore(backend);
    await store.save(referenceWords);
    final runtime = await _bootstrap(store: store);
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('start-screen')), findsNothing);
    expect(runtime.accountSession!.hasRecoveryKey, isTrue);
  });

  testWidgets('New user creates a key silently and opens registration', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    await tester.tap(find.byKey(const Key('start-screen-new-user')));
    await tester.pumpAndSettle();

    expect(backend.writes, 1);
    expect(runtime.accountSession!.hasRecoveryKey, isTrue);
    expect(find.byKey(const Key('registration-dialog')), findsOneWidget);
    // The registration dialog has no header close icon in onboarding.
    expect(
      find.byKey(const Key('registration-dialog-close-icon')),
      findsNothing,
    );
    // The start screen stays as the previous onboarding step behind it.
    expect(find.byKey(const Key('start-screen')), findsOneWidget);
  });

  testWidgets('cancelling onboarding registration returns to the start screen', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    await tester.tap(find.byKey(const Key('start-screen-new-user')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('registration-dialog')), findsOneWidget);

    await tester.ensureVisible(
      find.byKey(const Key('registration-dialog-cancel')),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('registration-dialog-cancel')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('registration-dialog')), findsNothing);
    expect(find.byKey(const Key('start-screen')), findsOneWidget);
    expect(backend.writes, 1);
  });

  testWidgets('onboarding view-key shows the current key without regenerating', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    await tester.tap(find.byKey(const Key('start-screen-new-user')));
    await tester.pumpAndSettle();

    await tester.ensureVisible(
      find.byKey(const Key('registration-dialog-view-key')),
    );
    await tester.pumpAndSettle();
    await tester.tapOnText(
      find.textRange.ofSubstring('view your current recovery key'),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('new-user-flow')), findsOneWidget);
    expect(find.text('Your recovery key'), findsOneWidget);
    expect(
      find.byKey(const ValueKey<String>('mnemonic-word-0')),
      findsOneWidget,
    );
    expect(backend.writes, 1);
  });

  testWidgets('cancelling after a registration attempt leaves onboarding', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    await tester.tap(find.byKey(const Key('start-screen-new-user')));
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

    expect(find.byKey(const Key('registration-dialog')), findsNothing);
    expect(find.byKey(const Key('start-screen')), findsNothing);
  });

  testWidgets('Enter recovery key opens the word entry dialog', (tester) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    await tester.tap(find.byKey(const Key('start-screen-enter-key')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('recovery-key-entry')), findsOneWidget);
    // No key was stored merely by opening the entry window.
    expect(backend.writes, 0);
    expect(runtime.accountSession!.hasRecoveryKey, isFalse);
  });

  testWidgets('a saved key closes the entry dialog and reports it', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(store: RecoveryKeyStore(backend));
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    await tester.tap(find.byKey(const Key('start-screen-enter-key')));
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
    expect(runtime.accountSession!.hasRecoveryKey, isTrue);
    // The host closed the entry window and the start screen, then surfaced
    // the local-save confirmation as a snack bar.
    expect(find.byKey(const Key('recovery-key-entry')), findsNothing);
    expect(find.byKey(const Key('start-screen')), findsNothing);
    expect(
      find.text('The recovery key was saved on this device.'),
      findsOneWidget,
    );
  });

  testWidgets('Load config starts the existing import flow', (tester) async {
    final backend = FakeRecoveryKeyBackend();
    final picker = _RecordingConfigPicker();
    final runtime = await _bootstrap(
      store: RecoveryKeyStore(backend),
      configFilePicker: picker,
    );
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);
    await tester.tapOnText(find.textRange.ofSubstring('load it'));
    await tester.pumpAndSettle();

    expect(picker.openCalls, 1);
  });

  testWidgets('settings show the account block and sign-in activates it', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final auth = FakeAuthServer(
      supportedAlgorithms: const <String>[authAlgEcdsaP384],
    );
    final runtime = await _bootstrap(
      store: RecoveryKeyStore(backend),
      httpClient: _accountTransport(auth, token: 'issued-api-token'),
    );
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _closeStartScreen(tester);
    await _dismissPreparedConfirmation(tester);

    final session = runtime.accountSession!;
    session.useMnemonic(referencePhrase);
    await tester.pump();

    // Open the settings route from the main menu.
    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiui-menu-settings')));
    await tester.pumpAndSettle();

    // The Account section is collapsed by default in every mode.
    expect(find.byKey(const Key('account-settings-section')), findsNothing);
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-settings-section')), findsOneWidget);
    final signIn = find.byKey(const Key('account-settings-sign-in'));
    expect(signIn, findsOneWidget);
    expect(tester.widget<ButtonStyleButton>(signIn).onPressed, isNotNull);

    // Signing in issues a token; the shell pushes it into the stats panel.
    final stats = runtime.serverStats!;
    expect(stats.hasToken, isFalse);
    await tester.runAsync(() async {
      await session.login();
      for (var attempt = 0; attempt < 50 && stats.snapshot == null; attempt++) {
        await Future<void>.delayed(const Duration(milliseconds: 2));
      }
    });
    await tester.pumpAndSettle();

    expect(session.state, AccountState.active);
    expect(session.apiToken, 'issued-api-token');
    expect(stats.hasToken, isTrue);
    expect(stats.snapshot, isNotNull);
    await tester.pumpAndSettle();
    expect(find.text('Signed in to the server.'), findsWidgets);
  });

  testWidgets('a server.endpoint edit re-points the live account services', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
      initialConfig:
          '{ schema_version: 1, '
          'server: { endpoint: "https://old.example" } }',
    );
    _disposeAfterTest(tester, runtime);

    expect(runtime.serverOrigin, Uri.parse('https://old.example'));
    expect(
      runtime.accountSession!.client.origin,
      Uri.parse('https://old.example'),
    );
    expect(runtime.serverStats!.origin, Uri.parse('https://old.example'));

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();

    final controller = runtime.appConfig.controller!;
    await controller.editor.stageOperations(<AisetOperation>[
      AisetOperation(
        kind: AisetOperationKind.set,
        path: '/server/endpoint',
        valueText: jsonEncode('https://new.example'),
      ),
    ]);
    await controller.editor.applyPending();
    await tester.pumpAndSettle();

    expect(
      runtime.accountSession!.client.origin,
      Uri.parse('https://new.example'),
    );
    expect(runtime.serverStats!.origin, Uri.parse('https://new.example'));
  });

  testWidgets('the debug server token reaches the stats panel (F1)', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final runtime = await _bootstrap(
      store: RecoveryKeyStore(backend),
      secrets: <String, String>{
        SecretNames.serverApiToken: 'debug-server-token',
      },
      httpClient: FakeHttpClient((request) {
        switch (request.url.path) {
          case '/info':
            return jsonResponse(sampleInfo);
          case '/api/v1/account':
            return request.headers['Authorization'] ==
                    'Bearer debug-server-token'
                ? jsonResponse(sampleAccount)
                : errorResponse('UNAUTHORIZED', 'bad token', status: 401);
          case '/api/v1/account/ledger':
            return jsonResponse(sampleLedger);
          default:
            return errorResponse('NOT_FOUND', 'unknown path', status: 404);
        }
      }),
    );
    _disposeAfterTest(tester, runtime);

    expect(
      runtime.secrets.lookup(SecretNames.serverApiToken),
      'debug-server-token',
    );
    expect(runtime.serverStats!.hasToken, isTrue);
    expect(runtime.serverStats!.configured, isTrue);
  });

  testWidgets(
    'a restored key auto-logs in; REGISTRATION_REQUIRED settles unregistered',
    (tester) async {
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

      await _waitFor(
        tester,
        () => session.lastOutcomeCode == AuthOutcomeCode.registrationRequired,
      );

      expect(auth.challengeCount, 1);
      expect(session.state, AccountState.unregistered);
      expect(session.apiToken, isNull);
      expect(session.busy, isFalse);
    },
  );

  testWidgets('a restored key auto-logs in and a token settles active', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final store = RecoveryKeyStore(backend);
    await store.save(referenceWords);
    final auth = FakeAuthServer(
      supportedAlgorithms: const <String>[authAlgEcdsaP384],
    );
    final runtime = await _bootstrap(
      store: store,
      httpClient: FakeAuthHttpClient(auth.handle),
    );
    _disposeAfterTest(tester, runtime);
    final session = runtime.accountSession!;

    await _waitFor(tester, () => session.state == AccountState.active);

    expect(auth.challengeCount, 1);
    expect(session.apiToken, 'issued-api-token');
    expect(session.lastOutcomeCode, AuthOutcomeCode.token);
  });

  testWidgets('an unreachable server settles error, not unregistered', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final store = RecoveryKeyStore(backend);
    await store.save(referenceWords);
    final runtime = await _bootstrap(
      store: store,
      httpClient: FakeAuthHttpClient(
        (_) async => throw StateError('offline test server'),
      ),
    );
    _disposeAfterTest(tester, runtime);
    final session = runtime.accountSession!;

    await _waitFor(tester, () => session.state == AccountState.error);

    expect(session.lastError?.kind, AuthErrorKind.network);
    expect(session.state, isNot(AccountState.unregistered));
  });

  testWidgets('a configured server with no stored key never logs in', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final auth = FakeAuthServer(
      supportedAlgorithms: const <String>[authAlgEcdsaP384],
    );
    final runtime = await _bootstrap(
      store: RecoveryKeyStore(backend),
      httpClient: FakeAuthHttpClient(auth.handle),
    );
    _disposeAfterTest(tester, runtime);

    // Wait until the restore read the (empty) store, then let login run.
    await _waitFor(tester, () => backend.reads > 0);
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );

    expect(auth.challengeCount, 0);
    expect(runtime.accountSession!.hasRecoveryKey, isFalse);
    expect(runtime.accountSession!.state, AccountState.unconfigured);
  });

  testWidgets('an empty server endpoint means no session and no login', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    final store = RecoveryKeyStore(backend);
    await store.save(referenceWords);
    final runtime = await _bootstrap(
      store: store,
      initialConfig: '{ schema_version: 1, server: { endpoint: "" } }',
    );
    _disposeAfterTest(tester, runtime);

    expect(runtime.serverOrigin, isNull);
    expect(runtime.accountSession, isNull);
    expect(backend.reads, 0);
  });
}
