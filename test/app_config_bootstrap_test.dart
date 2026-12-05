import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

const AppConfigPluginContribution _demoContribution =
    AppConfigPluginContribution(
      pluginId: 'demo_test',
      path: 'plugins.demo_test.settings',
      fragments: <AppConfigPluginFragment>[
        AppConfigPluginFragment(
          source: "{ root: { type: 'string', title: 'Greeting' } }",
          mount: '/root/children/plugins/children/demo_test/children/settings/children/greeting',
        ),
      ],
      defaults: <String, Object?>{
        'plugins': <String, Object?>{
          'demo_test': <String, Object?>{
            'settings': <String, Object?>{'greeting': 'hello'},
          },
        },
      },
    );

/// A build-time plugin that contributes settings and a real tool.
final class _SettingsPlugin implements AiuiPlugin {
  @override
  String get id => 'demo_test';

  @override
  void register(AiuiRegistry registry) {
    registry.registerSettings(
      const SettingsContribution(
        path: 'plugins.demo_test.settings',
        fragments: <SettingsFragment>[
          SettingsFragment(
            source: "{ root: { type: 'string', title: 'Greeting' } }",
            mount: '/root/children/plugins/children/demo_test/children/settings/children/greeting',
          ),
        ],
        defaults: <String, Object?>{
          'plugins': <String, Object?>{
            'demo_test': <String, Object?>{
              'settings': <String, Object?>{'greeting': 'hello'},
            },
          },
        },
      ),
    );
    registry.registerTool(
      const ToolSpec(name: 'echo', description: 'Echo a value'),
      (call) async => call.arguments,
    );
  }

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {}
}

void main() {
  test('bootstrap registers exactly one main AppConfig branch', () async {
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
    );

    expect(runtime.appConfig.available, isTrue);
    // Exactly one branch is the main document; the generated build also
    // contributes plugin branches (for example the demo plugin).
    expect(
      runtime.registry.settingsBranches
          .where((branch) => branch.path == appConfigDocumentId),
      hasLength(1),
    );
    expect(
      runtime.registry.settingsBranches.map((branch) => branch.path),
      contains(appConfigDocumentId),
    );
    expect(
      runtime.registry.services.get<AppConfigRuntime>(),
      same(runtime.appConfig),
    );

    await runtime.dispose();
  });

  test('the settings tool enable state reaches the tool registry', () async {
    final config = await AppConfigRuntime.open(
      const AppConfigBootstrapOptions.memory(),
    );
    await config.controller!.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/tools/memory_read/enabled',
        valueText: 'false',
      ),
    );
    final applied = await config.controller!.editor.applyPending();
    expect(applied.status, AisetApplyStatus.applied);

    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfig: config,
    );

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(tools.find('memory_read'), isNull);
    expect(tools.find('memory_write'), isNotNull);

    await runtime.dispose();
  });

  test(
    'AppConfig tool budgets are enforced by the bootstrapped runtime',
    () async {
      final runtime = await bootstrapAiui(
        locale: 'en',
        router: Router(
          graph: Graph(
            nodes: const <GraphNodeSpec>[],
            connections: const <GraphConnection>[],
            kinds: const <String, NodeKindDescriptor>{},
            subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
          ),
          nodeProvider: (id) => throw UnimplementedError(id),
        ),
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        plugins: <AiuiPlugin>[_SettingsPlugin()],
      );
      addTearDown(runtime.dispose);

      final session = runtime.router!.openSession('budget');
      await session.contextReady;
      await runtime.toolRuntime.handleToolCall(
        session,
        EventPacket(
          sid: 'budget',
          ttl: 16,
          epoch: 0,
          seq: 1,
          ts: 1,
          src: 'model',
          kind: EventKinds.toolCall,
          payload: const <String, Object?>{
            'name': 'echo',
            'arguments': <String, Object?>{'value': 1},
            'call_id': 'budget-1',
          },
        ),
      );

      final usage = runtime.toolRuntime.budgetUsageFor('echo', 'budget');
      expect(usage.callsInSession, 1);
      expect(usage.callsInWindow, 1);
      expect(usage.activeCalls, 0);
    },
  );

  test(
    'registered plugin settings are collected before AppConfig opens',
    () async {
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        plugins: <AiuiPlugin>[_SettingsPlugin()],
      );
      addTearDown(runtime.dispose);

      expect(
        runtime.appConfig.available,
        isTrue,
        reason: runtime.appConfig.failureMessage,
      );
      expect(
        runtime.registry.settingsBranchRegistrations
            .where((entry) => entry.branch is SettingsContribution)
            .map((entry) => entry.pluginId),
        contains('demo_test'),
      );
      final plugins =
          runtime.appConfig.values.root['plugins']! as Map<String, Object?>;
      final settings =
          (plugins['demo_test']! as Map<String, Object?>)['settings']!
              as Map<String, Object?>;
      expect(settings['greeting'], 'hello');
    },
  );

  test('a registered plugin tool is disabled through settings', () async {
    final config = await AppConfigRuntime.open(
      const AppConfigBootstrapOptions.memory(
        pluginContributions: <AppConfigPluginContribution>[_demoContribution],
        toolNames: <String>['echo'],
      ),
    );
    await config.controller!.editor.stageOperation(
      const AisetOperation(
        kind: AisetOperationKind.set,
        path: '/tools/echo/enabled',
        valueText: 'false',
      ),
    );
    final applied = await config.controller!.editor.applyPending();
    expect(applied.status, AisetApplyStatus.applied);

    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfig: config,
      plugins: <AiuiPlugin>[_SettingsPlugin()],
    );
    addTearDown(runtime.dispose);

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(tools.find('echo'), isNull);
    expect(tools.specs.map((spec) => spec.name), isNot(contains('echo')));
    expect(tools.find('memory_write'), isNotNull);
    // The tool exists in the catalog; only the runtime enable filter removed
    // it from the model request.
    expect(
      runtime.registry.resolvedTools.map((entry) => entry.spec.name),
      contains('echo'),
    );
  });

  test(
    'an imported extension and unapproved MCP server start nothing',
    () async {
      final config = await AppConfigRuntime.open(
        const AppConfigBootstrapOptions.memory(),
      );
      final preview = await config.controller!.previewText('''
{ schema_version: 1,
  future_branch: { answer: 42 },
  tools: { mcp: { servers: [
    { id: 'remote', host: '127.0.0.1', port: 1, path: '/mcp' }
  ] } } }
''');
      expect(preview.ready, isTrue, reason: preview.failureMessage);
      final commit = await config.controller!.commit(preview);
      expect(commit.stored, isTrue, reason: commit.failureMessage);
      expect(commit.keptPointers, contains('/future_branch'));

      var connectionAttempts = 0;
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        appConfig: config,
        mcpClientFactory: (_) {
          connectionAttempts++;
          throw StateError('an unapproved imported server must not connect');
        },
      );
      addTearDown(runtime.dispose);

      expect(connectionAttempts, 0);
      final tools = runtime.registry.services.get<ToolRegistry>();
      expect(
        tools.specs.map((spec) => spec.name),
        isNot(contains('remote.echo')),
      );
      expect(
        (runtime.appConfig.values.root['future_branch']! as Map)['answer'],
        42,
      );
    },
  );

  test('native secrets are injected behind credential_ref names', () async {
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      secrets: MapSecretsProvider(<String, String>{
        'BRAVE_API_KEY': 'dummy-brave-value',
      }),
    );

    expect(runtime.appConfig.available, isTrue);
    // No secret value is written into the configuration source.
    final export = await runtime.appConfig.controller!.export();
    expect(export.sourceText, isNot(contains('dummy-brave-value')));

    await runtime.dispose();
  });
}
