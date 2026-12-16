// The Settings "Account" section as a progressive-disclosure panel: always
// open without a collapse control in the basic mode, a normal ExpansionTile in
// the advanced and full modes, and a single title painted by the panel header.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'account/account_test_utils.dart';
import 'auth/auth_fakes.dart';

Future<AiuiRuntime> _bootstrap() => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: const AppConfigBootstrapOptions.memory(),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pump(
  WidgetTester tester,
  AiuiRuntime runtime, {
  required AccountSession session,
  required RecoveryKeyStore store,
}) async {
  tester.view.physicalSize = const Size(1000, 1000);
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
        recoveryKeyStore: store,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _enterAdvanced(WidgetTester tester) async {
  final advanced = find.byKey(const Key('settings-advanced-mode'));
  await tester.ensureVisible(advanced);
  await tester.pumpAndSettle();
  await tester.tap(advanced);
  await tester.pumpAndSettle();
}

Future<void> _enterFull(WidgetTester tester) async {
  await _enterAdvanced(tester);
  final all = find.byKey(const Key('settings-all-settings'));
  await tester.ensureVisible(all);
  await tester.pumpAndSettle();
  await tester.tap(all);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-advanced-warning-confirm')));
  await tester.pumpAndSettle();
}

Finder _accountPanel() => find.byKey(const Key('settings-account'));

Finder _accountToggle() =>
    find.descendant(of: _accountPanel(), matching: find.byType(ExpansionTile));

Finder _accountContent() => find.byKey(const Key('account-settings-section'));

void main() {
  testWidgets('basic mode keeps Account collapsible and collapsed', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    await _pump(
      tester,
      runtime,
      session: session,
      store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    );

    expect(_accountPanel(), findsOneWidget);
    // The section starts collapsed in every mode.
    expect(_accountToggle(), findsOneWidget);
    expect(_accountContent(), findsNothing);
    expect(find.text('Account'), findsOneWidget);

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(_accountContent(), findsOneWidget);
    expect(find.byKey(const Key('account-settings-state')), findsOneWidget);
  });

  testWidgets('basic mode hides timezone and location; advanced shows them', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    await _pump(
      tester,
      runtime,
      session: session,
      store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    );

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('account-settings-name')), findsOneWidget);
    expect(find.byKey(const Key('account-settings-timezone')), findsNothing);
    expect(find.byKey(const Key('account-settings-location')), findsNothing);

    await _enterAdvanced(tester);
    final header = find.text('Account');
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    if (_accountContent().evaluate().isEmpty) {
      await tester.tap(header);
      await tester.pumpAndSettle();
    }
    expect(find.byKey(const Key('account-settings-name')), findsOneWidget);
    expect(find.byKey(const Key('account-settings-timezone')), findsOneWidget);
    expect(find.byKey(const Key('account-settings-location')), findsOneWidget);
  });

  testWidgets('the Account panel header carries a help button', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    await _pump(
      tester,
      runtime,
      session: session,
      store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    );

    final help = find.descendant(
      of: _accountPanel(),
      matching: find.byTooltip('Help'),
    );
    expect(help, findsOneWidget);

    await tester.tap(help);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('help-dialog')), findsOneWidget);
    expect(find.text('About the account section'), findsOneWidget);
  });

  testWidgets('advanced mode makes Account a collapsible panel', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    await _pump(
      tester,
      runtime,
      session: session,
      store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    );
    await _enterAdvanced(tester);

    expect(_accountToggle(), findsOneWidget);
    // Defaults collapsed, then opens on the first tap.
    expect(_accountContent(), findsNothing);

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(_accountContent(), findsOneWidget);
    expect(find.byKey(const Key('account-settings-state')), findsOneWidget);

    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
    expect(_accountContent(), findsNothing);
  });

  testWidgets('full mode keeps the Account panel collapsible and collapsed', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);
    await _pump(
      tester,
      runtime,
      session: session,
      store: RecoveryKeyStore(FakeRecoveryKeyBackend()),
    );
    await _enterFull(tester);

    expect(_accountToggle(), findsOneWidget);
    // Entering full collapses the quick sections; Account follows the same
    // shared expansion state.
    expect(_accountContent(), findsNothing);

    final header = find.text('Account');
    await tester.ensureVisible(header);
    await tester.pumpAndSettle();
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(_accountContent(), findsOneWidget);
  });
}
