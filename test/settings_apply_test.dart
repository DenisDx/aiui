import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart'
    show qwenDefaultModel, qwenLiveModel;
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

/// A stored document with a customized Qwen branch: a non-default model,
/// region and voice, and a recognised workspace id that a preset must keep.
const String _customQwenDocument = '''
{
  schema_version: 1,
  providers: {
    qwen: {
      workspace_id: 'ws-abc',
      region: 'cn-beijing',
      model: 'custom-model-x',
      voice: 'Cherry',
    },
  },
  debug: {},
  debug_secrets: {},
}
''';

/// A stored document with no `providers` branch at all.
const String _noProvidersDocument = '''
{
  schema_version: 1,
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

/// The preset button of the given frontend model id.
Finder _presetButton(String model) =>
    find.byKey(ValueKey<String>('settings-model-preset-$model'));

/// Expands the collapsed voice-model section when its buttons are not built.
Future<void> _openVoiceModel(WidgetTester tester) async {
  if (_presetButton(qwenDefaultModel).evaluate().isNotEmpty) return;
  await tester.tap(find.text('Quick model preset'));
  await tester.pumpAndSettle();
}

/// Taps a voice-model preset, opening the panel first on a compact screen.
Future<void> _tapPreset(WidgetTester tester, String model) async {
  await _openVoiceModel(tester);
  final button = _presetButton(model);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

/// Switches the settings screen to the full tree editor through the warning.
Future<void> _openFullMode(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('settings-advanced-mode')));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const Key('settings-all-settings')));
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

  testWidgets('a model preset applies model, region and voice in one tap', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _customQwenDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _tapPreset(tester, qwenDefaultModel);

    expect(tester.takeException(), isNull);
    final qwen = runtime.appConfig.values.qwen;
    expect(qwen.model, qwenDefaultModel);
    expect(qwen.region, 'ap-southeast-1');
    expect(qwen.voice, isNull, reason: 'the preset clears the voice override');
    expect(
      qwen.workspaceId,
      'ws-abc',
      reason: 'the user workspace must survive a preset',
    );
    expect(
      runtime.appConfig.controller!.editor.snapshot!.sourceText,
      contains('model: "qwen3.8-omni-flash-realtime"'),
    );
  });

  testWidgets('a model preset creates absent providers containers', (
    tester,
  ) async {
    final runtime = await _bootstrap(stored: _noProvidersDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _tapPreset(tester, qwenLiveModel);

    expect(tester.takeException(), isNull);
    final qwen = runtime.appConfig.values.qwen;
    expect(qwen.model, qwenLiveModel);
    expect(qwen.region, 'ap-southeast-1');
    expect(qwen.voice, isNull);
    expect(
      runtime.appConfig.controller!.editor.snapshot!.sourceText,
      contains('qwen'),
      reason: 'the providers/qwen ancestors are created in the same batch',
    );
  });

  testWidgets('the active model preset is highlighted', (tester) async {
    final runtime = await _bootstrap(stored: _legacyDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _openVoiceModel(tester);
    // The effective default (no stored model) marks the primary preset.
    expect(
      tester.widget(_presetButton(qwenDefaultModel)),
      isA<FilledButton>(),
      reason: 'the effective model is the primary preset',
    );
    expect(tester.widget(_presetButton(qwenLiveModel)), isA<OutlinedButton>());

    await _tapPreset(tester, qwenLiveModel);

    expect(
      tester.widget(_presetButton(qwenDefaultModel)),
      isA<OutlinedButton>(),
    );
    expect(
      tester.widget(_presetButton(qwenLiveModel)),
      isA<FilledButton>(),
      reason: 'the highlight follows the applied model',
    );
  });

  testWidgets('the model preset section fits a phone', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(320, 800));

    await tester.tap(find.text('Quick model preset'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(_presetButton(qwenDefaultModel), findsOneWidget);
    expect(_presetButton(qwenLiveModel), findsOneWidget);
  });
}
