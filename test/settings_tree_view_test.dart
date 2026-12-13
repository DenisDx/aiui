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

/// Unmounts the app tree and then awaits runtime disposal so no bootstrap
/// timer survives the test.
void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

void main() {
  testWidgets('collapse/expand all buttons drive the aiset tree view', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);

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

    // The tree-level commands live in the full mode.
    final advanced = find.byKey(const Key('settings-advanced-mode'));
    await tester.ensureVisible(advanced);
    await tester.pumpAndSettle();
    await tester.tap(advanced);
    await tester.pumpAndSettle();
    // The added Set mode section can push the link below a short viewport.
    await tester.ensureVisible(find.byKey(const Key('settings-all-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-all-settings')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-advanced-warning-confirm')));
    await tester.pumpAndSettle();

    final editor = runtime.appConfig.controller!.editor;
    expect(editor.allCollapsed, isFalse);
    expect(editor.allExpanded, isFalse);
    expect(find.text('Collapse all'), findsOneWidget);
    expect(find.text('Expand all'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('settings-collapse-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-collapse-all')));
    await tester.pumpAndSettle();
    expect(editor.allCollapsed, isTrue);
    expect(editor.allExpanded, isFalse);

    await tester.ensureVisible(find.byKey(const Key('settings-expand-all')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-expand-all')));
    await tester.pumpAndSettle();
    expect(editor.allExpanded, isTrue);
    expect(editor.allCollapsed, isFalse);
  });
}
