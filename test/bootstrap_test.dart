import 'package:aiui/app/bootstrap.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test(
    'bootstrap assembles the generated plugin build and freezes the registry',
    () async {
      final runtime = await bootstrapAiui(locale: 'en');

      expect(runtime.host.pluginIds, isEmpty);
      expect(runtime.registry.isFrozen, isTrue);
      expect(runtime.context.locale, 'en');
      expect(runtime.context.services, same(runtime.registry));

      await runtime.dispose();
    },
  );

  test('the Router service is registered and resolving it without wiring fails clearly', () async {
    final runtime = await bootstrapAiui(locale: 'en');

    expect(
      () => runtime.registry.services.get<Router>(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('no Router is configured'),
        ),
      ),
    );

    await runtime.dispose();
  });

  test('an injected Router becomes the standard app-scope service', () async {
    final router = Router(
      graph: Graph(
        nodes: const [],
        connections: const [],
        kinds: const {},
        subscriptions: const {},
      ),
      nodeProvider: (id) => throw UnimplementedError(),
    );
    final runtime = await bootstrapAiui(locale: 'en', router: router);

    expect(runtime.registry.services.get<Router>(), same(router));

    await runtime.dispose();
  });

  test(
    'ToolRegistry and TaskStore are registered as standard app services',
    () async {
      final runtime = await bootstrapAiui(locale: 'en');

      final tools = runtime.registry.services.get<ToolRegistry>();
      final tasks = runtime.registry.services.get<TaskStore>();

      expect(tools, isA<ToolRegistryImpl>());
      expect(tools.specs, isEmpty);
      expect(tasks, isA<InMemoryTaskStore>());
      expect(await tasks.records(), isEmpty);

      await runtime.dispose();
    },
  );

  test(
    'injected ToolRegistry and TaskStore become the standard services',
    () async {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.freeze();
      final tools = ToolRegistryImpl(catalog: registry);
      final tasks = InMemoryTaskStore();
      final runtime = await bootstrapAiui(
        locale: 'en',
        toolRegistry: tools,
        taskStore: tasks,
      );

      expect(runtime.registry.services.get<ToolRegistry>(), same(tools));
      expect(runtime.registry.services.get<TaskStore>(), same(tasks));

      await runtime.dispose();
    },
  );

  test(
    'dispose is idempotent and disposes application services once',
    () async {
      final runtime = await bootstrapAiui(locale: 'en');

      final first = runtime.dispose();
      final second = runtime.dispose();

      expect(second, same(first));
      await first;
      await runtime.dispose();
      expect(runtime.registry.isFrozen, isTrue);
    },
  );
}
