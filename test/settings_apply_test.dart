import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A stored document that predates the `ui` branch (the shape reported by the
/// user: only providers and debug containers).
const String _legacyDocument = '''
{
  schema_version: 1,
  providers: { qwen: {} },
  debug: {},
  debug_secrets: {},
}
''';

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

Future<void> _pump(
  WidgetTester tester,
  AiuiRuntime runtime, {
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
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _choose(WidgetTester tester, Key key, String option) async {
  await _openAppearance(tester);
  await tester.ensureVisible(find.byKey(key));
  await tester.tap(find.byKey(key));
  await tester.pumpAndSettle();
  await tester.tap(find.text(option).last);
  await tester.pumpAndSettle();
}

/// Expands the collapsed appearance section when its controls are not built.
Future<void> _openAppearance(WidgetTester tester) async {
  if (find.byKey(const Key('settings-theme-mode')).evaluate().isNotEmpty) {
    return;
  }
  await tester.tap(find.text('Appearance and language'));
  await tester.pumpAndSettle();
}

/// Switches the settings screen to the full tree editor through the warning.
Future<void> _openFullMode(WidgetTester tester) async {
  final advanced = find.byKey(const Key('settings-advanced-mode'));
  await tester.ensureVisible(advanced);
  await tester.pumpAndSettle();
  await tester.tap(advanced);
  await tester.pumpAndSettle();
  final all = find.byKey(const Key('settings-all-settings'));
  await tester.ensureVisible(all);
  await tester.pumpAndSettle();
  await tester.tap(all);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-advanced-warning-confirm')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('theme mode applies when the document has no ui branch', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _legacyDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _choose(tester, const Key('settings-theme-mode'), 'Dark');

    expect(tester.takeException(), isNull);
    expect(runtime.appConfig.values.uiThemeMode, 'dark');
    // The parent branch was created in the same batch as the value.
    expect(
      runtime.appConfig.controller!.editor.snapshot!.storedTree,
      contains('ui'),
    );
    expect(
      runtime.appConfig.controller!.editor.snapshot!.sourceText,
      contains('theme_mode: "dark"'),
    );
  });

  testWidgets('language applies through a missing ui/localization parent', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _legacyDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _choose(tester, const Key('settings-language'), 'Русский');

    expect(tester.takeException(), isNull);
    expect(runtime.appConfig.values.uiLocalizationMode, 'manual');
    expect(runtime.appConfig.values.uiSelectedLocale, 'ru');
    expect(
      runtime.appConfig.controller!.editor.snapshot!.sourceText,
      contains('localization:'),
    );
  });

  testWidgets('density applies when the document has no ui branch', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _legacyDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _choose(tester, const Key('settings-density'), 'Compact');

    expect(tester.takeException(), isNull);
    expect(runtime.appConfig.values.uiDensity, 'compact');
    expect(
      runtime.appConfig.controller!.editor.isDirty,
      isFalse,
      reason: 'a successful apply retires the staged batch',
    );
  });

  testWidgets('discard clears both the refusal notice and the draft', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    // `ui.layout.width_percent` has a minimum of 1; 0 is a valid integer draft
    // and an invalid setting, so the shared pipeline refuses it.
    await _openAppearance(tester);
    final width = find.byKey(const Key('settings-width-percent'));
    await tester.enterText(width, '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('The change was not stored'),
      findsOneWidget,
      reason: 'the refusal must name the failed change',
    );
    expect(runtime.appConfig.values.uiLayout['width_percent'], 100);

    final cancel = find.byKey(const Key('settings-cancel-appearance'));
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();

    expect(
      find.textContaining('The change was not stored'),
      findsNothing,
      reason: 'discard must dismiss the validation error',
    );
    expect(runtime.appConfig.controller!.editor.isDirty, isFalse);
    expect(runtime.appConfig.values.uiLayout['width_percent'], 100);
  });

  testWidgets('the editor toolbar discard also clears the refusal notice', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    // The aiset toolbar discard exists in the full tree editor.
    await _openFullMode(tester);
    // The full mode collapses the quick sections; open the appearance card to
    // reach its width fields.
    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();
    // The pixel threshold has a minimum of 320; 0 is refused by the pipeline.
    final threshold = find.byKey(const Key('settings-width-threshold'));
    await tester.enterText(threshold, '0');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(find.textContaining('The change was not stored'), findsOneWidget);

    // The aiset editor has its own Discard; it does not go through the host
    // cancel, so the route listens for the draft becoming clean instead.
    runtime.appConfig.controller!.editor.clearStaged();
    await tester.pumpAndSettle();

    expect(find.textContaining('The change was not stored'), findsNothing);
    expect(runtime.appConfig.controller!.editor.isDirty, isFalse);
  });

  testWidgets('the appearance grid reflows without overflow on a phone', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(320, 800));

    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    for (final key in const <Key>[
      Key('settings-theme-preset'),
      Key('settings-theme-mode'),
      Key('settings-density'),
      Key('settings-language'),
    ]) {
      expect(find.byKey(key), findsOneWidget);
    }
    // One column on a 320 px viewport: all four controls share the left edge.
    final left = tester
        .getTopLeft(find.byKey(const Key('settings-theme-preset')))
        .dx;
    for (final key in const <Key>[
      Key('settings-theme-mode'),
      Key('settings-density'),
      Key('settings-language'),
    ]) {
      expect(tester.getTopLeft(find.byKey(key)).dx, left);
    }
  });
}
