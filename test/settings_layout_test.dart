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
  Future<void> Function()? onDeleteAll,
  Future<void> Function()? onSave,
  Future<void> Function()? onLoad,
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
        onDeleteAll: onDeleteAll,
        onSaveConfiguration: onSave,
        onLoadConfiguration: onLoad,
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
  testWidgets('the danger zone matches the action group width', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(
      tester,
      runtime,
      size: const Size(1280, 1200),
      onDeleteAll: () async {},
      onSave: () async {},
      onLoad: () async {},
    );

    await tester.tap(find.byKey(const Key('settings-advanced-mode')));
    await tester.pumpAndSettle();

    final delete = find.byKey(const Key('settings-delete-all'));
    await tester.ensureVisible(delete);
    await tester.pumpAndSettle();

    // Save/load define the shared action-group box; the danger-zone block is a
    // single full-width action and must span exactly that box (no card margin
    // or extra outer inset).
    final save = tester.getRect(find.byKey(const Key('settings-save-config')));
    final load = tester.getRect(find.byKey(const Key('settings-load-config')));
    final danger = tester.getRect(delete);
    expect(danger.left, moreOrLessEquals(save.left, epsilon: 0.5));
    expect(danger.right, moreOrLessEquals(load.right, epsilon: 0.5));
  });

  testWidgets('the full-mode exit button uses the action group width', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(
      tester,
      runtime,
      size: const Size(1280, 1200),
      onDeleteAll: () async {},
      onSave: () async {},
      onLoad: () async {},
    );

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
    await tester.tap(
      find.byKey(const Key('settings-advanced-warning-confirm')),
    );
    await tester.pumpAndSettle();

    final exit = tester.getRect(
      find.byKey(const Key('settings-return-simple')),
    );
    final save = tester.getRect(find.byKey(const Key('settings-save-config')));
    final load = tester.getRect(find.byKey(const Key('settings-load-config')));
    expect(exit.left, moreOrLessEquals(save.left, epsilon: 0.5));
    expect(exit.right, moreOrLessEquals(load.right, epsilon: 0.5));
  });

  testWidgets('a desktop appearance row keeps its value next to the label', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1400, 900));

    // The appearance card starts collapsed in the basic mode.
    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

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
    await _openFullMode(tester);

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
      tester.getSize(find.byKey(const Key('settings-appearance'))).height,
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
    await _openFullMode(tester);

    // Compact widths start collapsed so the tree is usable immediately.
    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(const Key('settings-editor'))).height,
      greaterThan(100),
      reason: 'the expanded panel must not consume the whole viewport',
    );

    // The strip scrolls when the expanded card is taller than its share, and
    // the reset/cancel commands stay reachable at the end of it.
    final cancel = find.byKey(const Key('settings-cancel-appearance'));
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
    expect(tester.getRect(cancel).bottom, lessThanOrEqualTo(568));
    expect(
      find.ancestor(of: cancel, matching: find.byType(Scrollbar)),
      findsWidgets,
    );
  });

  testWidgets('a 390px phone can reach the whole appearance card', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(390, 844));

    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    // The expanded card is taller than the window, so the page scrolls. The
    // last command row must still be fully visible after scrolling to it,
    // instead of being clipped inside a fixed-height box.
    final cancel = find.byKey(const Key('settings-cancel-appearance'));
    expect(cancel, findsOneWidget);
    await tester.ensureVisible(cancel);
    await tester.pumpAndSettle();
    expect(tester.getRect(cancel).bottom, lessThan(844));
    expect(
      tester.getRect(find.byKey(const Key('settings-reset-appearance'))).bottom,
      lessThan(844),
    );
    expect(
      find.ancestor(of: cancel, matching: find.byType(Scrollbar)),
      findsWidgets,
    );
  });

  testWidgets('the appearance card draws one rule above the tree', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1400, 900));
    await _openFullMode(tester);

    // The expanded expansion tiles must not add a second line above the
    // storage strip; the strip's own divider is the only rule.
    final context = tester.element(find.text('Appearance and language'));
    final shape = ExpansionTileTheme.of(context).shape;
    expect(shape, isA<Border>());
    expect((shape! as Border).bottom, BorderSide.none);
    expect(find.byType(Divider), findsWidgets);
  });

  testWidgets('the two working-area fields share one value column', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(390, 844));

    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    // Both controls are laid out in the same column regardless of their
    // labels' widths, so the stacked fields read as a table, not a stagger.
    final percent = tester.getRect(
      find.byKey(const Key('settings-width-percent')),
    );
    final threshold = tester.getRect(
      find.byKey(const Key('settings-width-threshold')),
    );
    expect((percent.left - threshold.left).abs(), lessThan(1));
    expect((percent.right - threshold.right).abs(), lessThan(1));
  });

  testWidgets('the working-area fields sit side by side on a desktop', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1400, 900));

    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    final percent = tester.getRect(
      find.byKey(const Key('settings-width-percent')),
    );
    final threshold = tester.getRect(
      find.byKey(const Key('settings-width-threshold')),
    );
    expect(percent.top, moreOrLessEquals(threshold.top, epsilon: 1));
    expect(threshold.left, greaterThan(percent.right));
  });

  testWidgets('the appearance reset actions share one width and cancel is separate', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1400, 900));

    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    final labels = <String>[
      'Reset all appearance',
      'Reset theme',
      'Reset layout',
      'Reset language',
      'Reset conversation',
    ];
    final rects = <Rect>[];
    for (final label in labels) {
      final button = find.widgetWithText(OutlinedButton, label);
      expect(button, findsOneWidget);
      rects.add(tester.getRect(button));
    }
    for (final rect in rects.skip(1)) {
      expect(rect.width, moreOrLessEquals(rects.first.width, epsilon: 0.5));
      expect((rect.top - rects.first.top).abs(), lessThan(10));
    }
    final groupBottom = rects
        .map((rect) => rect.bottom)
        .reduce((a, b) => a > b ? a : b);
    final cancel = tester.getRect(
      find.byKey(const Key('settings-cancel-appearance')),
    );
    expect(cancel.top, greaterThanOrEqualTo(groupBottom));
  });

  testWidgets('descriptor-declared palette roles are visible and editable', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1000, 1000));
    await _openFullMode(tester);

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

  testWidgets('the working-area width settings are visible and apply', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(1400, 900));

    // `ui.layout` is nested under the collapsed `ui` tree node; the appearance
    // panel surfaces both knobs so they do not need two expansions.
    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();
    final width = find.byKey(const Key('settings-width-percent'));
    final threshold = find.byKey(const Key('settings-width-threshold'));
    expect(width, findsOneWidget);
    expect(threshold, findsOneWidget);
    // The same titles also label the tree rows under `ui.layout`.
    expect(find.text('Working-area width share (%)'), findsWidgets);
    expect(find.text('Working-area pixel threshold'), findsWidgets);

    await tester.enterText(width, '80');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();

    expect(runtime.appConfig.values.uiLayout['width_percent'], 80);
    expect(tester.widget<TextField>(width).controller!.text, '80');
  });

  testWidgets('the storage id and revision token are selectable', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime, size: const Size(320, 800));
    await _openFullMode(tester);

    final storage = find.text('Storage: memory');
    final revision = find.textContaining('Revision sha256:');
    expect(storage, findsOneWidget);
    expect(revision, findsOneWidget);
    // A user reporting a configuration problem must be able to copy both.
    expect(
      find.ancestor(of: storage, matching: find.byType(SelectionArea)),
      findsOneWidget,
    );
    expect(
      find.ancestor(of: revision, matching: find.byType(SelectionArea)),
      findsOneWidget,
    );
  });
}
