/// Loading and validation of the aiui graph from JSON5 (spec_graph §2–§3).
library;

import 'package:aiset_core/aiset_core.dart' show Json5SourceException, parse;

import 'package:aiui_sdk/aiui_sdk.dart';

import 'graph.dart';

/// Loads a graph from [source] and validates its derived links against [kinds].
///
/// The document model is a `nodes` MAP keyed by the node id:
///
/// ```json5
/// {
///   nodes: {
///     sound_device: { outputs: ["model"] },
///     model: { type: "qwen_live_sound_llm", enabled: true, tags: [] },
///   },
/// }
/// ```
///
/// Every node object may carry `type` (defaults to the node id), `enabled`
/// (default `true`), `tags` (default `[]`), `outputs` (default `[]`) and
/// type-specific fields (ignored here). Connections are derived from a
/// producer's [outputs] entries: each output port of the source connects to
/// every input port of the destination whose [PortType] matches (spec_graph
/// §2.3, §3). If the destination has no input of the matching type, that output
/// simply does not connect.
///
/// Validation rules:
///
/// * an unknown node type, a non-map `nodes` root, an empty or dotted node key,
///   a non-string/empty `type` and an `outputs` entry that is not a string or
///   names an unknown node are errors;
/// * `enabled: false` omits the node from the constructed graph; its
///   type-specific settings are preserved by the configuration layer;
/// * type mismatches cannot arise from derived links (ports are matched by
///   type), but an unknown port or a differing base type on a matched pair is
///   still rejected;
/// * `supported_events` mismatches are warnings only (SPEC 5, SPEC 6.1): a
///   link warns when the source declares event kinds that the destination does
///   not declare, and an empty source set is not compared;
/// * every input accepts many connections; subscriptions are stored in the
///   inputs, so an input holds the list of outputs it listens to;
/// * exact duplicate derived connections are collapsed to one.
///
/// Fatal structure errors (invalid JSON5, malformed root or `nodes`, a
/// duplicate id) return a result with a `null` graph. Per-node and connection
/// errors keep the parsable graph, drop the invalid node or connection and fail
/// [GraphValidationReport.isValid].
GraphLoadResult loadGraphFromJson5(
  String source, {
  required Map<String, NodeKindDescriptor> kinds,
  String origin = '<graph>',
}) {
  final issues = <GraphIssue>[];

  Object? root;
  try {
    root = parse(source, origin: origin).storedValue();
  } on Json5SourceException catch (error) {
    issues.add(
      _error(
        GraphIssueCodes.invalidJson5,
        'Cannot parse the graph: ${error.message}',
      ),
    );
    return _failed(issues);
  }

  if (root is! Map) {
    issues.add(
      _error(
        GraphIssueCodes.invalidStructure,
        'The graph root must be an object with a `nodes` map',
      ),
    );
    return _failed(issues);
  }
  final rootMap = _asMap(root);

  final nodesValue = rootMap['nodes'];
  if (nodesValue is! Map) {
    issues.add(
      _error(
        GraphIssueCodes.invalidStructure,
        '`nodes` must be an object keyed by the node id',
      ),
    );
    return _failed(issues);
  }
  final nodesMap = _asMap(nodesValue);

  final declared = <String, GraphNodeSpec>{};
  final outputsById = <String, List<String>>{};
  final nodes = <GraphNodeSpec>[];

  for (final entry in nodesMap.entries) {
    final id = entry.key;
    final entryValue = entry.value;
    if (id.isEmpty || id.contains('.')) {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'A `nodes` key must be a non-empty string without a dot',
        ),
      );
      continue;
    }
    if (entryValue is! Map) {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes["$id"] must be an object',
          nodeId: id,
        ),
      );
      continue;
    }
    if (declared.containsKey(id)) {
      // A JSON5 map cannot normally repeat a key, but the guard keeps the
      // fatal rule explicit.
      issues.add(
        _error(
          GraphIssueCodes.duplicateNodeId,
          'Duplicate node id "$id"',
          nodeId: id,
        ),
      );
      return _failed(issues);
    }
    final map = _asMap(entryValue);

    final typeValue = map['type'];
    final String type;
    if (typeValue == null) {
      // `type` defaults to the node id (spec_graph §2.1).
      type = id;
    } else if (typeValue is String && typeValue.isNotEmpty) {
      type = typeValue;
    } else {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes["$id"].type must be a non-empty string',
          nodeId: id,
        ),
      );
      continue;
    }

    final enabledValue = map['enabled'];
    var enabled = true;
    if (enabledValue is bool) {
      enabled = enabledValue;
    } else if (enabledValue != null) {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes["$id"].enabled must be a boolean',
          nodeId: id,
        ),
      );
    }

    final tags = _parseTags(map['tags'], id, issues);
    final outputs = _parseOutputs(map['outputs'], id, issues);

    final spec = GraphNodeSpec(
      id: id,
      type: type,
      enabled: enabled,
      tags: tags,
    );
    declared[id] = spec;
    outputsById[id] = outputs;
    if (enabled) nodes.add(spec);
    if (!kinds.containsKey(type)) {
      issues.add(
        _error(
          GraphIssueCodes.unknownNodeKind,
          'Node "$id" has unknown type "$type"',
          nodeId: id,
        ),
      );
    }
  }

  final subscriptions = <String, Map<String, List<GraphPortRef>>>{};
  for (final node in nodes) {
    final descriptor = kinds[node.type];
    if (descriptor == null) continue;
    subscriptions[node.id] = <String, List<GraphPortRef>>{
      for (final port in descriptor.inputs) port.name: <GraphPortRef>[],
    };
  }

  final connections = <GraphConnection>[];
  // Structural identity of a derived connection: a duplicate is collapsed.
  final seenLinks = <(GraphPortRef, GraphPortRef)>{};
  for (final source in nodes) {
    final sourceDescriptor = kinds[source.type];
    final targets = outputsById[source.id] ?? const <String>[];
    for (final targetId in targets) {
      final target = declared[targetId];
      if (target == null) {
        issues.add(
          _error(
            GraphIssueCodes.unknownNode,
            'Node "${source.id}" outputs to an unknown node "$targetId"',
            nodeId: source.id,
            link: '${source.id} -> $targetId',
          ),
        );
        continue;
      }
      // A disabled destination is known but is not instantiated; its
      // connections are dropped without an error (spec_graph §2.2, §3).
      if (!target.enabled) continue;
      if (sourceDescriptor == null) continue;
      final targetDescriptor = kinds[target.type];
      if (targetDescriptor == null) continue;

      for (final sourcePort in sourceDescriptor.outputs) {
        for (final targetPort in targetDescriptor.inputs) {
          if (sourcePort.type != targetPort.type) continue;
          final from = GraphPortRef(source.id, sourcePort.name);
          final to = GraphPortRef(target.id, targetPort.name);
          if (!seenLinks.add((from, to))) continue;

          connections.add(
            GraphConnection(from: from, to: to, type: sourcePort.type),
          );
          subscriptions[to.nodeId]![to.port]!.add(from);

          if (sourcePort.type == PortType.event) {
            final missing = sourceDescriptor.supportedEvents.difference(
              targetDescriptor.supportedEvents,
            );
            if (missing.isNotEmpty) {
              final names = missing.toList()..sort();
              issues.add(
                _warning(
                  GraphIssueCodes.supportedEventsMismatch,
                  'Node "${target.id}" does not declare event(s) '
                  '${names.join(', ')} emitted by "${source.id}"',
                  nodeId: target.id,
                  link: '${source.id} -> ${target.id}',
                ),
              );
            }
          }
        }
      }
    }
  }

  return GraphLoadResult(
    report: GraphValidationReport(issues),
    graph: Graph(
      nodes: nodes,
      connections: connections,
      kinds: kinds,
      subscriptions: subscriptions,
    ),
  );
}

/// Parses the optional `tags` list of node [id]; malformed entries are errors.
List<String> _parseTags(Object? value, String id, List<GraphIssue> issues) {
  if (value == null) return const <String>[];
  if (value is! List) {
    issues.add(
      _error(
        GraphIssueCodes.invalidStructure,
        'nodes["$id"].tags must be a list of strings',
        nodeId: id,
      ),
    );
    return const <String>[];
  }
  final tags = <String>[];
  for (var index = 0; index < value.length; index++) {
    final tag = value[index];
    if (tag is String) {
      tags.add(tag);
    } else {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes["$id"].tags[$index] must be a string',
          nodeId: id,
        ),
      );
    }
  }
  return List<String>.unmodifiable(tags);
}

/// Parses the optional `outputs` list of node [id]; malformed entries are
/// errors and are skipped.
List<String> _parseOutputs(Object? value, String id, List<GraphIssue> issues) {
  if (value == null) return const <String>[];
  if (value is! List) {
    issues.add(
      _error(
        GraphIssueCodes.invalidStructure,
        'nodes["$id"].outputs must be a list of node ids',
        nodeId: id,
      ),
    );
    return const <String>[];
  }
  final outputs = <String>[];
  for (var index = 0; index < value.length; index++) {
    final target = value[index];
    if (target is String && target.isNotEmpty) {
      outputs.add(target);
    } else {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes["$id"].outputs[$index] must be a non-empty node id string',
          nodeId: id,
        ),
      );
    }
  }
  return outputs;
}

GraphLoadResult _failed(List<GraphIssue> issues) =>
    GraphLoadResult(report: GraphValidationReport(issues));

Map<String, Object?> _asMap(Object? value) => <String, Object?>{
  for (final entry in (value as Map).entries) '${entry.key}': entry.value,
};

GraphIssue _error(
  String code,
  String message, {
  String? nodeId,
  String? port,
  String? link,
}) => GraphIssue(
  severity: GraphIssueSeverity.error,
  code: code,
  message: message,
  nodeId: nodeId,
  port: port,
  link: link,
);

GraphIssue _warning(
  String code,
  String message, {
  String? nodeId,
  String? port,
  String? link,
}) => GraphIssue(
  severity: GraphIssueSeverity.warning,
  code: code,
  message: message,
  nodeId: nodeId,
  port: port,
  link: link,
);
