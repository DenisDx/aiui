import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<AiuiRuntime> _bootstrap() => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: const AppConfigBootstrapOptions.memory(),
);

Future<void> _pump(
  WidgetTester tester,
  AiuiRuntime runtime, {
  required Size size,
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

void main() {
  testWidgets('a desktop appearance row keeps its value next to the label', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1400, 900));

    final label = find.text('Theme preset').first;
    final dropdown = find.byKey(const Key('settings-theme-preset'));
    expect(label, findsOneWidget);
    expect(dropdown, findsOneWidget);

    final labelRect = tester.getRect(label);
    final dropdownRect = tester.getRect(dropdown);
    // The old `Expanded(label)` layout put the control ~1200 px away at this
    // width; the record only needs to prove the value stays adjacent.
    expect(
      dropdownRect.left - labelRect.right,
      lessThan(64),
      reason: 'label and value must not be separated by a large gap',
    );
    // The whole appearance column shares the editor form cap.
    expect(
      dropdownRect.right,
      lessThan(1400 - (1400 - 840) / 2),
      reason: 'the appearance column must stay inside the 840 px form cap',
    );
  });

  testWidgets('a phone keeps the storage label readable beside the revision', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(320, 800));

    expect(tester.takeException(), isNull);
    final storage = find.text('Storage: memory');
    expect(storage, findsOneWidget);
    // The old `Expanded(storage)` row squeezed this line to a handful of
    // characters because the unbreakable revision hash took all the width.
    expect(
      tester.getSize(storage).width,
      greaterThan(100),
      reason: 'the storage label must keep a readable width on a phone',
    );
    expect(find.textContaining('Revision sha256:'), findsOneWidget);
    // A fresh compact screen starts with the appearance panel collapsed.
    expect(
      tester.getSize(find.byType(ExpansionTile)).height,
      lessThan(100),
      reason: 'the compact layout must leave the tree the viewport',
    );
  });

  testWidgets('a short phone keeps the tree usable with the panel expanded', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(320, 568));

    // Compact widths start collapsed so the tree is usable immediately.
    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(const Key('settings-editor'))).height,
      greaterThan(100),
      reason: 'the expanded panel must not consume the whole viewport',
    );
  });

  testWidgets('descriptor-declared palette roles are visible and editable', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1000, 1000));

    // `ui.palettes.light.primary` has no stored value and no descriptor
    // default; the host opts into the aiset absent-keys view so the role is
    // rendered instead of being invisible inside an empty `{…}` container.
    expect(
      find.byKey(
        const ValueKey<String>('node-row:/ui/palettes/light/primary'),
        skipOffstage: false,
      ),
      findsOneWidget,
    );
  });
}
