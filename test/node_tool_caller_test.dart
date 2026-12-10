/// Tests for the `tool_caller` graph node (spec_graph §4.4).
library;

import 'package:aiui/nodes/node_tool_caller.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

final class _CapturingHost implements NodeHost {
  final List<EventPacket> events = <EventPacket>[];

  @override
  void emit(Packet packet, {String? fromPort}) {
    if (packet is EventPacket) events.add(packet);
  }
}

final class _Harness {
  _Harness({
    required this.node,
    required this.runtime,
    required this.host,
    required this.session,
    required this.calls,
  });

  final NodeToolCaller node;
  final ToolRuntime runtime;
  final _CapturingHost host;
  final RouterSession session;
  final List<ToolCall> calls;
}

_Harness _build({ToolConfirmationPolicy confirmation = ToolConfirmationPolicy.none}) {
  final calls = <ToolCall>[];
  final registry = AiuiRegistryImpl(logChains: false);
  registry.registerTool(
    ToolSpec(
      name: 'echo',
      description: 'Echo the call arguments',
      confirmation: confirmation,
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
      trustedNodeIds: <String>{'ui'},
    ),
    config: ToolRuntimeConfig(
      callTimeout: const Duration(seconds: 1),
      confirmationTimeout: const Duration(milliseconds: 100),
    ),
  );
  final node = NodeToolCaller(id: 'tool_caller1', runtime: runtime);
  final host = _CapturingHost();
  node.bindHost(host);
  return _Harness(
    node: node,
    runtime: runtime,
    host: host,
    session: RouterSession(sid: 's1', dedupCacheSize: 16),
    calls: calls,
  );
}

EventPacket _event({
  required String src,
  required String kind,
  Map<String, Object?>? payload,
  String? correlationId,
}) => EventPacket(
  sid: 's1',
  ttl: 16,
  epoch: 0,
  seq: 1,
  ts: 1000,
  src: src,
  kind: kind,
  payload: payload,
  correlationId: correlationId,
);

Future<void> _waitFor(
  bool Function() condition, {
  int attempts = 100,
}) async {
  for (var attempt = 0; attempt < attempts; attempt++) {
    if (condition()) return;
    await Future<void>.delayed(const Duration(milliseconds: 2));
  }
  fail('condition was not met in time');
}

void main() {
  test('a tool.call runs the runtime pipeline and emits tool.result', () async {
    final harness = _build();
    addTearDown(harness.node.dispose);
    addTearDown(harness.runtime.dispose);

    await harness.node.onPacket(
      _event(
        src: 'qwen_live_sound_llm',
        kind: EventKinds.toolCall,
        correlationId: 'call-1',
        payload: <String, Object?>{
          'call_id': 'call-1',
          'name': 'echo',
          'arguments': <String, Object?>{'value': 'hi'},
        },
      ),
      harness.session,
    );
    await harness.runtime.waitForQuiescence();

    expect(harness.calls, hasLength(1));
    expect(harness.calls.single.name, 'echo');
    final results = harness.host.events
        .where((event) => event.kind == EventKinds.toolResult)
        .toList();
    expect(results, isNotEmpty);
    expect(results.last.payload?['call_id'], 'call-1');
    expect(results.last.payload?['result'], <String, Object?>{'echo': 'hi'});
    expect(harness.host.events.any((e) => e.kind == EventKinds.toolStatus), isTrue);
  });

  test('a confirmation.response for a started call executes it once', () async {
    final harness = _build(confirmation: ToolConfirmationPolicy.required);
    addTearDown(harness.node.dispose);
    addTearDown(harness.runtime.dispose);

    await harness.node.onPacket(
      _event(
        src: 'qwen_live_sound_llm',
        kind: EventKinds.toolCall,
        correlationId: 'call-2',
        payload: <String, Object?>{
          'call_id': 'call-2',
          'name': 'echo',
          'arguments': <String, Object?>{'value': 'approved'},
        },
      ),
      harness.session,
    );
    await _waitFor(
      () => harness.host.events.any(
        (event) => event.kind == EventKinds.confirmationRequired,
      ),
    );
    expect(harness.calls, isEmpty);

    await harness.node.onPacket(
      _event(
        src: 'ui',
        kind: EventKinds.confirmationResponse,
        correlationId: 'call-2',
        payload: <String, Object?>{'call_id': 'call-2', 'decision': 'allow'},
      ),
      harness.session,
    );
    await harness.runtime.waitForQuiescence();

    expect(harness.calls, hasLength(1));
    final result = harness.host.events.lastWhere(
      (event) => event.kind == EventKinds.toolResult,
    );
    expect(result.payload?['call_id'], 'call-2');
    expect(result.payload?['result'], <String, Object?>{'echo': 'approved'});
  });

  test('a rejected confirmation never executes the call', () async {
    final harness = _build(confirmation: ToolConfirmationPolicy.required);
    addTearDown(harness.node.dispose);
    addTearDown(harness.runtime.dispose);

    await harness.node.onPacket(
      _event(
        src: 'qwen_live_sound_llm',
        kind: EventKinds.toolCall,
        correlationId: 'call-3',
        payload: <String, Object?>{
          'call_id': 'call-3',
          'name': 'echo',
          'arguments': <String, Object?>{'value': 'no'},
        },
      ),
      harness.session,
    );
    await _waitFor(
      () => harness.host.events.any(
        (event) => event.kind == EventKinds.confirmationRequired,
      ),
    );
    await harness.node.onPacket(
      _event(
        src: 'ui',
        kind: EventKinds.confirmationResponse,
        correlationId: 'call-3',
        payload: <String, Object?>{'call_id': 'call-3', 'decision': 'reject'},
      ),
      harness.session,
    );
    await harness.runtime.waitForQuiescence();

    expect(harness.calls, isEmpty);
    final result = harness.host.events.lastWhere(
      (event) => event.kind == EventKinds.toolResult,
    );
    expect(result.payload?['error'], isNotNull);
  });

  test('dispose removes the runtime sink', () async {
    final harness = _build();
    harness.node.dispose();
    await harness.runtime.handleToolCall(
      harness.session,
      _event(
        src: 'qwen_live_sound_llm',
        kind: EventKinds.toolCall,
        correlationId: 'call-4',
        payload: <String, Object?>{
          'call_id': 'call-4',
          'name': 'echo',
          'arguments': <String, Object?>{'value': 'late'},
        },
      ),
    );
    await harness.runtime.waitForQuiescence();
    expect(harness.calls, hasLength(1));
    expect(
      harness.host.events.where((e) => e.kind == EventKinds.toolResult),
      isEmpty,
    );
    harness.runtime.dispose();
  });
}
