// The "AI providers and AI models" settings section: the template-based
// add-provider flow, the id suffix rule, and the per-provider writes into the
// `providers` configuration branch.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart' show qwenDefaultModel;
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// A stored document with one non-Qwen provider (free-form entry) so the
/// enabled toggle and the field writes are not constrained by the Qwen rules.
const String _storedDocument = '''
{
  schema_version: 1,
  providers: {
    my_provider: { enabled: false },
  },
  debug: {},
  debug_secrets: {},
}
''';

Future<AiuiRuntime> _bootstrap(String stored) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(initialText: stored),
  ),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pumpAdvanced(WidgetTester tester, AiuiRuntime runtime) async {
  tester.view.physicalSize = const Size(1000, 1400);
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
  await tester.tap(find.byKey(const Key('settings-advanced-mode')));
  await tester.pumpAndSettle();
  // The AI-providers section starts collapsed; open it for every test.
  final providers = find.byKey(const Key('settings-providers'));
  await tester.ensureVisible(providers);
  await tester.pumpAndSettle();
  await tester.tap(providers);
  await tester.pumpAndSettle();
}

/// Opens the add-provider dialog from the section's top action.
Future<void> _openAddDialog(WidgetTester tester) async {
  final add = find.byKey(const Key('settings-providers-add'));
  await tester.ensureVisible(add);
  await tester.pumpAndSettle();
  await tester.tap(add);
  await tester.pumpAndSettle();
  expect(
    find.byKey(const Key('settings-providers-add-dialog')),
    findsOneWidget,
  );
}

/// Confirms the add-provider dialog and waits for the apply pipeline.
Future<void> _confirmAdd(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('settings-providers-add-confirm')));
  await tester.pumpAndSettle();
}

/// The effective `providers` branch of the runtime.
Map<String, Object?> _providers(AiuiRuntime runtime) {
  final providers = runtime.appConfig.values.root['providers'];
  expect(providers, isA<Map>(), reason: 'the providers branch must exist');
  return (providers! as Map).cast<String, Object?>();
}

void main() {
  testWidgets('lists the configured providers with a fixed id header', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    expect(find.byKey(const Key('settings-providers')), findsOneWidget);
    expect(find.text('AI providers and AI models'), findsOneWidget);
    // The descriptor default provider and the stored free-form one are listed.
    for (final id in const <String>['qwen', 'my_provider']) {
      expect(
        find.byKey(Key('settings-providers-$id-id')),
        findsOneWidget,
        reason: 'provider $id must have a fixed id header',
      );
    }
  });

  testWidgets('adds a Qwen template with the prefilled defaults and a suffix', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    await _openAddDialog(tester);
    await _confirmAdd(tester);

    // `qwen` already exists (descriptor default), so the first add gets `_2`.
    expect(_providers(runtime)['qwen_2'], <String, Object?>{
      'enabled': true,
      'base_url': 'wss://dashscope.aliyuncs.com',
      'model': qwenDefaultModel,
      // The mainland endpoint uses the Beijing region.
      'region': 'cn-beijing',
    });
    expect(
      find.byKey(const Key('settings-providers-qwen_2-id')),
      findsOneWidget,
    );

    // The next add of the same template takes the next free suffix.
    await _openAddDialog(tester);
    await _confirmAdd(tester);
    expect(
      _providers(runtime)['qwen_3'],
      containsPair('base_url', 'wss://dashscope.aliyuncs.com'),
    );
  });

  testWidgets('the international template uses its own endpoint', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    await _openAddDialog(tester);
    await tester.tap(
      find.byKey(const Key('settings-providers-template-qwen-intl')),
    );
    await tester.pumpAndSettle();
    await _confirmAdd(tester);

    expect(_providers(runtime)['qwen_intl'], <String, Object?>{
      'enabled': true,
      'base_url': 'wss://dashscope-intl.aliyuncs.com',
      'model': qwenDefaultModel,
      'region': 'ap-southeast-1',
    });
  });

  testWidgets('the provider list has a scrollbar and the hint wraps', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    // The bounded inner list paints a scrollbar, so clipped rows have a cue.
    expect(
      find.descendant(
        of: find.byKey(const Key('settings-providers')),
        matching: find.byType(Scrollbar),
      ),
      findsOneWidget,
    );

    // The add-provider API-key hint is allowed to wrap instead of truncating
    // with an ellipsis on a narrow dialog.
    await _openAddDialog(tester);
    final field = find.byKey(const Key('settings-providers-api-key'));
    final decoration = tester.widget<TextField>(field).decoration!;
    expect(decoration.helperMaxLines, greaterThanOrEqualTo(3));
    await tester.tap(find.byKey(const Key('settings-providers-add-cancel')));
    await tester.pumpAndSettle();
  });

  testWidgets('the enabled toggle writes through the configuration', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    final toggle = find.byKey(
      const Key('settings-providers-my_provider-enabled'),
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();
    await tester.tap(toggle);
    await tester.pumpAndSettle();

    final provider = _providers(runtime)['my_provider']! as Map;
    expect(provider['enabled'], isTrue);
  });

  testWidgets('the enabled switch has an accessible name', (tester) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    final toggle = find.byKey(
      const Key('settings-providers-my_provider-enabled'),
    );
    await tester.ensureVisible(toggle);
    await tester.pumpAndSettle();

    final handle = tester.ensureSemantics();
    try {
      // The row label is merged into the switch node, so a screen reader
      // announces "Enabled, switch" instead of a bare "switch, off".
      final data = tester.getSemantics(toggle).getSemanticsData();
      expect(data.label, contains('Enabled'));
    } finally {
      handle.dispose();
    }
  });

  testWidgets('field edits write through; invalid JSON is not applied', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    final url = find.byKey(const Key('settings-providers-my_provider-url'));
    final model = find.byKey(const Key('settings-providers-my_provider-model'));
    final other = find.byKey(const Key('settings-providers-my_provider-other'));
    final save = find.byKey(const Key('settings-providers-my_provider-save'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();

    await tester.enterText(url, 'wss://example.test');
    await tester.enterText(model, 'example-model');
    await tester.enterText(other, '{"workspace_id": "ws-1", "region": "eu"}');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    var provider = _providers(runtime)['my_provider']! as Map;
    expect(provider['base_url'], 'wss://example.test');
    expect(provider['model'], 'example-model');
    expect(provider['workspace_id'], 'ws-1');
    expect(provider['region'], 'eu');

    // An invalid JSON object shows an inline error and changes nothing.
    await tester.enterText(other, '{not json');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    provider = _providers(runtime)['my_provider']! as Map;
    expect(provider['model'], 'example-model');
    expect(provider['workspace_id'], 'ws-1');
    expect(find.textContaining('Invalid JSON:'), findsOneWidget);
  });

  testWidgets('the voice field saves a trimmed value and omits empty', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpAdvanced(tester, runtime);

    final voice = find.byKey(
      const Key('settings-providers-my_provider-voice'),
    );
    final save = find.byKey(const Key('settings-providers-my_provider-save'));
    await tester.ensureVisible(voice);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(voice).decoration!.labelText, 'Voice');

    await tester.enterText(voice, '  Tina  ');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    var provider = _providers(runtime)['my_provider']! as Map;
    expect(provider['voice'], 'Tina');

    await tester.ensureVisible(voice);
    await tester.pumpAndSettle();
    await tester.enterText(voice, '   ');
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();
    await tester.tap(save);
    await tester.pumpAndSettle();

    provider = _providers(runtime)['my_provider']! as Map;
    expect(provider.containsKey('voice'), isFalse);
  });
}
