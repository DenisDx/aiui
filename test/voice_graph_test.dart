/// Loads and validates the shipped voice graph against the real node classes.
library;

import 'dart:io';

import 'package:aiui/app/bootstrap.dart';
import 'package:aiui/nodes/aiuisrv1_node.dart';
import 'package:aiui/nodes/local_chat_node.dart';
import 'package:aiui/nodes/local_sound_node.dart';
import 'package:aiui/nodes/qwen/qwen_config.dart';
import 'package:aiui/nodes/qwen/qwen_initial_context.dart';
import 'package:aiui/nodes/qwenaudio_node.dart';
import 'package:aiui/settings/app_config_runtime.dart';
import 'package:aiui/tools/secrets.dart';
import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:flutter_test/flutter_test.dart';

import 'local_sound_fakes.dart' show FakePlatformAudioBackend;

Map<String, NodeKindDescriptor> _kindDescriptors() =>
    <String, NodeKindDescriptor>{
      'local_sound': _descriptor(
        LocalSoundNode(id: 'probe_sound', backend: FakePlatformAudioBackend()),
      ),
      'qwenaudio': _descriptor(
        QwenAudioNode(
          id: 'probe_qwen',
          config: QwenConfig(workspaceId: 'probe-workspace'),
          secrets: const EmptySecretsProvider(),
          contextProvider: (_) async => const QwenInitialContextSnapshot(),
        ),
      ),
      'local_chat': _descriptor(LocalChatNode(id: 'probe_chat')),
      'aiuisrv1': _descriptor(Aiuisrv1Node(id: 'probe_server')),
    };

NodeKindDescriptor _descriptor(Node node) => NodeKindDescriptor(
  kind: node.kind,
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
      <String>[for (final node in graph.nodes) '${node.id}:${node.kind}'],
      <String>[
        'local_sound:local_sound',
        'qwenaudio:qwenaudio',
        'local_chat:local_chat',
      ],
    );

    // The exact wiring: microphone/model audio plus the comment/command edges.
    expect(
      <String>[
        for (final link in graph.connections) '${link.from} -> ${link.to}',
      ],
      <String>[
        'local_sound.audio_out -> qwenaudio.audio_in',
        'qwenaudio.audio_out -> local_sound.audio_in',
        'qwenaudio.event_out -> local_chat.event_in',
        'local_chat.event_out -> qwenaudio.event_in',
      ],
    );
    expect(graph.connections.map((link) => link.type), <PortType>[
      PortType.audio,
      PortType.audio,
      PortType.event,
      PortType.event,
    ]);

    // `supported_events` is a single set per node kind in Stage 1: the
    // `local_chat` set describes what it displays, so the reverse edge warns.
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
    expect(kinds['local_sound']!.inputs.map((port) => port.name), <String>[
      'audio_in',
    ]);
    expect(kinds['local_sound']!.outputs.map((port) => port.name), <String>[
      'audio_out',
      'event_out',
    ]);
    expect(kinds['qwenaudio']!.inputs.map((port) => port.name), <String>[
      'audio_in',
      'event_in',
    ]);
    expect(kinds['qwenaudio']!.outputs.map((port) => port.name), <String>[
      'audio_out',
      'event_out',
    ]);
    expect(kinds['local_chat']!.inputs.map((port) => port.name), <String>[
      'event_in',
    ]);
    expect(kinds['local_chat']!.outputs.map((port) => port.name), <String>[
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
  });
}
