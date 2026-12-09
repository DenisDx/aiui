import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// A producer-declared graph using the `nodes` map and `outputs` (spec_graph
/// §2–§3).
const String _example = '''
{
  nodes: {
    snd:  { type: "sound_device", outputs: ["qwen"] },
    chat: { type: "screen_chat",  outputs: ["qwen"] },
    qwen: { type: "qwen_live_sound_llm",   outputs: ["snd", "chat"] },
  },
}
''';

Map<String, NodeKindDescriptor> _kinds() => <String, NodeKindDescriptor>{
  'sound_device': NodeKindDescriptor(
    type: 'sound_device',
    inputs: <PortSpec>[PortSpec('audio_in', PortType.audio)],
    outputs: <PortSpec>[
      PortSpec('audio_out', PortType.audio),
      PortSpec('event_out', PortType.event),
    ],
    supportedEvents: const <String>{
      'speech.started',
      'speech.stopped',
      'playback.progress',
      'cancel',
    },
  ),
  'screen_chat': NodeKindDescriptor(
    type: 'screen_chat',
    inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
    outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
    supportedEvents: const <String>{
      'text.input',
      'attachment.added',
      'cancel',
      'confirmation.response',
    },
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
    supportedEvents: const <String>{
      'transcript.partial',
      'transcript.final',
      'text.delta',
      'text.final',
      'response.started',
      'response.completed',
      'response.cancelled',
      'tool.call',
    },
  ),
};

GraphLoadResult _load(String source) =>
    loadGraphFromJson5(source, kinds: _kinds(), origin: 'test-graph');

void main() {
  group('graph loading (nodes map + outputs)', () {
    test('the producer-declared example loads with every connection', () {
      final result = _load(_example);
      final report = result.report;
      expect(report.errors, isEmpty, reason: report.errors.join('\n'));
      final graph = result.graph;
      expect(graph, isNotNull);
      expect(graph!.nodes, hasLength(3));
      expect(graph.connections, hasLength(5));
      expect(
        graph.connections.map((link) => '${link.from}=>${link.to}'),
        <String>[
          'snd.audio_out=>qwen.audio_in',
          'snd.event_out=>qwen.event_in',
          'chat.event_out=>qwen.event_in',
          'qwen.audio_out=>snd.audio_in',
          'qwen.event_out=>chat.event_in',
        ],
      );
      expect(graph.connections.map((link) => link.type), <PortType>[
        PortType.audio,
        PortType.event,
        PortType.event,
        PortType.audio,
        PortType.event,
      ]);
    });

    test('type-matching does not connect an output without a matching input', () {
      // `qwen.event_out` has no `event_in` on `sound_device`, and
      // `qwen.audio_out` has no `audio_in` on `screen_chat`; both simply skip.
      final graph = _load(_example).graph!;
      expect(
        graph.connections.map((link) => '${link.from}=>${link.to}'),
        isNot(contains('qwen.event_out=>snd.event_in')),
      );
      expect(
        graph.connections.map((link) => '${link.from}=>${link.to}'),
        isNot(contains('qwen.audio_out=>chat.audio_in')),
      );
    });

    test('multi-connections are stored in the destination input', () {
      final graph = _load(_example).graph!;
      final qwenEventIn = graph.subscriptionsOf('qwen', 'event_in');
      expect(qwenEventIn, hasLength(2));
      expect(
        qwenEventIn,
        containsAll(<GraphPortRef>[
          const GraphPortRef('chat', 'event_out'),
          const GraphPortRef('snd', 'event_out'),
        ]),
      );
      expect(graph.subscriptionsOf('snd', 'audio_in'), <GraphPortRef>[
        const GraphPortRef('qwen', 'audio_out'),
      ]);
      // Every declared input is present, even without connections.
      expect(graph.subscriptions['chat']!['event_in'], <GraphPortRef>[
        const GraphPortRef('qwen', 'event_out'),
      ]);
      expect(graph.subscriptions['qwen']!['audio_in'], hasLength(1));
    });

    test('port and node helpers resolve through descriptors', () {
      final graph = _load(_example).graph!;
      expect(graph.node('qwen')?.type, 'qwen_live_sound_llm');
      expect(graph.node('missing'), isNull);
      expect(
        graph.descriptorOf('qwen')?.input('event_in')?.type,
        PortType.event,
      );
      expect(graph.descriptorOf('missing'), isNull);
      expect(
        GraphPortRef.tryParse('qwen.event_in'),
        const GraphPortRef('qwen', 'event_in'),
      );
      expect(GraphPortRef.tryParse('qwen'), isNull);
      expect(GraphPortRef.tryParse('qwen.a.b'), isNull);
      expect(GraphPortRef.tryParse('.event_in'), isNull);
    });

    test('type defaults to the node id', () {
      final result = _load('{nodes: {qwen_live_sound_llm: {}}}');
      expect(result.report.errors, isEmpty);
      final node = result.graph!.node('qwen_live_sound_llm');
      expect(node, isNotNull);
      expect(node!.type, 'qwen_live_sound_llm');
      expect(node.id, 'qwen_live_sound_llm');
    });

    test('an explicit type may differ from the id', () {
      final result = _load('{nodes: {model: {type: "qwen_live_sound_llm"}}}');
      expect(result.report.errors, isEmpty);
      final node = result.graph!.node('model')!;
      expect(node.id, 'model');
      expect(node.type, 'qwen_live_sound_llm');
    });

    test('enabled: false drops the node from the constructed graph', () {
      final result = _load('''
        {
          nodes: {
            qwen_live_sound_llm: {},
            screen_chat: { enabled: false },
          },
        }
      ''');
      expect(result.report.errors, isEmpty);
      final graph = result.graph!;
      expect(graph.nodes.map((node) => node.id), <String>['qwen_live_sound_llm']);
      expect(graph.node('screen_chat'), isNull);
      expect(graph.subscriptions, isNot(contains('screen_chat')));
    });

    test('connections to a disabled destination are dropped without an error', () {
      final result = _load('''
        {
          nodes: {
            screen_chat: { enabled: false },
            qwen_live_sound_llm: { outputs: ["screen_chat"] },
          },
        }
      ''');
      expect(result.report.errors, isEmpty);
      expect(result.graph!.connections, isEmpty);
    });

    test('tags are carried on the node spec', () {
      final result = _load('''
        {nodes: {qwen_live_sound_llm: {tags: ["aaa", "bbb"]}}}
      ''');
      expect(result.report.errors, isEmpty);
      expect(result.graph!.node('qwen_live_sound_llm')!.tags, <String>['aaa', 'bbb']);
    });

    test('outputs derive fan-out connections by matching port types', () {
      final kinds = <String, NodeKindDescriptor>{
        'source': NodeKindDescriptor(
          type: 'source',
          outputs: <PortSpec>[
            PortSpec('event_out', PortType.event),
            PortSpec('audio_out', PortType.audio),
          ],
        ),
        'sink_a': NodeKindDescriptor(
          type: 'sink_a',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
        ),
        'sink_b': NodeKindDescriptor(
          type: 'sink_b',
          inputs: <PortSpec>[
            PortSpec('audio_in', PortType.audio),
            PortSpec('event_in', PortType.event),
          ],
        ),
      };
      final result = loadGraphFromJson5('''
        {
          nodes: {
            src: { type: "source", outputs: ["a", "b"] },
            a: { type: "sink_a" },
            b: { type: "sink_b" },
          },
        }
      ''', kinds: kinds);
      expect(result.report.errors, isEmpty);
      expect(
        result.graph!.connections.map((link) => '${link.from}=>${link.to}'),
        <String>[
          'src.event_out=>a.event_in',
          'src.event_out=>b.event_in',
          'src.audio_out=>b.audio_in',
        ],
      );
    });

    test('exact duplicate derived connections are collapsed', () {
      final result = _load('''
        {nodes: {snd: {type: "sound_device", outputs: ["qwen", "qwen"]},
                 qwen: {type: "qwen_live_sound_llm"}}}
      ''');
      expect(result.report.errors, isEmpty);
      expect(result.graph!.connections, hasLength(2)); // audio + event
    });

    test('an unknown output target is an error but the graph loads', () {
      final result = _load('''
        {nodes: {qwen: {type: "qwen_live_sound_llm", outputs: ["nope"]}}}
      ''');
      expect(result.graph, isNotNull);
      expect(
        result.report.errors.map((issue) => issue.code),
        contains(GraphIssueCodes.unknownNode),
      );
      expect(result.graph!.connections, isEmpty);
    });

    test('a non-string outputs entry is an error and is skipped', () {
      final result = _load('''
        {nodes: {qwen: {type: "qwen_live_sound_llm", outputs: [5, "snd"]},
                 snd: {type: "sound_device"}}}
      ''');
      expect(result.graph, isNotNull);
      expect(
        result.report.errors.map((issue) => issue.code),
        contains(GraphIssueCodes.invalidStructure),
      );
      // The valid entry still derives the audio connection.
      expect(result.graph!.connections, hasLength(1));
    });

    test('a malformed outputs field is an error', () {
      final result = _load('{nodes: {qwen: {type: "qwen_live_sound_llm", outputs: 5}}}');
      expect(result.graph, isNotNull);
      expect(
        result.report.errors.map((issue) => issue.code),
        contains(GraphIssueCodes.invalidStructure),
      );
    });

    test('a supported_events mismatch is a warning, not an error', () {
      final kinds = <String, NodeKindDescriptor>{
        'source': NodeKindDescriptor(
          type: 'source',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          supportedEvents: const <String>{'alpha', 'beta'},
        ),
        'sink': NodeKindDescriptor(
          type: 'sink',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          supportedEvents: const <String>{'beta'},
        ),
      };
      final result = loadGraphFromJson5(
        '{nodes: {a: {type: "source", outputs: ["b"]}, b: {type: "sink"}}}',
        kinds: kinds,
      );
      expect(result.report.isValid, isTrue);
      final warnings = result.report.warnings;
      expect(warnings, hasLength(1));
      expect(warnings.single.code, GraphIssueCodes.supportedEventsMismatch);
      expect(warnings.single.message, contains('alpha'));
      expect(result.graph!.connections, hasLength(1));
    });

    test('matching supported_events produce no warning', () {
      final kinds = <String, NodeKindDescriptor>{
        'source': NodeKindDescriptor(
          type: 'source',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          supportedEvents: const <String>{'alpha'},
        ),
        'sink': NodeKindDescriptor(
          type: 'sink',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          supportedEvents: const <String>{'alpha', 'beta'},
        ),
      };
      final result = loadGraphFromJson5(
        '{nodes: {a: {type: "source", outputs: ["b"]}, b: {type: "sink"}}}',
        kinds: kinds,
      );
      expect(result.report.warnings, isEmpty);
      expect(result.report.isValid, isTrue);
    });

    test('an empty source supported_events set suppresses the warning', () {
      final kinds = <String, NodeKindDescriptor>{
        'source': NodeKindDescriptor(
          type: 'source',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          supportedEvents: const <String>{},
        ),
        'sink': NodeKindDescriptor(
          type: 'sink',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          supportedEvents: const <String>{'alpha'},
        ),
      };
      final result = loadGraphFromJson5(
        '{nodes: {a: {type: "source", outputs: ["b"]}, b: {type: "sink"}}}',
        kinds: kinds,
      );
      expect(result.report.errors, isEmpty);
      expect(result.report.warnings, isEmpty);
      expect(result.graph!.connections, hasLength(1));
    });

    test('an unknown node type is reported but the graph still loads', () {
      final result = _load('{nodes: {x: {}}}');
      expect(result.graph, isNotNull);
      expect(result.report.isValid, isFalse);
      expect(result.report.errors.single.code, GraphIssueCodes.unknownNodeKind);
      expect(result.graph!.subscriptions, isEmpty);
    });

    test('a non-string or empty type is rejected and the node is skipped', () {
      for (final source in <String>['{nodes: {x: {type: 5}}}', '{nodes: {x: {type: ""}}}']) {
        final result = _load(source);
        expect(result.graph, isNotNull, reason: source);
        expect(
          result.report.errors.single.code,
          GraphIssueCodes.invalidStructure,
          reason: source,
        );
        expect(result.graph!.nodes, isEmpty, reason: source);
      }
    });

    test('invalid JSON5 is a clear error with no graph', () {
      final result = _load('{ nodes: { }');
      expect(result.graph, isNull);
      expect(result.report.isValid, isFalse);
      expect(result.report.errors.single.code, GraphIssueCodes.invalidJson5);
      expect(result.report.errors.single.message, contains('Cannot parse'));
    });

    test('a non-map nodes root is fatal', () {
      for (final source in <String>[
        '[1, 2]',
        '{links: []}',
        '{nodes: 5}',
        '{nodes: []}',
      ]) {
        final result = _load(source);
        expect(result.graph, isNull, reason: source);
        expect(
          result.report.errors.single.code,
          GraphIssueCodes.invalidStructure,
          reason: source,
        );
      }
    });

    test('an empty or dotted node key is rejected', () {
      final result = _load('{nodes: {"": {}, "a.b": {}}}');
      expect(result.graph, isNotNull);
      expect(
        result.report.errors.map((issue) => issue.code),
        everyElement(GraphIssueCodes.invalidStructure),
      );
      expect(result.graph!.nodes, isEmpty);
    });

    test('a non-map node entry is rejected and skipped', () {
      final result = _load('{nodes: {qwen_live_sound_llm: 5, sound_device: {}}}');
      expect(result.graph, isNotNull);
      expect(
        result.report.errors.single.code,
        GraphIssueCodes.invalidStructure,
      );
      expect(result.graph!.nodes.map((node) => node.id), <String>['sound_device']);
    });

    test('malformed tags are errors', () {
      final result = _load('{nodes: {qwen_live_sound_llm: {tags: [1, "ok"]}}}');
      expect(result.graph, isNotNull);
      expect(
        result.report.errors.single.code,
        GraphIssueCodes.invalidStructure,
      );
      expect(result.graph!.node('qwen_live_sound_llm')!.tags, <String>['ok']);
    });

    test('JSON5 comments and trailing commas are accepted', () {
      final result = _load('''
        {
          // Wiring for the voice loop.
          nodes: {
            qwen_live_sound_llm: {
              outputs: ["sound_device"],
            },
            sound_device: {},
          },
        }
      ''');
      expect(result.report.errors, isEmpty);
      expect(result.graph!.connections, hasLength(1));
    });
  });

  group('node type descriptors', () {
    test('reject empty or dotted type names', () {
      expect(() => NodeKindDescriptor(type: ''), throwsArgumentError);
      expect(() => NodeKindDescriptor(type: 'a.b'), throwsArgumentError);
    });

    test('reject invalid or duplicate port names per direction', () {
      expect(
        () => NodeKindDescriptor(
          type: 'k',
          inputs: <PortSpec>[
            PortSpec('in', PortType.audio),
            PortSpec('in', PortType.event),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => NodeKindDescriptor(
          type: 'k',
          outputs: <PortSpec>[
            PortSpec('out', PortType.audio),
            PortSpec('out', PortType.audio),
          ],
        ),
        throwsArgumentError,
      );
      expect(() => PortSpec('a.b', PortType.audio), throwsArgumentError);
      expect(() => PortSpec('', PortType.audio), throwsArgumentError);
    });

    test('the same name may be an input and an output', () {
      final descriptor = NodeKindDescriptor(
        type: 'k',
        inputs: <PortSpec>[PortSpec('stream', PortType.audio)],
        outputs: <PortSpec>[PortSpec('stream', PortType.audio)],
      );
      expect(descriptor.input('stream'), isNotNull);
      expect(descriptor.output('stream'), isNotNull);
    });

    test('GraphNodeSpec carries id, type, enabled and tags', () {
      const spec = GraphNodeSpec(
        id: 'model',
        type: 'qwen_live_sound_llm',
        enabled: false,
        tags: <String>['x'],
      );
      expect(spec.id, 'model');
      expect(spec.type, 'qwen_live_sound_llm');
      expect(spec.enabled, isFalse);
      expect(spec.tags, <String>['x']);

      const defaulted = GraphNodeSpec(id: 'sound_device');
      expect(defaulted.type, 'sound_device');
      expect(defaulted.enabled, isTrue);
      expect(defaulted.tags, isEmpty);
    });
  });
}
