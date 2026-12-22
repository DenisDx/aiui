import 'dart:async';
import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/generated/plugins.g.dart' show generatedPluginIds;
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/storage/memory_store_factory.dart';
import 'package:aiui/storage/task_store_factory.dart';
import 'package:aiui/tools/builtin_tools.dart';
import 'package:aiui/tools/http_client.dart';
import 'package:aiui/tools/mcp/mcp.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

/// A task store whose lifecycle steps can be observed or made to hang.
final class _ProbeTaskStore implements TaskStore {
  _ProbeTaskStore({
    this.initError,
    this.initHangs = false,
    this.flushHangs = false,
    this.saveDelay,
  });

  final Object? initError;
  final bool initHangs;
  final bool flushHangs;
  final Duration? saveDelay;

  final InMemoryTaskStore _inner = InMemoryTaskStore();
  Future<void> _saveTail = Future<void>.value();

  bool initCalled = false;
  bool flushCalled = false;
  bool saveCompleted = false;

  @override
  Future<void> init() {
    initCalled = true;
    if (initError != null) return Future<void>.error(initError!);
    if (initHangs) return Completer<void>().future;
    return _inner.init();
  }

  @override
  Future<void> save(TaskRecord record) {
    final future = _save(record);
    _saveTail = future;
    return future;
  }

  @override
  Future<void> discard(String taskId) => _inner.discard(taskId);

  Future<void> _save(TaskRecord record) async {
    final delay = saveDelay;
    if (delay != null) await Future<void>.delayed(delay);
    await _inner.save(record);
    saveCompleted = true;
  }

  @override
  Future<TaskRecord?> find(String taskId) => _inner.find(taskId);

  @override
  Future<List<TaskRecord>> records() => _inner.records();

  @override
  Future<List<TaskRecord>> pendingNotifications({String? sid}) =>
      _inner.pendingNotifications(sid: sid);

  @override
  Future<bool> markArchived(String taskId) => _inner.markArchived(taskId);

  @override
  Future<bool> markNotificationDelivered(String taskId) =>
      _inner.markNotificationDelivered(taskId);

  @override
  Future<void> flush() async {
    flushCalled = true;
    if (flushHangs) return Completer<void>().future;
    await _saveTail;
  }
}

final class _TaskStoreOverridePlugin implements AiuiPlugin {
  _TaskStoreOverridePlugin(this.store);

  final TaskStore store;
  bool sawInitializedStoreAtStart = false;

  @override
  String get id => 'test_task_store_override';

  @override
  void register(AiuiRegistry registry) {
    registry.overrideService<TaskStore>((base) => store);
  }

  @override
  Future<void> start(AiuiContext context) async {
    sawInitializedStoreAtStart = (store as _ProbeTaskStore).initCalled;
  }

  @override
  Future<void> dispose() async {}
}

final class _DisposeProbePlugin implements AiuiPlugin {
  bool disposed = false;

  @override
  String get id => 'test_dispose_probe';

  @override
  void register(AiuiRegistry registry) {}

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {
    disposed = true;
  }
}

/// A store that only makes saves durable when [flush] runs.
///
/// Models a store with a pending-write buffer so the shutdown ordering between
/// plugin disposal and the final flush is observable.
final class _BufferedTaskStore implements TaskStore {
  _BufferedTaskStore(this._inner);

  final TaskStore _inner;
  final List<TaskRecord> _pending = <TaskRecord>[];

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(TaskRecord record) async {
    _pending.add(record);
  }

  @override
  Future<void> discard(String taskId) async {
    _pending.removeWhere((record) => record.taskId == taskId);
    await _inner.discard(taskId);
  }

  @override
  Future<TaskRecord?> find(String taskId) => _inner.find(taskId);

  @override
  Future<List<TaskRecord>> records() => _inner.records();

  @override
  Future<List<TaskRecord>> pendingNotifications({String? sid}) =>
      _inner.pendingNotifications(sid: sid);

  @override
  Future<bool> markArchived(String taskId) => _inner.markArchived(taskId);

  @override
  Future<bool> markNotificationDelivered(String taskId) =>
      _inner.markNotificationDelivered(taskId);

  @override
  Future<void> flush() async {
    for (final record in _pending) {
      await _inner.save(record);
    }
    _pending.clear();
    await _inner.flush();
  }
}

/// Writes a task record from [dispose], after plugin shutdown started.
final class _DisposeWritingPlugin implements AiuiPlugin {
  TaskStore? _store;
  bool wrote = false;

  @override
  String get id => 'test_dispose_write';

  @override
  void register(AiuiRegistry registry) {}

  @override
  Future<void> start(AiuiContext context) async {
    _store = context.services.get<TaskStore>();
  }

  @override
  Future<void> dispose() async {
    await _store!.save(_record('shutdown'));
    wrote = true;
  }
}

/// Overrides the application MemoryStore service.
final class _MemoryStoreOverridePlugin implements AiuiPlugin {
  _MemoryStoreOverridePlugin(this.store);

  final MemoryStore store;

  @override
  String get id => 'test_memory_store_override';

  @override
  void register(AiuiRegistry registry) {
    registry.overrideService<MemoryStore>((base) => store);
  }

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {}
}

/// A Router replacement that wraps the base and forwards composition (R5-03).
final class _WrappingRouter implements Router, ComposableRouter {
  _WrappingRouter(this.base);

  final Router base;
  bool servicesAttached = false;
  bool toolRuntimeAttached = false;

  ComposableRouter? get _composable =>
      base is ComposableRouter ? base as ComposableRouter : null;

  @override
  void attachServices(AiuiServices services) {
    servicesAttached = true;
    _composable?.attachServices(services);
  }

  @override
  void attachToolRuntime(ToolRuntime runtime) {
    toolRuntimeAttached = true;
    _composable?.attachToolRuntime(runtime);
  }

  @override
  bool closeSession(String sid) => base.closeSession(sid);

  @override
  Future<void> flush() => base.flush();

  @override
  bool get isIdle => base.isIdle;

  @override
  RouterMetrics get metrics => base.metrics;

  @override
  RouterSession openSession(String sid, {int epoch = 0}) =>
      base.openSession(sid, epoch: epoch);

  @override
  bool publishEvent(EventPacket event) => base.publishEvent(event);

  @override
  RouterIngressResult receive(Packet packet, {String? fromPort}) =>
      base.receive(packet, fromPort: fromPort);

  @override
  RouterSession? session(String sid) => base.session(sid);

  @override
  List<RouterSession> get sessions => base.sessions;

  @override
  Future<void> waitForSessionDrain(String sid) => base.waitForSessionDrain(sid);
}

/// A full replacement that implements the composition contract itself (R5-03).
final class _FullComposableRouter implements Router, ComposableRouter {
  _FullComposableRouter(this.base);

  final Router base;
  AiuiServices? services;
  ToolRuntime? runtime;

  @override
  void attachServices(AiuiServices services) => this.services = services;

  @override
  void attachToolRuntime(ToolRuntime runtime) => this.runtime = runtime;

  @override
  bool closeSession(String sid) => base.closeSession(sid);

  @override
  Future<void> flush() => base.flush();

  @override
  bool get isIdle => base.isIdle;

  @override
  RouterMetrics get metrics => base.metrics;

  @override
  RouterSession openSession(String sid, {int epoch = 0}) =>
      base.openSession(sid, epoch: epoch);

  @override
  bool publishEvent(EventPacket event) => base.publishEvent(event);

  @override
  RouterIngressResult receive(Packet packet, {String? fromPort}) =>
      base.receive(packet, fromPort: fromPort);

  @override
  RouterSession? session(String sid) => base.session(sid);

  @override
  List<RouterSession> get sessions => base.sessions;

  @override
  Future<void> waitForSessionDrain(String sid) => base.waitForSessionDrain(sid);
}

/// A full replacement that does NOT implement the composition contract (R5-03).
final class _PlainRouter implements Router {
  _PlainRouter(this.base);

  final Router base;

  @override
  bool closeSession(String sid) => base.closeSession(sid);

  @override
  Future<void> flush() => base.flush();

  @override
  bool get isIdle => base.isIdle;

  @override
  RouterMetrics get metrics => base.metrics;

  @override
  RouterSession openSession(String sid, {int epoch = 0}) =>
      base.openSession(sid, epoch: epoch);

  @override
  bool publishEvent(EventPacket event) => base.publishEvent(event);

  @override
  RouterIngressResult receive(Packet packet, {String? fromPort}) =>
      base.receive(packet, fromPort: fromPort);

  @override
  RouterSession? session(String sid) => base.session(sid);

  @override
  List<RouterSession> get sessions => base.sessions;

  @override
  Future<void> waitForSessionDrain(String sid) => base.waitForSessionDrain(sid);
}

/// A router whose session drain fails with a non-timeout error (N5R-04).
final class _ThrowingDrainRouter implements Router, ComposableRouter {
  _ThrowingDrainRouter(this.base);

  final Router base;

  ComposableRouter get _composable => base as ComposableRouter;

  @override
  void attachServices(AiuiServices services) =>
      _composable.attachServices(services);

  @override
  void attachToolRuntime(ToolRuntime runtime) =>
      _composable.attachToolRuntime(runtime);

  @override
  bool closeSession(String sid) => base.closeSession(sid);

  @override
  Future<void> flush() => base.flush();

  @override
  bool get isIdle => base.isIdle;

  @override
  RouterMetrics get metrics => base.metrics;

  @override
  RouterSession openSession(String sid, {int epoch = 0}) =>
      base.openSession(sid, epoch: epoch);

  @override
  bool publishEvent(EventPacket event) => base.publishEvent(event);

  @override
  RouterIngressResult receive(Packet packet, {String? fromPort}) =>
      base.receive(packet, fromPort: fromPort);

  @override
  RouterSession? session(String sid) => base.session(sid);

  @override
  List<RouterSession> get sessions => base.sessions;

  @override
  Future<void> waitForSessionDrain(String sid) async {
    throw StateError('simulated drain failure');
  }
}

/// Replaces the Router service with the outcome of [factory].
final class _RouterOverridePlugin implements AiuiPlugin {
  _RouterOverridePlugin(this.factory);

  final Router Function(Router base) factory;

  @override
  String get id => 'test_router_override';

  @override
  void register(AiuiRegistry registry) {
    registry.overrideService<Router>((base) => factory(base));
  }

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {}
}

/// Replaces the session ContextBuilder with a delegating wrapper.
final class _BuilderOverridePlugin implements AiuiPlugin {
  @override
  String get id => 'test_context_builder_override';

  @override
  void register(AiuiRegistry registry) {
    registry.overrideService<ContextBuilder>(
      (base) => _BootstrapWrappingBuilder(base),
    );
  }

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {}
}

final class _BootstrapWrappingBuilder implements ContextBuilder {
  _BootstrapWrappingBuilder(this._base);

  final ContextBuilder _base;

  @override
  ContextMode get mode => _base.mode;

  @override
  ContextResult? get current => _base.current;

  @override
  bool get isInitialized => _base.isInitialized;

  @override
  Future<ContextResult> buildInitial({int epoch = 0}) async {
    final context = await _base.buildInitial(epoch: epoch);
    return context.copyWith(system: 'wrapped: ${context.system}');
  }

  @override
  Future<ContextResult> update(ContextResult context, EventPacket event) =>
      _base.update(context, event);

  @override
  Future<ContextResult> compress(ContextResult context) =>
      _base.compress(context);

  @override
  void dispose() => _base.dispose();
}

/// A task tool whose handler waits until the test releases [gate].
final class _SlowTaskPlugin implements AiuiPlugin {
  final Completer<void> gate = Completer<void>();

  @override
  String get id => 'test_slow_task';

  @override
  void register(AiuiRegistry registry) {
    registry.registerTool(
      const ToolSpec(
        name: 'slow_task',
        description: 'slow',
        mode: ToolMode.task,
      ),
      (call) async {
        await gate.future;
        return 'slow-result';
      },
    );
  }

  @override
  Future<void> start(AiuiContext context) async {}

  @override
  Future<void> dispose() async {}
}

/// Memory store whose [records] never completes (an in-flight initial build).
final class _HangingMemoryStore implements MemoryStore {
  final InMemoryMemoryStore _inner = InMemoryMemoryStore();
  final Completer<void> recordsGate = Completer<void>();

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(MemoryRecord record) => _inner.save(record);

  @override
  Future<MemoryRecord?> find(String id) => _inner.find(id);

  @override
  Future<List<MemoryRecord>> records() async {
    await recordsGate.future;
    return _inner.records();
  }

  @override
  Future<void> clear() => _inner.clear();

  @override
  Future<void> flush() => _inner.flush();
}

TaskRecord _record(String id) => TaskRecord(
  taskId: id,
  tool: 'job',
  state: TaskState.complete,
  epoch: 0,
  createdAt: 1,
  updatedAt: 1,
  result: 'ok',
  notificationPending: true,
);

/// Names of the built-in tools; plugin tools added by the generated build (for
/// example the demo `get_current_time`) are ignored by built-in-set assertions.
const Set<String> _builtinToolNames = <String>{
  'web_search',
  'web_fetch',
  'memory_read',
  'memory_write',
  'end_call',
};

Iterable<String> _namesOfBuiltins(ToolRegistry tools) =>
    tools.specs.map((spec) => spec.name).where(_builtinToolNames.contains);

void main() {
  test(
    'bootstrap assembles the generated plugin build and freezes the registry',
    () async {
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
      );

      expect(runtime.host.pluginIds, generatedPluginIds);
      expect(runtime.registry.isFrozen, isTrue);
      expect(runtime.context.locale, 'en');
      expect(runtime.context.services, same(runtime.registry));

      await runtime.dispose();
    },
  );

  test('the Router service is registered and resolving it without wiring fails clearly', () async {
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
    );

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
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      router: router,
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
    );

    expect(runtime.registry.services.get<Router>(), same(router));

    await runtime.dispose();
  });

  test('ToolRegistry, TaskStore and MemoryStore are registered as standard app '
      'services', () async {
    final tasks = InMemoryTaskStore();
    final memory = InMemoryMemoryStore();
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: tasks,
      memoryStore: memory,
    );

    final tools = runtime.registry.services.get<ToolRegistry>();

    expect(tools, isA<ToolRegistryImpl>());
    expect(
      tools.specs.map((spec) => spec.name),
      containsAll(<String>[
        'web_search',
        'web_fetch',
        'memory_read',
        'memory_write',
      ]),
    );
    expect(runtime.registry.services.get<TaskStore>(), same(tasks));
    expect(runtime.registry.services.get<MemoryStore>(), same(memory));
    expect(runtime.memoryStore, same(memory));
    expect(await tasks.records(), isEmpty);
    expect(await memory.records(), isEmpty);

    await runtime.dispose();
  });

  test(
    'injected ToolRegistry and TaskStore become the standard services',
    () async {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.freeze();
      final tools = ToolRegistryImpl(catalog: registry);
      final tasks = InMemoryTaskStore();
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        toolRegistry: tools,
        taskStore: tasks,
        memoryStore: InMemoryMemoryStore(),
      );

      expect(runtime.registry.services.get<ToolRegistry>(), same(tools));
      expect(runtime.registry.services.get<TaskStore>(), same(tasks));

      await runtime.dispose();
    },
  );

  test('the native platform default task store is a file store', () {
    expect(createPlatformTaskStore(), isA<FileTaskStore>());
  });

  test('the native platform default memory store is a file store', () {
    expect(createPlatformMemoryStore(), isA<FileMemoryStore>());
  });

  test(
    'a memory-only bootstrap never creates the platform HTTP client',
    () async {
      var factoryCalls = 0;
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        httpClientFactory: () {
          factoryCalls += 1;
          return const UnavailableHttpClient();
        },
      );

      expect(factoryCalls, 0);
      final tools = runtime.registry.services.get<ToolRegistry>();
      expect(_namesOfBuiltins(tools), <String>[
        'memory_read',
        'memory_write',
        'end_call',
      ]);

      await runtime.dispose();
    },
  );

  test('built-in tools honour the injected enable state (TOOL-01)', () async {
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      toolEnabled: MapToolEnabledState(<String, bool>{'web_search': false}),
    );

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(_namesOfBuiltins(tools), <String>[
      'web_fetch',
      'memory_read',
      'memory_write',
      'end_call',
    ]);
    expect(tools.find('web_search'), isNull);
    expect(tools.isKnown('web_search'), isTrue);

    await runtime.dispose();
  });

  test('a task-store initialization failure propagates', () async {
    final store = _ProbeTaskStore(initError: StateError('init boom'));

    await expectLater(
      bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: store,
        memoryStore: InMemoryMemoryStore(),
      ),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          'init boom',
        ),
      ),
    );
    expect(store.initCalled, isTrue);
  });

  test('a hung task-store initialization times out', () async {
    final store = _ProbeTaskStore(initHangs: true);

    await expectLater(
      bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: store,
        memoryStore: InMemoryMemoryStore(),
        storageTimeout: const Duration(milliseconds: 20),
      ),
      throwsA(isA<TaskStoreTimeoutException>()),
    );
    expect(store.initCalled, isTrue);
  });

  test('a plugin-overridden TaskStore is the final one and is initialized '
      'before startAll', () async {
    final store = _ProbeTaskStore();
    final plugin = _TaskStoreOverridePlugin(store);
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      memoryStore: InMemoryMemoryStore(),
      plugins: <AiuiPlugin>[plugin],
    );

    expect(runtime.registry.services.get<TaskStore>(), same(store));
    expect(runtime.taskStore, same(store));
    expect(store.initCalled, isTrue);
    expect(plugin.sawInitializedStoreAtStart, isTrue);

    await runtime.dispose();
  });

  test('dispose awaits a delayed save through flush', () async {
    final store = _ProbeTaskStore(saveDelay: const Duration(milliseconds: 40));
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: store,
      memoryStore: InMemoryMemoryStore(),
    );

    unawaited(store.save(_record('slow')));
    await Future<void>.delayed(Duration.zero);

    await runtime.dispose();

    expect(store.saveCompleted, isTrue);
    expect(store.flushCalled, isTrue);
  });

  test('a hung flush times out instead of blocking disposal', () async {
    final store = _ProbeTaskStore(flushHangs: true);
    final plugin = _DisposeProbePlugin();
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: store,
      memoryStore: InMemoryMemoryStore(),
      plugins: <AiuiPlugin>[plugin],
      storageTimeout: const Duration(milliseconds: 20),
    );

    await expectLater(
      runtime.dispose(),
      throwsA(isA<TaskStoreTimeoutException>()),
    );
    expect(store.flushCalled, isTrue);
    expect(plugin.disposed, isTrue);
  });

  test(
    'a record written by a plugin disposer is flushed and durable',
    () async {
      final directory = await Directory.systemTemp.createTemp('aiui_boot_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final buffered = _BufferedTaskStore(FileTaskStore(directory));
      final plugin = _DisposeWritingPlugin();
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: buffered,
        memoryStore: InMemoryMemoryStore(),
        plugins: <AiuiPlugin>[plugin],
      );

      expect(plugin.wrote, isFalse);
      await runtime.dispose();

      expect(plugin.wrote, isTrue);
      final reopened = FileTaskStore(directory);
      await reopened.init();
      expect((await reopened.find('shutdown'))?.state, TaskState.complete);
    },
  );

  test('Web-mode registration excludes Brave tools and keeps memory', () async {
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
    );

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(_namesOfBuiltins(tools), <String>[
      'memory_read',
      'memory_write',
      'end_call',
    ]);
    expect(tools.find('web_search'), isNull);
    expect(tools.find('web_fetch'), isNull);
    expect(tools.isKnown('web_search'), isFalse);
    expect(tools.isKnown('web_fetch'), isFalse);

    await runtime.dispose();
  });

  test('native-mode registration includes all four built-ins', () async {
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: true,
    );

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(_namesOfBuiltins(tools), <String>[
      'web_search',
      'web_fetch',
      'memory_read',
      'memory_write',
      'end_call',
    ]);

    await runtime.dispose();
  });

  test(
    'the built-in memory tool uses the plugin-overridden store at call time',
    () async {
      final overridden = InMemoryMemoryStore();
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        builtinToolsConfig: BuiltinToolsConfig(memoryWriteConfirmation: false),
        plugins: <AiuiPlugin>[_MemoryStoreOverridePlugin(overridden)],
      );
      addTearDown(runtime.dispose);

      final tools = runtime.registry.services.get<ToolRegistry>();
      await tools
          .find('memory_write')!
          .handler(
            const ToolCall(
              name: 'memory_write',
              arguments: <String, Object?>{'text': 'plugin note'},
            ),
          );

      expect((await overridden.records()).single.text, 'plugin note');
    },
  );

  test('bootstrap wires the session ContextBuilder and ToolRuntime into the '
      'injected router', () async {
    final router = Router(
      graph: Graph(
        nodes: const <GraphNodeSpec>[],
        connections: const <GraphConnection>[],
        kinds: const <String, NodeKindDescriptor>{},
        subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
      ),
      nodeProvider: (id) => throw UnimplementedError(id),
    );
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      router: router,
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
    );
    addTearDown(runtime.dispose);

    expect(
      runtime.registry.services.get<ToolRuntime>(),
      same(runtime.toolRuntime),
    );

    final session = router.openSession('s1');
    final context = await session.contextReady;

    expect(context, isNotNull);
    expect(session.contextBuilder, isA<ContextBuilderImpl>());
    expect(
      context!.tools.map((tool) => tool.name),
      containsAll(<String>['memory_read', 'memory_write']),
    );
    expect(context.systemInstructions, contains('aiui'));

    router.closeSession('s1');
  });

  test(
    'MCP startup discovery failure publishes a non-fatal session.error while a '
    'session is open (MCP-04)',
    () async {
      final closed = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      final closedPort = closed.port;
      await closed.close();

      final probe = _SessionErrorProbeNode();
      final graph = Graph(
        nodes: <GraphNodeSpec>[const GraphNodeSpec(id: 'ui', type: 'probe')],
        connections: const <GraphConnection>[],
        kinds: <String, NodeKindDescriptor>{
          'probe': NodeKindDescriptor(
            type: 'probe',
            inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
            supportedEvents: <String>{EventKinds.sessionError},
          ),
        },
        subscriptions: const <String, Map<String, List<GraphPortRef>>>{
          'ui': <String, List<GraphPortRef>>{'event_in': <GraphPortRef>[]},
        },
      );
      final router = Router(graph: graph, nodeProvider: (id) => probe);
      final session = router.openSession('s1');

      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        router: router,
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        mcpServers: <McpServerConfig>[
          McpServerConfig(
            id: 'down',
            host: '127.0.0.1',
            port: closedPort,
            path: '/mcp',
            approval: McpApprovalState.approved,
            timeout: const Duration(milliseconds: 200),
          ),
        ],
      );
      addTearDown(runtime.dispose);

      await router.flush();

      expect(probe.errors, hasLength(1));
      final error = probe.errors.single;
      expect(error.kind, EventKinds.sessionError);
      expect(error.sid, session.sid);
      expect(error.producerId, 'down');
      expect(error.correlationId, 'down');
      expect(error.payload!['fatal'], isFalse);
      expect(error.payload!['server_id'], 'down');
      expect(error.payload!['code'], 'mcp_server_unavailable');
      expect(
        runtime.registry.services.get<ToolRegistry>().specs.map(
          (spec) => spec.name,
        ),
        contains('memory_read'),
        reason: 'a failing MCP server must not break the other tools',
      );

      router.closeSession('s1');
    },
  );

  test(
    'the central MCP redaction set includes the DashScope key (R6C-05)',
    () async {
      const dashscopeKey = 'dashscope-secret-not-a-real-key';
      final probe = _SessionErrorProbeNode();
      final graph = Graph(
        nodes: <GraphNodeSpec>[const GraphNodeSpec(id: 'ui', type: 'probe')],
        connections: const <GraphConnection>[],
        kinds: <String, NodeKindDescriptor>{
          'probe': NodeKindDescriptor(
            type: 'probe',
            inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
            supportedEvents: <String>{EventKinds.sessionError},
          ),
        },
        subscriptions: const <String, Map<String, List<GraphPortRef>>>{
          'ui': <String, List<GraphPortRef>>{'event_in': <GraphPortRef>[]},
        },
      );
      final router = Router(graph: graph, nodeProvider: (id) => probe);
      router.openSession('s1');

      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        router: router,
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        secrets: MapSecretsProvider(<String, String>{
          SecretNames.dashscopeApiKey: dashscopeKey,
        }),
        mcpServers: <McpServerConfig>[
          McpServerConfig(
            id: 'reflecting',
            host: '127.0.0.1',
            port: 1,
            path: '/mcp',
            approval: McpApprovalState.approved,
          ),
        ],
        mcpClientFactory: (_) =>
            throw McpProtocolException('reflected $dashscopeKey'),
      );
      addTearDown(runtime.dispose);

      await router.flush();

      expect(probe.errors, hasLength(1));
      final message = probe.errors.single.payload!['message']! as String;
      expect(message, isNot(contains(dashscopeKey)));
      expect(message, contains('[redacted]'));

      router.closeSession('s1');
    },
  );

  test(
    'a wrapping Router replacement is the final one and is composed',
    () async {
      final base = Router(
        graph: Graph(
          nodes: const <GraphNodeSpec>[],
          connections: const <GraphConnection>[],
          kinds: const <String, NodeKindDescriptor>{},
          subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
        ),
        nodeProvider: (id) => throw UnimplementedError(id),
      );
      late final _WrappingRouter replacement;
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        router: base,
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        plugins: <AiuiPlugin>[
          _RouterOverridePlugin(
            (router) => replacement = _WrappingRouter(router),
          ),
        ],
      );
      addTearDown(runtime.dispose);

      expect(runtime.router, same(replacement));
      expect(runtime.registry.services.get<Router>(), same(replacement));
      expect(replacement.servicesAttached, isTrue);
      expect(replacement.toolRuntimeAttached, isTrue);

      final session = runtime.router!.openSession('s1');
      final context = await session.contextReady;
      expect(context, isNotNull);
      expect(session.contextBuilder, isA<ContextBuilderImpl>());
      runtime.router!.closeSession('s1');
    },
  );

  test(
    'a full Router replacement implementing ComposableRouter is composed',
    () async {
      final base = Router(
        graph: Graph(
          nodes: const <GraphNodeSpec>[],
          connections: const <GraphConnection>[],
          kinds: const <String, NodeKindDescriptor>{},
          subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
        ),
        nodeProvider: (id) => throw UnimplementedError(id),
      );
      late final _FullComposableRouter replacement;
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        router: base,
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        plugins: <AiuiPlugin>[
          _RouterOverridePlugin(
            (router) => replacement = _FullComposableRouter(router),
          ),
        ],
      );
      addTearDown(runtime.dispose);

      expect(runtime.router, same(replacement));
      expect(replacement.services, same(runtime.registry.services));
      expect(replacement.runtime, same(runtime.toolRuntime));
    },
  );

  test(
    'a full Router replacement without ComposableRouter fails bootstrap',
    () async {
      final base = Router(
        graph: Graph(
          nodes: const <GraphNodeSpec>[],
          connections: const <GraphConnection>[],
          kinds: const <String, NodeKindDescriptor>{},
          subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
        ),
        nodeProvider: (id) => throw UnimplementedError(id),
      );

      await expectLater(
        bootstrapAiui(
          appConfigOptions: const AppConfigBootstrapOptions.memory(),
          locale: 'en',
          router: base,
          taskStore: InMemoryTaskStore(),
          memoryStore: InMemoryMemoryStore(),
          braveToolsEnabled: false,
          plugins: <AiuiPlugin>[
            _RouterOverridePlugin((router) => _PlainRouter(router)),
          ],
        ),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            contains('ComposableRouter'),
          ),
        ),
      );
    },
  );

  test('a plugin ContextBuilder override builds the session context', () async {
    final base = Router(
      graph: Graph(
        nodes: const <GraphNodeSpec>[],
        connections: const <GraphConnection>[],
        kinds: const <String, NodeKindDescriptor>{},
        subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
      ),
      nodeProvider: (id) => throw UnimplementedError(id),
    );
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      router: base,
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      plugins: <AiuiPlugin>[_BuilderOverridePlugin()],
    );
    addTearDown(runtime.dispose);

    final session = runtime.router!.openSession('s1');
    final context = await session.contextReady;
    expect(session.contextBuilder, isA<_BootstrapWrappingBuilder>());
    expect(context!.system, startsWith('wrapped: '));
    runtime.router!.closeSession('s1');
  });

  test(
    'dispose closes open sessions, including an in-flight initial build',
    () async {
      final memory = _HangingMemoryStore();
      final base = Router(
        graph: Graph(
          nodes: const <GraphNodeSpec>[],
          connections: const <GraphConnection>[],
          kinds: const <String, NodeKindDescriptor>{},
          subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
        ),
        nodeProvider: (id) => throw UnimplementedError(id),
      );
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        router: base,
        taskStore: InMemoryTaskStore(),
        memoryStore: memory,
        braveToolsEnabled: false,
        shutdownDrainTimeout: const Duration(milliseconds: 50),
      );

      final session = runtime.router!.openSession('s1');
      final scope = session.sessionScope!;

      await runtime.dispose();

      expect(runtime.router!.sessions, isEmpty);
      expect(session.isOpen, isFalse);
      expect(scope.isDisposed, isTrue);
      memory.recordsGate.complete();
    },
  );

  test('dispose bounds a slow task and marks it interrupted (R5-05)', () async {
    final plugin = _SlowTaskPlugin();
    final base = Router(
      graph: Graph(
        nodes: const <GraphNodeSpec>[],
        connections: const <GraphConnection>[],
        kinds: const <String, NodeKindDescriptor>{},
        subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
      ),
      nodeProvider: (id) => throw UnimplementedError(id),
    );
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      router: base,
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      shutdownDrainTimeout: const Duration(milliseconds: 60),
      plugins: <AiuiPlugin>[plugin],
    );

    final session = runtime.router!.openSession('s1');
    await session.contextReady;
    await runtime.toolRuntime.handleToolCall(
      session,
      EventPacket(
        sid: 's1',
        ttl: 16,
        epoch: 0,
        seq: 1,
        ts: 1,
        src: 'model',
        kind: EventKinds.toolCall,
        payload: const <String, Object?>{
          'name': 'slow_task',
          'arguments': <String, Object?>{},
          'call_id': 'slow-1',
        },
      ),
    );
    expect(runtime.toolRuntime.backgroundTasks, 1);

    await runtime.dispose();

    final record = (await runtime.taskStore.records()).single;
    expect(record.state, TaskState.error);
    expect(record.error, contains('interrupted'));
    expect(record.notificationPending, isTrue);
    expect(runtime.toolRuntime.activeTimers, 0);

    // A handler that finishes after the bound must not overwrite the record.
    plugin.gate.complete();
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(
      (await runtime.taskStore.find(record.taskId))!.state,
      TaskState.error,
    );
    expect(
      session.contextEntries.where(
        (entry) => entry.kind == SessionContextKinds.taskCompleted,
      ),
      isEmpty,
    );
  });

  test('a non-timeout router drain failure is reported in the disposal errors (N5R-04)', () async {
    final base = Router(
      graph: Graph(
        nodes: const <GraphNodeSpec>[],
        connections: const <GraphConnection>[],
        kinds: const <String, NodeKindDescriptor>{},
        subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
      ),
      nodeProvider: (id) => throw UnimplementedError(id),
    );
    final router = _ThrowingDrainRouter(base);
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      router: router,
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      shutdownDrainTimeout: const Duration(milliseconds: 50),
    );
    router.openSession('s1');

    await expectLater(
      runtime.dispose(),
      throwsA(
        isA<StateError>().having(
          (error) => error.message,
          'message',
          contains('simulated drain failure'),
        ),
      ),
    );
  });

  test(
    'dispose is idempotent and disposes application services once',
    () async {
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
      );

      final first = runtime.dispose();
      final second = runtime.dispose();

      expect(second, same(first));
      await first;
      await runtime.dispose();
      expect(runtime.registry.isFrozen, isTrue);
    },
  );
  test(
    'bootstrap registers the qwen_live_sound_llm node factory when configured',
    () async {
      final runtime = await bootstrapAiui(
        appConfigOptions: const AppConfigBootstrapOptions.memory(),
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
        braveToolsEnabled: false,
        qwenConfig: QwenConfig(workspaceId: 'ws-1'),
      );
      addTearDown(runtime.dispose);

      final factory = runtime.registry.nodeFactory('qwen_live_sound_llm');
      expect(factory, isNotNull);
      final node = factory!('qwen');
      expect(node.type, 'qwen_live_sound_llm');
      expect(node.id, 'qwen');
    },
  );
  test('bootstrap registers the aiui_live_sound_llm node factory', () async {
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
    );
    addTearDown(runtime.dispose);

    final factory = runtime.registry.nodeFactory('aiui_live_sound_llm');
    expect(factory, isNotNull);
    final node = factory!('srv');
    expect(node.type, 'aiui_live_sound_llm');
    expect(node.id, 'srv');
    expect(node.inputs.map((port) => port.name), <String>[
      'audio_in',
      'event_in',
    ]);
    expect(node.outputs.map((port) => port.name), <String>[
      'audio_out',
      'event_out',
    ]);
  });

  group('resolveQwenBaseCodex', () {
    test('a nonblank selected codex wins', () {
      final context = ContextResult(
        system: 'CONTEXT-SYSTEM',
        systemInstructions: 'CONTEXT-INSTRUCTIONS',
        selectedCodex: const CodexSpec(
          id: 'selected',
          systemInstructions: ' SELECTED ',
        ),
      );
      final codex = resolveQwenBaseCodex(context);
      expect(codex.id, 'selected');
      expect(codex.systemInstructions, ' SELECTED ');
    });

    test('blank selected codex falls back to the context instructions', () {
      final context = ContextResult(
        system: 'CONTEXT-SYSTEM',
        systemInstructions: 'CONTEXT-INSTRUCTIONS',
        selectedCodex: const CodexSpec(
          id: 'selected',
          systemInstructions: '   ',
        ),
      );
      final codex = resolveQwenBaseCodex(context);
      expect(codex.id, 'selected');
      expect(codex.systemInstructions, 'CONTEXT-INSTRUCTIONS');
    });

    test('blank context instructions fall back to the context system', () {
      final context = ContextResult(
        system: 'CONTEXT-SYSTEM',
        systemInstructions: '  ',
        selectedCodex: const CodexSpec(id: 'selected', systemInstructions: ''),
      );
      final codex = resolveQwenBaseCodex(context);
      expect(codex.id, 'selected');
      expect(codex.systemInstructions, 'CONTEXT-SYSTEM');
    });

    test('no selected codex uses the base id and the context text', () {
      final context = ContextResult(
        system: 'CONTEXT-SYSTEM',
        systemInstructions: 'CONTEXT-INSTRUCTIONS',
      );
      final codex = resolveQwenBaseCodex(context);
      expect(codex.id, 'base');
      expect(codex.systemInstructions, 'CONTEXT-INSTRUCTIONS');
    });

    test('a null context yields an empty base codex', () {
      final codex = resolveQwenBaseCodex(null);
      expect(codex.id, 'base');
      expect(codex.systemInstructions, '');
    });
  });
}

/// Minimal graph node that records `session.error` events.
final class _SessionErrorProbeNode implements Node {
  final List<EventPacket> errors = <EventPacket>[];

  @override
  String get id => 'ui';

  @override
  String get type => 'probe';

  @override
  List<PortSpec> get inputs => <PortSpec>[PortSpec('event_in', PortType.event)];

  @override
  List<PortSpec> get outputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => <String>{EventKinds.sessionError};

  @override
  SettingsRef get settings => SettingsRef('probe');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (packet is EventPacket) errors.add(packet);
  }
}
