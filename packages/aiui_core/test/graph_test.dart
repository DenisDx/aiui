import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';
import 'package:test/test.dart';

/// The graph example of SPEC 6.2.
const String _specExample = '''
{
  nodes: [
    { id: "snd",  kind: "local_sound" },
    { id: "chat", kind: "local_chat" },
    { id: "qwen", kind: "qwenaudio" }
  ],
  links: [
    { from: "snd.audio_out",  to: "qwen.audio_in" },
    { from: "qwen.audio_out", to: "snd.audio_in"  },
    { from: "chat.event_out", to: "qwen.event_in" },
    { from: "qwen.event_out", to: "chat.event_in" },
    { from: "snd.event_out",  to: "qwen.event_in" }
  ]
}
''';

Map<String, NodeKindDescriptor> _kinds() => <String, NodeKindDescriptor>{
  'local_sound': NodeKindDescriptor(
    kind: 'local_sound',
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
  'local_chat': NodeKindDescriptor(
    kind: 'local_chat',
    inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
    outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
    supportedEvents: const <String>{
      'text.input',
      'attachment.added',
      'cancel',
      'confirmation.response',
    },
  ),
  'qwenaudio': NodeKindDescriptor(
    kind: 'qwenaudio',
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
  group('graph loading', () {
    test('the SPEC 6.2 example loads with every link accepted', () {
      final result = _load(_specExample);
      final report = result.report;
      expect(report.errors, isEmpty, reason: report.errors.join('\n'));
      final graph = result.graph;
      expect(graph, isNotNull);
      expect(graph!.nodes, hasLength(3));
      expect(graph.connections, hasLength(5));
      expect(
        graph.connections.map((link) => '${link.from}=>${link.to}'),
        containsAll(<String>[
          'snd.audio_out=>qwen.audio_in',
          'qwen.audio_out=>snd.audio_in',
          'chat.event_out=>qwen.event_in',
          'qwen.event_out=>chat.event_in',
          'snd.event_out=>qwen.event_in',
        ]),
      );
    });

    test('multi-connections are stored in the destination input', () {
      final graph = _load(_specExample).graph!;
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
      final graph = _load(_specExample).graph!;
      expect(graph.node('qwen')?.kind, 'qwenaudio');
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

    test('a port type mismatch rejects the connection', () {
      final result = _load('''
        {
          nodes: [{id: "chat", kind: "local_chat"}, {id: "qwen", kind: "qwenaudio"}],
          links: [{from: "chat.event_out", to: "qwen.audio_in"}],
        }
      ''');
      final report = result.report;
      expect(report.isValid, isFalse);
      expect(
        report.errors.map((issue) => issue.code),
        contains(GraphIssueCodes.typeMismatch),
      );
      expect(result.graph!.connections, isEmpty);
      expect(result.graph!.subscriptionsOf('qwen', 'audio_in'), isEmpty);
    });

    test('a supported_events mismatch is a warning, not an error', () {
      final kinds = <String, NodeKindDescriptor>{
        'source': NodeKindDescriptor(
          kind: 'source',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          supportedEvents: const <String>{'alpha', 'beta'},
        ),
        'sink': NodeKindDescriptor(
          kind: 'sink',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          supportedEvents: const <String>{'beta'},
        ),
      };
      final result = loadGraphFromJson5(
        '{nodes: [{id: "a", kind: "source"}, {id: "b", kind: "sink"}], '
        'links: [{from: "a.event_out", to: "b.event_in"}]}',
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
          kind: 'source',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          supportedEvents: const <String>{'alpha'},
        ),
        'sink': NodeKindDescriptor(
          kind: 'sink',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          supportedEvents: const <String>{'alpha', 'beta'},
        ),
      };
      final result = loadGraphFromJson5(
        '{nodes: [{id: "a", kind: "source"}, {id: "b", kind: "sink"}], '
        'links: [{from: "a.event_out", to: "b.event_in"}]}',
        kinds: kinds,
      );
      expect(result.report.warnings, isEmpty);
      expect(result.report.isValid, isTrue);
    });

    test('invalid JSON5 is a clear error with no graph', () {
      final result = _load('{ nodes: [ }');
      expect(result.graph, isNull);
      expect(result.report.isValid, isFalse);
      expect(result.report.errors.single.code, GraphIssueCodes.invalidJson5);
      expect(result.report.errors.single.message, contains('Cannot parse'));
    });

    test('a duplicate node id is fatal', () {
      final result = _load('''
        {
          nodes: [{id: "x", kind: "local_sound"}, {id: "x", kind: "local_sound"}],
          links: [],
        }
      ''');
      expect(result.graph, isNull);
      expect(
        result.report.errors.map((issue) => issue.code),
        contains(GraphIssueCodes.duplicateNodeId),
      );
    });

    test('unknown nodes and ports are errors and reject the link', () {
      final unknownNode = _load('''
        {
          nodes: [{id: "qwen", kind: "qwenaudio"}],
          links: [{from: "nope.audio_out", to: "qwen.audio_in"}],
        }
      ''');
      expect(
        unknownNode.report.errors.map((issue) => issue.code),
        contains(GraphIssueCodes.unknownNode),
      );
      expect(unknownNode.graph!.connections, isEmpty);

      final unknownPort = _load('''
        {
          nodes: [{id: "qwen", kind: "qwenaudio"}],
          links: [{from: "qwen.audio_out", to: "qwen.audio_missing"}],
        }
      ''');
      expect(
        unknownPort.report.errors.map((issue) => issue.code),
        contains(GraphIssueCodes.unknownPort),
      );
      expect(unknownPort.graph!.connections, isEmpty);
    });

    test('an unknown node kind is reported but the graph still loads', () {
      final result = _load('''
        {
          nodes: [{id: "x", kind: "not_registered"}],
          links: [],
        }
      ''');
      expect(result.graph, isNotNull);
      expect(result.report.isValid, isFalse);
      expect(result.report.errors.single.code, GraphIssueCodes.unknownNodeKind);
      expect(result.graph!.subscriptions, isEmpty);
    });

    test('a malformed link is an error', () {
      final result = _load('''
        {
          nodes: [{id: "qwen", kind: "qwenaudio"}],
          links: [{from: "qwen", to: "qwen.audio_in"}],
        }
      ''');
      expect(result.graph, isNotNull);
      expect(result.report.errors.single.code, GraphIssueCodes.invalidLink);
      expect(result.graph!.connections, isEmpty);
    });

    test('the graph may omit links', () {
      final result = _load('{nodes: [{id: "qwen", kind: "qwenaudio"}]}');
      expect(result.report.errors, isEmpty);
      expect(result.graph!.connections, isEmpty);
      expect(result.graph!.subscriptionsOf('qwen', 'audio_in'), isEmpty);
      expect(result.graph!.subscriptionsOf('qwen', 'event_in'), isEmpty);
    });

    test('JSON5 comments and trailing commas are accepted', () {
      final result = _load('''
        {
          // Wiring for the voice loop.
          nodes: [
            { id: "snd", kind: "local_sound" },
            { id: "qwen", kind: "qwenaudio" },
          ],
          links: [
            { from: "snd.audio_out", to: "qwen.audio_in" },
          ],
        }
      ''');
      expect(result.report.errors, isEmpty);
      expect(result.graph!.connections, hasLength(1));
    });

    test('exact duplicate links collapse to the first occurrence', () {
      final result = _load('''
        {
          nodes: [{id: "snd", kind: "local_sound"}, {id: "qwen", kind: "qwenaudio"}],
          links: [
            { from: "snd.audio_out", to: "qwen.audio_in" },
            { from: "snd.audio_out", to: "qwen.audio_in" },
          ],
        }
      ''');
      expect(result.report.errors, isEmpty);
      expect(result.report.warnings, isEmpty);
      expect(result.graph!.connections, hasLength(1));
      expect(result.graph!.subscriptionsOf('qwen', 'audio_in'), <GraphPortRef>[
        const GraphPortRef('snd', 'audio_out'),
      ]);
    });

    test('links whose identifiers contain arrows are distinct', () {
      final kinds = <String, NodeKindDescriptor>{
        'relay': NodeKindDescriptor(
          kind: 'relay',
          inputs: <PortSpec>[PortSpec('b', PortType.event)],
          outputs: <PortSpec>[
            PortSpec('p1', PortType.event),
            PortSpec('p1 -> n2', PortType.event),
          ],
        ),
      };
      final result = loadGraphFromJson5('''
        {
          nodes: [
            { id: "n1", kind: "relay" },
            { id: "a", kind: "relay" },
            { id: "n2 -> a", kind: "relay" },
          ],
          links: [
            { from: "n1.p1 -> n2", to: "a.b" },
            { from: "n1.p1", to: "n2 -> a.b" },
          ],
        }
      ''', kinds: kinds);
      expect(result.report.errors, isEmpty);
      expect(result.graph!.connections, hasLength(2));
      final first = result.graph!.connections[0];
      expect(first.from, const GraphPortRef('n1', 'p1 -> n2'));
      expect(first.to, const GraphPortRef('a', 'b'));
      final second = result.graph!.connections[1];
      expect(second.from, const GraphPortRef('n1', 'p1'));
      expect(second.to, const GraphPortRef('n2 -> a', 'b'));
      expect(result.graph!.subscriptionsOf('a', 'b'), <GraphPortRef>[
        const GraphPortRef('n1', 'p1 -> n2'),
      ]);
      expect(result.graph!.subscriptionsOf('n2 -> a', 'b'), <GraphPortRef>[
        const GraphPortRef('n1', 'p1'),
      ]);
    });

    test('one output to many inputs (fan-out) is preserved', () {
      final kinds = <String, NodeKindDescriptor>{
        'source': NodeKindDescriptor(
          kind: 'source',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
        ),
        'sink_a': NodeKindDescriptor(
          kind: 'sink_a',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
        ),
        'sink_b': NodeKindDescriptor(
          kind: 'sink_b',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
        ),
      };
      final result = loadGraphFromJson5(
        '{nodes: [{id: "a", kind: "source"}, {id: "b", kind: "sink_a"}, '
        '{id: "c", kind: "sink_b"}], links: ['
        '{from: "a.event_out", to: "b.event_in"}, '
        '{from: "a.event_out", to: "c.event_in"}]}',
        kinds: kinds,
      );
      expect(result.report.errors, isEmpty);
      expect(result.graph!.connections, hasLength(2));
      expect(result.graph!.subscriptionsOf('b', 'event_in'), <GraphPortRef>[
        const GraphPortRef('a', 'event_out'),
      ]);
      expect(result.graph!.subscriptionsOf('c', 'event_in'), <GraphPortRef>[
        const GraphPortRef('a', 'event_out'),
      ]);
    });

    test('an empty source supported_events set suppresses the warning', () {
      final kinds = <String, NodeKindDescriptor>{
        'source': NodeKindDescriptor(
          kind: 'source',
          outputs: <PortSpec>[PortSpec('event_out', PortType.event)],
          supportedEvents: const <String>{},
        ),
        'sink': NodeKindDescriptor(
          kind: 'sink',
          inputs: <PortSpec>[PortSpec('event_in', PortType.event)],
          supportedEvents: const <String>{'alpha'},
        ),
      };
      final result = loadGraphFromJson5(
        '{nodes: [{id: "a", kind: "source"}, {id: "b", kind: "sink"}], '
        'links: [{from: "a.event_out", to: "b.event_in"}]}',
        kinds: kinds,
      );
      expect(result.report.errors, isEmpty);
      expect(result.report.warnings, isEmpty);
      expect(result.graph!.connections, hasLength(1));
    });

    test('malformed structures are fatal or partial as documented', () {
      for (final source in <String>[
        '[1, 2]',
        '{links: []}',
        '{nodes: 5}',
        '{nodes: [{id: "qwen", kind: "qwenaudio"}], links: 5}',
      ]) {
        final result = _load(source);
        expect(result.graph, isNull, reason: source);
        expect(
          result.report.errors.single.code,
          GraphIssueCodes.invalidStructure,
          reason: source,
        );
      }

      final badNode = _load(
        '{nodes: ["qwen", {id: "qwen", kind: "qwenaudio"}], links: []}',
      );
      expect(badNode.graph, isNotNull);
      expect(
        badNode.report.errors.single.code,
        GraphIssueCodes.invalidStructure,
      );
      expect(badNode.graph!.nodes, hasLength(1));

      final badLink = _load(
        '{nodes: [{id: "qwen", kind: "qwenaudio"}], links: [5]}',
      );
      expect(badLink.graph, isNotNull);
      expect(badLink.report.errors.single.code, GraphIssueCodes.invalidLink);
      expect(badLink.graph!.connections, isEmpty);
    });
  });

  group('node kind descriptors', () {
    test('reject empty or dotted kind names', () {
      expect(() => NodeKindDescriptor(kind: ''), throwsArgumentError);
      expect(() => NodeKindDescriptor(kind: 'a.b'), throwsArgumentError);
    });

    test('reject invalid or duplicate port names per direction', () {
      expect(
        () => NodeKindDescriptor(
          kind: 'k',
          inputs: <PortSpec>[
            PortSpec('in', PortType.audio),
            PortSpec('in', PortType.event),
          ],
        ),
        throwsArgumentError,
      );
      expect(
        () => NodeKindDescriptor(
          kind: 'k',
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
        kind: 'k',
        inputs: <PortSpec>[PortSpec('stream', PortType.audio)],
        outputs: <PortSpec>[PortSpec('stream', PortType.audio)],
      );
      expect(descriptor.input('stream'), isNotNull);
      expect(descriptor.output('stream'), isNotNull);
    });
  });
}
