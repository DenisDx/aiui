// Progressive-disclosure modes of the settings screen (basic / advanced /
// full), including the risk warning that guards the full tree editor.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AiuiRuntime> _bootstrap({String? stored}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: stored == null
        ? null
        : AisetMemoryStorage(initialText: stored),
  ),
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
  Future<void> Function()? onSave,
  Future<void> Function()? onLoad,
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
        onDeleteAll: () async {},
        onSaveConfiguration: onSave,
        onLoadConfiguration: onLoad,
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
  final allSettings = find.byKey(const Key('settings-all-settings'));
  await tester.ensureVisible(allSettings);
  await tester.pumpAndSettle();
  await tester.tap(allSettings);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-advanced-warning-confirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens in basic with two collapsed sections', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    expect(find.byKey(const Key('settings-advanced-mode')), findsOneWidget);
    expect(find.text('Appearance and language'), findsOneWidget);
    // The removed "Quick model preset" section must not come back.
    expect(find.text('Quick model preset'), findsNothing);

    // The section is collapsed, so its controls are not built yet.
    expect(find.byKey(const Key('settings-theme-mode')), findsNothing);

    // The full editor, the danger zone and the import/export actions are not
    // part of the basic mode.
    expect(find.byKey(const Key('settings-editor')), findsNothing);
    expect(find.byKey(const Key('settings-danger-zone')), findsNothing);
    expect(find.byKey(const Key('settings-save-config')), findsNothing);
    expect(find.byKey(const Key('settings-load-config')), findsNothing);
  });

  testWidgets('advanced adds the danger zone, save/load and mode actions', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(
      tester,
      runtime,
      onSave: () async {},
      onLoad: () async {},
    );
    await _enterAdvanced(tester);

    expect(find.byKey(const Key('settings-danger-zone')), findsOneWidget);
    expect(find.byKey(const Key('settings-save-config')), findsOneWidget);
    expect(find.byKey(const Key('settings-load-config')), findsOneWidget);
    expect(find.byKey(const Key('settings-switch-simple')), findsOneWidget);
    expect(find.byKey(const Key('settings-all-settings')), findsOneWidget);
    expect(find.byKey(const Key('settings-editor')), findsNothing);
  });

  testWidgets('action buttons share one width inside their group', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(
      tester,
      runtime,
      onSave: () async {},
      onLoad: () async {},
    );
    await _enterAdvanced(tester);

    double widthOf(String key) =>
        tester.getSize(find.byKey(Key(key))).width;

    expect(widthOf('settings-save-config'), widthOf('settings-load-config'));
    expect(widthOf('settings-switch-simple'), widthOf('settings-all-settings'));
  });

  testWidgets('the all-settings link warns and cancel stays in advanced', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);
    await _enterAdvanced(tester);

    final allSettings = find.byKey(const Key('settings-all-settings'));
    await tester.ensureVisible(allSettings);
    await tester.pumpAndSettle();
    await tester.tap(allSettings);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-advanced-warning')), findsOneWidget);
    expect(
      find.text(
        'This mode shows every setting, including dangerous ones. '
        'Changing them can break the application or cause loss of data and '
        'access.',
      ),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const Key('settings-advanced-warning-cancel')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-advanced-warning')), findsNothing);
    expect(find.byKey(const Key('settings-editor')), findsNothing);
    expect(find.byKey(const Key('settings-switch-simple')), findsOneWidget);
  });

  testWidgets('confirming the warning enters full; return goes to basic', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);
    await _enterFull(tester);

    expect(find.byKey(const Key('settings-editor')), findsOneWidget);
    expect(find.byKey(const Key('settings-return-simple')), findsOneWidget);
    expect(find.byKey(const Key('settings-danger-zone')), findsOneWidget);

    await tester.tap(find.byKey(const Key('settings-return-simple')));
    await tester.pumpAndSettle();

    // Return goes straight to basic, not to advanced.
    expect(find.byKey(const Key('settings-advanced-mode')), findsOneWidget);
    expect(find.byKey(const Key('settings-switch-simple')), findsNothing);
    expect(find.byKey(const Key('settings-editor')), findsNothing);
  });

  testWidgets('full collapses the quick sections and expands All settings', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);
    await _enterFull(tester);

    // The new tree panel is present and expanded, so the editor is built.
    expect(find.byKey(const Key('settings-all-settings')), findsOneWidget);
    expect(find.text('All settings'), findsOneWidget);
    expect(find.byKey(const Key('settings-editor')), findsOneWidget);

    // Entering full collapsed the other sections: their controls stay unbuilt.
    expect(find.byKey(const Key('settings-theme-mode')), findsNothing);
    expect(find.byKey(const Key('settings-server-address')), findsNothing);
    expect(
      tester.getSize(find.byKey(const Key('settings-appearance'))).height,
      lessThan(100),
      reason: 'the appearance card must be collapsed in the full mode',
    );
  });

  testWidgets('switch to simple mode returns to basic', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);
    await _enterAdvanced(tester);

    final switchSimple = find.byKey(const Key('settings-switch-simple'));
    await tester.ensureVisible(switchSimple);
    await tester.pumpAndSettle();
    await tester.tap(switchSimple);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-advanced-mode')), findsOneWidget);
    expect(find.byKey(const Key('settings-danger-zone')), findsNothing);
  });

  testWidgets('save and load buttons forward to the shell callbacks', (
    tester,
  ) async {
    var saves = 0;
    var loads = 0;
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(
      tester,
      runtime,
      onSave: () async => saves++,
      onLoad: () async => loads++,
    );
    await _enterAdvanced(tester);

    final save = find.byKey(const Key('settings-save-config'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();
    final load = find.byKey(const Key('settings-load-config'));
    await tester.ensureVisible(load);
    await tester.pumpAndSettle();
    await tester.tap(load);
    await tester.pumpAndSettle();

    expect(saves, 1);
    expect(loads, 1);
  });

  testWidgets('a document with ui.settings_mode advanced opens advanced', (
    tester,
  ) async {
    final runtime = await _bootstrap(
      stored: '''
{
  schema_version: 1,
  ui: { settings_mode: 'advanced' },
}
''',
    );
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    expect(find.byKey(const Key('settings-switch-simple')), findsOneWidget);
    expect(find.byKey(const Key('settings-advanced-mode')), findsNothing);
    expect(find.byKey(const Key('settings-editor')), findsNothing);
  });

  testWidgets('switching modes persists ui.settings_mode', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    expect(runtime.appConfig.values.uiSettingsMode, 'basic');

    await _enterAdvanced(tester);
    expect(runtime.appConfig.values.uiSettingsMode, 'advanced');
    expect(
      runtime.appConfig.controller!.editor.snapshot!.sourceText,
      contains('settings_mode: "advanced"'),
    );

    final switchSimple = find.byKey(const Key('settings-switch-simple'));
    await tester.ensureVisible(switchSimple);
    await tester.pumpAndSettle();
    await tester.tap(switchSimple);
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.uiSettingsMode, 'basic');
    expect(
      runtime.appConfig.controller!.editor.snapshot!.sourceText,
      contains('settings_mode: "basic"'),
    );
  });

  testWidgets('a new visit restores the persisted basic or advanced mode', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);
    await _enterFull(tester);
    expect(find.byKey(const Key('settings-editor')), findsOneWidget);

    // Remount the screen: full is never persisted; the basic/advanced choice
    // made on the way to full (advanced) is restored.
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pump(tester, runtime);

    expect(find.byKey(const Key('settings-switch-simple')), findsOneWidget);
    expect(find.byKey(const Key('settings-advanced-mode')), findsNothing);
    expect(find.byKey(const Key('settings-editor')), findsNothing);

    // Returning to simple persists basic for the next visit.
    final switchSimple = find.byKey(const Key('settings-switch-simple'));
    await tester.ensureVisible(switchSimple);
    await tester.pumpAndSettle();
    await tester.tap(switchSimple);
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
    await tester.pumpAndSettle();
    await _pump(tester, runtime);

    expect(find.byKey(const Key('settings-advanced-mode')), findsOneWidget);
    expect(find.byKey(const Key('settings-editor')), findsNothing);
  });
}
