/// Loads and validates the shipped voice graph against the real node classes.
library;

import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/nodes/node_aiui_graph.dart';
import 'package:aiui/nodes/node_aiui_live_sound_llm.dart';
import 'package:aiui/nodes/node_context_builder.dart';
import 'package:aiui/nodes/node_screen_chat.dart';
import 'package:aiui/nodes/node_sound_device.dart';
import 'package:aiui/nodes/node_tool_caller.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/node_qwen_live_sound_llm.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'sound_device_fakes.dart' show FakePlatformAudioBackend;

ToolRuntime _probeToolRuntime() {
  final registry = AiuiRegistryImpl(logChains: false)..freeze();
  return ToolRuntime(
    registry: ToolRegistryImpl(catalog: registry),
    taskStore: InMemoryTaskStore(),
    hooks: registry,
    diagnostics: const NullRouterDiagnosticSink(),
  );
}

Map<String, NodeKindDescriptor> _kindDescriptors() =>
    <String, NodeKindDescriptor>{
      'sound_device': _descriptor(
        NodeSoundDevice(id: 'probe_sound', backend: FakePlatformAudioBackend()),
      ),
      'qwen_live_sound_llm': _descriptor(
        NodeQwenLiveSoundLLM(
          id: 'probe_qwen',
          config: QwenConfig(workspaceId: 'probe-workspace'),
          secrets: const EmptySecretsProvider(),
          contextProvider: (_) async => const QwenInitialContextSnapshot(),
        ),
      ),
      'screen_chat': _descriptor(NodeScreenChat(id: 'probe_chat')),
      'aiui_graph': _descriptor(NodeAIUIGraph(id: 'probe_graph')),
      'aiui_live_sound_llm': _descriptor(NodeAIUILiveSoundLLM(id: 'probe_server')),
      'context_builder': _descriptor(
        NodeContextBuilder(
          id: 'probe_context',
          source: (_, _) async => null,
        ),
      ),
      'tool_caller': _descriptor(
        NodeToolCaller(id: 'probe_tools', runtime: _probeToolRuntime()),
      ),
    };

NodeKindDescriptor _descriptor(Node node) => NodeKindDescriptor(
  type: node.type,
  inputs: node.inputs,
  outputs: node.outputs,
  supportedEvents: node.supportedEvents,
);

void main() {
  test('the shipped voice graph loads and validates against the node classes', () {
    final source = File('assets/voice_graph.json5').readAsStringSync();
    final result = loadGraphFromJson5(
      source,
      kinds: _kindDescriptors(),
      origin: 'assets/voice_graph.json5',
    );

    expect(result.report.errors, isEmpty);
    expect(result.graph, isNotNull);
    final graph = result.graph!;

    expect(
      <String>[for (final node in graph.nodes) '${node.id}:${node.type}'],
      <String>[
        'aiui_graph:aiui_graph',
        'sound_device:sound_device',
        'screen_chat:screen_chat',
      ],
    );

    // The producer-declared wiring of the server-full graph: audio and events
    // flow between the terminal nodes through the server graph node.
    expect(
      <String>[
        for (final link in graph.connections) '${link.from} -> ${link.to}',
      ],
      containsAll(<String>[
        'aiui_graph.audio_out -> sound_device.audio_in',
        'aiui_graph.event_out -> screen_chat.event_in',
        'sound_device.audio_out -> aiui_graph.audio_in',
        'screen_chat.event_out -> aiui_graph.event_in',
      ]),
    );

    // `supported_events` is a single set per node kind in Stage 1: the
    // `screen_chat` set describes what it displays, so the reverse edge warns.
    // Only warning-level findings are acceptable.
    expect(
      result.report.warnings,
      everyElement(
        isA<GraphIssue>().having(
          (issue) => issue.code,
          'code',
          GraphIssueCodes.supportedEventsMismatch,
        ),
      ),
    );
  });

  test('the graph uses the declared node ports', () {
    final kinds = _kindDescriptors();
    expect(kinds['sound_device']!.inputs.map((port) => port.name), <String>[
      'audio_in',
    ]);
    expect(kinds['sound_device']!.outputs.map((port) => port.name), <String>[
      'audio_out',
      'event_out',
    ]);
    expect(kinds['qwen_live_sound_llm']!.inputs.map((port) => port.name), <String>[
      'audio_in',
      'event_in',
    ]);
    expect(kinds['qwen_live_sound_llm']!.outputs.map((port) => port.name), <String>[
      'audio_out',
      'event_out',
    ]);
    expect(kinds['screen_chat']!.inputs.map((port) => port.name), <String>[
      'event_in',
    ]);
    expect(kinds['screen_chat']!.outputs.map((port) => port.name), <String>[
      'event_out',
    ]);
    expect(kinds['context_builder']!.inputs.map((port) => port.name), <String>[
      'event_in',
    ]);
    expect(kinds['context_builder']!.outputs.map((port) => port.name), <String>[
      'event_out',
    ]);
    expect(kinds['tool_caller']!.inputs.map((port) => port.name), <String>[
      'event_in',
    ]);
    expect(kinds['tool_caller']!.outputs.map((port) => port.name), <String>[
      'event_out',
    ]);
  });

  testWidgets('bootstrap loads and builds the tracked voice graph asset', (
    tester,
  ) async {
    final runtime = await bootstrapAiui(
      appConfigOptions: const AppConfigBootstrapOptions.memory(),
      locale: 'en',
      taskStore: InMemoryTaskStore(),
      memoryStore: InMemoryMemoryStore(),
      braveToolsEnabled: false,
      qwenConfig: QwenConfig(workspaceId: 'ws-asset'),
    );
    addTearDown(runtime.dispose);

    expect(runtime.voiceGraph, isNotNull);
    expect(runtime.router, isNotNull);
    expect(runtime.voiceGraph!.router, same(runtime.router));
    // The shipped server-full graph is a terminal: model, context and tools
    // live on the server.
    expect(runtime.voiceGraph!.aiuiGraph, isNotNull);
    expect(runtime.voiceGraph!.model, isNull);
    expect(runtime.voiceGraph!.contextBuilder, isNull);
    expect(runtime.voiceGraph!.toolCaller, isNull);
  });
}
