import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/settings/app_config_schema.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:aiset_core/aiset_core.dart';
import 'package:aiset_flutter/aiset_flutter.dart' show AisetApplyStatus;
// ignore: deprecated_member_use
import 'package:flutter/material.dart' hide Router;
import 'package:flutter_test/flutter_test.dart';

/// A plugin whose whole runtime surface can be observed.
final class _SurfacePlugin implements AiuiPlugin {
  bool started = false;
  bool disposed = false;

  @override
  String get id => 'f2_probe';

  @override
  void register(AiuiRegistry registry) {
    registry.registerTool(
      const ToolSpec(name: 'f2_probe_tool', description: 'probe'),
      (call) async => 'ok',
    );
    registry.hook(HookPoints.contextBuild, (input, next) {
      return next(input.copyWith(systemPrompt: 'F2 hook replaced the prompt'));
    });
    registry.addMenuItem(
      const MenuItem(id: 'f2', labelKey: 'f2.menu', route: 'f2/route'),
    );
    registry.registerScreen('f2/route', (_) => const SizedBox());
    registry.registerTheme(const ThemePreset(id: 'f2', labelKey: 'f2.theme'));
    registry.registerLocalization(
      const ArbBundle(
        locale: 'en',
        namespace: 'f2',
        entries: <String, String>{'menu': 'F2'},
      ),
    );
    registry.registerSettings(
      const SettingsContribution(path: 'plugins.f2_probe.settings'),
    );
  }

  @override
  Future<void> start(AiuiContext context) async {
    started = true;
  }

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

Router _emptyRouter() => Router(
  graph: Graph(
    nodes: const <GraphNodeSpec>[],
    connections: const <GraphConnection>[],
    kinds: const <String, NodeKindDescriptor>{},
    subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
  ),
  nodeProvider: (id) => throw UnimplementedError(id),
);

void main() {
  group('F-2 plugins.<id>.enabled enforcement', () {
    test(
      'a disabled plugin is not started and its runtime surface is inert',
      () async {
        final config = await AppConfigRuntime.open(
          const AppConfigBootstrapOptions.memory(
            includeBraveTools: false,
            pluginContributions: <AppConfigPluginContribution>[
              AppConfigPluginContribution(
                pluginId: 'f2_probe',
                path: 'plugins.f2_probe.settings',
              ),
            ],
          ),
        );
        addTearDown(config.dispose);
        await config.controller!.editor.stageOperation(
          const AisetOperation(
            kind: AisetOperationKind.set,
            path: '/plugins/f2_probe/enabled',
            valueText: 'false',
          ),
        );
        final validation = await config.controller!.editor.validatePending();
        expect(
          validation.valid,
          isTrue,
          reason: validation.issues.map((issue) => issue.toString()).join('; '),
        );
        final applied = await config.controller!.editor.applyPending();
        expect(
          applied.status,
          AisetApplyStatus.applied,
          reason: applied.failure?.message,
        );

        final plugin = _SurfacePlugin();
        final router = _emptyRouter();
        final runtime = await bootstrapAiui(
          locale: 'en',
          router: router,
          taskStore: InMemoryTaskStore(),
          memoryStore: InMemoryMemoryStore(),
          braveToolsEnabled: false,
          appConfig: config,
          plugins: <AiuiPlugin>[plugin],
        );
        addTearDown(runtime.dispose);

        expect(plugin.started, isFalse);
        expect(runtime.registry.runtimeDisabledPlugins, contains('f2_probe'));
        expect(
          runtime.registry.resolvedTools.map((entry) => entry.spec.name),
          isNot(contains('f2_probe_tool')),
        );
        final tools = runtime.registry.services.get<ToolRegistry>();
        expect(tools.find('f2_probe_tool'), isNull);
        expect(
          runtime.registry.menuItems.map((item) => item.id),
          isNot(contains('f2')),
        );
        expect(
          runtime.registry.screens.map((screen) => screen.route),
          isNot(contains('f2/route')),
        );
        expect(
          runtime.registry.themePresets.map((preset) => preset.id),
          isNot(contains('f2')),
        );
        expect(
          runtime.registry.localizationBundles.where(
            (bundle) => bundle.namespace == 'f2',
          ),
          isEmpty,
        );
        // The settings contribution is still collected (SPEC §11.2, F-2).
        expect(
          runtime.registry.settingsBranchRegistrations.map(
            (registration) => registration.branch.path,
          ),
          contains('plugins.f2_probe.settings'),
        );

        final session = router.openSession('f2');
        final context = await session.contextReady;
        expect(context!.system, isNot(contains('F2 hook')));
        router.closeSession('f2');
      },
    );

    test('an enabled plugin starts and its surface is active', () async {
      final plugin = _SurfacePlugin();
      final router = _emptyRouter();
      final runtime = await bootstrapAiui(
        locale: 'en',
        router: router,
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        appConfigOptions: const AppConfigBootstrapOptions.memory(
          includeBraveTools: false,
        ),
        plugins: <AiuiPlugin>[plugin],
      );
      addTearDown(runtime.dispose);

      expect(plugin.started, isTrue);
      expect(
        runtime.registry.resolvedTools.map((entry) => entry.spec.name),
        contains('f2_probe_tool'),
      );
      expect(runtime.registry.menuItems.map((item) => item.id), contains('f2'));
      expect(
        runtime.registry.screens.map((screen) => screen.route),
        contains('f2/route'),
      );
      expect(
        runtime.registry.themePresets.map((preset) => preset.id),
        contains('f2'),
      );

      final session = router.openSession('f2-on');
      final context = await session.contextReady;
      expect(context!.system, contains('F2 hook'));
      router.closeSession('f2-on');
    });
  });

  group('F-9 Brave descriptor/runtime seam', () {
    test(
      'native-false removes the Brave descriptor branches and tools',
      () async {
        final runtime = await bootstrapAiui(
          locale: 'en',
          taskStore: InMemoryTaskStore(),
          memoryStore: InMemoryMemoryStore(),
          braveToolsEnabled: false,
          appConfigOptions: const AppConfigBootstrapOptions.memory(),
        );
        addTearDown(runtime.dispose);

        expect(runtime.appConfig.options.braveToolsIncluded, isFalse);
        expect(
          runtime.appConfig.descriptorSource,
          isNot(contains('web_search')),
        );
        final tools = runtime.appConfig.values.root['tools'];
        expect(tools, isA<Map>());
        expect(tools as Map, isNot(contains('web_search')));
        expect(
          runtime.registry.resolvedTools.map((entry) => entry.spec.name),
          isNot(contains('web_search')),
        );
      },
    );

    test('a true runtime seam also enables the descriptor branches', () async {
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: true,
        // Simulates the Web compile-time default asking for no Brave branches:
        // the explicit runtime seam must reconcile both sides.
        appConfigOptions: const AppConfigBootstrapOptions.memory(
          includeBraveTools: false,
        ),
      );
      addTearDown(runtime.dispose);

      expect(runtime.appConfig.options.braveToolsIncluded, isTrue);
      expect(runtime.appConfig.descriptorSource, contains('web_search'));
      final tools = runtime.appConfig.values.root['tools'];
      expect(tools, isA<Map>());
      expect(tools as Map, contains('web_search'));
      expect(
        runtime.registry.resolvedTools.map((entry) => entry.spec.name),
        containsAll(<String>['web_search', 'web_fetch']),
      );
    });

    test('an injected configuration keeps its own fixed descriptor policy', () async {
      final config = await AppConfigRuntime.open(
        const AppConfigBootstrapOptions.memory(includeBraveTools: false),
      );
      addTearDown(config.dispose);

      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: true,
        appConfig: config,
      );
      addTearDown(runtime.dispose);

      // No settings for Brave exist in the injected document, so no Brave tool
      // may be registered (the "Web-true registers tools without settings" case
      // F-9 closes).
      expect(runtime.appConfig.options.braveToolsIncluded, isFalse);
      expect(
        runtime.registry.resolvedTools.map((entry) => entry.spec.name),
        isNot(contains('web_search')),
      );
    });
  });
}
