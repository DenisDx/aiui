// The advanced "Server configuration" placeholder panel and the conflict
// dialog (help detail, choice result).

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/server/server_config_sync.dart';
import 'package:aiui/server/server_models.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

const String _storedDocument = '''
{
  schema_version: 1,
}
''';

Future<AiuiRuntime> _bootstrap() => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: AppConfigBootstrapOptions.memory(
    memoryStorage: AisetMemoryStorage(initialText: _storedDocument),
  ),
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pumpSettings(WidgetTester tester, AiuiRuntime runtime) async {
  tester.view.physicalSize = const Size(1000, 1800);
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

ServerConfigSyncConflict _conflict() => const ServerConfigSyncConflict(
  server: ServerConfigDocument(
    config: <String, Object?>{
      'nodes': <String, Object?>{'server': <String, Object?>{}},
    },
    revision: 'server-rev',
  ),
  local: ServerConfigLocalState(
    content: <String, Object?>{
      'nodes': <String, Object?>{'device': <String, Object?>{}},
    },
    revision: 'device-rev',
    dirty: true,
  ),
);

void main() {
  testWidgets('the panel is hidden in the basic mode', (tester) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);

    expect(find.byKey(const Key('settings-server-config')), findsNothing);
  });

  testWidgets('the advanced panel is a disabled placeholder with help', (
    tester,
  ) async {
    final runtime = await _bootstrap();
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);

    await tester.tap(find.byKey(const Key('settings-advanced-mode')));
    await tester.pumpAndSettle();

    final panel = find.byKey(const Key('settings-server-config'));
    await tester.ensureVisible(panel);
    await tester.pumpAndSettle();
    await tester.tap(panel);
    await tester.pumpAndSettle();

    expect(
      find.descendant(of: panel, matching: find.text('Server configuration')),
      findsWidgets,
    );
    final field = tester.widget<TextField>(
      find.byKey(const Key('settings-server-config-placeholder')),
    );
    expect(field.enabled, isFalse);
    final button = tester.widget<OutlinedButton>(
      find.byKey(const Key('settings-server-config-edit')),
    );
    expect(button.onPressed, isNull);

    await tester.tap(
      find.descendant(of: panel, matching: find.byIcon(Icons.help_outline)),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('help-dialog')), findsOneWidget);
    final helpBody = tester.widget<Text>(
      find.byKey(const Key('help-dialog-body')),
    );
    expect(helpBody.data, contains('account server'));
  });

  testWidgets(
    'the conflict dialog explains both revisions and returns the choice',
    (tester) async {
      ServerConfigConflictChoice? choice;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              key: const Key('open-conflict'),
              onPressed: () => showServerConfigConflictDialog(
                context,
                _conflict(),
              ).then((value) => choice = value),
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const Key('open-conflict')));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('server-config-conflict')), findsOneWidget);
      expect(find.text('Settings changed in both places'), findsOneWidget);
      expect(find.text('Use this device\'s settings'), findsOneWidget);
      expect(find.text('Use the server\'s settings'), findsOneWidget);

      await tester.tap(
        find.descendant(
          of: find.byKey(const Key('server-config-conflict')),
          matching: find.byIcon(Icons.help_outline),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('help-dialog')), findsOneWidget);
      final helpBody = tester.widget<Text>(
        find.byKey(const Key('help-dialog-body')),
      );
      expect(helpBody.data, contains('device-rev'));
      expect(helpBody.data, contains('server-rev'));
      expect(helpBody.data, contains('revision'));

      await tester.tap(find.byKey(const Key('help-dialog-close')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const Key('server-config-conflict-use-device')),
      );
      await tester.pumpAndSettle();

      expect(choice, ServerConfigConflictChoice.useDevice);
    },
  );
}
