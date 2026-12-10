// The "MCP servers" settings section: the AIUI-server MCP switch writing
// `tools.mcp.use_aiui`, its disabled state without a connected server, and the
// placeholder server list with a disabled Add action.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/account_session.dart';
import 'package:aiui/auth/auth_client.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth/auth_fakes.dart';
import 'account/account_test_utils.dart';

/// A stored document that never set the AIUI MCP flag, so the switch starts
/// off and the test proves the write.
const String _storedDocument = '''
{
  schema_version: 1,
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

/// A session that holds an API token, i.e. the connected server state.
AccountSession _connectedSession() => AccountSession(
  client: AuthClient(
    origin: Uri.parse('https://server.test'),
    httpClient: FakeAuthHttpClient(
      (_) async => authError('NOT_FOUND', 'No transport in this test.'),
    ),
  ),
  apiToken: 'test-token',
);

void _disposeAfterTest(WidgetTester tester, AiuiRuntime runtime) {
  addTearDown(() async {
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(runtime.dispose);
  });
}

Future<void> _pumpSettings(
  WidgetTester tester,
  AiuiRuntime runtime, {
  AccountSession? session,
}) async {
  tester.view.physicalSize = const Size(1000, 1600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
  await tester.pumpWidget(
    MaterialApp(
      home: SettingsScreen(
        appConfig: runtime.appConfig,
        registry: runtime.registry,
        filePicker: runtime.configFilePicker,
        accountSession: session,
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// Opens the advanced mode (the MCP section is not part of the basic mode).
Future<void> _enterAdvanced(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('settings-advanced-mode')));
  await tester.pumpAndSettle();
}

/// Expands the collapsed MCP section.
Future<void> _openMcp(WidgetTester tester) async {
  final mcp = find.byKey(const Key('settings-mcp'));
  await tester.ensureVisible(mcp);
  await tester.pumpAndSettle();
  await tester.tap(mcp);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('the section is hidden in the basic mode', (tester) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);

    expect(find.byKey(const Key('settings-mcp')), findsNothing);
  });

  testWidgets('the section is present in the full mode', (tester) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    await _pumpSettings(tester, runtime);
    await _enterAdvanced(tester);

    final all = find.byKey(const Key('settings-all-settings'));
    await tester.ensureVisible(all);
    await tester.pumpAndSettle();
    await tester.tap(all);
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const Key('settings-advanced-warning-confirm')),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('settings-mcp')), findsOneWidget);
  });

  testWidgets(
    'the AIUI MCP switch writes use_aiui when a server is connected',
    (tester) async {
      final runtime = await _bootstrap(_storedDocument);
      _disposeAfterTest(tester, runtime);
      final session = _connectedSession();
      addTearDown(session.dispose);

      await _pumpSettings(tester, runtime, session: session);
      await _enterAdvanced(tester);
      await _openMcp(tester);

      expect(find.byKey(const Key('settings-mcp')), findsOneWidget);
      expect(find.text('MCP servers'), findsOneWidget);

      final toggle = find.byKey(const Key('settings-mcp-use-aiui'));
      expect(tester.widget<SwitchListTile>(toggle).onChanged, isNotNull);
      expect(runtime.appConfig.values.useAiuiMcp, isFalse);

      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      expect(runtime.appConfig.values.useAiuiMcp, isTrue);
      expect(runtime.appConfig.useAiuiMcp, isTrue);

      // The server list stays a stub: the Add action is disabled.
      final add = find.byKey(const Key('settings-mcp-add'));
      expect(tester.widget<OutlinedButton>(add).onPressed, isNull);
    },
  );

  testWidgets('the switch is disabled and hinted without a connected server', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);

    await _pumpSettings(tester, runtime);
    await _enterAdvanced(tester);
    await _openMcp(tester);

    final toggle = find.byKey(const Key('settings-mcp-use-aiui'));
    expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
    expect(
      find.text('Connect to an AIUI server to use its MCP tools.'),
      findsOneWidget,
    );

    final add = find.byKey(const Key('settings-mcp-add'));
    expect(tester.widget<OutlinedButton>(add).onPressed, isNull);
  });

  testWidgets('the panel help uses the shared "About" title', (tester) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);

    await _pumpSettings(tester, runtime);
    await _enterAdvanced(tester);
    await _openMcp(tester);

    final help = find.descendant(
      of: find.byKey(const Key('settings-mcp')),
      matching: find.byTooltip('Help'),
    );
    await tester.ensureVisible(help);
    await tester.pumpAndSettle();
    await tester.tap(help);
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('help-dialog')), findsOneWidget);
    expect(find.text('About MCP servers'), findsOneWidget);
    await tester.tap(find.byKey(const Key('help-dialog-close')));
    await tester.pumpAndSettle();
  });

  testWidgets('a recovery key without a signed-in token is not connected', (
    tester,
  ) async {
    final runtime = await _bootstrap(_storedDocument);
    _disposeAfterTest(tester, runtime);
    // A session object exists, but no token has been obtained: the AIUI MCP
    // tools are unavailable until the account is authenticated.
    final session = sessionWithReferenceKey();
    addTearDown(session.dispose);

    await _pumpSettings(tester, runtime, session: session);
    await _enterAdvanced(tester);
    await _openMcp(tester);

    expect(session.apiToken, isNull);
    final toggle = find.byKey(const Key('settings-mcp-use-aiui'));
    expect(tester.widget<SwitchListTile>(toggle).onChanged, isNull);
    expect(
      find.text('Connect to an AIUI server to use its MCP tools.'),
      findsOneWidget,
    );
  });
}
