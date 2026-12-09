import 'dart:convert';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Future<void> _set(AiuiRuntime runtime, String path, Object? value) async {
  final editor = runtime.appConfig.controller!.editor;
  await editor.stageOperations(<AisetOperation>[
    AisetOperation(
      kind: AisetOperationKind.set,
      path: path,
      valueText: jsonEncode(value),
    ),
  ]);
  final outcome = await editor.applyPending();
  expect(
    outcome.status,
    AisetApplyStatus.applied,
    reason: '${outcome.failure}',
  );
}

void main() {
  testWidgets('reset theme clears nested overrides instead of pinning them', (
    tester,
  ) async {
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(runtime.dispose);
    });
    // User overrides that must be cleared, not replaced by default literals.
    await _set(runtime, '/ui/geometry/radius_medium', 20);
    await _set(runtime, '/ui/spacing/medium', 20);
    await _set(runtime, '/ui/density', 'compact');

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
        ),
      ),
    );
    await tester.pumpAndSettle();

    // The appearance card is collapsed by default in the basic mode.
    await tester.tap(find.text('Appearance and language'));
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.byKey(const Key('settings-reset-theme')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('settings-reset-theme')));
    await tester.pumpAndSettle();

    final stored =
        runtime.appConfig.controller!.editor.snapshot!.storedTree as Map;
    final ui = stored['ui'] as Map;
    expect(ui['density'], 'standard');
    expect(ui['theme_mode'], 'system');
    expect(ui['theme_preset'], 'default');
    // Empty containers keep the descriptor defaults reachable AND let a later
    // preset change those roles (a written default would pin them).
    expect(ui['spacing'], isEmpty);
    expect(ui['geometry'], isEmpty);
    expect(ui['typography'], isEmpty);
    expect((ui['palettes'] as Map)['light'], isEmpty);
    expect((ui['palettes'] as Map)['dark'], isEmpty);
  });
}
