import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/auth/recovery_key_store.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui/tools/platform_timezone.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/mcp/mcp_config.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'auth/auth_fakes.dart';
import 'sound_device_fakes.dart';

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
  test('first-run default config stores the device timezone and display name', () async {
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
    );
    addTearDown(runtime.dispose);

    expect(runtime.appConfig.available, isTrue);
    expect(runtime.appConfig.applicationName, 'Aiui');
    expect(runtime.appConfig.timezone, deviceTimezone());
    expect(runtime.appConfig.location, '');
    expect(deviceTimezone(), isNotEmpty);
  });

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
      runtime.registry.settingsBranches.where(
        (branch) => branch.path == appConfigDocumentId,
      ),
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

  test('debug builds seed debug_secrets over the environment', () async {
    final requests = <HttpTransportRequest>[];
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'debug_secrets: { BRAVE_API_KEY: "dummy-debug-brave" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: true,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      secrets: MapSecretsProvider(<String, String>{
        'BRAVE_API_KEY': 'dummy-env-brave',
      }),
      httpClient: _RecordingHttpClient(requests),
    );
    addTearDown(runtime.dispose);

    final tool = runtime.registry.services.get<ToolRegistry>().find(
      'web_search',
    )!;
    await tool.handler(
      const ToolCall(
        name: 'web_search',
        arguments: <String, Object?>{'query': 'debug-secret-seam'},
      ),
    );

    expect(requests, hasLength(1));
    expect(
      requests.single.headers['X-Subscription-Token'],
      'dummy-debug-brave',
    );
  });

  test('release builds ignore debug_secrets', () async {
    final requests = <HttpTransportRequest>[];
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'debug_secrets: { BRAVE_API_KEY: "dummy-debug-brave" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: true,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
        debugMode: false,
      ),
      secrets: MapSecretsProvider(<String, String>{
        'BRAVE_API_KEY': 'dummy-env-brave',
      }),
      httpClient: _RecordingHttpClient(requests),
    );
    addTearDown(runtime.dispose);

    final tool = runtime.registry.services.get<ToolRegistry>().find(
      'web_search',
    )!;
    await tool.handler(
      const ToolCall(
        name: 'web_search',
        arguments: <String, Object?>{'query': 'release-secret-seam'},
      ),
    );

    expect(requests, hasLength(1));
    expect(requests.single.headers['X-Subscription-Token'], 'dummy-env-brave');
  });

  test('a debug server URL redirects the Web MCP preset', () async {
    McpServerConfig? captured;
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'debug: { server_base_url: "http://localhost:8081" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      mcpClientFactory: (config) {
        captured = config;
        throw StateError('offline test server');
      },
    );
    addTearDown(runtime.dispose);

    expect(captured, isNotNull);
    expect(captured!.host, 'localhost');
    expect(captured!.port, 8081);
    expect(captured!.tls, isFalse);
    expect(captured!.id, 'origin');
  });

  test('a release build keeps the same-origin MCP preset', () async {
    var created = 0;
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'debug: { server_base_url: "http://localhost:8081" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
        debugMode: false,
      ),
      mcpClientFactory: (_) {
        created++;
        throw StateError('offline test server');
      },
    );
    addTearDown(runtime.dispose);

    // Native has no Web origin, so a release build creates no preset.
    expect(created, 0);
  });

  test('a debug local LAN server URL is accepted for the Qwen proxy', () async {
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'debug: { server_base_url: "http://192.168.1.5:8081" } }',
    );
    // A private plaintext origin is accepted only because the debug URL is
    // wired with the debug-local-server switch; otherwise QwenConfig would
    // throw ArgumentError and bootstrap would fail.
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      qwenConfig: QwenConfig(workspaceId: 'ws-local'),
      mcpClientFactory: (_) => throw StateError('offline test server'),
    );
    addTearDown(runtime.dispose);
    expect(runtime.appConfig.available, isTrue);
  });
  test('server.endpoint sets the account server origin', () async {
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'server: { endpoint: "https://example.test" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
      mcpClientFactory: (_) => throw StateError('offline test server'),
    );
    addTearDown(runtime.dispose);

    expect(runtime.serverOrigin, Uri.parse('https://example.test'));
    expect(runtime.accountSession, isNotNull);
    expect(runtime.serverStats, isNotNull);
  });

  test(
    'an absent server.endpoint falls back to the aiui.services default',
    () async {
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
        mcpClientFactory: (_) => throw StateError('offline test server'),
      );
      addTearDown(runtime.dispose);

      expect(runtime.serverOrigin, Uri.parse('https://aiui.services'));
    },
  );

  test('an empty server.endpoint falls back to the load origin', () async {
    final storage = AisetMemoryStorage(
      initialText: '{ schema_version: 1, server: { endpoint: "" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
      mcpClientFactory: (_) => throw StateError('offline test server'),
    );
    addTearDown(runtime.dispose);

    // Native has no load origin, so no account server is created.
    expect(runtime.serverOrigin, isNull);
    expect(runtime.accountSession, isNull);
    expect(runtime.serverStats, isNull);
  });

  test('debug.server_base_url wins over server.endpoint', () async {
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'server: { endpoint: "https://example.test" }, '
          'debug: { server_base_url: "http://localhost:8081" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
      mcpClientFactory: (_) => throw StateError('offline test server'),
    );
    addTearDown(runtime.dispose);

    expect(runtime.serverOrigin, Uri.parse('http://localhost:8081'));
  });

  test('the account origin ignores the Qwen proxy origin', () async {
    final storage = AisetMemoryStorage(
      initialText:
          '{ schema_version: 1, '
          'server: { endpoint: "https://example.test" } }',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      recoveryKeyStore: RecoveryKeyStore(FakeRecoveryKeyBackend()),
      qwenConfig: QwenConfig(
        workspaceId: 'ws-local',
        proxyOrigin: Uri.parse('https://qwen-proxy.test'),
      ),
      mcpClientFactory: (_) => throw StateError('offline test server'),
    );
    addTearDown(runtime.dispose);

    expect(runtime.serverOrigin, Uri.parse('https://example.test'));
    expect(runtime.accountSession, isNotNull);
  });

  test('a config nodes graph drives the production voice graph', () async {
    final audio = FakePlatformAudioBackend();
    final storage = AisetMemoryStorage(
      initialText: '''
{ schema_version: 1,
  nodes: {
    mic1: { type: 'sound_device', outputs: ['chat1'] },
    chat1: { type: 'screen_chat' },
  } }
''',
    );
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      qwenConfig: QwenConfig(workspaceId: 'ws-test'),
      qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
      secrets: MapSecretsProvider(<String, String>{
        SecretNames.dashscopeApiKey: 'test-key',
      }),
      platformAudioBackend: audio,
      appConfigOptions: AppConfigBootstrapOptions.memory(
        memoryStorage: storage,
      ),
      // A different (asset) fallback proves the config branch wins.
      voiceGraphJson5: File('assets/voice_graph.json5').readAsStringSync(),
    );
    addTearDown(runtime.dispose);

    expect(runtime.appConfig.nodes.keys, <String>['mic1', 'chat1']);
    expect(runtime.voiceGraph, isNotNull);
    expect(runtime.voiceGraph!.sound.id, 'mic1');
    expect(runtime.voiceGraph!.chat.id, 'chat1');
  });

  for (final label in const <String>['absent', 'empty']) {
    test('$label config nodes falls back to the bundled graph asset', () async {
      final storage = label == 'empty'
          ? AisetMemoryStorage(initialText: '{ schema_version: 1, nodes: {} }')
          : null;
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        qwenConfig: QwenConfig(workspaceId: 'ws-test'),
        qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
        secrets: MapSecretsProvider(<String, String>{
          SecretNames.dashscopeApiKey: 'test-key',
        }),
        platformAudioBackend: FakePlatformAudioBackend(),
        appConfigOptions: storage == null
            ? const AppConfigBootstrapOptions.memory()
            : AppConfigBootstrapOptions.memory(memoryStorage: storage),
        // The established deterministic stand-in for the bundled asset.
        voiceGraphJson5: File('assets/voice_graph.json5').readAsStringSync(),
      );
      addTearDown(runtime.dispose);

      expect(runtime.appConfig.nodes, isEmpty);
      expect(runtime.voiceGraph, isNotNull);
      expect(runtime.voiceGraph!.sound.id, 'sound_device');
      expect(runtime.voiceGraph!.chat.id, 'screen_chat');
    });
  }

  test(
    'a malformed config nodes graph fails without building a graph',
    () async {
      final sink = _DiagnosticSink();
      final storage = AisetMemoryStorage(
        initialText: '''
{ schema_version: 1,
  nodes: { sound_device: { outputs: ['missing_model'] } } }
''',
      );
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        qwenConfig: QwenConfig(workspaceId: 'ws-test'),
        qwenContextProvider: (_) async => const QwenInitialContextSnapshot(),
        secrets: MapSecretsProvider(<String, String>{
          SecretNames.dashscopeApiKey: 'test-key',
        }),
        platformAudioBackend: FakePlatformAudioBackend(),
        appConfigOptions: AppConfigBootstrapOptions.memory(
          memoryStorage: storage,
        ),
        voiceGraphJson5: File('assets/voice_graph.json5').readAsStringSync(),
        diagnostics: sink,
      );
      addTearDown(runtime.dispose);

      expect(runtime.appConfig.nodes, isNotEmpty);
      expect(runtime.voiceGraph, isNull);
      expect(
        sink.diagnostics.map((diagnostic) => diagnostic.code),
        contains('voice_graph_invalid'),
      );
    },
  );
}

final class _DiagnosticSink implements RouterDiagnosticSink {
  final List<RouterDiagnostic> diagnostics = <RouterDiagnostic>[];

  @override
  void onDiagnostic(RouterDiagnostic diagnostic) => diagnostics.add(diagnostic);
}

/// A fake HTTP client that records requests and returns an empty Brave result.
final class _RecordingHttpClient implements HttpClientPort {
  _RecordingHttpClient(this.requests);

  final List<HttpTransportRequest> requests;

  @override
  Future<HttpTransportResponse> send(
    HttpTransportRequest request, {
    required Duration timeout,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) => sendStreaming(
    request,
    timeout: timeout,
    maxResponseBytes: maxResponseBytes,
    onChunk: (_, _) => false,
  );

  @override
  Future<HttpTransportResponse> sendStreaming(
    HttpTransportRequest request, {
    required Duration timeout,
    required HttpStreamConsumer onChunk,
    int maxResponseBytes = defaultMaxResponseBytes,
  }) async {
    requests.add(request);
    return const HttpTransportResponse(
      statusCode: 200,
      headers: <String, String>{'content-type': 'application/json'},
      body: '{"web":{"results":[]}}',
    );
  }
}
