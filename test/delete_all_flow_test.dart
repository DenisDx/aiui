// End-to-end settings wipe (proposal T11): key, session and config reset.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/main.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';
import 'server/fake_server_http.dart';

/// Bootstraps a runtime with a stored key and one non-default UI value.
Future<AiuiRuntime> _bootstrap(FakeRecoveryKeyBackend backend) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'debug: { server_base_url: "http://localhost:8081" }, '
          'ui: { theme_mode: "light" } }',
    ),
  ),
  recoveryKeyStore: RecoveryKeyStore(backend),
  httpClient: FakeHttpClient(
    (_) => errorResponse('OFFLINE', 'offline test server', status: 503),
  ),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _dismissPreparedConfirmation(WidgetTester tester) async {
  final reject = find.byKey(const Key('chat-confirm-reject'));
  if (reject.evaluate().isEmpty) return;
  await tester.tap(reject, warnIfMissed: false);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('deleting everything clears the key, session and settings', (
    tester,
  ) async {
    final backend = FakeRecoveryKeyBackend();
    await RecoveryKeyStore(backend).save(referenceWords);
    final runtime = await _bootstrap(backend);
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();
    await _dismissPreparedConfirmation(tester);

    // The stored key was restored, no start screen is shown and the custom
    // theme value is active.
    expect(runtime.accountSession, isNotNull);
    expect(runtime.accountSession!.hasRecoveryKey, isTrue);
    expect(runtime.appConfig.values.uiThemeMode, 'light');
    expect(find.byKey(const Key('start-screen')), findsNothing);

    await runtime.taskStore.save(
      TaskRecord(
        taskId: 'task-to-wipe',
        tool: 'echo',
        state: TaskState.running,
        epoch: 0,
        createdAt: 1,
        updatedAt: 1,
      ),
    );
    expect(await runtime.taskStore.records(), hasLength(1));

    await runtime.memoryStore.save(
      const MemoryRecord(id: 'mem-to-wipe', text: 'private note', time: 1),
    );
    expect(await runtime.memoryStore.records(), hasLength(1));

    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiui-menu-settings')));
    await tester.pumpAndSettle();

    // The danger zone is an advanced-mode action. The always-visible server
    // section pushes the mode button below a 600 px viewport, so scroll first.
    final advanced = find.byKey(const Key('settings-advanced-mode'));
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(advanced);
    await tester.pumpAndSettle();

    final danger = find.byKey(const Key('settings-delete-all'));
    expect(danger, findsOneWidget);
    await tester.ensureVisible(danger);
    await tester.pumpAndSettle();
    await tester.tap(danger);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('delete-all-dialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('delete-all-confirm')));
    await tester.pumpAndSettle();

    // Key document and session key are gone.
    expect(backend.text, isNull);
    expect(backend.clears, greaterThanOrEqualTo(1));
    expect(runtime.accountSession!.hasRecoveryKey, isFalse);

    // The configuration is back to its defaults.
    expect(runtime.appConfig.values.uiThemeMode, 'system');

    // The task store was cleared record by record and the memory store was
    // cleared with its own operation.
    expect(await runtime.taskStore.records(), isEmpty);
    expect(await runtime.memoryStore.records(), isEmpty);

    // The app returns to the fresh state and offers the start screen again.
    expect(find.byKey(const Key('start-screen')), findsOneWidget);
  });
}
