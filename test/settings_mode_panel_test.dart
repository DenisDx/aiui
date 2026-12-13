// The "Set mode" settings section: active-mode detection from the graph and
// the three working presets that rewrite `nodes` and the MCP settings.

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/presentation/settings_page.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiset_core/aiset_core.dart';
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// The three-node server loop: detected as `server_full`.
const String _serverFullDocument = '''
{
  schema_version: 1,
  nodes: {
    aiui_graph: { outputs: ["sound_device", "screen_chat"] },
    sound_device: { outputs: ["aiui_graph"] },
    screen_chat: { outputs: ["aiui_graph"] },
  },
  tools: { mcp: { use_aiui: false, servers: [] } },
  debug: {},
  debug_secrets: {},
}
''';

/// `aiui_live_sound_llm` is reachable from `sound_device` only over two hops:
/// detected as `local_model_server`.
const String _localModelDocument = '''
{
  schema_version: 1,
  nodes: {
    sound_device: { outputs: ["screen_chat"] },
    screen_chat: { outputs: ["aiui_live_sound_llm"] },
    aiui_live_sound_llm: { outputs: ["sound_device", "context_builder"] },
    context_builder: { outputs: ["aiui_live_sound_llm"] },
  },
  tools: { mcp: { use_aiui: false, servers: [] } },
  debug: {},
  debug_secrets: {},
}
''';

/// No server model and no server loop: detected as `offline`.
const String _offlineDocument = '''
{
  schema_version: 1,
  nodes: {
    sound_device: { outputs: ["qwen_live_sound_llm"] },
    qwen_live_sound_llm: { outputs: ["sound_device", "screen_chat"] },
    screen_chat: { outputs: ["qwen_live_sound_llm"] },
  },
  tools: { mcp: { use_aiui: true, servers: [] } },
  debug: {},
  debug_secrets: {},
}
''';

/// A local graph with a configured MCP server, to prove a preset keeps or
/// disables its entry.
const String _mcpServerDocument = '''
{
  schema_version: 1,
  nodes: {
    sound_device: { outputs: ["qwen_live_sound_llm"] },
    qwen_live_sound_llm: { outputs: ["sound_device"] },
    aiui_live_sound_llm: { outputs: [] },
  },
  tools: {
    mcp: {
      use_aiui: false,
      servers: [
        { id: 's1', host: 'example.com', enabled: true, approved: true },
      ],
    },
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

Future<void> _pump(WidgetTester tester, AiuiRuntime runtime) async {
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
  final advanced = find.byKey(const Key('settings-advanced-mode'));
  await tester.ensureVisible(advanced);
  await tester.pumpAndSettle();
  await tester.tap(advanced);
  await tester.pumpAndSettle();
  if (find.byKey(const Key('settings-mode-offline')).evaluate().isEmpty) {
    final mode = find.byKey(const Key('settings-mode'));
    await tester.ensureVisible(mode);
    await tester.pumpAndSettle();
    await tester.tap(mode);
    await tester.pumpAndSettle();
  }
}

/// The check mark carried only by the active preset button.
Finder _activeMark(String buttonKey) => find.descendant(
  of: find.byKey(Key(buttonKey)),
  matching: find.byIcon(Icons.check_circle),
);

/// Asserts exactly [active] is highlighted and every button stays enabled.
void _expectActive(String active) {
  for (final key in const <String>[
    'settings-mode-offline',
    'settings-mode-local-server',
    'settings-mode-server-full',
  ]) {
    final button = find.byKey(Key(key));
    expect(button, findsOneWidget);
    final widget = button.evaluate().single.widget as OutlinedButton;
    expect(
      widget.onPressed,
      isNotNull,
      reason: 'every preset button must stay clickable',
    );
    expect(
      _activeMark(key),
      key == active ? findsOneWidget : findsNothing,
      reason: 'the detected mode must be the only highlighted button',
    );
  }
}

/// Opens the confirmation of [buttonKey] and applies it.
Future<void> _apply(WidgetTester tester, String buttonKey) async {
  final button = find.byKey(Key(buttonKey));
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
  expect(find.byKey(const Key('settings-mode-confirm')), findsOneWidget);
  await tester.tap(find.byKey(const Key('settings-mode-confirm-apply')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('detects server_full from the three-node server loop', (
    tester,
  ) async {
    final runtime = await _bootstrap(_serverFullDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    expect(find.byKey(const Key('settings-mode')), findsOneWidget);
    expect(find.text('Set mode'), findsOneWidget);
    _expectActive('settings-mode-server-full');
  });

  testWidgets('detects local_model_server through a reachable model', (
    tester,
  ) async {
    final runtime = await _bootstrap(_localModelDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    _expectActive('settings-mode-local-server');
  });

  testWidgets('detects offline when no server mode matches', (tester) async {
    final runtime = await _bootstrap(_offlineDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    _expectActive('settings-mode-offline');
  });

  testWidgets('every preset opens a confirmation with help', (tester) async {
    final runtime = await _bootstrap(_offlineDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    // Even the active (offline) button asks for confirmation.
    await tester.tap(find.byKey(const Key('settings-mode-offline')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-mode-confirm')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const Key('settings-mode-confirm')),
        matching: find.byIcon(Icons.help_outline),
      ),
      findsOneWidget,
    );

    await tester.tap(
      find.descendant(
        of: find.byKey(const Key('settings-mode-confirm')),
        matching: find.byIcon(Icons.help_outline),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('help-dialog')), findsOneWidget);

    await tester.tap(find.byKey(const Key('help-dialog-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('help-dialog')), findsNothing);

    await tester.tap(find.byKey(const Key('settings-mode-confirm-cancel')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('settings-mode-confirm')), findsNothing);
  });

  testWidgets('the confirmation body describes what each preset changes', (
    tester,
  ) async {
    final runtime = await _bootstrap(_offlineDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    // Offline keeps the graph and only flips the MCP/server-model flags.
    await tester.tap(find.byKey(const Key('settings-mode-offline')));
    await tester.pumpAndSettle();
    expect(find.textContaining('The graph is kept as it is.'), findsOneWidget);
    expect(find.textContaining('whole graph is replaced'), findsNothing);
    await tester.tap(find.byKey(const Key('settings-mode-confirm-cancel')));
    await tester.pumpAndSettle();

    // Server-full replaces the graph, so its body says so.
    await tester.tap(find.byKey(const Key('settings-mode-server-full')));
    await tester.pumpAndSettle();
    expect(
      find.textContaining('The whole graph is replaced with the server node'),
      findsOneWidget,
    );
    expect(find.textContaining('The graph is kept as it is.'), findsNothing);
    await tester.tap(find.byKey(const Key('settings-mode-confirm-cancel')));
    await tester.pumpAndSettle();
  });

  testWidgets('each preset is one toggle button with its active state', (
    tester,
  ) async {
    final runtime = await _bootstrap(_offlineDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    final handle = tester.ensureSemantics();
    try {
      // The active preset exposes `toggled` on the single focusable button;
      // the old wrapper produced a second, stateless button node.
      expect(
        tester.getSemantics(find.byKey(const Key('settings-mode-offline'))),
        matchesSemantics(
          isButton: true,
          hasToggledState: true,
          isToggled: true,
          hasTapAction: true,
          hasFocusAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
        ),
      );
      expect(
        tester.getSemantics(find.byKey(const Key('settings-mode-server-full'))),
        matchesSemantics(
          isButton: true,
          hasToggledState: true,
          isToggled: false,
          hasTapAction: true,
          hasFocusAction: true,
          hasEnabledState: true,
          isEnabled: true,
          isFocusable: true,
        ),
      );
    } finally {
      handle.dispose();
    }
  });

  testWidgets('server_full rewrites the graph and disables every MCP server', (
    tester,
  ) async {
    final runtime = await _bootstrap(_mcpServerDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _apply(tester, 'settings-mode-server-full');

    expect(runtime.appConfig.nodes, <String, Object?>{
      'aiui_graph': <String, Object?>{
        'outputs': <String>['sound_device', 'screen_chat'],
      },
      'sound_device': <String, Object?>{
        'outputs': <String>['aiui_graph'],
      },
      'screen_chat': <String, Object?>{
        'outputs': <String>['aiui_graph'],
      },
    });
    expect(runtime.appConfig.useAiuiMcp, isFalse);
    final servers = runtime.appConfig.values.mcpServers;
    expect(servers, hasLength(1));
    expect(servers.single.enabled, isFalse);
    // The server entry itself is kept, not deleted.
    expect(servers.single.host, 'example.com');
    _expectActive('settings-mode-server-full');
  });

  testWidgets(
    'local_model_server writes the basic graph and enables AIUI MCP',
    (tester) async {
      final runtime = await _bootstrap(_mcpServerDocument);
      _disposeAfterTest(tester, runtime);
      await _pump(tester, runtime);

      await _apply(tester, 'settings-mode-local-server');

      expect(runtime.appConfig.nodes, <String, Object?>{
        'sound_device': <String, Object?>{
          'outputs': <String>['aiui_live_sound_llm'],
        },
        'aiui_live_sound_llm': <String, Object?>{
          'outputs': <String>['sound_device', 'screen_chat', 'tool_caller1'],
        },
        'screen_chat': <String, Object?>{
          'outputs': <String>['aiui_live_sound_llm', 'context_builder'],
        },
        'context_builder': <String, Object?>{
          'outputs': <String>['aiui_live_sound_llm'],
        },
        'tool_caller1': <String, Object?>{
          'type': 'tool_caller',
          'outputs': <String>['context_builder'],
        },
      });
      expect(runtime.appConfig.useAiuiMcp, isTrue);
      expect(
        runtime.appConfig.values.mcpServers.single.enabled,
        isTrue,
        reason: 'other MCP servers are left unchanged',
      );
      _expectActive('settings-mode-local-server');
    },
  );

  testWidgets('offline keeps the graph, switches the server model off', (
    tester,
  ) async {
    final runtime = await _bootstrap(_mcpServerDocument);
    _disposeAfterTest(tester, runtime);
    await _pump(tester, runtime);

    await _apply(tester, 'settings-mode-offline');

    final nodes = runtime.appConfig.nodes;
    expect(nodes.keys.toSet(), <String>{
      'sound_device',
      'qwen_live_sound_llm',
      'aiui_live_sound_llm',
    }, reason: 'the graph must not be replaced or cleared');
    expect(
      (nodes['aiui_live_sound_llm']! as Map)['enabled'],
      isFalse,
      reason: 'the server model node is switched off',
    );
    expect(
      (nodes['qwen_live_sound_llm']! as Map)['enabled'],
      isNull,
      reason: 'the rest of the graph is untouched',
    );
    expect(runtime.appConfig.useAiuiMcp, isFalse);
    _expectActive('settings-mode-offline');
  });
}
