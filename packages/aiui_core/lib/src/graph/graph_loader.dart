/// Loading and validation of the aiui graph from JSON5 (SPEC 6.2).
library;

import 'package:aiset_core/aiset_core.dart' show Json5SourceException, parse;

import 'package:aiui_sdk/aiui_sdk.dart';

import 'graph.dart';

/// Loads a graph from [source] and validates its links against [kinds].
///
/// The document model is `nodes: [{id, kind}]` and
/// `links: [{from: "node.port", to: "node.port"}]`. Validation rules:
///
/// * unknown node kinds, nodes and ports are errors;
/// * a link whose ports have different base types is rejected;
/// * `supported_events` mismatches are warnings only (SPEC 5, SPEC 6.1): a
///   link warns when the source declares event kinds that the destination does
///   not declare, and an empty source set is not compared;
/// * every input accepts many connections; subscriptions are stored in the
///   inputs, so an input holds the list of outputs it listens to;
/// * exact duplicate links (the same `from` and `to`) are collapsed to their
///   first occurrence; distinct fan-in and fan-out connections are preserved.
///
/// Fatal structure errors (invalid JSON5, malformed root, duplicate node ids)
/// return a result with a `null` graph. Referential and connection errors keep
/// the parsable graph, drop the invalid link and fail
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
        'The graph root must be an object with `nodes` and `links`',
      ),
    );
    return _failed(issues);
  }
  final rootMap = _asMap(root);

  final nodesValue = rootMap['nodes'];
  if (nodesValue is! List) {
    issues.add(
      _error(
        GraphIssueCodes.invalidStructure,
        '`nodes` must be a list of {id, kind} objects',
      ),
    );
    return _failed(issues);
  }
  final linksValue = rootMap['links'] ?? const <Object?>[];
  if (linksValue is! List) {
    issues.add(
      _error(GraphIssueCodes.invalidStructure, '`links` must be a list'),
    );
    return _failed(issues);
  }

  final nodes = <GraphNodeSpec>[];
  final byId = <String, GraphNodeSpec>{};
  for (var index = 0; index < nodesValue.length; index++) {
    final entry = nodesValue[index];
    if (entry is! Map) {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes[$index] must be an object with string `id` and `kind`',
        ),
      );
      continue;
    }
    final map = _asMap(entry);
    final id = map['id'];
    final kind = map['kind'];
    if (id is! String || id.isEmpty || id.contains('.')) {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes[$index].id must be a non-empty string without a dot',
        ),
      );
      continue;
    }
    if (kind is! String || kind.isEmpty) {
      issues.add(
        _error(
          GraphIssueCodes.invalidStructure,
          'nodes[$index].kind must be a non-empty string',
          nodeId: id,
        ),
      );
      continue;
    }
    if (byId.containsKey(id)) {
      issues.add(
        _error(
          GraphIssueCodes.duplicateNodeId,
          'Duplicate node id "$id"',
          nodeId: id,
        ),
      );
      return _failed(issues);
    }
    final node = GraphNodeSpec(id: id, kind: kind);
    nodes.add(node);
    byId[id] = node;
    if (!kinds.containsKey(kind)) {
      issues.add(
        _error(
          GraphIssueCodes.unknownNodeKind,
          'Node "$id" has unknown kind "$kind"',
          nodeId: id,
        ),
      );
    }
  }

  final subscriptions = <String, Map<String, List<GraphPortRef>>>{};
  for (final node in nodes) {
    final descriptor = kinds[node.kind];
    if (descriptor == null) continue;
    subscriptions[node.id] = <String, List<GraphPortRef>>{
      for (final port in descriptor.inputs) port.name: <GraphPortRef>[],
    };
  }

  final connections = <GraphConnection>[];
  // Structural identity of a link: two distinct links can share one display
  // string (`from -> to`) when identifiers contain arrows.
  final seenLinks = <(GraphPortRef, GraphPortRef)>{};
  for (var index = 0; index < linksValue.length; index++) {
    final entry = linksValue[index];
    if (entry is! Map) {
      issues.add(
        _error(
          GraphIssueCodes.invalidLink,
          'links[$index] must be an object with string `from` and `to`',
        ),
      );
      continue;
    }
    final map = _asMap(entry);
    final fromText = map['from'];
    final toText = map['to'];
    if (fromText is! String || toText is! String) {
      issues.add(
        _error(
          GraphIssueCodes.invalidLink,
          'links[$index] needs string `from` and `to`',
        ),
      );
      continue;
    }
    final link = '$fromText -> $toText';
    final from = GraphPortRef.tryParse(fromText);
    final to = GraphPortRef.tryParse(toText);
    if (from == null || to == null) {
      issues.add(
        _error(
          GraphIssueCodes.invalidLink,
          'Link "$link" must use the `node.port` form',
          link: link,
        ),
      );
      continue;
    }
    // Exact duplicates are one connection; distinct fan-in/fan-out is kept.
    if (!seenLinks.add((from, to))) {
      continue;
    }

    final sourceNode = byId[from.nodeId];
    if (sourceNode == null) {
      issues.add(
        _error(
          GraphIssueCodes.unknownNode,
          'Link "$link" starts at an unknown node "${from.nodeId}"',
          link: link,
        ),
      );
      continue;
    }
    final destinationNode = byId[to.nodeId];
    if (destinationNode == null) {
      issues.add(
        _error(
          GraphIssueCodes.unknownNode,
          'Link "$link" ends at an unknown node "${to.nodeId}"',
          link: link,
        ),
      );
      continue;
    }

    final sourceDescriptor = kinds[sourceNode.kind];
    final destinationDescriptor = kinds[destinationNode.kind];
    if (sourceDescriptor == null || destinationDescriptor == null) {
      // The unknown node kind was already reported.
      continue;
    }

    final sourcePort = sourceDescriptor.output(from.port);
    if (sourcePort == null) {
      issues.add(
        _error(
          GraphIssueCodes.unknownPort,
          'Node kind "${sourceNode.kind}" has no output "${from.port}"',
          nodeId: sourceNode.id,
          port: from.port,
          link: link,
        ),
      );
      continue;
    }
    final destinationPort = destinationDescriptor.input(to.port);
    if (destinationPort == null) {
      issues.add(
        _error(
          GraphIssueCodes.unknownPort,
          'Node kind "${destinationNode.kind}" has no input "${to.port}"',
          nodeId: destinationNode.id,
          port: to.port,
          link: link,
        ),
      );
      continue;
    }
    if (sourcePort.type != destinationPort.type) {
      issues.add(
        _error(
          GraphIssueCodes.typeMismatch,
          'Link "$link" connects ${sourcePort.type.wireName} to '
          '${destinationPort.type.wireName}; the connection is rejected',
          link: link,
        ),
      );
      continue;
    }

    connections.add(GraphConnection(from: from, to: to, type: sourcePort.type));
    subscriptions[to.nodeId]![to.port]!.add(from);

    if (sourcePort.type == PortType.event) {
      final missing = sourceDescriptor.supportedEvents.difference(
        destinationDescriptor.supportedEvents,
      );
      if (missing.isNotEmpty) {
        final names = missing.toList()..sort();
        issues.add(
          _warning(
            GraphIssueCodes.supportedEventsMismatch,
            'Node "${destinationNode.id}" does not declare event(s) '
            '${names.join(', ')} emitted by "${sourceNode.id}"',
            nodeId: destinationNode.id,
            link: link,
          ),
        );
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
