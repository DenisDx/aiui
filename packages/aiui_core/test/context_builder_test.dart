import 'dart:async';
import 'dart:io';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_core/io.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

Graph _emptyGraph() => Graph(
  nodes: const <GraphNodeSpec>[],
  connections: const <GraphConnection>[],
  kinds: const <String, NodeKindDescriptor>{},
  subscriptions: const <String, Map<String, List<GraphPortRef>>>{},
);

Node _noNode(String id) => throw UnimplementedError(id);

EventPacket _event(
  String kind, {
  String sid = 's1',
  int epoch = 0,
  int seq = 1,
  String src = 'model',
  Map<String, Object?>? payload,
}) => EventPacket(
  sid: sid,
  ttl: 16,
  epoch: epoch,
  seq: seq,
  ts: 1,
  src: src,
  kind: kind,
  payload: payload,
);

TaskRecord _task(
  String id, {
  String sid = 's1',
  TaskState state = TaskState.complete,
  bool notificationPending = true,
  Object? result = 'done',
  String? error,
}) => TaskRecord(
  taskId: id,
  tool: 'job',
  state: state,
  epoch: 0,
  createdAt: 10,
  updatedAt: 20,
  sid: sid,
  result: result,
  error: error,
  notificationPending: notificationPending,
);

final class _ProbeCodexProvider implements CodexProvider {
  _ProbeCodexProvider(this.value);

  final CodexSpec value;
  int calls = 0;

  @override
  CodexSpec codex() {
    calls += 1;
    return value;
  }
}

final class _CollectingDiagnostics implements RouterDiagnosticSink {
  final List<RouterDiagnostic> entries = <RouterDiagnostic>[];

  List<String> get codes => entries.map((entry) => entry.code).toList();

  @override
  void onDiagnostic(RouterDiagnostic diagnostic) => entries.add(diagnostic);
}

/// Task store delegate with injectable failures for the notification paths.
final class _FailingTaskStore implements TaskStore {
  _FailingTaskStore([TaskStore? inner]) : _inner = inner ?? InMemoryTaskStore();

  final TaskStore _inner;

  /// Thrown by [pendingNotifications] before any record is read.
  Object? pendingError;

  /// Task ids whose [markArchived] throws without mutating the record.
  final Set<String> failArchive = <String>{};

  final List<String> archiveCalls = <String>[];

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(TaskRecord record) => _inner.save(record);

  @override
  Future<void> discard(String taskId) => _inner.discard(taskId);

  @override
  Future<TaskRecord?> find(String taskId) => _inner.find(taskId);

  @override
  Future<List<TaskRecord>> records() => _inner.records();

  @override
  Future<List<TaskRecord>> pendingNotifications({String? sid}) {
    final error = pendingError;
    if (error != null) return Future<List<TaskRecord>>.error(error);
    return _inner.pendingNotifications(sid: sid);
  }

  @override
  Future<bool> markArchived(String taskId) {
    archiveCalls.add(taskId);
    if (failArchive.contains(taskId)) {
      return Future<bool>.error(StateError('archive failed for $taskId'));
    }
    return _inner.markArchived(taskId);
  }

  @override
  Future<bool> markNotificationDelivered(String taskId) =>
      _inner.markNotificationDelivered(taskId);

  @override
  Future<void> flush() => _inner.flush();
}

/// Runs a callback immediately before or after reading the pending snapshot.
final class _RaceTaskStore extends _FailingTaskStore {
  _RaceTaskStore();

  Future<void> Function()? beforeSnapshot;
  Future<void> Function()? afterSnapshot;

  @override
  Future<List<TaskRecord>> pendingNotifications({String? sid}) async {
    await beforeSnapshot?.call();
    final records = await super.pendingNotifications(sid: sid);
    await afterSnapshot?.call();
    return records;
  }
}

/// Task store whose [find] waits for a gate, keeping a storage timer active.
final class _GatedFindTaskStore extends _FailingTaskStore {
  final Completer<void> gate = Completer<void>();
  bool findReturned = false;

  @override
  Future<TaskRecord?> find(String taskId) async {
    await gate.future;
    findReturned = true;
    return super.find(taskId);
  }

  Future<TaskRecord?> findDirect(String taskId) => super.find(taskId);
}

/// Router/session/tool-runtime harness for the completion-race tests.
final class _RaceHarness {
  _RaceHarness(this.store) {
    validation = _Services(
      taskStore: store,
      configure: (registry) {
        registry.registerTool(
          const ToolSpec(
            name: 'race_job',
            description: 'race task',
            mode: ToolMode.task,
          ),
          (call) async => 'race-result',
        );
      },
    );
  }

  final _RaceTaskStore store;
  late final _Services validation;
  late final ToolRuntime runtime;
  late final Router router;
  late final RouterSession session;
  int _calls = 0;

  void open() {
    runtime = ToolRuntime(
      registry: validation.registry.services.get<ToolRegistry>(),
      taskStore: store,
      hooks: validation.registry,
      diagnostics: _CollectingDiagnostics(),
    );
    router = validation.router(toolRuntime: runtime);
    session = router.openSession('s1');
  }

  Future<String> completeTask() async {
    final callId = 'race-${_calls++}';
    await runtime.handleToolCall(
      session,
      _event(
        EventKinds.toolCall,
        payload: <String, Object?>{
          'name': 'race_job',
          'arguments': <String, Object?>{},
          'call_id': callId,
        },
      ),
    );
    await runtime.waitForIdle();
    final records = await store.records();
    return records.last.taskId;
  }

  List<SessionContextEntry> get taskEntries => session.contextEntries
      .where(
        (entry) =>
            entry.kind == SessionContextKinds.taskCompleted ||
            entry.kind == SessionContextKinds.taskFailed,
      )
      .toList();

  void close() {
    try {
      router.closeSession('s1');
    } catch (_) {
      // The rejection test may already have closed it.
    }
  }
}

/// Delegating ContextBuilder used to test a real session-service override.
final class _WrappingContextBuilder implements ContextBuilder {
  _WrappingContextBuilder(this._base);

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

/// Registry + services wired like the composition root, without the app layer.
final class _Services {
  _Services({
    Map<String, bool> toolEnabled = const <String, bool>{},
    void Function(AiuiRegistry registry)? configure,
    TaskStore? taskStore,
    MemoryStore? memoryStore,
  }) : taskStore = taskStore ?? InMemoryTaskStore(),
       memoryStore = memoryStore ?? InMemoryMemoryStore() {
    registry.registerTool(
      const ToolSpec(name: 'tool_a', description: 'tool A'),
      (call) async => 'a',
    );
    registry.registerTool(
      const ToolSpec(name: 'disabled_flag', description: 'off', enabled: false),
      (call) async => 'off',
    );
    registry.registerTool(
      const ToolSpec(name: 'tool_b', description: 'tool B'),
      (call) async => 'b',
    );
    configure?.call(registry);
    registry.registerStandardService<ToolRegistry>(
      () => ToolRegistryImpl(
        catalog: registry,
        enabled: MapToolEnabledState(toolEnabled),
      ),
    );
    registry.registerStandardService<TaskStore>(() => this.taskStore);
    registry.registerStandardService<MemoryStore>(() => this.memoryStore);
    registry.registerStandardSessionService<ContextBuilder>(
      (session) => ContextBuilderImpl(
        hooks: registry,
        sid: session.sid,
        toolRegistry: registry.services.get<ToolRegistry>(),
        taskStore: registry.services.get<TaskStore>(),
        memoryStore: registry.services.get<MemoryStore>(),
      ),
    );
    registry.freeze();
  }

  final AiuiRegistryImpl registry = AiuiRegistryImpl(logChains: false);
  final TaskStore taskStore;
  final MemoryStore memoryStore;

  Router router({
    ToolRuntime? toolRuntime,
    RouterDiagnosticSink? diagnostics,
  }) => Router(
    graph: _emptyGraph(),
    nodeProvider: _noNode,
    services: registry.services,
    toolRuntime: toolRuntime,
    diagnostics: diagnostics,
  );
}

void main() {
  group('A-14: initial context only, once', () {
    test(
      'buildInitial runs once and update/compress fail explicitly',
      () async {
        final registry = AiuiRegistryImpl(logChains: false);
        var hookCalls = 0;
        registry.hook(HookPoints.contextBuild, (input, next) {
          hookCalls += 1;
          return next(input);
        });
        registry.freeze();
        final builder = ContextBuilderImpl(
          hooks: registry,
          sid: 's1',
          toolRegistry: ToolRegistryImpl(catalog: registry),
          taskStore: InMemoryTaskStore(),
          memoryStore: InMemoryMemoryStore(),
        );

        final context = await builder.buildInitial(epoch: 4);

        expect(hookCalls, 1);
        expect(builder.isInitialized, isTrue);
        expect(builder.current, same(context));
        expect(
          () => builder.buildInitial(),
          throwsA(isA<StateError>()),
          reason: 'the initial context is built exactly once (A-14)',
        );

        final event = _event(EventKinds.responseStarted);
        expect(() => builder.update(context, event), throwsUnsupportedError);
        expect(() => builder.compress(context), throwsUnsupportedError);
        expect(hookCalls, 1, reason: 'reserved paths never invoke hooks');
      },
    );
  });

  group('initial context contents', () {
    test('includes the codex, enabled tools and memory', () async {
      final validation = _Services(
        toolEnabled: <String, bool>{'tool_b': false},
      );
      final memory = validation.memoryStore;
      await memory.save(
        const MemoryRecord(id: 'm1', text: 'remember me', time: 5),
      );
      const codex = CodexSpec(
        id: 'custom',
        systemInstructions: 'custom instructions',
        role: 'assistant',
        responseStyle: 'brief',
      );
      final provider = _ProbeCodexProvider(codex);
      final builder = ContextBuilderImpl(
        hooks: validation.registry,
        sid: 's1',
        toolRegistry: validation.registry.services.get<ToolRegistry>(),
        taskStore: validation.taskStore,
        memoryStore: memory,
        codexProvider: provider,
      );

      final context = await builder.buildInitial(epoch: 2);

      expect(provider.calls, 1);
      expect(context.systemInstructions, 'custom instructions');
      expect(context.system, 'custom instructions');
      expect(context.mode, ContextMode.continuousSession);
      expect(
        context.tools.map((tool) => tool.name),
        <String>['tool_a'],
        reason: 'tool_b is disabled by configuration and disabled_flag by spec',
      );
      expect(context.memory.single, isA<MemoryRecord>());
      expect((context.memory.single as MemoryRecord).text, 'remember me');
      expect(context.notifications, isEmpty);
      expect(context.userTranscript, isNull);
      expect(context.audioContext, isNull);
    });

    test(
      'the standard build preserves the full selected codex (C5-01)',
      () async {
        final validation = _Services();
        const codex = CodexSpec(
          id: 'full',
          systemInstructions: 'full instructions',
          version: '7',
          role: 'assistant',
          responseStyle: 'concise_spoken',
          languagePolicy: 'follow_user_language',
          toolPolicyRef: 'tools.default',
          contextPolicyRef: 'context.continuous',
          kind: CodexKind.assistant,
        );
        final builder = ContextBuilderImpl(
          hooks: validation.registry,
          sid: 's1',
          toolRegistry: validation.registry.services.get<ToolRegistry>(),
          taskStore: validation.taskStore,
          memoryStore: validation.memoryStore,
          codexProvider: _ProbeCodexProvider(codex),
        );

        final context = await builder.buildInitial();
        final selected = context.selectedCodex!;

        expect(selected.id, 'full');
        expect(selected.systemInstructions, 'full instructions');
        expect(selected.version, '7');
        expect(selected.role, 'assistant');
        expect(selected.responseStyle, 'concise_spoken');
        expect(selected.languagePolicy, 'follow_user_language');
        expect(selected.toolPolicyRef, 'tools.default');
        expect(selected.contextPolicyRef, 'context.continuous');
        expect(selected.kind, CodexKind.assistant);
      },
    );

    test('memory-disabled mode omits memory records', () async {
      final validation = _Services();
      await validation.memoryStore.save(
        const MemoryRecord(id: 'm1', text: 'secret', time: 5),
      );
      final builder = ContextBuilderImpl(
        hooks: validation.registry,
        sid: 's1',
        toolRegistry: validation.registry.services.get<ToolRegistry>(),
        taskStore: validation.taskStore,
        memoryStore: validation.memoryStore,
        memoryEnabled: false,
      );

      final context = await builder.buildInitial();
      expect(context.memory, isEmpty);
    });
  });

  group('context.build hook', () {
    test(
      'a codex copyWith change keeps the standard tools and memory',
      () async {
        late final _Services validation;
        validation = _Services(
          configure: (registry) =>
              registry.hook(HookPoints.contextBuild, (input, next) {
                final codex = input.codex!.copyWith(
                  systemInstructions: 'plugin codex',
                  role: 'plugin role',
                );
                return next(input.copyWith(codex: codex));
              }),
        );
        await validation.memoryStore.save(
          const MemoryRecord(id: 'm1', text: 'note', time: 5),
        );

        final builder = ContextBuilderImpl(
          hooks: validation.registry,
          sid: 's1',
          toolRegistry: validation.registry.services.get<ToolRegistry>(),
          taskStore: validation.taskStore,
          memoryStore: validation.memoryStore,
        );
        final context = await builder.buildInitial();

        expect(context.systemInstructions, 'plugin codex');
        expect(context.system, 'plugin codex');
        expect(context.tools.map((tool) => tool.name), <String>[
          'tool_a',
          'tool_b',
        ]);
        expect((context.memory.single as MemoryRecord).text, 'note');
        expect(context.selectedCodex, isNotNull);
        expect(context.selectedCodex!.systemInstructions, 'plugin codex');
        expect(context.selectedCodex!.role, 'plugin role');
        expect(
          context.selectedCodex!.contextPolicyRef,
          'continuous_session',
          reason: 'fields not changed by copyWith survive (C5-01)',
        );
      },
    );

    test(
      'a hook without next fully replaces the context and its codex',
      () async {
        const replacementCodex = CodexSpec(
          id: 'plugin_codex',
          systemInstructions: 'replacement instructions',
          role: 'analysis',
          responseStyle: 'detailed',
          languagePolicy: 'en',
          toolPolicyRef: 'plugin.tools',
          contextPolicyRef: 'turn_based',
          kind: CodexKind.analysis,
        );
        final validation = _Services(
          configure: (registry) => registry.hook(
            HookPoints.contextBuild,
            (input, next) => ContextResult(
              system: 'replaced',
              systemInstructions: 'replaced codex',
              mode: input.mode,
              selectedCodex: replacementCodex,
            ),
          ),
        );

        final builder = ContextBuilderImpl(
          hooks: validation.registry,
          sid: 's1',
          toolRegistry: validation.registry.services.get<ToolRegistry>(),
          taskStore: validation.taskStore,
          memoryStore: validation.memoryStore,
        );
        final context = await builder.buildInitial();

        expect(context.system, 'replaced');
        expect(context.systemInstructions, 'replaced codex');
        expect(context.tools, isEmpty);
        expect(context.selectedCodex, same(replacementCodex));
        expect(builder.current, same(context));
      },
    );

    test(
      'a hook error is non-fatal, reported with metadata and skipped',
      () async {
        final errors = <RegistryError>[];
        final registry = AiuiRegistryImpl(
          logChains: false,
          errorReporter: errors.add,
        );
        registry.hook(HookPoints.contextBuild, (input, next) {
          throw StateError('plugin boom');
        });
        registry.hook(HookPoints.contextBuild, (input, next) {
          return next(
            input.copyWith(
              codex: input.codex!.copyWith(systemInstructions: 'lower hook'),
            ),
          );
        });
        registry.freeze();
        final builder = ContextBuilderImpl(
          hooks: registry,
          sid: 's1',
          toolRegistry: ToolRegistryImpl(catalog: registry),
          taskStore: InMemoryTaskStore(),
          memoryStore: InMemoryMemoryStore(),
        );

        final context = await builder.buildInitial(epoch: 7);

        expect(context.systemInstructions, 'lower hook');
        expect(errors, hasLength(1));
        expect(errors.single.kind, RegistryErrorKind.hookException);
        expect(errors.single.point, 'context.build');
        expect(errors.single.sid, 's1');
        expect(errors.single.epoch, 7);
      },
    );
  });

  group('session scope and composition (PLG-09 real mappings)', () {
    test(
      'the router creates one builder per session and disposes it on close',
      () async {
        final validation = _Services();
        final router = validation.router();

        final first = router.openSession('s1');
        final second = router.openSession('s2');
        final firstBuilder = first.contextBuilder;
        final secondBuilder = second.contextBuilder;
        final firstScope = first.sessionScope;

        expect(firstBuilder, isA<ContextBuilderImpl>());
        expect(secondBuilder, isA<ContextBuilderImpl>());
        expect(firstBuilder, isNot(same(secondBuilder)));
        expect(firstScope, isNotNull);
        expect(firstScope!.sid, 's1');

        await first.contextReady;
        await second.contextReady;
        expect(first.initialContext, isNotNull);
        expect(second.initialContext, isNotNull);
        expect(
          validation.registry.services.get<MemoryStore>(),
          same(validation.memoryStore),
          reason: 'MemoryStore stays one application-scoped instance',
        );

        expect(router.closeSession('s1'), isTrue);
        expect(firstScope.isDisposed, isTrue);
        expect((firstBuilder! as ContextBuilderImpl).isDisposed, isTrue);
        expect((secondBuilder! as ContextBuilderImpl).isDisposed, isFalse);

        final reopened = router.openSession('s1');
        await reopened.contextReady;
        expect(reopened.contextBuilder, isNot(same(firstBuilder)));
        await router.waitForSessionDrain('s1');
        router.closeSession('s2');
        router.closeSession('s1');
      },
    );

    test('a ContextBuilder service override is used for the session', () async {
      final validation = _Services(
        configure: (registry) => registry.overrideService<ContextBuilder>(
          (base) => _WrappingContextBuilder(base),
        ),
      );
      final router = validation.router();
      final session = router.openSession('s1');
      final context = await session.contextReady;

      expect(session.contextBuilder, isA<_WrappingContextBuilder>());
      expect(context!.system, startsWith('wrapped: '));
      router.closeSession('s1');
    });

    test('repeated contextReady awaiters see one build', () async {
      var builds = 0;
      final validation = _Services(
        configure: (registry) =>
            registry.hook(HookPoints.contextBuild, (input, next) {
              builds += 1;
              return next(input);
            }),
      );
      final router = validation.router();
      final session = router.openSession('s1');

      final results = await Future.wait(<Future<ContextResult?>>[
        session.contextReady,
        session.contextReady,
        session.contextReady,
      ]);

      expect(results, hasLength(3));
      expect(results[0], same(results[1]));
      expect(results[1], same(results[2]));
      expect(results.first, same(session.initialContext));
      expect(builds, 1);
      router.closeSession('s1');
    });

    test('opening the same sid twice returns the same live session', () async {
      final validation = _Services();
      final router = validation.router();
      final first = router.openSession('s1');
      final second = router.openSession('s1');
      expect(second, same(first));
      await first.contextReady;
      router.closeSession('s1');
    });
  });

  group('task notifications (SPEC 7.4)', () {
    test(
      'pending notifications enter the context and are marked consumed',
      () async {
        final validation = _Services();
        await validation.taskStore.save(_task('task_ok'));
        await validation.taskStore.save(
          _task(
            'task_err',
            state: TaskState.error,
            result: null,
            error: 'failed',
          ),
        );
        final router = validation.router();
        final session = router.openSession('s1');
        await router.flush();
        final context = await session.contextReady;

        expect(context!.notifications.map((entry) => entry.taskId), <String>[
          'task_ok',
          'task_err',
        ]);
        expect(context.notifications.last.isError, isTrue);
        expect(session.contextEntries.map((entry) => entry.kind), <String>[
          SessionContextKinds.taskCompleted,
          SessionContextKinds.taskFailed,
        ]);

        for (final id in <String>['task_ok', 'task_err']) {
          final record = await validation.taskStore.find(id);
          expect(record!.archived, isTrue, reason: '$id is consumed');
          expect(record.notificationPending, isFalse);
        }

        expect(
          await validation.taskStore.pendingNotifications(sid: 's1'),
          isEmpty,
        );
        router.closeSession('s1');
      },
    );

    test('a notification of another session is not consumed', () async {
      final validation = _Services();
      await validation.taskStore.save(_task('mine'));
      await validation.taskStore.save(_task('other', sid: 's2'));
      final router = validation.router();
      final session = router.openSession('s1');
      final context = await session.contextReady;

      expect(context!.notifications.single.taskId, 'mine');
      expect((await validation.taskStore.find('other'))!.archived, isFalse);
      router.closeSession('s1');
    });
  });

  group('notification durability and finalization (R5-01)', () {
    test(
      'a build failure acknowledges nothing and leaves records pending',
      () async {
        final store = _FailingTaskStore();
        await store.save(_task('task_a'));
        store.pendingError = StateError('snapshot failure');
        final diagnostics = _CollectingDiagnostics();
        final validation = _Services(taskStore: store);
        final router = validation.router(diagnostics: diagnostics);
        final session = router.openSession('s1');

        final context = await session.contextReady;

        expect(context, isNull);
        expect(session.initialContextError, isA<StateError>());
        expect(store.archiveCalls, isEmpty);
        final record = (await store.find('task_a'))!;
        expect(record.notificationPending, isTrue);
        expect(record.archived, isFalse);
        expect(
          diagnostics.codes,
          contains(RouterDiagnosticCodes.contextBuildFailed),
        );
        router.closeSession('s1');
      },
    );

    test('a later archive failure stays pending for the next session while the '
        'finalized entry is durably archived', () async {
      final directory = await Directory.systemTemp.createTemp('aiui_ctx_');
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final fileStore = FileTaskStore(directory);
      await fileStore.init();
      await fileStore.save(_task('task_ok'));
      await fileStore.save(
        _task(
          'task_err',
          state: TaskState.error,
          result: null,
          error: 'failed',
        ),
      );
      final store = _FailingTaskStore(fileStore);
      store.failArchive.add('task_err');
      final diagnostics = _CollectingDiagnostics();
      final validation = _Services(taskStore: store);
      final router = validation.router(diagnostics: diagnostics);

      final first = router.openSession('s1');
      final firstContext = await first.contextReady;

      expect(firstContext!.notifications.map((item) => item.taskId), <String>[
        'task_ok',
        'task_err',
      ]);
      expect(first.contextEntries.map((entry) => entry.taskId), <String>[
        'task_ok',
        'task_err',
      ], reason: 'the session log is finalized before acknowledgment');
      final archived = (await store.find('task_ok'))!;
      expect(archived.archived, isTrue);
      expect(archived.notificationPending, isFalse);
      final pending = (await fileStore.find('task_err'))!;
      expect(pending.archived, isFalse);
      expect(pending.notificationPending, isTrue);
      expect(store.archiveCalls, <String>['task_ok', 'task_err']);
      expect(diagnostics.codes, contains(RouterDiagnosticCodes.taskStoreError));

      // The failure is durable and the next session retries that one record.
      final reopened = FileTaskStore(directory);
      await reopened.init();
      expect(
        (await reopened.pendingNotifications()).map((item) => item.taskId),
        <String>['task_err'],
      );
      store.failArchive.clear();
      router.closeSession('s1');
      final second = router.openSession('s1');
      final secondContext = await second.contextReady;
      expect(secondContext!.notifications.map((item) => item.taskId), <String>[
        'task_err',
      ]);
      expect(second.contextEntries.map((entry) => entry.taskId), <String>[
        'task_err',
      ]);
      expect((await store.find('task_err'))!.archived, isTrue);
      router.closeSession('s1');
    });

    test('a hook that drops a notification keeps it pending', () async {
      final validation = _Services(
        configure: (registry) => registry.hook(HookPoints.contextBuild, (
          input,
          next,
        ) {
          return ContextResult(
            system: 'drop one',
            notifications: <ContextTaskNotification>[input.notifications.first],
            mode: input.mode,
          );
        }),
      );
      await validation.taskStore.save(_task('task_a'));
      await validation.taskStore.save(_task('task_b'));
      final router = validation.router();
      final session = router.openSession('s1');
      final context = await session.contextReady;

      expect(context!.notifications.single.taskId, 'task_a');
      expect(session.contextEntries.single.taskId, 'task_a');
      expect((await validation.taskStore.find('task_a'))!.archived, isTrue);
      final dropped = (await validation.taskStore.find('task_b'))!;
      expect(dropped.archived, isFalse);
      expect(dropped.notificationPending, isTrue);
      router.closeSession('s1');
    });
  });

  group('initial-build vs live task completion (R5-02)', () {
    test(
      'completion before the pending snapshot yields one session entry',
      () async {
        final store = _RaceTaskStore();
        final harness = _RaceHarness(store);
        String? taskId;
        store.beforeSnapshot = () async {
          taskId = await harness.completeTask();
        };

        harness.open();
        final context = await harness.session.contextReady;

        expect(taskId, isNotNull);
        expect(context!.notifications, isEmpty);
        expect(harness.taskEntries, hasLength(1));
        expect(harness.taskEntries.single.taskId, taskId);
        harness.close();
      },
    );

    test(
      'completion after the pending snapshot yields one session entry',
      () async {
        final store = _RaceTaskStore();
        final harness = _RaceHarness(store);
        String? taskId;
        store.afterSnapshot = () async {
          taskId = await harness.completeTask();
        };

        harness.open();
        final context = await harness.session.contextReady;

        expect(taskId, isNotNull);
        expect(context!.notifications, isEmpty);
        expect(harness.taskEntries, hasLength(1));
        expect(harness.taskEntries.single.taskId, taskId);
        harness.close();
      },
    );

    test(
      'completion after initial finalization yields one session entry',
      () async {
        final store = _RaceTaskStore();
        final harness = _RaceHarness(store);
        harness.open();
        final context = await harness.session.contextReady;
        expect(context!.notifications, isEmpty);

        final taskId = await harness.completeTask();

        expect(harness.taskEntries, hasLength(1));
        expect(harness.taskEntries.single.taskId, taskId);
        harness.close();
      },
    );
  });

  group('append, never rebuild (§7.4/§8)', () {
    test('the log models interrupted answers and played estimates', () {
      const entry = SessionContextEntry(
        kind: SessionContextKinds.interruptedAnswer,
        epoch: 1,
        seq: 2,
        ts: 3,
        interrupted: true,
        generatedText: 'full generated answer',
        sentToTtsText: 'sent part',
        playedEstimate: 'approximate played part',
      );
      expect(entry.interrupted, isTrue);
      expect(entry.generatedText, 'full generated answer');
      expect(entry.sentToTtsText, 'sent part');
      expect(entry.playedEstimate, 'approximate played part');
    });

    test(
      'tool results append while the initial context stays identical',
      () async {
        final harness = _ToolHarness();
        final context = await harness.builder.buildInitial();
        final before = harness.session.contextEntries;

        await harness.runtime.handleToolCall(
          harness.session,
          _event(
            EventKinds.toolCall,
            payload: const <String, Object?>{
              'name': 'tool_a',
              'arguments': <String, Object?>{},
              'call_id': 'call-1',
            },
          ),
        );

        expect(before, isEmpty);
        expect(harness.session.contextEntries, hasLength(1));
        expect(
          harness.session.contextEntries.single.kind,
          SessionContextKinds.toolResult,
        );
        expect(harness.builder.current, same(context));
        expect(harness.hookCalls, 1, reason: 'the initial part is not rebuilt');
      },
    );
  });

  group('ToolRuntime lifecycle', () {
    test('dispose cancels pending confirmation timers', () async {
      final diagnostics = _CollectingDiagnostics();
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerTool(
        const ToolSpec(
          name: 'danger',
          description: 'dangerous',
          mode: ToolMode.execute,
          confirmation: ToolConfirmationPolicy.required,
        ),
        (call) async => 'executed',
      );
      registry.freeze();
      final runtime = ToolRuntime(
        registry: ToolRegistryImpl(catalog: registry),
        taskStore: InMemoryTaskStore(),
        hooks: registry,
        diagnostics: diagnostics,
        config: ToolRuntimeConfig(
          callTimeout: const Duration(seconds: 2),
          confirmationTimeout: const Duration(milliseconds: 30),
        ),
      );
      final session = RouterSession(sid: 's1', dedupCacheSize: 8);

      final future = runtime.handleToolCall(
        session,
        _event(
          EventKinds.toolCall,
          payload: const <String, Object?>{
            'name': 'danger',
            'arguments': <String, Object?>{},
            'call_id': 'call-1',
          },
        ),
      );
      await _waitFor(() => runtime.pendingConfirmations == 1);

      runtime.dispose();
      expect(runtime.pendingConfirmations, 0);
      await future;
      await Future<void>.delayed(const Duration(milliseconds: 60));

      expect(
        diagnostics.codes,
        isNot(contains(RouterDiagnosticCodes.toolConfirmationTimeout)),
        reason: 'the confirmation timer must be cancelled on dispose',
      );
      expect(runtime.activeCalls, 0);
    });

    test('dispose cancels every tracked invocation timer (R5-05)', () async {
      final gate = Completer<void>();
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerTool(const ToolSpec(name: 'slow', description: 'slow'), (
        call,
      ) async {
        await gate.future;
        return 'late';
      });
      registry.freeze();
      final runtime = ToolRuntime(
        registry: ToolRegistryImpl(catalog: registry),
        taskStore: InMemoryTaskStore(),
        hooks: registry,
        diagnostics: _CollectingDiagnostics(),
        config: ToolRuntimeConfig(
          callTimeout: const Duration(seconds: 30),
          confirmationTimeout: const Duration(seconds: 30),
        ),
      );
      final session = RouterSession(sid: 's1', dedupCacheSize: 8);

      final future = runtime.handleToolCall(
        session,
        _event(
          EventKinds.toolCall,
          payload: const <String, Object?>{
            'name': 'slow',
            'arguments': <String, Object?>{},
            'call_id': 'call-slow',
          },
        ),
      );
      await _waitFor(() => runtime.activeCalls == 1);
      expect(runtime.activeTimers, 1);

      runtime.dispose();
      expect(runtime.activeTimers, 0);
      gate.complete();
      await future;
      await _waitFor(() => runtime.activeCalls == 0);
    });

    test(
      'dispose cancels storage-timeout timers and suppresses late writes',
      () async {
        final store = _GatedFindTaskStore();
        final registry = AiuiRegistryImpl(logChains: false);
        registry.registerTool(
          const ToolSpec(name: 'job', description: 'job', mode: ToolMode.task),
          (call) async => 'job-result',
        );
        registry.freeze();
        final runtime = ToolRuntime(
          registry: ToolRegistryImpl(catalog: registry),
          taskStore: store,
          hooks: registry,
          diagnostics: _CollectingDiagnostics(),
          config: ToolRuntimeConfig(
            callTimeout: const Duration(seconds: 30),
            confirmationTimeout: const Duration(seconds: 30),
            storageTimeout: const Duration(seconds: 30),
          ),
        );
        final session = RouterSession(sid: 's1', dedupCacheSize: 8);

        await runtime.handleToolCall(
          session,
          _event(
            EventKinds.toolCall,
            payload: const <String, Object?>{
              'name': 'job',
              'arguments': <String, Object?>{},
              'call_id': 'call-job',
            },
          ),
        );
        await _waitFor(() => runtime.activeTimers >= 1);
        expect(runtime.backgroundTasks, 1);

        runtime.dispose();
        expect(runtime.activeTimers, 0);
        store.gate.complete();
        await _waitFor(() => runtime.backgroundTasks == 0);
        expect(store.findReturned, isTrue);

        final record = (await store.findDirect('missing'));
        expect(record, isNull);
        expect(
          session.contextEntries.where(
            (entry) => entry.kind == SessionContextKinds.taskCompleted,
          ),
          isEmpty,
          reason: 'a late task result must not be written after dispose',
        );
      },
    );
  });
}

final class _ToolHarness {
  _ToolHarness() {
    registry.registerTool(
      const ToolSpec(name: 'tool_a', description: 'tool A'),
      (call) async => 'a',
    );
    registry.hook(HookPoints.contextBuild, (input, next) {
      hookCalls += 1;
      return next(input);
    });
    registry.freeze();
    runtime = ToolRuntime(
      registry: ToolRegistryImpl(catalog: registry),
      taskStore: InMemoryTaskStore(),
      hooks: registry,
      diagnostics: _CollectingDiagnostics(),
    );
    builder = ContextBuilderImpl(
      hooks: registry,
      sid: 's1',
      toolRegistry: ToolRegistryImpl(catalog: registry),
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
    );
    session = RouterSession(sid: 's1', dedupCacheSize: 8);
  }

  final AiuiRegistryImpl registry = AiuiRegistryImpl(logChains: false);
  late final ToolRuntime runtime;
  late final ContextBuilderImpl builder;
  late final RouterSession session;
  int hookCalls = 0;
}

Future<void> _waitFor(bool Function() condition) async {
  final deadline = DateTime.now().add(const Duration(seconds: 2));
  while (!condition()) {
    if (DateTime.now().isAfter(deadline)) {
      throw TimeoutException('condition was not met');
    }
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
}
