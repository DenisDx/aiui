// The app menu uses MenuAnchor; "Server operations" expands to devices/authorize.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/main.dart';
import 'package:aiui/presentation/server/xiaozhi_devices_screen.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  testWidgets('the server operations submenu opens the devices screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1000, 900);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: AisetMemoryStorage(
          initialText:
              '{ schema_version: 1, '
              'server: { endpoint: "" }, '
              'debug: { server_base_url: "http://localhost:8081" } }',
        ),
      ),
    );
    addTearDown(() async {
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(runtime.dispose);
    });

    await tester.pumpWidget(AiuiApp(runtime: runtime));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aiui-menu-server')), findsOneWidget);

    await tester.tap(find.byKey(const Key('aiui-menu-server')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('aiui-menu-server-devices')), findsOneWidget);
    expect(find.byKey(const Key('aiui-menu-server-authorize')), findsOneWidget);

    await tester.tap(find.byKey(const Key('aiui-menu-server-devices')));
    await tester.pumpAndSettle();
    expect(find.byType(XiaozhiDevicesScreen), findsOneWidget);
  });
}
