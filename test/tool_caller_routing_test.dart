/// Router integration: `tool.call` and `confirmation.response` reach the
/// `tool_caller` node instead of being swallowed by the router (spec_graph §4.4).
library;

import 'package:aiui/nodes/node_tool_caller.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

final class _FakeNode implements Node {
  _FakeNode({
    required this.id,
    required this.type,
    this.inputs = const <PortSpec>[],
    this.outputs = const <PortSpec>[],
    this.supportedEvents = const <String>{},
  });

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

  final List<EventPacket> received = <EventPacket>[];

  @override
  SettingsRef get settings => SettingsRef('nodes.$id');

  @override
  NodeCapabilities get capabilities =>
      const NodeCapabilities(location: ExecutionLocation.local);

  @override
  NodeExecution get execution => NodeExecution(queueSize: 16);

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (packet is EventPacket) received.add(packet);
  }
}

NodeKindDescriptor _descriptor(Node node) => NodeKindDescriptor(
  type: node.type,
  inputs: node.inputs,
  outputs: node.outputs,
  supportedEvents: node.supportedEvents,
);

EventPacket _event({
  required String src,
  required String kind,
  int seq = 1,
  Map<String, Object?>? payload,
  String? correlationId,
}) => EventPacket(
  sid: 's1',
  ttl: 16,
  epoch: 0,
  seq: seq,
  ts: 1000,
  src: src,
  kind: kind,
  payload: payload,
  correlationId: correlationId,
);

Future<void> _waitFor(bool Function() condition, {int attempts = 200}) async {
  for (var attempt = 0; attempt < attempts; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('condition was not met in time');
}

void main() {
  test('tool.call and confirmation.response route through the tool_caller node', () async {
    const graphSource = '''
{
  nodes: {
    model: { outputs: ["tool_caller1"] },
    screen_chat: { outputs: [] },
    tool_caller1: { type: "tool_caller", outputs: ["context_builder"] },
    context_builder: { outputs: [] },
  },
}
''';

    final calls = <ToolCall>[];
    final registry = AiuiRegistryImpl(logChains: false);
    registry.registerTool(
      const ToolSpec(
        name: 'echo',
        description: 'Echo',
        confirmation: ToolConfirmationPolicy.required,
      ),
      (call) async {
        calls.add(call);
        return <String, Object?>{'echo': call.arguments['value']};
      },
    );
    registry.freeze();
    final runtime = ToolRuntime(
      registry: ToolRegistryImpl(catalog: registry),
      taskStore: InMemoryTaskStore(),
      hooks: registry,
      diagnostics: const NullRouterDiagnosticSink(),
      confirmationTrust: const ToolConfirmationTrust(
        trustedNodeIds: <String>{'screen_chat'},
      ),
      config: ToolRuntimeConfig(
        callTimeout: const Duration(seconds: 1),
        confirmationTimeout: const Duration(milliseconds: 200),
      ),
    );

    final model = _FakeNode(
      id: 'model',
      type: 'model',
      outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
    );
    final chat = _FakeNode(
      id: 'screen_chat',
      type: 'screen_chat',
      inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
      outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
      supportedEvents: const <String>{
        EventKinds.confirmationRequired,
        EventKinds.toolStatus,
        EventKinds.toolResult,
      },
    );
    final context = _FakeNode(
      id: 'context_builder',
      type: 'context_builder',
      inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
      supportedEvents: const <String>{
        EventKinds.toolStatus,
        EventKinds.toolResult,
        EventKinds.confirmationRequired,
        EventKinds.taskCompleted,
        EventKinds.taskFailed,
      },
    );
    final tools = NodeToolCaller(id: 'tool_caller1', runtime: runtime);
    final kinds = <String, NodeKindDescriptor>{
      'model': _descriptor(model),
      'screen_chat': _descriptor(chat),
      'context_builder': _descriptor(context),
      'tool_caller': _descriptor(tools),
    };
    final loaded = loadGraphFromJson5(graphSource, kinds: kinds);
    expect(loaded.report.errors, isEmpty);
    final graph = loaded.graph!;
    final nodes = <String, Node>{
      'model': model,
      'screen_chat': chat,
      'context_builder': context,
      'tool_caller1': tools,
    };
    final router = RouterImpl(
      graph: graph,
      nodeProvider: (id) => nodes[id]!,
      toolRuntime: runtime,
    );
    addTearDown(() {
      tools.dispose();
      runtime.dispose();
      router.closeSession('s1');
    });
    router.openSession('s1');

    // The model's tool.call travels model.event_out -> tool_caller1.event_in.
    router.receive(
      _event(
        src: 'model',
        kind: EventKinds.toolCall,
        correlationId: 'c1',
        payload: <String, Object?>{
          'call_id': 'c1',
          'name': 'echo',
          'arguments': <String, Object?>{'value': 'routed'},
        },
      ),
      fromPort: 'event_out',
    );

    await _waitFor(
      () => chat.received.any(
        (event) => event.kind == EventKinds.confirmationRequired,
      ),
    );
    expect(calls, isEmpty, reason: 'confirmation is required before execution');

    // The screen_chat answers; there is no graph edge for confirmations, so the
    // router must deliver the internal command to the declaring node.
    router.receive(
      _event(
        src: 'screen_chat',
        kind: EventKinds.confirmationResponse,
        correlationId: 'c1',
        payload: <String, Object?>{'call_id': 'c1', 'decision': 'allow'},
      ),
      fromPort: 'event_out',
    );

    await _waitFor(() => calls.isNotEmpty);
    await runtime.waitForQuiescence();
    await router.flush();

    expect(calls, hasLength(1));
    final result = context.received.lastWhere(
      (event) => event.kind == EventKinds.toolResult,
    );
    expect(result.payload?['call_id'], 'c1');
    expect(result.payload?['result'], <String, Object?>{'echo': 'routed'});
  });

  test('a graph without a tool_caller keeps the router-side tool interception', () async {
    const graphSource = '''
{
  nodes: {
    model: { outputs: [] },
    screen_chat: { outputs: [] },
    context_builder: { outputs: [] },
  },
}
''';
    final calls = <ToolCall>[];
    final registry = AiuiRegistryImpl(logChains: false);
    registry.registerTool(
      const ToolSpec(name: 'echo', description: 'Echo'),
      (call) async {
        calls.add(call);
        return <String, Object?>{'ok': true};
      },
    );
    registry.freeze();
    final runtime = ToolRuntime(
      registry: ToolRegistryImpl(catalog: registry),
      taskStore: InMemoryTaskStore(),
      hooks: registry,
      diagnostics: const NullRouterDiagnosticSink(),
    );
    final model = _FakeNode(
      id: 'model',
      type: 'model',
      outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
    );
    final chat = _FakeNode(
      id: 'screen_chat',
      type: 'screen_chat',
      outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
    );
    final context = _FakeNode(
      id: 'context_builder',
      type: 'context_builder',
      inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
      supportedEvents: const <String>{EventKinds.toolResult},
    );
    final kinds = <String, NodeKindDescriptor>{
      'model': _descriptor(model),
      'screen_chat': _descriptor(chat),
      'context_builder': _descriptor(context),
    };
    final loaded = loadGraphFromJson5(graphSource, kinds: kinds);
    expect(loaded.report.errors, isEmpty);
    final nodes = <String, Node>{
      'model': model,
      'screen_chat': chat,
      'context_builder': context,
    };
    final router = RouterImpl(
      graph: loaded.graph!,
      nodeProvider: (id) => nodes[id]!,
      toolRuntime: runtime,
    );
    addTearDown(() {
      runtime.dispose();
      router.closeSession('s1');
    });
    router.openSession('s1');

    router.receive(
      _event(
        src: 'model',
        kind: EventKinds.toolCall,
        correlationId: 'c9',
        payload: <String, Object?>{
          'call_id': 'c9',
          'name': 'echo',
          'arguments': <String, Object?>{},
        },
      ),
      fromPort: 'event_out',
    );
    await _waitFor(() => calls.isNotEmpty);
    await runtime.waitForQuiescence();
    await router.flush();
    expect(context.received.any((e) => e.kind == EventKinds.toolResult), isTrue);
  });
}
