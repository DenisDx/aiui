import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/aiui_shell.dart';
import 'package:aiui/presentation/mcp_servers_page.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/settings_file_picker.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiui_core/aiui_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

final class _RecordingPicker implements AppConfigFilePicker {
  _RecordingPicker({this.openResult});

  PickedConfigFile? openResult;
  String? lastText;
  String? lastName;

  @override
  bool get available => true;

  @override
  Future<PickedConfigFile?> openConfig({int? maxBytes}) async => openResult;

  @override
  Future<bool> saveText({
    required String suggestedName,
    required String text,
  }) async {
    lastName = suggestedName;
    lastText = text;
    return true;
  }
}

Future<AiuiRuntime> _bootstrap({
  AppConfigBootstrapOptions? options,
  AppConfigFilePicker? configPicker,
  AppConfigRuntime? appConfig,
}) => bootstrapAiui(
  locale: 'en',
  taskStore: InMemoryTaskStore(),
  memoryStore: InMemoryMemoryStore(),
  braveToolsEnabled: false,
  appConfigOptions: options ?? const AppConfigBootstrapOptions.memory(),
  configFilePicker: configPicker,
  appConfig: appConfig,
);

PickedConfigFile _file(String text) => PickedConfigFile(
  name: 'config.json5',
  bytes: Uint8List.fromList(utf8.encode(text)),
);

/// Pumps the shell and dismisses the demo's prepared confirmation dialog so
/// the app-bar menu is reachable.
Future<void> _pumpApp(WidgetTester tester, AiuiRuntime runtime) async {
  await tester.pumpWidget(MaterialApp(home: AiuiShell(runtime: runtime)));
  await tester.pumpAndSettle();
  final reject = find.byKey(const Key('chat-confirm-reject'));
  if (reject.evaluate().isNotEmpty) {
    await tester.tap(reject);
    await tester.pumpAndSettle();
  }
}

/// Unmounts the app tree and then awaits runtime disposal so no bootstrap
/// timer survives the test.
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
  testWidgets('the settings page renders the generated tree', (tester) async {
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

    // The screen opens in the basic mode; the full editor is one level deeper.
    expect(find.byKey(const Key('settings-advanced-mode')), findsOneWidget);
    await _openFullMode(tester);
    expect(find.byKey(const Key('settings-editor')), findsOneWidget);
    expect(find.byType(AisetEditor), findsOneWidget);
  });

  testWidgets('Save writes a secret-stripped copy and reports no apply', (
    tester,
  ) async {
    final picker = _RecordingPicker();
    final runtime = await _bootstrap(configPicker: picker);
    _disposeAfterTest(tester, runtime);

    await _pumpApp(tester, runtime);

    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiui-menu-save')));
    await tester.pumpAndSettle();

    expect(picker.lastText, isNotNull);
    expect(picker.lastName, 'aiui-settings.json5');
    expect(find.text('Configuration saved'), findsOneWidget);
    expect(find.textContaining('Applied settings: unchanged'), findsOneWidget);
    expect(find.textContaining('Configuration'), findsWidgets);
  });

  testWidgets('an invalid import is refused and changes nothing', (
    tester,
  ) async {
    final picker = _RecordingPicker(
      openResult: _file(
        '{ schema_version: 1, ui: { layout: { medium_min_width: 2000, '
        'expanded_min_width: 1200 } } }',
      ),
    );
    final runtime = await _bootstrap(configPicker: picker);
    _disposeAfterTest(tester, runtime);
    final before = runtime.appConfig.controller!.revision;

    await _pumpApp(tester, runtime);
    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiui-menu-load')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('load-refused-dialog')), findsOneWidget);
    expect(find.textContaining('Nothing changed'), findsWidgets);
    expect(runtime.appConfig.controller!.revision, before);
  });

  testWidgets('the load review calls the whole-document policy advisory', (
    tester,
  ) async {
    final picker = _RecordingPicker();
    final runtime = await _bootstrap(configPicker: picker);
    _disposeAfterTest(tester, runtime);
    final exported = await runtime.appConfig.controller!.export();
    picker.openResult = _file(exported.sourceText!);

    await _pumpApp(tester, runtime);
    await tester.tap(find.byKey(const Key('aiui-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('aiui-menu-load')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('load-review-dialog')), findsOneWidget);
    expect(find.textContaining('advisory'), findsOneWidget);
    expect(find.textContaining('reload or restart'), findsOneWidget);

    await tester.tap(find.byKey(const Key('load-review-commit')));
    await tester.pumpAndSettle();

    expect(find.text('Configuration import stored'), findsOneWidget);
    expect(find.textContaining('Stored: yes'), findsOneWidget);
    expect(find.textContaining('advisory'), findsOneWidget);
  });

  testWidgets('MCP approval toggles persist in the AppConfig', (tester) async {
    final config = await AppConfigRuntime.open(
      const AppConfigBootstrapOptions.memory(),
    );
    addTearDown(config.dispose);
    final imported = await config.controller!.loadText('''
{ schema_version: 1,
  tools: { mcp: { servers: [
    { id: 'remote', host: 'example.test' }
  ] } } }
''');
    expect(imported.stored, isTrue, reason: imported.failureMessage);
    final runtime = await _bootstrap(appConfig: config);
    _disposeAfterTest(tester, runtime);

    await tester.pumpWidget(
      MaterialApp(home: McpServersScreen(appConfig: runtime.appConfig)),
    );
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.mcpServers.single.approved, isFalse);

    await tester.tap(find.byKey(const Key('mcp-approved-0')));
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.mcpServers.single.approved, isTrue);

    await tester.tap(find.byKey(const Key('mcp-allowed-tools-0')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const Key('mcp-allowed-tools-input')),
      'search, fetch',
    );
    await tester.tap(find.byKey(const Key('mcp-allowed-tools-save')));
    await tester.pumpAndSettle();
    expect(runtime.appConfig.values.mcpServers.single.allowedTools, <String>[
      'search',
      'fetch',
    ]);
  });

  testWidgets('the unavailable settings page repairs from a file', (
    tester,
  ) async {
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, ui: { layout: { medium_min_width: 2000, '
          'expanded_min_width: 1200 } } }',
    );
    final picker = _RecordingPicker(openResult: _file('{ schema_version: 1 }'));
    final runtime = await _bootstrap(
      options: AppConfigBootstrapOptions.memory(memoryStorage: storage),
      configPicker: picker,
    );
    _disposeAfterTest(tester, runtime);
    expect(runtime.appConfig.available, isFalse);

    await tester.pumpWidget(
      MaterialApp(
        home: SettingsScreen(
          appConfig: runtime.appConfig,
          registry: runtime.registry,
          filePicker: picker,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Validity rules violated'), findsOneWidget);
    await tester.tap(find.byKey(const Key('settings-repair')));
    await tester.pumpAndSettle();

    expect(runtime.appConfig.available, isTrue);
    expect(find.byKey(const Key('settings-editor')), findsOneWidget);
  });
}
