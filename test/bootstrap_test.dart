import 'dart:async';
import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/storage/memory_store_factory.dart';
import 'package:aiui/storage/task_store_factory.dart';
import 'package:aiui/tools/builtin_tools.dart';
import 'package:aiui/tools/http_client.dart';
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

void main() {
  test(
    'bootstrap assembles the generated plugin build and freezes the registry',
    () async {
      final runtime = await bootstrapAiui(
        locale: 'en',
        taskStore: InMemoryTaskStore(),
        memoryStore: InMemoryMemoryStore(),
      );

      expect(runtime.host.pluginIds, isEmpty);
      expect(runtime.registry.isFrozen, isTrue);
      expect(runtime.context.locale, 'en');
      expect(runtime.context.services, same(runtime.registry));

      await runtime.dispose();
    },
  );

  test('the Router service is registered and resolving it without wiring fails clearly', () async {
    final runtime = await bootstrapAiui(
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
      expect(tools.specs.map((spec) => spec.name), <String>[
        'memory_read',
        'memory_write',
      ]);

      await runtime.dispose();
    },
  );

  test('built-in tools honour the injected enable state (TOOL-01)', () async {
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      toolEnabled: MapToolEnabledState(<String, bool>{'web_search': false}),
    );

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(tools.specs.map((spec) => spec.name), <String>[
      'web_fetch',
      'memory_read',
      'memory_write',
    ]);
    expect(tools.find('web_search'), isNull);
    expect(tools.isKnown('web_search'), isTrue);

    await runtime.dispose();
  });

  test('a task-store initialization failure propagates', () async {
    final store = _ProbeTaskStore(initError: StateError('init boom'));

    await expectLater(
      bootstrapAiui(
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
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
    );

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(tools.specs.map((spec) => spec.name), <String>[
      'memory_read',
      'memory_write',
    ]);
    expect(tools.find('web_search'), isNull);
    expect(tools.find('web_fetch'), isNull);
    expect(tools.isKnown('web_search'), isFalse);
    expect(tools.isKnown('web_fetch'), isFalse);

    await runtime.dispose();
  });

  test('native-mode registration includes all four built-ins', () async {
    final runtime = await bootstrapAiui(
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: true,
    );

    final tools = runtime.registry.services.get<ToolRegistry>();
    expect(tools.specs.map((spec) => spec.name), <String>[
      'web_search',
      'web_fetch',
      'memory_read',
      'memory_write',
    ]);

    await runtime.dispose();
  });

  test(
    'the built-in memory tool uses the plugin-overridden store at call time',
    () async {
      final overridden = InMemoryMemoryStore();
      final runtime = await bootstrapAiui(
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

  test(
    'dispose is idempotent and disposes application services once',
    () async {
      final runtime = await bootstrapAiui(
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
}
