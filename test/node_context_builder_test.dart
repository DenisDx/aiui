/// Tests for the `context_builder` graph node (spec_graph §4.3).
library;

import 'package:aiui/nodes/node_context_builder.dart';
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

EventPacket _event({
  required String sid,
  required String src,
  required String kind,
  int epoch = 0,
  int seq = 1,
  Map<String, Object?>? payload,
}) => EventPacket(
  sid: sid,
  ttl: 16,
  epoch: epoch,
  seq: seq,
  ts: 1000,
  src: src,
  kind: kind,
  payload: payload,
);

void main() {
  test('contextFor builds once per session and emits context.build once', () async {
    var builds = 0;
    final node = NodeContextBuilder(
      id: 'context_builder',
      source: (sid, epoch) async {
        builds++;
        return ContextResult(system: 'system-$sid', systemInstructions: 'sys');
      },
      clock: () => 42,
    );
    final host = _CapturingHost();
    node.bindHost(host);

    final first = await node.contextFor('s1', epoch: 3);
    final second = await node.contextFor('s1');

    expect(identical(first, second), isTrue);
    expect(builds, 1);
    expect(host.events, hasLength(1));
    final emitted = host.events.single;
    expect(emitted.kind, contextBuildEventKind);
    expect(emitted.src, 'context_builder');
    expect(emitted.epoch, 3);
    expect(emitted.ts, 42);
    expect(emitted.payload?['session_id'], 's1');
    expect(emitted.payload?['system'], 'system-s1');
  });

  test('concurrent contextFor callers share one build', () async {
    var builds = 0;
    final node = NodeContextBuilder(
      id: 'context_builder',
      source: (sid, epoch) async {
        builds++;
        await Future<void>.delayed(const Duration(milliseconds: 5));
        return ContextResult(system: 's', systemInstructions: 's');
      },
    );
    final results = await Future.wait(<Future<ContextResult?>>[
      node.contextFor('s1'),
      node.contextFor('s1'),
      node.contextFor('s1'),
    ]);
    expect(builds, 1);
    expect(results.every((result) => identical(result, results.first)), isTrue);
  });

  test('separates tool_caller results from screen_chat history', () async {
    final node = NodeContextBuilder(
      id: 'context_builder',
      source: (_, _) async => null,
      sourceType: (nodeId) => switch (nodeId) {
        'screen_chat' => 'screen_chat',
        'tool_caller1' => 'tool_caller',
        _ => null,
      },
    );
    final session = RouterSession(sid: 's1', dedupCacheSize: 8);

    await node.onPacket(
      _event(
        sid: 's1',
        src: 'screen_chat',
        kind: EventKinds.textFinal,
        payload: <String, Object?>{'text': 'hello'},
      ),
      session,
    );
    await node.onPacket(
      _event(
        sid: 's1',
        src: 'tool_caller1',
        kind: EventKinds.toolResult,
        payload: <String, Object?>{'call_id': 'c1'},
      ),
      session,
    );
    await node.onPacket(
      _event(
        sid: 's1',
        src: 'tool_caller1',
        kind: EventKinds.taskCompleted,
        payload: <String, Object?>{'task_id': 't1'},
      ),
      session,
    );

    expect(node.historyFor('s1').map((event) => event.kind), <String>[
      EventKinds.textFinal,
    ]);
    expect(
      node.toolUpdatesFor('s1').map((event) => event.kind),
      <String>[EventKinds.toolResult, EventKinds.taskCompleted],
    );
    expect(node.historyFor('unknown'), isEmpty);
  });

  test('recorded history and tool updates are merged into the next build', () async {
    var builds = 0;
    final node = NodeContextBuilder(
      id: 'context_builder',
      source: (sid, epoch) async {
        builds++;
        return ContextResult(system: 's', systemInstructions: 's');
      },
      sourceType: (nodeId) => switch (nodeId) {
        'screen_chat' => 'screen_chat',
        'tool_caller1' => 'tool_caller',
        _ => null,
      },
    );
    final host = _CapturingHost();
    node.bindHost(host);
    final session = RouterSession(sid: 's1', dedupCacheSize: 8);

    final first = await node.contextFor('s1');
    expect(first!.history, isEmpty);

    await node.onPacket(
      _event(
        sid: 's1',
        src: 'screen_chat',
        kind: EventKinds.textFinal,
        payload: <String, Object?>{'text': 'hi'},
      ),
      session,
    );
    await node.onPacket(
      _event(
        sid: 's1',
        src: 'tool_caller1',
        kind: EventKinds.toolResult,
        payload: <String, Object?>{'call_id': 'c1'},
      ),
      session,
    );

    final second = await node.contextFor('s1');
    expect(builds, 2);
    expect(second!.history, hasLength(1));
    expect(second.extra['tool_updates'], hasLength(1));
    // The build event is emitted once; later builds update the cached result.
    expect(host.events, hasLength(1));
  });

  test('a failed build is recorded and retried on the next request', () async {
    var attempts = 0;
    final node = NodeContextBuilder(
      id: 'context_builder',
      source: (_, _) async {
        attempts++;
        if (attempts == 1) throw StateError('boom');
        return ContextResult(system: 'ok', systemInstructions: 'ok');
      },
    );

    await expectLater(node.contextFor('s1'), throwsStateError);
    expect(node.contextErrorFor('s1'), isA<StateError>());

    final result = await node.contextFor('s1');
    expect(result?.system, 'ok');
    expect(attempts, 2);
    expect(node.contextErrorFor('s1'), isNull);
  });
}
