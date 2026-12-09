/// Router integration assertion for `qwen_live_sound_llm` (step-6 integration rule).
///
/// The node is placed in a real router graph: its output reaches a sink through
/// the standard seam with the node's own `src`; a router `cancel` increments the
/// epoch and broadcasts `response.cancelled`, after which the node stops
/// forwarding the cancelled response and the next turn uses the new epoch.
library;

import 'dart:async';
import 'dart:convert';

import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'qwen_fakes.dart';

const String _key = 'router-test-key';

final class _SourceNode implements Node {
  @override
  String get id => 'src';

  @override
  String get type => 'test_src';

  @override
  List<PortSpec> get inputs => const <PortSpec>[];

  @override
  List<PortSpec> get outputs => <PortSpec>[
    PortSpec('audio_out', PortType.audio),
    PortSpec('event_out', PortType.event),
  ];

  @override
  Set<String> get supportedEvents => const <String>{};

  @override
  SettingsRef get settings => SettingsRef('nodes.src');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {}
}

final class _SinkNode implements Node {
  final List<AudioPacket> audio = <AudioPacket>[];
  final List<EventPacket> events = <EventPacket>[];

  @override
  String get id => 'sink';

  @override
  String get type => 'test_sink';

  @override
  List<PortSpec> get inputs => <PortSpec>[
    PortSpec('audio_in', PortType.audio),
    PortSpec('event_in', PortType.event),
  ];

  @override
  List<PortSpec> get outputs => const <PortSpec>[];

  @override
  Set<String> get supportedEvents => const <String>{};

  @override
  SettingsRef get settings => SettingsRef('nodes.sink');

  @override
  NodeCapabilities get capabilities => const NodeCapabilities();

  @override
  NodeExecution get execution => NodeExecution();

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (packet is AudioPacket) audio.add(packet);
    if (packet is EventPacket) events.add(packet);
  }

  List<EventPacket> ofKind(String kind) =>
      events.where((event) => event.kind == kind).toList();
}

Graph _graph() {
  final srcAudio = GraphPortRef('src', 'audio_out');
  final srcEvent = GraphPortRef('src', 'event_out');
  final qwenAudio = GraphPortRef('qwen', 'audio_out');
  final qwenEvent = GraphPortRef('qwen', 'event_out');
  return Graph(
    nodes: const <GraphNodeSpec>[
      GraphNodeSpec(id: 'src', type: 'test_src'),
      GraphNodeSpec(id: 'qwen', type: 'qwen_live_sound_llm'),
      GraphNodeSpec(id: 'sink', type: 'test_sink'),
    ],
    connections: <GraphConnection>[
      GraphConnection(
        from: srcAudio,
        to: GraphPortRef('qwen', 'audio_in'),
        type: PortType.audio,
      ),
      GraphConnection(
        from: srcEvent,
        to: GraphPortRef('qwen', 'event_in'),
        type: PortType.event,
      ),
      GraphConnection(
        from: qwenAudio,
        to: GraphPortRef('sink', 'audio_in'),
        type: PortType.audio,
      ),
      GraphConnection(
        from: qwenEvent,
        to: GraphPortRef('sink', 'event_in'),
        type: PortType.event,
      ),
    ],
    kinds: <String, NodeKindDescriptor>{
      'test_src': NodeKindDescriptor(
        type: 'test_src',
        outputs: <PortSpec>[
          PortSpec('audio_out', PortType.audio),
          PortSpec('event_out', PortType.event),
        ],
      ),
      'qwen_live_sound_llm': NodeKindDescriptor(
        type: 'qwen_live_sound_llm',
        inputs: <PortSpec>[
          PortSpec('audio_in', PortType.audio),
          PortSpec('event_in', PortType.event),
        ],
        outputs: <PortSpec>[
          PortSpec('audio_out', PortType.audio),
          PortSpec('event_out', PortType.event),
        ],
      ),
      'test_sink': NodeKindDescriptor(
        type: 'test_sink',
        inputs: <PortSpec>[
          PortSpec('audio_in', PortType.audio),
          PortSpec('event_in', PortType.event),
        ],
      ),
    },
    subscriptions: <String, Map<String, List<GraphPortRef>>>{
      'src': <String, List<GraphPortRef>>{
        'audio_out': const <GraphPortRef>[],
        'event_out': const <GraphPortRef>[],
      },
      'qwen': <String, List<GraphPortRef>>{
        'audio_in': <GraphPortRef>[srcAudio],
        'event_in': <GraphPortRef>[srcEvent],
      },
      'sink': <String, List<GraphPortRef>>{
        'audio_in': <GraphPortRef>[qwenAudio],
        'event_in': <GraphPortRef>[qwenEvent],
      },
    },
  );
}

AudioPacket _micStart() => const AudioPacket(
  sid: 's1',
  ttl: 8,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'src',
  kind: 'start',
  streamId: 'mic',
  frameTs: 0,
  descriptor: AudioDescriptor(
    streamId: 'mic',
    role: 'mic',
    codec: 'pcm_s16le',
    sampleRate: 16000,
    channels: 1,
    frameMs: 20,
    framing: 'raw',
  ),
);

EventPacket _cancel() => const EventPacket(
  sid: 's1',
  ttl: 8,
  epoch: 0,
  seq: 1,
  ts: 1,
  src: 'src',
  kind: EventKinds.cancel,
  payload: <String, Object?>{'reason': 'user_stop'},
);

void main() {
  test('router cancel stops the node and stamps node output src', () async {
    final server = FakeQwenServer();
    final sink = _SinkNode();
    final timers = ManualQwenTimerScheduler();
    late NodeQwenLiveSoundLLM qwen;
    qwen = NodeQwenLiveSoundLLM(
      id: 'qwen',
      config: QwenConfig(workspaceId: 'ws-123', model: qwenLiveModel),
      secrets: MapSecretsProvider(<String, String>{
        SecretNames.dashscopeApiKey: _key,
      }),
      contextProvider: (_) async => const QwenInitialContextSnapshot(),
      transportFactory: server.create,
      useWebProxy: false,
      timers: timers,
      readyTimeout: const Duration(seconds: 1),
    );
    final router = Router(
      graph: _graph(),
      nodeProvider: (id) => switch (id) {
        'src' => _SourceNode(),
        'qwen' => qwen,
        _ => sink,
      },
    );
    addTearDown(() async {
      await qwen.dispose();
      router.closeSession('s1');
    });
    final session = router.openSession('s1');

    router.receive(_micStart());
    await pumpUntil(
      () => server.transports.isNotEmpty && server.last.sent.isNotEmpty,
    );
    server.last.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await router.flush();

    server.last.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_a1',
      'delta': base64Encode(List<int>.filled(960, 3)),
      'start_ms': 0,
      'end_ms': 20,
    });
    await pumpUntil(() => sink.events.isNotEmpty && sink.audio.length >= 2);

    final started = sink.ofKind(EventKinds.responseStarted).single;
    expect(started.src, 'qwen');
    expect(started.epoch, 1);
    expect(sink.audio.first.src, 'qwen');

    router.receive(_cancel());
    await pumpUntil(() => sink.ofKind(EventKinds.responseCancelled).isNotEmpty);
    final cancelled = sink.ofKind(EventKinds.responseCancelled).single;
    expect(cancelled.src, routerSourceId);
    expect(cancelled.epoch, 2);
    expect(cancelled.payload?['cancelled_epoch'], 1);
    expect(session.epoch, 2);

    final audioBefore = sink.audio.length;
    server.last.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_old',
      'delta': base64Encode(List<int>.filled(960, 4)),
      'start_ms': 20,
      'end_ms': 40,
    });
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(sink.audio.length, audioBefore);

    // A new user utterance clears the cancel suppression; the next model
    // output starts a new response in the router's new epoch.
    server.last.serverSend(<String, Object?>{
      'type': 'session.input_transcript.delta',
      'event_id': 'evt_in',
      'delta': 'again',
      'start_ms': 40,
      'end_ms': 60,
    });
    server.last.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_new',
      'delta': base64Encode(List<int>.filled(960, 5)),
      'start_ms': 60,
      'end_ms': 80,
    });
    await pumpUntil(() => sink.ofKind(EventKinds.responseStarted).length == 2);
    final second = sink.ofKind(EventKinds.responseStarted).last;
    expect(second.epoch, 3);
    expect(second.src, 'qwen');
  });

  test('a tool call executes through ToolRuntime while audio streams, and a '
      'call after cancel is never executed', () async {
    final server = FakeQwenServer();
    final sink = _SinkNode();
    final timers = ManualQwenTimerScheduler();

    final catalog = AiuiRegistryImpl(logChains: false);
    var sideEffects = 0;
    final gate = Completer<void>();
    catalog.registerTool(
      const ToolSpec(
        name: 'side_effect',
        description: 'Performs a side effect',
        mode: ToolMode.execute,
      ),
      (call) async {
        sideEffects++;
        await gate.future;
        return <String, Object?>{'ok': true};
      },
    );
    catalog.freeze();
    final toolRuntime = ToolRuntime(
      registry: ToolRegistryImpl(catalog: catalog),
      taskStore: InMemoryTaskStore(),
      hooks: catalog,
      diagnostics: const NullRouterDiagnosticSink(),
    );

    late NodeQwenLiveSoundLLM qwen;
    qwen = NodeQwenLiveSoundLLM(
      id: 'qwen',
      config: QwenConfig(workspaceId: 'ws-123', model: qwenLiveModel),
      secrets: MapSecretsProvider(<String, String>{
        SecretNames.dashscopeApiKey: _key,
      }),
      contextProvider: (_) async => const QwenInitialContextSnapshot(),
      transportFactory: server.create,
      useWebProxy: false,
      timers: timers,
      readyTimeout: const Duration(seconds: 1),
    );
    final router = Router(
      graph: _graph(),
      nodeProvider: (id) => switch (id) {
        'src' => _SourceNode(),
        'qwen' => qwen,
        _ => sink,
      },
      toolRuntime: toolRuntime,
    );
    addTearDown(() async {
      await qwen.dispose();
      toolRuntime.dispose();
      router.closeSession('s1');
    });
    router.openSession('s1');

    router.receive(_micStart());
    await pumpUntil(
      () => server.transports.isNotEmpty && server.last.sent.isNotEmpty,
    );
    server.last.serverSend(<String, Object?>{
      'type': 'session.updated',
      'event_id': 'evt_updated',
      'session': <String, Object?>{'id': 'sess_1'},
    });
    await router.flush();

    // The response is active before the function call arrives.
    server.last.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_a1',
      'delta': base64Encode(List<int>.filled(960, 3)),
      'start_ms': 0,
      'end_ms': 20,
    });
    await pumpUntil(() => sink.ofKind(EventKinds.responseStarted).isNotEmpty);

    // A real graph -> router -> ToolRuntime round trip: the handler starts
    // and the model audio keeps flowing while it is pending (A-13).
    server.last.serverSend(<String, Object?>{
      'type': 'session.event',
      'event_id': 'evt_call_1',
      'event': <String, Object?>{
        'type': 'response.output_item.added',
        'item': <String, Object?>{
          'type': 'function_call',
          'name': 'side_effect',
          'call_id': 'call_1',
          'arguments': '{}',
        },
      },
    });
    await pumpUntil(() => sideEffects == 1);
    final audioBefore = sink.audio.length;
    server.last.serverSend(<String, Object?>{
      'type': 'session.output_audio.delta',
      'event_id': 'evt_a2',
      'delta': base64Encode(List<int>.filled(960, 4)),
      'start_ms': 20,
      'end_ms': 40,
    });
    await pumpUntil(() => sink.audio.length > audioBefore);

    gate.complete();
    await pumpUntil(
      () => server.last.sentJson.any(
        (frame) =>
            frame['type'] == 'session.item.create' &&
            frame['item'] is Map &&
            (frame['item']! as Map)['type'] == 'function_call_output' &&
            (frame['item']! as Map)['call_id'] == 'call_1',
      ),
    );
    final output = server.last.sentJson.lastWhere(
      (frame) =>
          frame['type'] == 'session.item.create' &&
          frame['item'] is Map &&
          (frame['item']! as Map)['type'] == 'function_call_output',
    );
    expect((output['item']! as Map)['output'], contains('"ok":true'));

    // After the barge-in, a later function call must never reach the tool
    // handler (R6C-02 with the real runtime).
    router.receive(_cancel());
    await pumpUntil(() => sink.ofKind(EventKinds.responseCancelled).isNotEmpty);
    server.last.serverSend(<String, Object?>{
      'type': 'session.event',
      'event_id': 'evt_call_2',
      'event': <String, Object?>{
        'type': 'response.output_item.added',
        'item': <String, Object?>{
          'type': 'function_call',
          'name': 'side_effect',
          'call_id': 'call_2',
          'arguments': '{}',
        },
      },
    });
    await Future<void>.delayed(const Duration(milliseconds: 30));
    expect(sideEffects, 1);
    expect(
      server.last.sentJson.any(
        (frame) =>
            frame['type'] == 'session.item.create' &&
            frame['item'] is Map &&
            (frame['item']! as Map)['call_id'] == 'call_2',
      ),
      isFalse,
    );
  });

  test(
    'response ids captured from post-cancel audio/text reject a late tool call',
    () async {
      final server = FakeQwenServer();
      final sink = _SinkNode();
      final timers = ManualQwenTimerScheduler();

      final catalog = AiuiRegistryImpl(logChains: false);
      var sideEffects = 0;
      catalog.registerTool(
        const ToolSpec(
          name: 'side_effect',
          description: 'Performs a side effect',
          mode: ToolMode.execute,
        ),
        (call) async {
          sideEffects++;
          return <String, Object?>{'ok': true};
        },
      );
      catalog.freeze();
      final toolRuntime = ToolRuntime(
        registry: ToolRegistryImpl(catalog: catalog),
        taskStore: InMemoryTaskStore(),
        hooks: catalog,
        diagnostics: const NullRouterDiagnosticSink(),
      );

      late NodeQwenLiveSoundLLM qwen;
      qwen = NodeQwenLiveSoundLLM(
        id: 'qwen',
        config: QwenConfig(workspaceId: 'ws-123', model: qwenLiveModel),
        secrets: MapSecretsProvider(<String, String>{
          SecretNames.dashscopeApiKey: _key,
        }),
        contextProvider: (_) async => const QwenInitialContextSnapshot(),
        transportFactory: server.create,
        useWebProxy: false,
        timers: timers,
        readyTimeout: const Duration(seconds: 1),
      );
      final router = Router(
        graph: _graph(),
        nodeProvider: (id) => switch (id) {
          'src' => _SourceNode(),
          'qwen' => qwen,
          _ => sink,
        },
        toolRuntime: toolRuntime,
      );
      addTearDown(() async {
        await qwen.dispose();
        toolRuntime.dispose();
        router.closeSession('s1');
      });
      router.openSession('s1');

      router.receive(_micStart());
      await pumpUntil(
        () => server.transports.isNotEmpty && server.last.sent.isNotEmpty,
      );
      server.last.serverSend(<String, Object?>{
        'type': 'session.updated',
        'event_id': 'evt_updated',
        'session': <String, Object?>{'id': 'sess_1'},
      });
      await router.flush();

      Map<String, Object?> audio(String eventId, String responseId) =>
          <String, Object?>{
            'type': 'session.output_audio.delta',
            'event_id': eventId,
            'response_id': responseId,
            'delta': base64Encode(List<int>.filled(960, 3)),
            'start_ms': 0,
            'end_ms': 20,
          };
      Map<String, Object?> functionCall(
        String callId, {
        String? wrapperResponseId,
        String? innerResponseId,
      }) => <String, Object?>{
        'type': 'session.event',
        'event_id': 'evt_$callId',
        'response_id': ?wrapperResponseId,
        'event': <String, Object?>{
          'type': 'response.output_item.added',
          'response_id': ?innerResponseId,
          'item': <String, Object?>{
            'type': 'function_call',
            'name': 'side_effect',
            'call_id': callId,
            'arguments': '{}',
          },
        },
      };

      // An active response with a provider identity.
      server.last.serverSend(audio('evt_a1', 'resp_a'));
      await pumpUntil(() => sink.ofKind(EventKinds.responseStarted).isNotEmpty);

      router.receive(_cancel());
      await pumpUntil(
        () => sink.ofKind(EventKinds.responseCancelled).isNotEmpty,
      );

      // Immediate post-cancel model events carry the cancelled generation's
      // response ids even though every event is suppressed (R6C-02 residual).
      final audioBefore = sink.audio.length;
      server.last.serverSend(audio('evt_a2', 'resp_audio_late'));
      server.last.serverSend(<String, Object?>{
        'type': 'session.output_transcript.delta',
        'event_id': 'evt_t2',
        'response_id': 'resp_text_late',
        'delta': 'stale',
        'start_ms': 0,
        'end_ms': 10,
      });
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(sink.audio.length, audioBefore);

      // A confirmed new user utterance lifts the general suppression.
      server.last.serverSend(<String, Object?>{
        'type': 'session.input_transcript.delta',
        'event_id': 'evt_in',
        'delta': 'again',
        'start_ms': 20,
        'end_ms': 30,
      });
      await pumpUntil(
        () => sink.ofKind(EventKinds.transcriptPartial).isNotEmpty,
      );

      // Wrapper-level id captured from the post-cancel audio; inner-level id
      // captured from the post-cancel text. Both must be rejected.
      server.last.serverSend(
        functionCall('call_late_audio', wrapperResponseId: 'resp_audio_late'),
      );
      server.last.serverSend(
        functionCall('call_late_text', innerResponseId: 'resp_text_late'),
      );
      // A genuinely new response executes normally.
      server.last.serverSend(
        functionCall('call_new', wrapperResponseId: 'resp_new'),
      );
      await pumpUntil(
        () => server.last.sentJson.any(
          (frame) =>
              frame['type'] == 'session.item.create' &&
              frame['item'] is Map &&
              (frame['item']! as Map)['type'] == 'function_call_output' &&
              (frame['item']! as Map)['call_id'] == 'call_new',
        ),
      );
      await Future<void>.delayed(const Duration(milliseconds: 30));

      expect(sideEffects, 1);
      bool hasOutput(String callId) => server.last.sentJson.any(
        (frame) =>
            frame['type'] == 'session.item.create' &&
            frame['item'] is Map &&
            (frame['item']! as Map)['call_id'] == callId,
      );
      expect(hasOutput('call_late_audio'), isFalse);
      expect(hasOutput('call_late_text'), isFalse);
      expect(hasOutput('call_new'), isTrue);
    },
  );
}
