import 'dart:async';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// One graph port reference used by the test graph.
final class _Link {
  const _Link(this.fromNode, this.fromPort, this.toNode, this.toPort);

  final String fromNode;
  final String fromPort;
  final String toNode;
  final String toPort;
}

/// Fake node that records deliveries; the UI node uses it as an event sink.
final class _FakeNode implements Node {
  _FakeNode({
    required this.id,
    String? type,
    required List<PortSpec> inputs,
    required List<PortSpec> outputs,
    this.supportedEvents = const <String>{},
    NodeExecution? execution,
  }) : type = type ?? 'kind_$id',
       inputs = List<PortSpec>.unmodifiable(inputs),
       outputs = List<PortSpec>.unmodifiable(outputs),
       execution = execution ?? NodeExecution();

  @override
  final String id;

  @override
  final String type;

  @override
  final List<PortSpec> inputs;

  @override
  final List<PortSpec> outputs;

  @override
  final Set<String> supportedEvents;

  @override
  final NodeExecution execution;

  final List<Packet> received = <Packet>[];
  final List<SessionHandle> sessions = <SessionHandle>[];

  @override
  SettingsRef get settings => SettingsRef('nodes.$id');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    received.add(packet);
    sessions.add(session);
  }

  List<EventPacket> events(String kind) => received
      .whereType<EventPacket>()
      .where((event) => event.kind == kind)
      .toList();
}

final class _FakeClock {
  int now = 1000;

  int call() => now;
}

final class _CollectingSink implements RouterDiagnosticSink {
  final List<RouterDiagnostic> diagnostics = <RouterDiagnostic>[];

  @override
  void onDiagnostic(RouterDiagnostic diagnostic) {
    diagnostics.add(diagnostic);
  }

  bool hasCode(String code) => diagnostics.any((item) => item.code == code);
}

final class _ToolFixture {
  const _ToolFixture(this.spec, this.handler);

  final ToolSpec spec;
  final ToolHandler handler;
}

/// Tool runtime plus the router, graph and fakes of one test.
final class _Harness {
  _Harness._({
    required this.registry,
    required this.toolRegistry,
    required this.taskStore,
    required this.runtime,
    required this.router,
    required this.session,
    required this.ui,
    required this.plain,
    required this.sink,
    required this.clock,
  });

  final AiuiRegistryImpl registry;
  final ToolRegistry toolRegistry;
  final TaskStore taskStore;
  final ToolRuntime runtime;
  final Router router;
  final RouterSession session;
  final _FakeNode ui;
  final _FakeNode plain;
  final _CollectingSink sink;
  final _FakeClock clock;

  static _Harness create({
    required List<_ToolFixture> tools,
    ToolRuntimeConfig? config,
    ToolEnabledState? enabled,
    TaskStore? taskStore,
    ToolConfirmationTrust? confirmationTrust,
    NodeExecution? uiExecution,
    String? uiKind,
    TaskIdGenerator? taskIdGenerator,
    ToolBudgetResolver? budgetResolver,
    void Function(AiuiRegistryImpl registry)? configure,
  }) {
    final sink = _CollectingSink();
    final clock = _FakeClock();
    final registry = AiuiRegistryImpl(logChains: false);
    for (final tool in tools) {
      registry.registerTool(tool.spec, tool.handler);
    }
    configure?.call(registry);
    registry.freeze();

    final toolRegistry = ToolRegistryImpl(catalog: registry, enabled: enabled);
    final taskStoreInstance = taskStore ?? InMemoryTaskStore();
    final runtime = ToolRuntime(
      registry: toolRegistry,
      taskStore: taskStoreInstance,
      hooks: registry,
      diagnostics: sink,
      clock: clock.call,
      config:
          config ??
          ToolRuntimeConfig(
            callTimeout: const Duration(seconds: 2),
            confirmationTimeout: const Duration(milliseconds: 100),
          ),
      confirmationTrust:
          confirmationTrust ??
          const ToolConfirmationTrust(trustedNodeIds: <String>{'ui'}),
      taskIdGenerator: taskIdGenerator,
      budgetResolver: budgetResolver,
    );

    final model = _FakeNode(
      id: 'model',
      inputs: const <PortSpec>[],
      outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
    );
    final ui = _FakeNode(
      id: 'ui',
      type: uiKind,
      inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
      outputs: const <PortSpec>[],
      execution: uiExecution,
      supportedEvents: <String>{
        EventKinds.toolStatus,
        EventKinds.toolResult,
        EventKinds.confirmationRequired,
        EventKinds.taskStarted,
        EventKinds.taskCompleted,
        EventKinds.taskFailed,
        EventKinds.sessionError,
      },
    );
    final plain = _FakeNode(
      id: 'plain',
      inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
      outputs: const <PortSpec>[],
      supportedEvents: <String>{EventKinds.toolResult},
    );
    final nodes = <_FakeNode>[model, ui, plain];
    final router = Router(
      graph: _buildGraph(nodes, const <_Link>[]),
      nodeProvider: (id) => nodes.firstWhere((node) => node.id == id),
      clock: clock.call,
      diagnostics: sink,
      toolRuntime: runtime,
    );
    final session = router.openSession('s1');
    return _Harness._(
      registry: registry,
      toolRegistry: toolRegistry,
      taskStore: taskStoreInstance,
      runtime: runtime,
      router: router,
      session: session,
      ui: ui,
      plain: plain,
      sink: sink,
      clock: clock,
    );
  }

  void sendToolCall(
    String name, {
    Map<String, Object?> arguments = const <String, Object?>{},
    String? callId,
    String? parent,
    int epoch = 0,
    String src = 'model',
    String sid = 's1',
  }) {
    final payload = <String, Object?>{
      'name': name,
      'arguments': arguments,
      'call_id': ?callId,
      'parent': ?parent,
    };
    final result = router.receive(
      _event(
        kind: EventKinds.toolCall,
        src: src,
        epoch: epoch,
        sid: sid,
        payload: payload,
      ),
    );
    expect(result.status, RouterIngressStatus.accepted);
  }

  void sendCancel({
    int epoch = 0,
    String reason = 'barge_in',
    String sid = 's1',
  }) {
    final result = router.receive(
      _event(
        kind: EventKinds.cancel,
        src: 'model',
        epoch: epoch,
        sid: sid,
        payload: <String, Object?>{'reason': reason},
      ),
    );
    expect(result.status, RouterIngressStatus.cancelled);
  }

  void sendConfirmationResponse(
    String callId, {
    required bool allow,
    String src = 'ui',
    String sid = 's1',
    String? eventId,
  }) {
    final result = router.receive(
      _event(
        kind: EventKinds.confirmationResponse,
        src: src,
        sid: sid,
        eventId: eventId,
        payload: <String, Object?>{
          'call_id': callId,
          'decision': allow ? 'allow' : 'reject',
        },
      ),
    );
    expect(result.status, RouterIngressStatus.accepted);
  }

  List<EventPacket> events(String kind) => ui.events(kind);

  EventPacket? lastEvent(String kind) {
    final matches = events(kind);
    return matches.isEmpty ? null : matches.last;
  }

  List<EventPacket> resultsFor(String callId) => ui
      .events(EventKinds.toolResult)
      .where((event) => event.payload?['call_id'] == callId)
      .toList();

  List<EventPacket> statusesFor(String callId) => ui
      .events(EventKinds.toolStatus)
      .where((event) => event.payload?['call_id'] == callId)
      .toList();

  void dispose() => runtime.dispose();
}

Graph _buildGraph(List<_FakeNode> nodes, List<_Link> links) {
  final byId = <String, _FakeNode>{for (final node in nodes) node.id: node};
  final kinds = <String, NodeKindDescriptor>{
    for (final node in nodes)
      node.type: NodeKindDescriptor(
        type: node.type,
        inputs: node.inputs,
        outputs: node.outputs,
        supportedEvents: node.supportedEvents,
      ),
  };
  final connections = <GraphConnection>[];
  final subscriptions = <String, Map<String, List<GraphPortRef>>>{
    for (final node in nodes)
      node.id: <String, List<GraphPortRef>>{
        for (final port in node.inputs) port.name: <GraphPortRef>[],
      },
  };
  for (final link in links) {
    final source = byId[link.fromNode]!;
    final port = source.outputs.firstWhere(
      (candidate) => candidate.name == link.fromPort,
    );
    final from = GraphPortRef(link.fromNode, link.fromPort);
    final to = GraphPortRef(link.toNode, link.toPort);
    connections.add(GraphConnection(from: from, to: to, type: port.type));
    subscriptions[link.toNode]![link.toPort]!.add(from);
  }
  return Graph(
    nodes: <GraphNodeSpec>[
      for (final node in nodes) GraphNodeSpec(id: node.id, type: node.type),
    ],
    connections: connections,
    kinds: kinds,
    subscriptions: subscriptions,
  );
}

EventPacket _event({
  required String kind,
  required String src,
  int epoch = 0,
  int seq = 1,
  String sid = 's1',
  int ttl = 5,
  String? eventId,
  Map<String, Object?>? payload,
}) => EventPacket(
  sid: sid,
  ttl: ttl,
  epoch: epoch,
  seq: seq,
  ts: 1000,
  src: src,
  eventId: eventId,
  kind: kind,
  payload: payload,
);

/// Waits until [predicate] holds, yielding between checks.
Future<void> _waitFor(bool Function() predicate, {String? reason}) async {
  for (var attempt = 0; attempt < 2000; attempt++) {
    if (predicate()) return;
    await Future<void>.delayed(const Duration(milliseconds: 1));
  }
  fail(reason ?? 'condition was not met');
}

Map<String, Object?> _errorOf(EventPacket result) =>
    result.payload?['error'] as Map<String, Object?>? ?? <String, Object?>{};

String? _errorCode(EventPacket result) => _errorOf(result)['code'] as String?;

ToolSpec _spec(
  String name, {
  ToolMode mode = ToolMode.request,
  ToolConfirmationPolicy confirmation = ToolConfirmationPolicy.none,
  Map<String, Object?> parameters = const <String, Object?>{},
  bool enabled = true,
  ToolTargetExtractor? target,
}) => ToolSpec(
  name: name,
  description: 'Tool $name',
  parameters: parameters,
  mode: mode,
  confirmation: confirmation,
  enabled: enabled,
  target: target,
);

void main() {
  group('TOOL-01 tool enable flags', () {
    test('disabled tools are absent from the resolved enabled set', () {
      final registry = AiuiRegistryImpl(logChains: false);
      registry.registerTool(_spec('enabled'), (call) async => 'ok');
      registry.registerTool(
        _spec('spec_disabled', enabled: false),
        (call) async => 'ok',
      );
      registry.registerTool(_spec('config_disabled'), (call) async => 'ok');
      registry.freeze();

      final tools = ToolRegistryImpl(
        catalog: registry,
        enabled: MapToolEnabledState(<String, bool>{'config_disabled': false}),
      );

      expect(tools.specs.map((spec) => spec.name), <String>['enabled']);
      expect(tools.find('enabled'), isNotNull);
      expect(tools.find('spec_disabled'), isNull);
      expect(tools.find('config_disabled'), isNull);
      expect(tools.isKnown('spec_disabled'), isTrue);
      expect(tools.isEnabled('spec_disabled'), isFalse);
    });

    test(
      'provider tools are resolved after catalog tools, first name wins',
      () async {
        final registry = AiuiRegistryImpl(logChains: false);
        registry.registerTool(_spec('catalog'), (call) async => 'catalog');
        registry.freeze();

        final tools = ToolRegistryImpl(
          catalog: registry,
          providers: <ToolProvider>[
            _StaticProvider(<ToolRegistration>[
              ToolRegistration(_spec('provider'), (call) async => 'provider'),
              ToolRegistration(_spec('catalog'), (call) async => 'shadowed'),
            ]),
          ],
        );

        expect(tools.specs.map((spec) => spec.name).toList(), <String>[
          'catalog',
          'provider',
        ]);
        expect(
          await tools.find('catalog')!.handler(const ToolCall(name: 'catalog')),
          'catalog',
        );
      },
    );
  });

  group('tool call dispatch', () {
    test(
      'unknown and disabled tools produce error results, never execute',
      () async {
        var calls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('off', enabled: false), (call) async {
              calls++;
              return 'never';
            }),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('missing', callId: 'c-missing');
        harness.sendToolCall('off', callId: 'c-off');

        await _waitFor(() => harness.resultsFor('c-off').isNotEmpty);
        expect(
          _errorCode(harness.resultsFor('c-missing').single),
          'unknown_tool',
        );
        expect(_errorCode(harness.resultsFor('c-off').single), 'tool_disabled');
        expect(calls, 0);
        expect(harness.sink.hasCode(RouterDiagnosticCodes.toolUnknown), isTrue);
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.toolDisabled),
          isTrue,
        );
      },
    );

    test('arguments are validated before execution', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec(
              'strict',
              parameters: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'query': <String, Object?>{'type': 'string'},
                },
                'required': <String>['query'],
                'additionalProperties': false,
              },
            ),
            (call) async {
              calls++;
              return call.arguments['query'];
            },
          ),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('strict', callId: 'c-missing');
      harness.sendToolCall(
        'strict',
        callId: 'c-type',
        arguments: <String, Object?>{'query': 5},
      );
      harness.sendToolCall(
        'strict',
        callId: 'c-extra',
        arguments: <String, Object?>{'query': 'ok', 'extra': true},
      );
      harness.sendToolCall(
        'strict',
        callId: 'c-ok',
        arguments: <String, Object?>{'query': 'ok'},
      );

      await _waitFor(() => harness.resultsFor('c-ok').isNotEmpty);
      for (final id in <String>['c-missing', 'c-type', 'c-extra']) {
        expect(_errorCode(harness.resultsFor(id).single), 'invalid_arguments');
      }
      expect(harness.resultsFor('c-ok').single.payload?['result'], 'ok');
      expect(calls, 1);
    });

    test(
      'an unsupported schema construct refuses the call explicitly',
      () async {
        var calls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec(
                'weird',
                parameters: <String, Object?>{
                  'type': 'object',
                  'oneOf': <Object?>[],
                },
              ),
              (call) async {
                calls++;
                return 'never';
              },
            ),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('weird', callId: 'c-weird');
        await _waitFor(() => harness.resultsFor('c-weird').isNotEmpty);

        expect(
          _errorCode(harness.resultsFor('c-weird').single),
          'unsupported_schema',
        );
        expect(calls, 0);
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.toolSchemaUnsupported),
          isTrue,
        );
      },
    );

    test('invalid results are refused before delivery', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('invalid'), (call) async => DateTime.now()),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('invalid', callId: 'c-invalid');
      await _waitFor(() => harness.resultsFor('c-invalid').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-invalid').single),
        'invalid_result',
      );
      expect(harness.session.contextEntries.single.isError, isTrue);
    });

    test('oversized results are refused', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('large'), (call) async => '0123456789'),
        ],
        config: ToolRuntimeConfig(maxResultBytes: 4),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('large', callId: 'c-large');
      await _waitFor(() => harness.resultsFor('c-large').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-large').single),
        'invalid_result',
      );
      expect(
        harness.sink.hasCode(RouterDiagnosticCodes.toolResultInvalid),
        isTrue,
      );
    });

    test('the per-call timeout is enforced without a blind retry', () async {
      var calls = 0;
      final never = Completer<void>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('stuck'), (call) async {
            calls++;
            await never.future;
            return 'never';
          }),
        ],
        config: ToolRuntimeConfig(
          callTimeout: const Duration(milliseconds: 20),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('stuck', callId: 'c-stuck');
      await _waitFor(() => harness.resultsFor('c-stuck').isNotEmpty);

      expect(calls, 1);
      expect(_errorCode(harness.resultsFor('c-stuck').single), 'timeout');
      expect(
        harness.statusesFor('c-stuck').map((event) => event.payload?['state']),
        contains(ToolStatusStates.running),
      );
      expect(harness.sink.hasCode(RouterDiagnosticCodes.toolTimeout), isTrue);
    });
  });

  group('tool hooks', () {
    test('tool.beforeCall can refuse a call', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('guarded'), (call) async {
            calls++;
            return 'never';
          }),
        ],
        configure: (registry) {
          registry.hook(
            HookPoints.toolBeforeCall,
            (input, next) async => ToolCallResult.refuse(reason: 'blocked'),
          );
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('guarded', callId: 'c-refused');
      await _waitFor(() => harness.resultsFor('c-refused').isNotEmpty);

      expect(_errorCode(harness.resultsFor('c-refused').single), 'refused');
      expect(calls, 0);
      expect(harness.sink.hasCode(RouterDiagnosticCodes.toolRefused), isTrue);
    });

    test('tool.beforeCall can modify arguments before execution', () async {
      ToolCall? seen;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('echo'), (call) async {
            seen = call;
            return call.arguments['value'];
          }),
        ],
        configure: (registry) {
          registry.hook(HookPoints.toolBeforeCall, (input, next) async {
            final modified = input.call.copyWith(
              arguments: <String, Object?>{'value': 'from-hook'},
            );
            return next(input.copyWith(call: modified));
          });
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall(
        'echo',
        callId: 'c-before',
        arguments: <String, Object?>{'value': 'from-model'},
      );
      await _waitFor(() => harness.resultsFor('c-before').isNotEmpty);

      expect(seen?.arguments['value'], 'from-hook');
      expect(
        harness.resultsFor('c-before').single.payload?['result'],
        'from-hook',
      );
    });

    test('tool.afterCall can modify the result', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('raw'), (call) async => 'raw'),
        ],
        configure: (registry) {
          registry.hook(HookPoints.toolAfterCall, (input, next) async {
            final output = await next(input);
            return output.copyWith(result: 'rewritten');
          });
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('raw', callId: 'c-after');
      await _waitFor(() => harness.resultsFor('c-after').isNotEmpty);

      expect(
        harness.resultsFor('c-after').single.payload?['result'],
        'rewritten',
      );
      expect(harness.session.contextEntries.single.data, 'rewritten');
    });

    test(
      'a beforeCall hook cannot drop the request cancellation token',
      () async {
        final started = Completer<void>();
        Future<void>? seenCancellation;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('slow'), (call) async {
              seenCancellation = call.cancellation;
              started.complete();
              await call.cancellation;
              return 'late';
            }),
          ],
          configure: (registry) {
            registry.hook(HookPoints.toolBeforeCall, (input, next) async {
              return next(
                input.copyWith(call: input.call.copyWith(cancellation: null)),
              );
            });
          },
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('slow', callId: 'c-token');
        await started.future;
        expect(seenCancellation, isNotNull);

        harness.sendCancel();
        await _waitFor(() => harness.runtime.activeCalls == 0);
        expect(harness.resultsFor('c-token'), isEmpty);
      },
    );
  });

  group('A-10 confirmation', () {
    test('allow executes the call exactly once', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'executed';
            },
          ),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall(
        'danger',
        callId: 'c-allow',
        arguments: <String, Object?>{'target': 'file.txt'},
      );
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );
      final required = harness.lastEvent(EventKinds.confirmationRequired)!;
      expect(required.payload?['call_id'], 'c-allow');
      expect(required.payload?['tool'], 'danger');
      expect(required.payload?['target'], 'danger: target=file.txt');
      expect(required.payload?['arguments'], <String, Object?>{
        'target': 'file.txt',
      });
      expect(required.payload?['description'], 'Tool danger');
      expect(calls, 0);

      harness.sendConfirmationResponse('c-allow', allow: true);
      await _waitFor(() => harness.resultsFor('c-allow').isNotEmpty);

      expect(calls, 1);
      expect(
        harness.resultsFor('c-allow').single.payload?['result'],
        'executed',
      );
    });

    test('reject never executes the call', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'never';
            },
          ),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('danger', callId: 'c-reject');
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );
      harness.sendConfirmationResponse('c-reject', allow: false);
      await _waitFor(() => harness.resultsFor('c-reject').isNotEmpty);

      expect(calls, 0);
      expect(
        _errorCode(harness.resultsFor('c-reject').single),
        'confirmation_rejected',
      );
      expect(harness.session.contextEntries.single.isError, isTrue);
    });

    test('timeout counts as refusal and never executes the call', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'never';
            },
          ),
        ],
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(milliseconds: 20),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('danger', callId: 'c-timeout');
      await _waitFor(
        () => harness.resultsFor('c-timeout').isNotEmpty,
        reason: 'confirmation timeout did not produce a result',
      );

      expect(calls, 0);
      expect(
        _errorCode(harness.resultsFor('c-timeout').single),
        'confirmation_timeout',
      );
      expect(
        harness.sink.hasCode(RouterDiagnosticCodes.toolConfirmationTimeout),
        isTrue,
      );
    });

    test(
      'barge-in while a request waits for confirmation discards it',
      () async {
        var calls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('danger', confirmation: ToolConfirmationPolicy.required),
              (call) async {
                calls++;
                return 'never';
              },
            ),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('danger', callId: 'c-cancel-confirm');
        await _waitFor(
          () => harness.lastEvent(EventKinds.confirmationRequired) != null,
        );
        harness.sendCancel();
        await _waitFor(() => harness.runtime.activeCalls == 0);

        expect(calls, 0);
        expect(harness.resultsFor('c-cancel-confirm'), isEmpty);
        expect(harness.session.contextEntries, isEmpty);
        expect(
          harness
              .statusesFor('c-cancel-confirm')
              .map((event) => event.payload?['state']),
          contains(ToolStatusStates.cancelled),
        );
      },
    );
  });

  group('A-08 modes and barge-in', () {
    test('request calls are cancelled and their result is discarded', () async {
      final started = Completer<void>();
      var handlerCompleted = false;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('slow_request'), (call) async {
            started.complete();
            await call.cancellation;
            handlerCompleted = true;
            return 'late';
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('slow_request', callId: 'c-request');
      await started.future;
      expect(harness.runtime.activeCalls, 1);

      harness.sendCancel();
      await _waitFor(
        () => handlerCompleted && harness.runtime.activeCalls == 0,
      );

      expect(harness.session.epoch, 1);
      expect(harness.resultsFor('c-request'), isEmpty);
      expect(harness.session.contextEntries, isEmpty);
      expect(
        harness
            .statusesFor('c-request')
            .map((event) => event.payload?['state']),
        contains('cancelled'),
      );
    });

    test('execute calls are not cancelled; the late result is recorded and not delivered', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      Future<void>? cancellation;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('write', mode: ToolMode.execute), (call) async {
            cancellation = call.cancellation;
            started.complete();
            await gate.future;
            return 'written';
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('write', callId: 'c-execute');
      await started.future;
      harness.sendCancel();
      expect(harness.session.epoch, 1);
      expect(cancellation, isNull);

      gate.complete();
      await _waitFor(() => harness.session.contextEntries.isNotEmpty);

      // Late execute results are recorded but not delivered: the event keeps
      // the original epoch and the router's generic stale check suppresses it,
      // even for a declaring node (C4-01).
      expect(harness.resultsFor('c-execute'), isEmpty);
      expect(harness.plain.events(EventKinds.toolResult), isEmpty);
      final entry = harness.session.contextEntries.single;
      expect(entry.kind, SessionContextKinds.toolResult);
      expect(entry.epoch, 0);
      expect(entry.stale, isTrue);
      expect(entry.data, 'written');
    });

    test(
      'task calls are not cancelled; completion is stored and notified',
      () async {
        final started = Completer<void>();
        final gate = Completer<void>();
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('long_task', mode: ToolMode.task), (call) async {
              started.complete();
              await gate.future;
              return 'task-result';
            }),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('long_task', callId: 'c-task');
        await _waitFor(() => harness.lastEvent(EventKinds.taskStarted) != null);
        final startedEvent = harness.lastEvent(EventKinds.taskStarted)!;
        final taskId = startedEvent.payload?['task_id'] as String;
        expect(taskId, isNotEmpty);
        expect(
          (await harness.taskStore.find(taskId))!.state,
          TaskState.running,
        );

        harness.sendCancel();
        gate.complete();
        await harness.runtime.waitForIdle();
        await _waitFor(
          () => harness.session.contextEntries.any(
            (entry) => entry.kind == SessionContextKinds.taskCompleted,
          ),
        );

        // task.completed keeps the original epoch and is therefore not
        // delivered to the declaring UI node, but the store record and the
        // context notification still exist (C4-01).
        expect(harness.lastEvent(EventKinds.taskCompleted), isNull);
        final record = (await harness.taskStore.find(taskId))!;
        expect(record.state, TaskState.complete);
        expect(record.result, 'task-result');
        expect(record.archived, isTrue);
        expect(record.notificationPending, isFalse);
        expect(await harness.taskStore.pendingNotifications(), isEmpty);
        final notification = harness.session.contextEntries
            .where((entry) => entry.kind == SessionContextKinds.taskCompleted)
            .single;
        expect(notification.taskId, taskId);
        expect(notification.epoch, 0);
        expect(notification.stale, isTrue);
      },
    );

    test('late results never start a generation for a stale epoch', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('write', mode: ToolMode.execute), (call) async {
            started.complete();
            await gate.future;
            return 'late';
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('write', callId: 'c-late');
      await started.future;
      harness.sendCancel();
      final epochBeforeResult = harness.session.epoch;
      gate.complete();
      await _waitFor(() => harness.session.contextEntries.isNotEmpty);

      // The runtime only records; the stale entry carries the original epoch
      // and the router suppresses delivery, so no generation can follow from
      // it (C4-01).
      expect(harness.session.epoch, epochBeforeResult);
      expect(harness.resultsFor('c-late'), isEmpty);
      final entry = harness.session.contextEntries.single;
      expect(entry.epoch, 0);
      expect(entry.stale, isTrue);
    });

    test('the concurrent call limit is enforced', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('hold'), (call) async {
            started.complete();
            await gate.future;
            return 'done';
          }),
        ],
        config: ToolRuntimeConfig(maxConcurrentCallsPerSession: 1),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('hold', callId: 'c-first');
      await started.future;
      harness.sendToolCall('hold', callId: 'c-second');
      await _waitFor(() => harness.resultsFor('c-second').isNotEmpty);

      expect(_errorCode(harness.resultsFor('c-second').single), 'call_limit');
      gate.complete();
      await _waitFor(() => harness.resultsFor('c-first').isNotEmpty);
    });
  });

  group('task lifecycle', () {
    test(
      'a task completes, stores its result and appends a notification',
      () async {
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('job', mode: ToolMode.task),
              (call) async => 'job-result',
            ),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('job', callId: 'c-job');
        await harness.runtime.waitForIdle();
        await _waitFor(
          () => harness.lastEvent(EventKinds.taskCompleted) != null,
        );

        final started = harness.lastEvent(EventKinds.taskStarted)!;
        final completed = harness.lastEvent(EventKinds.taskCompleted)!;
        final taskId = started.payload?['task_id'] as String;
        expect(completed.payload?['task_id'], taskId);
        expect(completed.payload?['result'], 'job-result');
        final record = (await harness.taskStore.find(taskId))!;
        expect(record.state, TaskState.complete);
        expect(record.sid, 's1');
        expect(record.archived, isTrue);
        expect(record.notificationPending, isFalse);
        expect(
          await harness.taskStore.pendingNotifications(sid: 's1'),
          isEmpty,
        );
        expect(
          harness.session.contextEntries.where(
            (entry) => entry.kind == SessionContextKinds.taskCompleted,
          ),
          hasLength(1),
        );

        expect(
          await harness.taskStore.markNotificationDelivered(taskId),
          isTrue,
        );
        expect(await harness.taskStore.pendingNotifications(), isEmpty);
      },
    );

    test('a failing task becomes task.failed and stores the error', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('broken', mode: ToolMode.task),
            (call) async => throw StateError('boom'),
          ),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('broken', callId: 'c-broken');
      await harness.runtime.waitForIdle();
      await _waitFor(() => harness.lastEvent(EventKinds.taskFailed) != null);

      final failed = harness.lastEvent(EventKinds.taskFailed)!;
      final taskId = failed.payload?['task_id'] as String;
      final record = (await harness.taskStore.find(taskId))!;
      expect(record.state, TaskState.error);
      expect(record.error, contains('StateError'));
      expect(record.archived, isTrue);
      expect(record.notificationPending, isFalse);
      expect(await harness.taskStore.pendingNotifications(), isEmpty);
      expect(
        harness.session.contextEntries
            .where((entry) => entry.kind == SessionContextKinds.taskFailed)
            .single
            .isError,
        isTrue,
      );
    });

    test('a child task does not notify the ContextBuilder', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('child', mode: ToolMode.task),
            (call) async => 'child-result',
          ),
        ],
      );
      addTearDown(harness.dispose);
      await harness.taskStore.save(
        const TaskRecord(
          taskId: 'parent-task',
          tool: 'parent',
          state: TaskState.running,
          epoch: 0,
          createdAt: 1,
          updatedAt: 1,
          sid: 's1',
        ),
      );

      harness.sendToolCall('child', callId: 'c-child', parent: 'parent-task');
      await harness.runtime.waitForIdle();
      await _waitFor(() => harness.lastEvent(EventKinds.taskCompleted) != null);

      final completed = harness.lastEvent(EventKinds.taskCompleted)!;
      final taskId = completed.payload?['task_id'] as String;
      expect((await harness.taskStore.find(taskId))!.parent, 'parent-task');
      expect(await harness.taskStore.pendingNotifications(), isEmpty);
      expect(
        harness.session.contextEntries.where(
          (entry) => entry.kind == SessionContextKinds.taskCompleted,
        ),
        isEmpty,
        reason: 'a child task must not append a ContextBuilder notification',
      );
    });

    test('a task with an unknown parent is rejected before hooks', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('child', mode: ToolMode.task), (call) async {
            calls++;
            return 'never';
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('child', callId: 'c-orphan', parent: 'missing');
      await _waitFor(() => harness.resultsFor('c-orphan').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-orphan').single),
        'invalid_parent',
      );
      expect(harness.lastEvent(EventKinds.taskStarted), isNull);
      expect(calls, 0);
      expect(await harness.taskStore.records(), isEmpty);
    });

    test(
      'a task whose parent belongs to another session is rejected',
      () async {
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('child', mode: ToolMode.task),
              (call) async => 'never',
            ),
          ],
        );
        addTearDown(harness.dispose);
        await harness.taskStore.save(
          const TaskRecord(
            taskId: 'foreign-parent',
            tool: 'parent',
            state: TaskState.running,
            epoch: 0,
            createdAt: 1,
            updatedAt: 1,
            sid: 's2',
          ),
        );

        harness.sendToolCall(
          'child',
          callId: 'c-foreign',
          parent: 'foreign-parent',
        );
        await _waitFor(() => harness.resultsFor('c-foreign').isNotEmpty);

        expect(
          _errorCode(harness.resultsFor('c-foreign').single),
          'invalid_parent',
        );
      },
    );
  });

  group('F-01 registry failures become non-fatal session.error', () {
    test('hook failure is published with correlation metadata and does not block the call', () async {
      late Router router;
      final sink = _CollectingSink();
      final reporter = RegistryErrorSessionReporter(router: () => router);
      final registry = AiuiRegistryImpl(
        logChains: false,
        errorReporter: reporter.call,
      );
      registry.registerTool(_spec('echo'), (call) async => 'ok');
      registry.hook(HookPoints.toolBeforeCall, (input, next) async {
        throw StateError('hook boom');
      });
      registry.freeze();

      final clock = _FakeClock();
      final runtime = ToolRuntime(
        registry: ToolRegistryImpl(catalog: registry),
        taskStore: InMemoryTaskStore(),
        hooks: registry,
        diagnostics: sink,
        clock: clock.call,
      );
      final model = _FakeNode(
        id: 'model',
        inputs: const <PortSpec>[],
        outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
      );
      final ui = _FakeNode(
        id: 'ui',
        inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
        outputs: const <PortSpec>[],
        supportedEvents: <String>{
          EventKinds.sessionError,
          EventKinds.toolResult,
        },
      );
      final nodes = <_FakeNode>[model, ui];
      router = Router(
        graph: _buildGraph(nodes, const <_Link>[]),
        nodeProvider: (id) => nodes.firstWhere((node) => node.id == id),
        clock: clock.call,
        diagnostics: sink,
        toolRuntime: runtime,
      );
      addTearDown(runtime.dispose);
      router.openSession('s1');

      router.receive(
        _event(
          kind: EventKinds.toolCall,
          src: 'model',
          payload: <String, Object?>{
            'name': 'echo',
            'arguments': const <String, Object?>{},
            'call_id': 'c-hook',
          },
        ),
      );

      await _waitFor(() => ui.events(EventKinds.sessionError).isNotEmpty);
      await _waitFor(() => ui.events(EventKinds.toolResult).isNotEmpty);

      final error = ui.events(EventKinds.sessionError).single;
      expect(error.payload?['code'], RouterDiagnosticCodes.registryHookFailure);
      expect(error.payload?['fatal'], isFalse);
      expect(error.payload?['point'], 'tool.beforeCall');
      expect(error.payload?['origin'], 'plugin');
      expect(error.payload?['failure'], 'hookException');
      expect(error.payload?['hook_epoch'], 0);
      expect(error.payload?['hook_seq'], 1);
      expect(error.sid, 's1');
      expect(error.epoch, 0);
      expect(ui.events(EventKinds.toolResult).single.payload?['result'], 'ok');
    });

    test(
      'an undelivered session.error is logged, not reported as published',
      () {
        final logs = <String>[];
        final sink = _CollectingSink();
        late Router router;
        final reporter = RegistryErrorSessionReporter(
          router: () => router,
          log: logs.add,
        );
        final model = _FakeNode(
          id: 'model',
          inputs: const <PortSpec>[],
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
        );
        router = Router(
          graph: _buildGraph(<_FakeNode>[model], const <_Link>[]),
          nodeProvider: (id) => model,
          diagnostics: sink,
        );
        router.openSession('s1');

        reporter.call(
          RegistryError(
            kind: RegistryErrorKind.hookException,
            pluginId: 'demo',
            point: 'tool.beforeCall',
            error: StateError('boom'),
            sid: 's1',
          ),
        );

        expect(logs, hasLength(1));
        expect(logs.single, contains('not published'));
        expect(
          sink.diagnostics.where(
            (item) => item.code == RouterDiagnosticCodes.registryHookFailure,
          ),
          isEmpty,
        );
      },
    );
  });

  group('R4-01 trusted confirmation responders', () {
    test('a model-originated allow is rejected and never executes', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'executed';
            },
          ),
        ],
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(seconds: 2),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('danger', callId: 'c-forged');
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );

      harness.sendConfirmationResponse('c-forged', allow: true, src: 'model');
      await _waitFor(
        () => harness.sink.hasCode(
          RouterDiagnosticCodes.toolConfirmationForbidden,
        ),
      );

      expect(calls, 0, reason: 'a model may never approve its own call');
      expect(harness.runtime.pendingConfirmations, 1);

      // The trusted UI can still answer the still-open confirmation.
      harness.sendConfirmationResponse('c-forged', allow: true);
      await _waitFor(() => harness.resultsFor('c-forged').isNotEmpty);
      expect(calls, 1);
    });

    test('a response from another session is rejected', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'never';
            },
          ),
        ],
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(seconds: 2),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('danger', callId: 'c-cross');
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );
      harness.router.openSession('s2');

      harness.sendConfirmationResponse('c-cross', allow: true, sid: 's2');
      await _waitFor(
        () => harness.sink.hasCode(RouterDiagnosticCodes.toolCallInvalid),
      );

      expect(calls, 0);
      expect(harness.runtime.pendingConfirmations, 1);
    });
  });

  group('R4-02 cross-mode retargeting', () {
    test('request -> execute retargeting is rejected', () async {
      var writeCalls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('safe'), (call) async => 'safe'),
          _ToolFixture(_spec('write', mode: ToolMode.execute), (call) async {
            writeCalls++;
            return 'written';
          }),
        ],
        configure: (registry) {
          registry.hook(HookPoints.toolBeforeCall, (input, next) async {
            if (input.call.name != 'safe') return next(input);
            return next(
              input.copyWith(call: input.call.copyWith(name: 'write')),
            );
          });
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('safe', callId: 'c-retarget-req');
      await _waitFor(() => harness.resultsFor('c-retarget-req').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-retarget-req').single),
        'retarget_rejected',
      );
      expect(writeCalls, 0);
      expect(
        harness.sink.hasCode(RouterDiagnosticCodes.toolRetargetRejected),
        isTrue,
      );
    });

    test('execute -> request retargeting is rejected', () async {
      var readCalls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('write', mode: ToolMode.execute),
            (call) async => 'ok',
          ),
          _ToolFixture(_spec('read'), (call) async {
            readCalls++;
            return 'read';
          }),
        ],
        configure: (registry) {
          registry.hook(HookPoints.toolBeforeCall, (input, next) async {
            if (input.call.name != 'write') return next(input);
            return next(
              input.copyWith(call: input.call.copyWith(name: 'read')),
            );
          });
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('write', callId: 'c-retarget-exec');
      await _waitFor(() => harness.resultsFor('c-retarget-exec').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-retarget-exec').single),
        'retarget_rejected',
      );
      expect(readCalls, 0);
    });

    test(
      'changing the confirmation policy via retargeting is rejected',
      () async {
        var guardedCalls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('open'), (call) async => 'open'),
            _ToolFixture(
              _spec('guarded', confirmation: ToolConfirmationPolicy.required),
              (call) async {
                guardedCalls++;
                return 'guarded';
              },
            ),
          ],
          configure: (registry) {
            registry.hook(HookPoints.toolBeforeCall, (input, next) async {
              if (input.call.name != 'open') return next(input);
              return next(
                input.copyWith(call: input.call.copyWith(name: 'guarded')),
              );
            });
          },
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('open', callId: 'c-retarget-confirm');
        await _waitFor(
          () => harness.resultsFor('c-retarget-confirm').isNotEmpty,
        );

        expect(
          _errorCode(harness.resultsFor('c-retarget-confirm').single),
          'retarget_rejected',
        );
        expect(guardedCalls, 0);
        expect(harness.lastEvent(EventKinds.confirmationRequired), isNull);
      },
    );

    test(
      'a same-mode same-policy retarget still executes the target',
      () async {
        var otherCalls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('first'), (call) async => 'first'),
            _ToolFixture(_spec('second'), (call) async {
              otherCalls++;
              return 'second';
            }),
          ],
          configure: (registry) {
            registry.hook(HookPoints.toolBeforeCall, (input, next) async {
              if (input.call.name != 'first') return next(input);
              return next(
                input.copyWith(call: input.call.copyWith(name: 'second')),
              );
            });
          },
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('first', callId: 'c-retarget-same');
        await _waitFor(() => harness.resultsFor('c-retarget-same').isNotEmpty);

        expect(
          harness.resultsFor('c-retarget-same').single.payload?['result'],
          'second',
        );
        expect(otherCalls, 1);
      },
    );
  });

  group('R4-05 duplicate call ids and responses', () {
    test('a concurrent duplicate active call id is refused', () async {
      var calls = 0;
      final started = Completer<void>();
      final gate = Completer<void>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('hold'), (call) async {
            calls++;
            started.complete();
            await gate.future;
            return 'first';
          }),
        ],
        config: ToolRuntimeConfig(callTimeout: const Duration(seconds: 30)),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('hold', callId: 'c-dup');
      await started.future;
      harness.sendToolCall('hold', callId: 'c-dup');

      await _waitFor(() => harness.resultsFor('c-dup').isNotEmpty);
      expect(_errorCode(harness.resultsFor('c-dup').single), 'duplicate_call');
      expect(calls, 1);

      gate.complete();
      await _waitFor(() => harness.resultsFor('c-dup').length == 2);
      expect(harness.resultsFor('c-dup').last.payload?['result'], 'first');
    });

    test('a call id can be reused after the previous call finished', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('fast'), (call) async {
            calls++;
            return 'ok';
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('fast', callId: 'c-reuse');
      await _waitFor(() => harness.resultsFor('c-reuse').length == 1);
      harness.sendToolCall('fast', callId: 'c-reuse');
      await _waitFor(() => harness.resultsFor('c-reuse').length == 2);

      expect(calls, 2);
      expect(
        harness.resultsFor('c-reuse').map((event) => _errorCode(event)),
        everyElement(isNull),
      );
    });

    test('a duplicate confirmation response executes once', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'executed';
            },
          ),
        ],
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(seconds: 2),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('danger', callId: 'c-double-response');
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );
      harness.sendConfirmationResponse('c-double-response', allow: true);
      await _waitFor(() => harness.resultsFor('c-double-response').isNotEmpty);
      harness.sendConfirmationResponse('c-double-response', allow: true);
      await _waitFor(
        () => harness.sink.hasCode(RouterDiagnosticCodes.toolCallInvalid),
      );

      expect(calls, 1);
      expect(harness.runtime.pendingConfirmations, 0);
    });

    test('a response after the confirmation timed out is ignored', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'never';
            },
          ),
        ],
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(milliseconds: 20),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('danger', callId: 'c-late-response');
      await _waitFor(
        () => harness.resultsFor('c-late-response').isNotEmpty,
        reason: 'the confirmation should time out',
      );
      expect(
        _errorCode(harness.resultsFor('c-late-response').single),
        'confirmation_timeout',
      );

      harness.sendConfirmationResponse('c-late-response', allow: true);
      await _waitFor(
        () => harness.sink.hasCode(RouterDiagnosticCodes.toolCallInvalid),
      );
      expect(calls, 0);
    });
  });

  group('R4-06 fail-closed schema and argument checks', () {
    const validator = ToolArgumentValidator();

    void expectUnsupported(Map<String, Object?> schema) {
      expect(
        () => validator.validate('t', schema, const <String, Object?>{}),
        throwsA(isA<UnsupportedToolSchemaException>()),
        reason: 'schema $schema must be refused',
      );
    }

    test('explicit null and wrong keyword types are unsupported', () {
      expectUnsupported(<String, Object?>{'type': null});
      expectUnsupported(<String, Object?>{
        'type': 'object',
        'uniqueItems': 'yes',
      });
      expectUnsupported(<String, Object?>{'type': 'object', 'items': null});
      expectUnsupported(<String, Object?>{'type': 'object', 'enum': 'x'});
      expectUnsupported(<String, Object?>{'type': 'object', 'required': 'x'});
      expectUnsupported(<String, Object?>{'type': 'object', 'pattern': 5});
      expectUnsupported(<String, Object?>{
        'type': <Object?>['object', 5],
      });
      expectUnsupported(<String, Object?>{'type': 'object', 'minLength': -1});
    });

    test('an unsupported declaration in an unused property is refused', () {
      expectUnsupported(<String, Object?>{
        'type': 'object',
        'properties': <String, Object?>{
          'unused': <String, Object?>{'type': 'array', 'uniqueItems': 'yes'},
        },
      });
    });

    test('valid schemas still reject invalid values', () {
      expect(
        () => validator.validate(
          't',
          <String, Object?>{
            'type': 'object',
            'properties': <String, Object?>{
              'name': <String, Object?>{'type': 'string'},
            },
          },
          <String, Object?>{'name': 5},
        ),
        throwsA(isA<ToolArgumentException>()),
      );
    });

    test('cyclic, deeply nested and non-JSON arguments are refused', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('echo'), (call) async {
            calls++;
            return 'never';
          }),
        ],
      );
      addTearDown(harness.dispose);

      final cyclic = <String, Object?>{};
      cyclic['self'] = cyclic;

      Object? deep = 'leaf';
      for (var i = 0; i < 70; i++) {
        deep = <Object?>[deep];
      }

      harness.sendToolCall('echo', callId: 'c-cyclic', arguments: cyclic);
      harness.sendToolCall(
        'echo',
        callId: 'c-deep',
        arguments: <String, Object?>{'deep': deep},
      );
      harness.sendToolCall(
        'echo',
        callId: 'c-nonjson',
        arguments: <String, Object?>{'bad': DateTime.now()},
      );

      for (final id in <String>['c-cyclic', 'c-deep', 'c-nonjson']) {
        await _waitFor(() => harness.resultsFor(id).isNotEmpty);
        expect(_errorCode(harness.resultsFor(id).single), 'invalid_call');
      }
      expect(calls, 0);
    });

    test('invalid modified arguments are refused after the hook', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec(
              'echo',
              parameters: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'value': <String, Object?>{'type': 'string'},
                },
              },
            ),
            (call) async {
              calls++;
              return 'never';
            },
          ),
        ],
        configure: (registry) {
          registry.hook(HookPoints.toolBeforeCall, (input, next) async {
            return next(
              input.copyWith(
                call: input.call.copyWith(
                  arguments: <String, Object?>{'value': 5},
                ),
              ),
            );
          });
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('echo', callId: 'c-bad-modified');
      await _waitFor(() => harness.resultsFor('c-bad-modified').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-bad-modified').single),
        'invalid_arguments',
      );
      expect(calls, 0);
    });
  });

  group('C4-02 task store failures', () {
    test('a running-record save failure produces a correlated error', () async {
      final store = _FailingTaskStore(failSaveState: TaskState.running);
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('job', mode: ToolMode.task),
            (call) async => 'result',
          ),
        ],
        taskStore: store,
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('job', callId: 'c-store-running');
      await _waitFor(() => harness.resultsFor('c-store-running').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-store-running').single),
        'store_error',
      );
      expect(harness.lastEvent(EventKinds.taskStarted), isNull);
      expect(harness.runtime.activeCalls, 0);
      expect(await store.records(), isEmpty);
    });

    test(
      'a completion-save failure becomes task.failed, not an unhandled throw',
      () async {
        final store = _FailingTaskStore(failSaveState: TaskState.complete);
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('job', mode: ToolMode.task),
              (call) async => 'result',
            ),
          ],
          taskStore: store,
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('job', callId: 'c-store-complete');
        await harness.runtime.waitForIdle();
        await _waitFor(() => harness.lastEvent(EventKinds.taskFailed) != null);

        final failed = harness.lastEvent(EventKinds.taskFailed)!;
        expect(_errorOf(failed)['code'], 'store_error');
        final taskId = failed.payload?['task_id'] as String;
        final record = (await store.find(taskId))!;
        expect(record.state, TaskState.error);
        expect(
          harness.session.contextEntries
              .where((entry) => entry.kind == SessionContextKinds.taskFailed)
              .single
              .isError,
          isTrue,
        );
      },
    );
  });

  group('C4-03 frozen argument snapshots', () {
    test(
      'mutating the model alias after validation does not reach the handler',
      () async {
        Map<String, Object?>? seen;
        final nested = <String, Object?>{'v': 'model'};
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('danger', confirmation: ToolConfirmationPolicy.required),
              (call) async {
                seen = call.arguments;
                return 'done';
              },
            ),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall(
          'danger',
          callId: 'c-freeze-model',
          arguments: <String, Object?>{'target': 'file', 'cfg': nested},
        );
        await _waitFor(
          () => harness.lastEvent(EventKinds.confirmationRequired) != null,
        );
        final confirmation = harness.lastEvent(
          EventKinds.confirmationRequired,
        )!;
        expect(
          (confirmation.payload!['arguments'] as Map)['cfg'],
          <String, Object?>{'v': 'model'},
        );
        expect(
          () => (confirmation.payload!['arguments'] as Map)['target'] = 'other',
          throwsUnsupportedError,
        );

        nested['v'] = 'hacked';
        harness.sendConfirmationResponse('c-freeze-model', allow: true);
        await _waitFor(() => harness.resultsFor('c-freeze-model').isNotEmpty);

        expect(seen?['cfg'], <String, Object?>{'v': 'model'});
      },
    );

    test(
      'mutating a hook alias after validation does not reach the handler',
      () async {
        Map<String, Object?>? seen;
        Map<Object?, Object?>? alias;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('danger', confirmation: ToolConfirmationPolicy.required),
              (call) async {
                seen = call.arguments;
                return 'done';
              },
            ),
          ],
          configure: (registry) {
            registry.hook(HookPoints.toolBeforeCall, (input, next) async {
              final cfg = <String, Object?>{'v': 'hook'};
              alias = cfg;
              return next(
                input.copyWith(
                  call: input.call.copyWith(
                    arguments: <String, Object?>{'target': 'file', 'cfg': cfg},
                  ),
                ),
              );
            });
          },
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('danger', callId: 'c-freeze-hook');
        await _waitFor(
          () => harness.lastEvent(EventKinds.confirmationRequired) != null,
        );

        alias!['v'] = 'hacked';
        harness.sendConfirmationResponse('c-freeze-hook', allow: true);
        await _waitFor(() => harness.resultsFor('c-freeze-hook').isNotEmpty);

        expect(seen?['cfg'], <String, Object?>{'v': 'hook'});
      },
    );
  });

  group('C4-04 uncooperative cancellation', () {
    test(
      'cancelling a request handler that ignores its token completes promptly',
      () async {
        final started = Completer<void>();
        final never = Completer<void>();
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('stubborn'), (call) async {
              started.complete();
              await never.future;
              return 'late';
            }),
          ],
          config: ToolRuntimeConfig(callTimeout: const Duration(seconds: 30)),
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('stubborn', callId: 'c-stubborn');
        await started.future;
        harness.sendCancel();

        await _waitFor(
          () => harness.runtime.activeCalls == 0,
          reason: 'cancellation must not wait for the 30 s timeout',
        );
        expect(harness.resultsFor('c-stubborn'), isEmpty);
        expect(harness.session.contextEntries, isEmpty);

        never.complete();
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(harness.resultsFor('c-stubborn'), isEmpty);
      },
    );

    test('dispose releases an uncooperative request call promptly', () async {
      final started = Completer<void>();
      final never = Completer<void>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('stubborn'), (call) async {
            started.complete();
            await never.future;
            return 'late';
          }),
        ],
        config: ToolRuntimeConfig(callTimeout: const Duration(seconds: 30)),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('stubborn', callId: 'c-stubborn-dispose');
      await started.future;
      harness.runtime.dispose();

      await _waitFor(() => harness.runtime.activeCalls == 0);
      expect(harness.resultsFor('c-stubborn-dispose'), isEmpty);
    });
  });

  group('enable revocation and multi-session limits', () {
    test('a tool disabled during confirmation is not executed', () async {
      var calls = 0;
      final enabled = _MutableToolEnabled();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('danger', confirmation: ToolConfirmationPolicy.required),
            (call) async {
              calls++;
              return 'never';
            },
          ),
        ],
        enabled: enabled,
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(seconds: 2),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('danger', callId: 'c-revoked');
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );
      enabled.value = false;
      harness.sendConfirmationResponse('c-revoked', allow: true);
      await _waitFor(() => harness.resultsFor('c-revoked').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-revoked').single),
        'tool_disabled',
      );
      expect(calls, 0);
    });

    test('the concurrent call limit is per session', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('hold'), (call) async {
            if (call.sessionId == 's2') return 's2';
            started.complete();
            await gate.future;
            return 's1';
          }),
        ],
        config: ToolRuntimeConfig(
          callTimeout: const Duration(seconds: 30),
          maxConcurrentCallsPerSession: 1,
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('hold', callId: 'c-s1');
      await started.future;
      harness.router.openSession('s2');
      harness.sendToolCall('hold', callId: 'c-s2', sid: 's2');

      await _waitFor(() => harness.resultsFor('c-s2').isNotEmpty);
      expect(harness.resultsFor('c-s2').single.payload?['result'], 's2');
      expect(_errorCode(harness.resultsFor('c-s2').single), isNull);

      gate.complete();
      await _waitFor(() => harness.resultsFor('c-s1').isNotEmpty);
    });
  });

  group('execute/task confirmation across barge-in', () {
    test('an execute call keeps its confirmation across barge-in', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec(
              'write',
              mode: ToolMode.execute,
              confirmation: ToolConfirmationPolicy.required,
            ),
            (call) async {
              calls++;
              return 'written';
            },
          ),
        ],
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(seconds: 2),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('write', callId: 'c-exec-confirm');
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );
      harness.sendCancel();
      expect(harness.runtime.pendingConfirmations, 1);

      harness.sendConfirmationResponse('c-exec-confirm', allow: true);
      await _waitFor(() => harness.session.contextEntries.isNotEmpty);

      expect(calls, 1);
      expect(harness.resultsFor('c-exec-confirm'), isEmpty);
      final entry = harness.session.contextEntries.single;
      expect(entry.epoch, 0);
      expect(entry.stale, isTrue);
    });

    test('a task call keeps its confirmation across barge-in', () async {
      var calls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec(
              'job',
              mode: ToolMode.task,
              confirmation: ToolConfirmationPolicy.required,
            ),
            (call) async {
              calls++;
              return 'job-result';
            },
          ),
        ],
        config: ToolRuntimeConfig(
          confirmationTimeout: const Duration(seconds: 2),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('job', callId: 'c-task-confirm');
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );
      harness.sendCancel();
      expect(harness.runtime.pendingConfirmations, 1);

      harness.sendConfirmationResponse('c-task-confirm', allow: true);
      await harness.runtime.waitForIdle();
      await _waitFor(
        () => harness.session.contextEntries.any(
          (entry) => entry.kind == SessionContextKinds.taskCompleted,
        ),
      );

      expect(calls, 1);
      final started = harness.lastEvent(EventKinds.taskStarted)!;
      final taskId = started.payload?['task_id'] as String;
      expect((await harness.taskStore.find(taskId))!.state, TaskState.complete);
      expect(harness.lastEvent(EventKinds.taskCompleted), isNull);
    });
  });

  group('R4-03 router-produced tool.status filtering', () {
    test('tool.status reaches only nodes that declare it', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('echo'), (call) async => 'ok'),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('echo', callId: 'c-status');
      await _waitFor(() => harness.resultsFor('c-status').isNotEmpty);

      expect(harness.statusesFor('c-status'), isNotEmpty);
      expect(harness.plain.events(EventKinds.toolStatus), isEmpty);
    });
  });

  group('R4-08 confirmation target', () {
    test('a per-tool extractor supplies the target', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec(
              'remove',
              confirmation: ToolConfirmationPolicy.required,
              target: (arguments) => 'DELETE ${arguments['id']}',
            ),
            (call) async => 'removed',
          ),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall(
        'remove',
        callId: 'c-target',
        arguments: <String, Object?>{'id': '42'},
      );
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );

      final required = harness.lastEvent(EventKinds.confirmationRequired)!;
      expect(required.payload?['target'], 'DELETE 42');
      expect(required.payload?['arguments'], <String, Object?>{'id': '42'});
    });

    test('the default extractor uses an obvious key argument', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('fetch', confirmation: ToolConfirmationPolicy.required),
            (call) async => 'fetched',
          ),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall(
        'fetch',
        callId: 'c-target-default',
        arguments: <String, Object?>{'url': 'https://example.test/a'},
      );
      await _waitFor(
        () => harness.lastEvent(EventKinds.confirmationRequired) != null,
      );

      final required = harness.lastEvent(EventKinds.confirmationRequired)!;
      expect(required.payload?['target'], 'fetch: url=https://example.test/a');
    });
  });

  group('N4-01 frozen final result snapshot', () {
    test('a request result ignores later handler alias mutation', () async {
      late Map<String, Object?> mutable;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('read'), (call) async {
            mutable = <String, Object?>{
              'value': 'original',
              'nested': <String, Object?>{'n': 1},
            };
            return mutable;
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('read', callId: 'c-freeze-request');
      await _waitFor(() => harness.resultsFor('c-freeze-request').isNotEmpty);
      final event = harness.resultsFor('c-freeze-request').single;
      final entry = harness.session.contextEntries.singleWhere(
        (item) => item.kind == SessionContextKinds.toolResult,
      );

      mutable['value'] = 'mutated';
      (mutable['nested']! as Map<String, Object?>)['n'] = 2;
      await Future<void>.delayed(Duration.zero);

      const expected = <String, Object?>{
        'value': 'original',
        'nested': <String, Object?>{'n': 1},
      };
      expect(event.payload?['result'], expected);
      expect(entry.data, expected);
    });

    test('an execute result ignores later handler alias mutation', () async {
      late Map<String, Object?> mutable;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('write', mode: ToolMode.execute), (call) async {
            mutable = <String, Object?>{'value': 'original'};
            return mutable;
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('write', callId: 'c-freeze-execute');
      await _waitFor(() => harness.resultsFor('c-freeze-execute').isNotEmpty);
      final event = harness.resultsFor('c-freeze-execute').single;
      final entry = harness.session.contextEntries.singleWhere(
        (item) => item.kind == SessionContextKinds.toolResult,
      );

      mutable['value'] = 'mutated';
      await Future<void>.delayed(Duration.zero);

      expect(event.payload?['result'], <String, Object?>{'value': 'original'});
      expect(entry.data, <String, Object?>{'value': 'original'});
    });

    test(
      'an afterCall-retained alias cannot mutate the delivered result',
      () async {
        late Map<String, Object?> retained;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('read'), (call) async {
              return <String, Object?>{'value': 'original'};
            }),
          ],
          configure: (registry) {
            registry.hook(HookPoints.toolAfterCall, (input, next) async {
              final output = await next(input);
              retained = output.result as Map<String, Object?>;
              return output;
            });
          },
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('read', callId: 'c-after-alias');
        await _waitFor(() => harness.resultsFor('c-after-alias').isNotEmpty);
        final event = harness.resultsFor('c-after-alias').single;
        final entry = harness.session.contextEntries.singleWhere(
          (item) => item.kind == SessionContextKinds.toolResult,
        );

        retained['value'] = 'mutated';
        await Future<void>.delayed(Duration.zero);

        expect(event.payload?['result'], <String, Object?>{
          'value': 'original',
        });
        expect(entry.data, <String, Object?>{'value': 'original'});
      },
    );

    test(
      'a task result snapshot is shared by event, context and store',
      () async {
        late Map<String, Object?> mutable;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('job', mode: ToolMode.task), (call) async {
              mutable = <String, Object?>{
                'value': 'original',
                'nested': <String, Object?>{'n': 1},
              };
              return mutable;
            }),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('job', callId: 'c-freeze-task');
        await harness.runtime.waitForIdle();
        await _waitFor(
          () => harness.lastEvent(EventKinds.taskCompleted) != null,
        );
        final completed = harness.lastEvent(EventKinds.taskCompleted)!;
        final taskId = completed.payload?['task_id'] as String;
        final record = (await harness.taskStore.find(taskId))!;
        final entry = harness.session.contextEntries.singleWhere(
          (item) => item.kind == SessionContextKinds.taskCompleted,
        );

        mutable['value'] = 'mutated';
        (mutable['nested']! as Map<String, Object?>)['n'] = 2;
        await Future<void>.delayed(Duration.zero);

        const expected = <String, Object?>{
          'value': 'original',
          'nested': <String, Object?>{'n': 1},
        };
        expect(completed.payload?['result'], expected);
        expect(entry.data, expected);
        expect(record.result, expected);
      },
    );

    test(
      'a task mutation during the completion lookup cannot reach the store',
      () async {
        final store = _DelayedFindTaskStore(
          delay: const Duration(milliseconds: 30),
        );
        late Map<String, Object?> mutable;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('job', mode: ToolMode.task), (call) async {
              mutable = <String, Object?>{'value': 'original'};
              Timer(const Duration(milliseconds: 5), () {
                mutable['value'] = 'late';
              });
              return mutable;
            }),
          ],
          taskStore: store,
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('job', callId: 'c-freeze-window');
        await harness.runtime.waitForIdle();
        await _waitFor(
          () => harness.lastEvent(EventKinds.taskCompleted) != null,
        );
        final completed = harness.lastEvent(EventKinds.taskCompleted)!;
        final taskId = completed.payload?['task_id'] as String;
        final record = (await store.find(taskId))!;

        expect(record.result, <String, Object?>{'value': 'original'});
        expect(completed.payload?['result'], <String, Object?>{
          'value': 'original',
        });
      },
    );
  });

  group('N4-02 confirmation target extractor failure', () {
    test(
      'a throwing extractor leaves no pending state and returns a correlated '
      'error',
      () async {
        var calls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec(
                'danger',
                confirmation: ToolConfirmationPolicy.required,
                target: (arguments) => throw StateError('target boom'),
              ),
              (call) async {
                calls++;
                return 'never';
              },
            ),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('danger', callId: 'c-target-boom');
        await _waitFor(
          () => harness.resultsFor('c-target-boom').isNotEmpty,
          reason: 'a throwing target extractor must still produce a result',
        );
        await Future<void>.delayed(Duration.zero);

        expect(
          _errorCode(harness.resultsFor('c-target-boom').single),
          'execution_error',
        );
        expect(calls, 0);
        expect(harness.runtime.activeCalls, 0);
        expect(harness.runtime.pendingConfirmations, 0);
        expect(harness.lastEvent(EventKinds.confirmationRequired), isNull);
        expect(harness.session.contextEntries.single.isError, isTrue);

        // A later trusted response must not match stale state.
        harness.sendConfirmationResponse('c-target-boom', allow: true);
        await Future<void>.delayed(const Duration(milliseconds: 10));
        expect(calls, 0);
        expect(harness.resultsFor('c-target-boom'), hasLength(1));
      },
    );
  });

  group('N4-03 storage timeout', () {
    test('a hung task start save returns a correlated store_error', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('job', mode: ToolMode.task),
            (call) async => 'never',
          ),
        ],
        taskStore: _HangingSaveTaskStore(),
        config: ToolRuntimeConfig(
          storageTimeout: const Duration(milliseconds: 20),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('job', callId: 'c-store-hang');
      await _waitFor(
        () => harness.resultsFor('c-store-hang').isNotEmpty,
        reason: 'a hung save must time out instead of blocking the call',
      );
      await Future<void>.delayed(Duration.zero);

      final result = harness.resultsFor('c-store-hang').single;
      expect(_errorCode(result), 'store_error');
      expect(_errorOf(result)['message'], contains('timed out'));
      expect(harness.runtime.activeCalls, 0);
    });

    test('a hung completion save becomes a handled task.failed', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec('job', mode: ToolMode.task),
            (call) async => 'done',
          ),
        ],
        taskStore: _HangOnStateTaskStore(
          hangStates: const <TaskState>{TaskState.complete},
        ),
        config: ToolRuntimeConfig(
          storageTimeout: const Duration(milliseconds: 20),
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('job', callId: 'c-store-hang-complete');
      await _waitFor(
        () => harness.lastEvent(EventKinds.taskFailed) != null,
        reason: 'a hung completion save must produce task.failed',
      );

      final failed = harness.lastEvent(EventKinds.taskFailed)!;
      final error = failed.payload?['error'] as Map<String, Object?>?;
      expect(error?['code'], 'store_error');
      expect(error?['message'], contains('timed out'));
    });
  });

  group('T4B-01 execution error hygiene', () {
    test(
      'a deliberate tool error message is capped at 500 characters',
      () async {
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('fail'), (call) async {
              throw ToolExecutionException('x' * 600);
            }),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('fail', callId: 'c-cap');
        await _waitFor(() => harness.resultsFor('c-cap').isNotEmpty);

        final message =
            _errorOf(harness.resultsFor('c-cap').single)['message'] as String;
        expect(message.length, 500);
        expect(message.endsWith('...'), isTrue);
      },
    );

    test(
      'an explicit ToolExecutionException code reaches tool.result',
      () async {
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('fail'), (call) async {
              throw const ToolExecutionException(
                'the remote result is malformed',
                code: ToolErrorCodes.invalidResult,
              );
            }),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('fail', callId: 'c-code');
        await _waitFor(() => harness.resultsFor('c-code').isNotEmpty);

        final error = _errorOf(harness.resultsFor('c-code').single);
        expect(error['code'], ToolErrorCodes.invalidResult);
        expect(error['message'], contains('malformed'));
      },
    );

    test(
      'an allowlisted handler code uncertain_outcome reaches tool.result',
      () async {
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('fail'), (call) async {
              throw const ToolExecutionException(
                'the remote outcome is unknown',
                code: ToolErrorCodes.uncertainOutcome,
              );
            }),
          ],
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('fail', callId: 'c-uncertain');
        await _waitFor(() => harness.resultsFor('c-uncertain').isNotEmpty);

        final error = _errorOf(harness.resultsFor('c-uncertain').single);
        expect(error['code'], ToolErrorCodes.uncertainOutcome);
      },
    );

    test('an arbitrary handler code falls back to execution_error', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('fail'), (call) async {
            throw const ToolExecutionException(
              'the handler picked a code',
              code: 'made_up_code',
            );
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('fail', callId: 'c-arbitrary');
      await _waitFor(() => harness.resultsFor('c-arbitrary').isNotEmpty);

      final error = _errorOf(harness.resultsFor('c-arbitrary').single);
      expect(error['code'], ToolErrorCodes.executionError);
      expect(error['message'], contains('picked a code'));
    });

    test(
      'framework-reserved handler codes fall back to execution_error',
      () async {
        const reserved = <String>[
          ToolErrorCodes.storeError,
          ToolErrorCodes.duplicateCall,
          ToolErrorCodes.retargetRejected,
          ToolErrorCodes.toolDisabled,
          ToolErrorCodes.invalidParent,
          ToolErrorCodes.confirmationRejected,
        ];
        for (final code in reserved) {
          final harness = _Harness.create(
            tools: <_ToolFixture>[
              _ToolFixture(_spec('fail'), (call) async {
                throw ToolExecutionException('reserved $code', code: code);
              }),
            ],
          );
          addTearDown(harness.dispose);
          final callId = 'c-${code.replaceAll('_', '-')}';
          harness.sendToolCall('fail', callId: callId);
          await _waitFor(() => harness.resultsFor(callId).isNotEmpty);
          expect(
            _errorOf(harness.resultsFor(callId).single)['code'],
            ToolErrorCodes.executionError,
            reason: code,
          );
        }
      },
    );

    test('an arbitrary handler exception is reported by type only', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('fail'), (call) async {
            throw StateError('secret payload sk-live-123');
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('fail', callId: 'c-type-only');
      await _waitFor(() => harness.resultsFor('c-type-only').isNotEmpty);

      final message =
          _errorOf(harness.resultsFor('c-type-only').single)['message']
              as String;
      expect(message, contains('StateError'));
      expect(message, isNot(contains('secret payload')));
      expect(message, isNot(contains('sk-live-123')));
    });

    test('a throwing task id generator becomes a correlated error', () async {
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('job', mode: ToolMode.task), (call) async => 'x'),
        ],
        taskIdGenerator: () => throw StateError('generator boom'),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('job', callId: 'c-generator-boom');
      await _waitFor(() => harness.resultsFor('c-generator-boom').isNotEmpty);

      final result = harness.resultsFor('c-generator-boom').single;
      expect(_errorCode(result), 'execution_error');
      expect(_errorOf(result)['message'], contains('task id generator failed'));
      expect(_errorOf(result)['message'], contains('StateError'));
      expect(harness.lastEvent(EventKinds.taskStarted), isNull);
      expect(harness.runtime.activeCalls, 0);
      expect(await harness.taskStore.records(), isEmpty);
    });
  });

  group('R4B-06 late-write reconciliation', () {
    test(
      'a delayed running-save success is discarded after a timeout',
      () async {
        final store = _DelayedSaveTaskStore(
          delay: const Duration(milliseconds: 40),
        );
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('job', mode: ToolMode.task),
              (call) async => 'x',
            ),
          ],
          taskStore: store,
          config: ToolRuntimeConfig(
            storageTimeout: const Duration(milliseconds: 30),
          ),
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('job', callId: 'c-late-save');
        await _waitFor(() => harness.resultsFor('c-late-save').isNotEmpty);
        expect(
          _errorCode(harness.resultsFor('c-late-save').single),
          'store_error',
        );

        // The late save completes, then the queued discard removes it.
        await harness.runtime.waitForIdle();
        expect(await store.records(), isEmpty);
        expect(await store.pendingNotifications(), isEmpty);
      },
    );

    test(
      'a reconciled late save leaves no phantom record after restart',
      () async {
        final backend = _DelayedSnapshotBackend(
          delay: const Duration(milliseconds: 40),
        );
        final store = DurableTaskStore(backend);
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('job', mode: ToolMode.task),
              (call) async => 'x',
            ),
          ],
          taskStore: store,
          config: ToolRuntimeConfig(
            storageTimeout: const Duration(milliseconds: 30),
          ),
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('job', callId: 'c-restart');
        await _waitFor(() => harness.resultsFor('c-restart').isNotEmpty);
        await harness.runtime.waitForIdle();

        final reopened = DurableTaskStore(backend);
        await reopened.init();
        expect(await reopened.records(), isEmpty);
        expect(await reopened.pendingNotifications(), isEmpty);
      },
    );
  });

  group('N4-04 original task epoch', () {
    test('the stored record keeps the original epoch after barge-in', () async {
      final started = Completer<void>();
      final gate = Completer<String>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('job', mode: ToolMode.task), (call) {
            if (!started.isCompleted) started.complete();
            return gate.future;
          }),
        ],
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('job', callId: 'c-epoch', epoch: 0);
      await started.future;
      harness.sendCancel();
      expect(harness.session.epoch, 1);

      gate.complete('done');
      await harness.runtime.waitForIdle();
      await _waitFor(
        () => harness.session.contextEntries.any(
          (item) => item.kind == SessionContextKinds.taskCompleted,
        ),
      );

      final entry = harness.session.contextEntries.singleWhere(
        (item) => item.kind == SessionContextKinds.taskCompleted,
      );
      final taskId = entry.taskId!;
      final record = (await harness.taskStore.find(taskId))!;
      expect(record.epoch, 0);
      expect(entry.epoch, 0);
      expect(entry.stale, isTrue);
      expect(
        harness.lastEvent(EventKinds.taskCompleted),
        isNull,
        reason: 'a stale task result is stored but not delivered',
      );
    });
  });

  group('default screen_chat confirmation trust', () {
    test(
      'a screen_chat-kind responder is trusted without injected ids',
      () async {
        var calls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('danger', confirmation: ToolConfirmationPolicy.required),
              (call) async {
                calls++;
                return 'executed';
              },
            ),
          ],
          uiKind: 'screen_chat',
          confirmationTrust: const ToolConfirmationTrust(),
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('danger', callId: 'c-default-trust');
        await _waitFor(
          () => harness.lastEvent(EventKinds.confirmationRequired) != null,
        );
        harness.sendConfirmationResponse('c-default-trust', allow: true);
        await _waitFor(() => harness.resultsFor('c-default-trust').isNotEmpty);

        expect(calls, 1);
        expect(
          harness.resultsFor('c-default-trust').single.payload?['result'],
          'executed',
        );
      },
    );

    test(
      'a responder of another kind is rejected by the default policy',
      () async {
        var calls = 0;
        final harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(
              _spec('danger', confirmation: ToolConfirmationPolicy.required),
              (call) async {
                calls++;
                return 'never';
              },
            ),
          ],
          uiKind: 'untrusted_ui',
          confirmationTrust: const ToolConfirmationTrust(),
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('danger', callId: 'c-default-untrusted');
        await _waitFor(
          () => harness.lastEvent(EventKinds.confirmationRequired) != null,
        );
        harness.sendConfirmationResponse('c-default-untrusted', allow: true);
        await Future<void>.delayed(const Duration(milliseconds: 20));

        expect(calls, 0);
        expect(harness.resultsFor('c-default-untrusted'), isEmpty);
        expect(
          harness.sink.hasCode(RouterDiagnosticCodes.toolConfirmationForbidden),
          isTrue,
        );
      },
    );
  });

  group('same-mode retarget argument validation', () {
    test('arguments are revalidated against the new tool schema', () async {
      var secondCalls = 0;
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(
            _spec(
              'first',
              parameters: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'a': <String, Object?>{'type': 'string'},
                },
                'required': <String>['a'],
              },
            ),
            (call) async => 'first',
          ),
          _ToolFixture(
            _spec(
              'second',
              parameters: <String, Object?>{
                'type': 'object',
                'properties': <String, Object?>{
                  'b': <String, Object?>{'type': 'integer'},
                },
                'required': <String>['b'],
              },
            ),
            (call) async {
              secondCalls++;
              return 'second';
            },
          ),
        ],
        configure: (registry) {
          registry.hook(HookPoints.toolBeforeCall, (input, next) async {
            if (input.call.name != 'first') return next(input);
            return next(
              input.copyWith(call: input.call.copyWith(name: 'second')),
            );
          });
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall(
        'first',
        callId: 'c-retarget-args',
        arguments: <String, Object?>{'a': 'value'},
      );
      await _waitFor(() => harness.resultsFor('c-retarget-args').isNotEmpty);

      expect(
        _errorCode(harness.resultsFor('c-retarget-args').single),
        'invalid_arguments',
      );
      expect(secondCalls, 0);
    });
  });

  group('N5R-01 late-work fence', () {
    test(
      'a call paused in beforeCall never starts its handler after shutdown',
      () async {
        final hookEntered = Completer<void>();
        final hookGate = Completer<void>();
        var afterCallHooks = 0;
        var handlerCalls = 0;
        final built = _buildDirectRuntime(
          spec: _spec('write', mode: ToolMode.execute),
          handler: (call) async {
            handlerCalls++;
            return 'late';
          },
          configure: (registry) {
            registry.hook(HookPoints.toolBeforeCall, (input, next) async {
              if (!hookEntered.isCompleted) hookEntered.complete();
              await hookGate.future;
              return next(input);
            });
            registry.hook(HookPoints.toolAfterCall, (input, next) async {
              afterCallHooks++;
              return next(input);
            });
          },
        );
        final runtime = built.runtime;
        final session = built.session;
        addTearDown(runtime.dispose);

        final future = runtime.handleToolCall(
          session,
          _event(
            kind: EventKinds.toolCall,
            src: 'model',
            payload: const <String, Object?>{
              'name': 'write',
              'arguments': <String, Object?>{},
              'call_id': 'c-before',
            },
          ),
        );
        await hookEntered.future;

        await runtime.shutdown(drainTimeout: const Duration(milliseconds: 20));
        expect(runtime.activeTimers, 0);

        hookGate.complete();
        await future;
        await Future<void>.delayed(Duration.zero);

        expect(handlerCalls, 0, reason: 'no handler may start after the fence');
        expect(afterCallHooks, 0, reason: 'no hook may start after the fence');
        expect(runtime.activeTimers, 0);
        expect(runtime.activeCalls, 0);
        expect(session.contextEntries, isEmpty);
        expect(await built.store.records(), isEmpty);
      },
    );

    test(
      'a running execute released after shutdown does not enter afterCall',
      () async {
        final handlerEntered = Completer<void>();
        final handlerGate = Completer<void>();
        final events = <EventPacket>[];
        var afterCallHooks = 0;
        final built = _buildDirectRuntime(
          spec: _spec('write', mode: ToolMode.execute),
          handler: (call) async {
            if (!handlerEntered.isCompleted) handlerEntered.complete();
            await handlerGate.future;
            return 'late';
          },
          configure: (registry) {
            registry.hook(HookPoints.toolAfterCall, (input, next) async {
              afterCallHooks++;
              return next(input);
            });
          },
        );
        final runtime = built.runtime;
        final session = built.session;
        addTearDown(runtime.dispose);
        runtime.attachEventSink((session, event) => events.add(event));

        final future = runtime.handleToolCall(
          session,
          _event(
            kind: EventKinds.toolCall,
            src: 'model',
            payload: const <String, Object?>{
              'name': 'write',
              'arguments': <String, Object?>{},
              'call_id': 'c-running',
            },
          ),
        );
        await handlerEntered.future;

        await runtime.shutdown(drainTimeout: const Duration(milliseconds: 20));
        final eventsAfterFence = events.length;

        handlerGate.complete();
        await future;
        await Future<void>.delayed(Duration.zero);

        expect(
          afterCallHooks,
          0,
          reason: 'afterCall is not entered after the fence',
        );
        expect(runtime.activeTimers, 0);
        expect(runtime.activeCalls, 0);
        expect(session.contextEntries, isEmpty);
        expect(
          events
              .skip(eventsAfterFence)
              .where((event) => event.kind == EventKinds.toolResult),
          isEmpty,
          reason: 'no late tool.result may be emitted after the fence',
        );
        expect(await built.store.records(), isEmpty);
      },
    );

    test(
      'a confirmation pending at shutdown is resolved with a correlated result',
      () async {
        var handlerCalls = 0;
        final built = _buildDirectRuntime(
          spec: _spec(
            'danger',
            mode: ToolMode.execute,
            confirmation: ToolConfirmationPolicy.required,
          ),
          handler: (call) async {
            handlerCalls++;
            return 'executed';
          },
        );
        final runtime = built.runtime;
        final session = built.session;
        addTearDown(runtime.dispose);

        final future = runtime.handleToolCall(
          session,
          _event(
            kind: EventKinds.toolCall,
            src: 'model',
            payload: const <String, Object?>{
              'name': 'danger',
              'arguments': <String, Object?>{},
              'call_id': 'c-confirm',
            },
          ),
        );
        await _waitFor(() => runtime.pendingConfirmations == 1);

        await runtime.shutdown(drainTimeout: const Duration(milliseconds: 20));
        await future;

        expect(runtime.pendingConfirmations, 0);
        expect(runtime.activeCalls, 0);
        expect(handlerCalls, 0);
        final entry = session.contextEntries.singleWhere(
          (item) => item.kind == SessionContextKinds.toolResult,
        );
        expect(entry.callId, 'c-confirm');
        expect(entry.isError, isTrue);
        expect(
          (entry.data! as Map<String, Object?>)['message'],
          contains('shut down'),
        );
      },
    );

    test('interruption-store writes still succeed after the fence', () async {
      final started = Completer<void>();
      final gate = Completer<void>();
      final store = InMemoryTaskStore();
      final built = _buildDirectRuntime(
        spec: _spec('job', mode: ToolMode.task),
        handler: (call) async {
          if (!started.isCompleted) started.complete();
          await gate.future;
          return 'late';
        },
        taskStore: store,
      );
      final runtime = built.runtime;
      final session = built.session;
      addTearDown(runtime.dispose);

      await runtime.handleToolCall(
        session,
        _event(
          kind: EventKinds.toolCall,
          src: 'model',
          payload: const <String, Object?>{
            'name': 'job',
            'arguments': <String, Object?>{},
            'call_id': 'c-task-fence',
          },
        ),
      );
      await started.future;
      await _waitFor(() => runtime.backgroundTasks == 1);

      await runtime.shutdown(drainTimeout: const Duration(milliseconds: 10));

      final record = (await store.records()).single;
      expect(record.state, TaskState.error);
      expect(record.error, contains('interrupted'));
      expect(record.notificationPending, isTrue);
      expect(runtime.activeTimers, 0);

      gate.complete();
      await Future<void>.delayed(Duration.zero);
      expect(
        (await store.find(record.taskId))!.state,
        TaskState.error,
        reason: 'a late handler result must not overwrite the interruption',
      );
    });
  });

  group('N5R-02 live-completion archive', () {
    test(
      'a live completion appends once and is not re-notified next session',
      () async {
        final store = InMemoryTaskStore();
        final built = _buildDirectRuntime(
          spec: _spec('job', mode: ToolMode.task),
          handler: (call) async => 'done',
          taskStore: store,
        );
        final runtime = built.runtime;
        addTearDown(runtime.dispose);

        await runtime.handleToolCall(
          built.session,
          _event(
            kind: EventKinds.toolCall,
            src: 'model',
            payload: const <String, Object?>{
              'name': 'job',
              'arguments': <String, Object?>{},
              'call_id': 'c-live',
            },
          ),
        );
        await runtime.waitForIdle();

        final entries = built.session.contextEntries
            .where((entry) => entry.kind == SessionContextKinds.taskCompleted)
            .toList();
        expect(entries, hasLength(1));
        final record = (await store.records()).single;
        expect(entries.single.taskId, record.taskId);
        expect(record.archived, isTrue);

        final builder = ContextBuilderImpl(
          hooks: built.registry,
          sid: 's1',
          toolRegistry: ToolRegistryImpl(catalog: built.registry),
          taskStore: store,
          memoryStore: InMemoryMemoryStore(),
        );
        final next = await builder.buildInitial();
        expect(next.notifications, isEmpty);
        expect(await store.pendingNotifications(), isEmpty);
      },
    );

    test('an archive failure keeps the live completion pending', () async {
      final store = _ArchiveFailTaskStore();
      final built = _buildDirectRuntime(
        spec: _spec('job', mode: ToolMode.task),
        handler: (call) async => 'done',
        taskStore: store,
      );
      final runtime = built.runtime;
      addTearDown(runtime.dispose);

      await runtime.handleToolCall(
        built.session,
        _event(
          kind: EventKinds.toolCall,
          src: 'model',
          payload: const <String, Object?>{
            'name': 'job',
            'arguments': <String, Object?>{},
            'call_id': 'c-archive-fail',
          },
        ),
      );
      await runtime.waitForIdle();

      expect(
        built.session.contextEntries.where(
          (entry) => entry.kind == SessionContextKinds.taskCompleted,
        ),
        hasLength(1),
      );
      final record = (await store.records()).single;
      expect(record.archived, isFalse);
      expect(record.notificationPending, isTrue);
      expect(built.sink.hasCode(RouterDiagnosticCodes.taskStoreError), isTrue);
      expect(
        (await store.pendingNotifications(sid: 's1')).single.taskId,
        record.taskId,
      );

      final builder = ContextBuilderImpl(
        hooks: built.registry,
        sid: 's1',
        toolRegistry: ToolRegistryImpl(catalog: built.registry),
        taskStore: store,
        memoryStore: InMemoryMemoryStore(),
      );
      final next = await builder.buildInitial();
      expect(next.notifications.single.taskId, record.taskId);
    });
  });

  group('tool budgets (SPEC 7.10)', () {
    _Harness budgetHarness(
      String tool,
      ToolBudget budget, {
      ToolHandler? handler,
    }) => _Harness.create(
      tools: <_ToolFixture>[
        _ToolFixture(_spec(tool), handler ?? (call) async => 'ok'),
      ],
      budgetResolver: MapToolBudgetResolver(
        budgets: <String, ToolBudget>{tool: budget},
      ),
    );

    test('max_calls_per_minute refuses the next call in the window', () async {
      final harness = budgetHarness(
        'limited',
        ToolBudget(maxCallsPerMinute: 2),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('limited', callId: 'c-1');
      await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);
      harness.sendToolCall('limited', callId: 'c-2');
      await _waitFor(() => harness.resultsFor('c-2').isNotEmpty);
      harness.sendToolCall('limited', callId: 'c-3');
      await _waitFor(() => harness.resultsFor('c-3').isNotEmpty);

      expect(_errorCode(harness.resultsFor('c-1').single), isNull);
      expect(_errorCode(harness.resultsFor('c-2').single), isNull);
      expect(_errorCode(harness.resultsFor('c-3').single), 'rate_limited');
      expect(
        harness.sink.hasCode(RouterDiagnosticCodes.toolLimitExceeded),
        isTrue,
      );
      expect(harness.runtime.budgetUsageFor('limited', 's1').callsInWindow, 2);
    });

    test(
      'max_calls_per_session refuses the next call in the session',
      () async {
        final harness = budgetHarness(
          'limited',
          ToolBudget(maxCallsPerSession: 1),
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('limited', callId: 'c-1');
        await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);
        harness.sendToolCall('limited', callId: 'c-2');
        await _waitFor(() => harness.resultsFor('c-2').isNotEmpty);

        expect(_errorCode(harness.resultsFor('c-1').single), isNull);
        expect(
          _errorCode(harness.resultsFor('c-2').single),
          'session_budget_exceeded',
        );
      },
    );

    test('max_concurrent_calls bounds in-flight calls of one tool', () async {
      final gate = Completer<void>();
      final harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('limited'), (call) async {
            await gate.future;
            return 'ok';
          }),
        ],
        budgetResolver: MapToolBudgetResolver(
          budgets: <String, ToolBudget>{
            'limited': ToolBudget(maxConcurrentCalls: 1),
          },
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('limited', callId: 'c-1');
      await _waitFor(
        () => harness.runtime.budgetUsageFor('limited', 's1').activeCalls == 1,
      );
      harness.sendToolCall('limited', callId: 'c-2');
      await _waitFor(() => harness.resultsFor('c-2').isNotEmpty);

      expect(_errorCode(harness.resultsFor('c-2').single), 'concurrency_limit');

      gate.complete();
      await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);
      expect(_errorCode(harness.resultsFor('c-1').single), isNull);
      expect(harness.runtime.budgetUsageFor('limited', 's1').activeCalls, 0);
    });

    test(
      'max_duration_ms refuses a call after the session time is spent',
      () async {
        late _Harness harness;
        harness = _Harness.create(
          tools: <_ToolFixture>[
            _ToolFixture(_spec('limited'), (call) async {
              harness.clock.now += 60;
              return 'ok';
            }),
          ],
          budgetResolver: MapToolBudgetResolver(
            budgets: <String, ToolBudget>{
              'limited': ToolBudget(maxDurationMs: 50),
            },
          ),
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('limited', callId: 'c-1');
        await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);
        harness.sendToolCall('limited', callId: 'c-2');
        await _waitFor(() => harness.resultsFor('c-2').isNotEmpty);

        expect(_errorCode(harness.resultsFor('c-1').single), isNull);
        expect(
          _errorCode(harness.resultsFor('c-2').single),
          'duration_budget_exceeded',
        );
        expect(harness.runtime.budgetUsageFor('limited', 's1').durationMs, 60);
      },
    );

    test('the remaining duration budget caps the next call timeout', () async {
      final never = Completer<void>();
      var first = true;
      late _Harness harness;
      harness = _Harness.create(
        tools: <_ToolFixture>[
          _ToolFixture(_spec('limited'), (call) async {
            if (first) {
              first = false;
              harness.clock.now += 20;
              return 'ok';
            }
            await never.future;
            return 'never';
          }),
        ],
        budgetResolver: MapToolBudgetResolver(
          budgets: <String, ToolBudget>{
            'limited': ToolBudget(maxDurationMs: 30),
          },
        ),
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('limited', callId: 'c-1');
      await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);
      harness.sendToolCall('limited', callId: 'c-2');
      await _waitFor(() => harness.resultsFor('c-2').isNotEmpty);

      expect(_errorCode(harness.resultsFor('c-1').single), isNull);
      expect(_errorCode(harness.resultsFor('c-2').single), 'timeout');
    });

    test(
      'max_volume_bytes refuses a call whose arguments would overflow',
      () async {
        final harness = budgetHarness(
          'limited',
          ToolBudget(maxVolumeBytes: 10),
          handler: (call) async => '0123456789',
        );
        addTearDown(harness.dispose);

        harness.sendToolCall('limited', callId: 'c-1');
        await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);
        harness.sendToolCall(
          'limited',
          callId: 'c-2',
          arguments: <String, Object?>{'text': '0123456789'},
        );
        await _waitFor(() => harness.resultsFor('c-2').isNotEmpty);

        // The first call's result (12 bytes) plus arguments exceeds the budget
        // during execution: the result is discarded.
        expect(
          _errorCode(harness.resultsFor('c-1').single),
          'volume_budget_exceeded',
        );
        expect(
          _errorCode(harness.resultsFor('c-2').single),
          'volume_budget_exceeded',
        );
      },
    );

    test('the budget timeout replaces the runtime default', () async {
      final never = Completer<void>();
      final harness = budgetHarness(
        'limited',
        ToolBudget(callTimeout: const Duration(milliseconds: 20)),
        handler: (call) async {
          await never.future;
          return 'never';
        },
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('limited', callId: 'c-1');
      await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);

      expect(_errorCode(harness.resultsFor('c-1').single), 'timeout');
    });

    test('the budget result cap replaces the runtime default', () async {
      final harness = budgetHarness(
        'limited',
        ToolBudget(maxResultBytes: 4),
        handler: (call) async => '0123456789',
      );
      addTearDown(harness.dispose);

      harness.sendToolCall('limited', callId: 'c-1');
      await _waitFor(() => harness.resultsFor('c-1').isNotEmpty);

      expect(_errorCode(harness.resultsFor('c-1').single), 'invalid_result');
    });

    test(
      'a task runs under its budget and counts toward the session cap',
      () async {
        final built = _buildDirectRuntime(
          spec: _spec('job', mode: ToolMode.task),
          handler: (call) async => 'done',
          budgetResolver: MapToolBudgetResolver(
            budgets: <String, ToolBudget>{
              'job': ToolBudget(maxCallsPerSession: 1),
            },
          ),
        );
        addTearDown(built.runtime.dispose);

        await built.runtime.handleToolCall(
          built.session,
          _event(
            kind: EventKinds.toolCall,
            src: 'model',
            payload: const <String, Object?>{
              'name': 'job',
              'arguments': <String, Object?>{},
              'call_id': 'task-1',
            },
          ),
        );
        await built.runtime.waitForIdle();
        await built.runtime.handleToolCall(
          built.session,
          _event(
            kind: EventKinds.toolCall,
            src: 'model',
            payload: const <String, Object?>{
              'name': 'job',
              'arguments': <String, Object?>{},
              'call_id': 'task-2',
            },
          ),
        );

        final second = built.session.contextEntries
            .where(
              (entry) =>
                  entry.kind == SessionContextKinds.toolResult &&
                  entry.callId == 'task-2',
            )
            .single;
        expect(
          (second.data as Map<String, Object?>)['code'],
          'session_budget_exceeded',
        );
      },
    );

    test('a task is capped by the remaining duration budget', () async {
      final never = Completer<void>();
      final store = InMemoryTaskStore();
      final built = _buildDirectRuntime(
        spec: _spec('job', mode: ToolMode.task),
        handler: (call) async {
          await never.future;
          return 'never';
        },
        taskStore: store,
        budgetResolver: MapToolBudgetResolver(
          budgets: <String, ToolBudget>{'job': ToolBudget(maxDurationMs: 20)},
        ),
      );
      addTearDown(built.runtime.dispose);

      await built.runtime.handleToolCall(
        built.session,
        _event(
          kind: EventKinds.toolCall,
          src: 'model',
          payload: const <String, Object?>{
            'name': 'job',
            'arguments': <String, Object?>{},
            'call_id': 'task-cap',
          },
        ),
      );
      await built.runtime.waitForIdle();

      final record = (await store.records()).single;
      expect(record.state, TaskState.error);
      expect(record.error, contains('did not finish in time'));
    });
  });
}

/// Direct (router-free) ToolRuntime harness for the fence regressions.
final class _DirectRuntime {
  _DirectRuntime({
    required this.registry,
    required this.runtime,
    required this.session,
    required this.sink,
    required this.store,
  });

  final AiuiRegistryImpl registry;
  final ToolRuntime runtime;
  final RouterSession session;
  final _CollectingSink sink;
  final TaskStore store;
}

_DirectRuntime _buildDirectRuntime({
  required ToolSpec spec,
  required ToolHandler handler,
  void Function(AiuiRegistryImpl registry)? configure,
  TaskStore? taskStore,
  ToolBudgetResolver? budgetResolver,
}) {
  final sink = _CollectingSink();
  final registry = AiuiRegistryImpl(logChains: false);
  registry.registerTool(spec, handler);
  configure?.call(registry);
  registry.freeze();
  final store = taskStore ?? InMemoryTaskStore();
  final runtime = ToolRuntime(
    registry: ToolRegistryImpl(catalog: registry),
    taskStore: store,
    hooks: registry,
    diagnostics: sink,
    budgetResolver: budgetResolver,
    config: ToolRuntimeConfig(
      callTimeout: const Duration(seconds: 30),
      confirmationTimeout: const Duration(seconds: 30),
    ),
  );
  return _DirectRuntime(
    registry: registry,
    runtime: runtime,
    session: RouterSession(sid: 's1', dedupCacheSize: 8),
    sink: sink,
    store: store,
  );
}

final class _MutableToolEnabled implements ToolEnabledState {
  bool value = true;

  @override
  bool isToolEnabled(String name) => value;
}

final class _FailingTaskStore implements TaskStore {
  _FailingTaskStore({this.failSaveState});

  final TaskState? failSaveState;
  final InMemoryTaskStore _inner = InMemoryTaskStore();

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(TaskRecord record) async {
    if (record.state == failSaveState) {
      throw StateError('simulated task store failure');
    }
    await _inner.save(record);
  }

  @override
  Future<void> discard(String taskId) => _inner.discard(taskId);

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
  Future<void> flush() => _inner.flush();
}

final class _ArchiveFailTaskStore implements TaskStore {
  final InMemoryTaskStore _inner = InMemoryTaskStore();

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
  Future<List<TaskRecord>> pendingNotifications({String? sid}) =>
      _inner.pendingNotifications(sid: sid);

  @override
  Future<bool> markArchived(String taskId) async {
    throw StateError('simulated archive failure');
  }

  @override
  Future<bool> markNotificationDelivered(String taskId) =>
      _inner.markNotificationDelivered(taskId);

  @override
  Future<void> flush() => _inner.flush();
}

final class _DelayedFindTaskStore implements TaskStore {
  _DelayedFindTaskStore({required this.delay});

  final Duration delay;
  final InMemoryTaskStore _inner = InMemoryTaskStore();

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(TaskRecord record) => _inner.save(record);

  @override
  Future<void> discard(String taskId) => _inner.discard(taskId);

  @override
  Future<TaskRecord?> find(String taskId) async {
    await Future<void>.delayed(delay);
    return _inner.find(taskId);
  }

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
  Future<void> flush() => _inner.flush();
}

final class _HangingSaveTaskStore implements TaskStore {
  final InMemoryTaskStore _inner = InMemoryTaskStore();
  final Completer<void> _never = Completer<void>();

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(TaskRecord record) => _never.future;

  @override
  Future<void> discard(String taskId) async {
    // The pending save never settles, so the queued removal cannot run either;
    // the fake reports the attempt without blocking the test.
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
  Future<void> flush() => _inner.flush();
}

final class _HangOnStateTaskStore implements TaskStore {
  _HangOnStateTaskStore({required this.hangStates});

  final Set<TaskState> hangStates;
  final InMemoryTaskStore _inner = InMemoryTaskStore();
  final Map<TaskState, Completer<void>> _never = <TaskState, Completer<void>>{};

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(TaskRecord record) {
    if (hangStates.contains(record.state)) {
      return (_never[record.state] ??= Completer<void>()).future;
    }
    return _inner.save(record);
  }

  @override
  Future<void> discard(String taskId) => _inner.discard(taskId);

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
  Future<void> flush() => _inner.flush();
}

final class _DelayedSaveTaskStore implements TaskStore {
  _DelayedSaveTaskStore({required this.delay});

  final Duration delay;
  final InMemoryTaskStore _inner = InMemoryTaskStore();
  Future<void> _tail = Future<void>.value();

  @override
  Future<void> init() => _inner.init();

  @override
  Future<void> save(TaskRecord record) {
    final future = _save(record);
    _tail = future;
    return future;
  }

  Future<void> _save(TaskRecord record) async {
    await Future<void>.delayed(delay);
    await _inner.save(record);
  }

  @override
  Future<void> discard(String taskId) async {
    await _tail;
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
    await _tail;
  }
}

final class _DelayedSnapshotBackend implements SnapshotBackend {
  _DelayedSnapshotBackend({required this.delay});

  final Duration delay;
  String? snapshot;
  String? backup;
  bool _delayNextWrite = true;

  @override
  Future<String?> readSnapshot() async => snapshot;

  @override
  Future<String?> readBackup() async => backup;

  @override
  Future<void> writeSnapshot(String contents) async {
    if (_delayNextWrite) {
      _delayNextWrite = false;
      await Future<void>.delayed(delay);
    }
    final previous = snapshot;
    if (previous != null) backup = previous;
    snapshot = contents;
  }

  @override
  Future<void> restoreSnapshot(String contents) async {
    snapshot = contents;
  }
}

final class _StaticProvider implements ToolProvider {
  const _StaticProvider(this.tools);

  @override
  final List<ToolRegistration> tools;
}
