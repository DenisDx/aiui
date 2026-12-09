/// Graph model of aiui (SPEC 6.2).
library;

import 'package:aiui_sdk/aiui_sdk.dart';

/// Severity of a graph validation issue.
enum GraphIssueSeverity {
  /// The graph is not usable as loaded.
  error,

  /// The connection is accepted but deserves attention.
  warning,
}

/// Stable codes of graph validation issues.
abstract final class GraphIssueCodes {
  /// The source is not valid JSON5.
  static const String invalidJson5 = 'invalid_json5';

  /// The document structure does not match the graph schema.
  static const String invalidStructure = 'invalid_structure';

  /// Two nodes share an id.
  static const String duplicateNodeId = 'duplicate_node_id';

  /// A link does not have the `node.port` form.
  static const String invalidLink = 'invalid_link';

  /// A link names a node that is not declared.
  static const String unknownNode = 'unknown_node';

  /// A node kind has no registered descriptor.
  static const String unknownNodeKind = 'unknown_node_kind';

  /// A link names a port the node kind does not declare.
  static const String unknownPort = 'unknown_port';

  /// The connected ports carry different base types.
  static const String typeMismatch = 'type_mismatch';

  /// The destination does not declare all events the source declares.
  static const String supportedEventsMismatch = 'supported_events_mismatch';
}

/// One finding of graph validation.
final class GraphIssue {
  /// Creates a validation issue.
  const GraphIssue({
    required this.severity,
    required this.code,
    required this.message,
    this.nodeId,
    this.port,
    this.link,
  });

  /// Error or warning.
  final GraphIssueSeverity severity;

  /// Stable issue code from [GraphIssueCodes].
  final String code;

  /// Human-readable description.
  final String message;

  /// Node the issue belongs to, when applicable.
  final String? nodeId;

  /// Port the issue belongs to, when applicable.
  final String? port;

  /// Link (`from -> to`) the issue belongs to, when applicable.
  final String? link;

  @override
  String toString() => '${severity.name} $code: $message';
}

/// Structured result of graph validation: errors and warnings.
final class GraphValidationReport {
  /// Creates a report from [issues]; the order is preserved.
  GraphValidationReport(Iterable<GraphIssue> issues)
    : issues = List<GraphIssue>.unmodifiable(issues);

  /// All issues in discovery order.
  final List<GraphIssue> issues;

  /// Error-level issues.
  List<GraphIssue> get errors => issues
      .where((issue) => issue.severity == GraphIssueSeverity.error)
      .toList(growable: false);

  /// Warning-level issues.
  List<GraphIssue> get warnings => issues
      .where((issue) => issue.severity == GraphIssueSeverity.warning)
      .toList(growable: false);

  /// Whether the graph may be used (it has no errors).
  bool get isValid =>
      !issues.any((issue) => issue.severity == GraphIssueSeverity.error);

  /// Whether at least one warning was collected.
  bool get hasWarnings =>
      issues.any((issue) => issue.severity == GraphIssueSeverity.warning);
}

/// One end of a link in the `node.port` form.
final class GraphPortRef {
  /// Creates a reference to [port] of [nodeId].
  const GraphPortRef(this.nodeId, this.port)
    : assert(nodeId.length > 0),
      assert(port.length > 0);

  /// Parses `node.port`; returns `null` when the text is not of that form.
  ///
  /// Node ids and port names cannot contain a dot, so exactly one dot is
  /// required.
  static GraphPortRef? tryParse(String text) {
    final index = text.indexOf('.');
    if (index <= 0 || index == text.length - 1) return null;
    final nodeId = text.substring(0, index);
    final port = text.substring(index + 1);
    if (port.contains('.')) return null;
    return GraphPortRef(nodeId, port);
  }

  /// Node id.
  final String nodeId;

  /// Port name.
  final String port;

  /// Text form used in the graph: `node.port`.
  String get qualifiedName => '$nodeId.$port';

  @override
  bool operator ==(Object other) =>
      other is GraphPortRef && other.nodeId == nodeId && other.port == port;

  @override
  int get hashCode => Object.hash(nodeId, port);

  @override
  String toString() => qualifiedName;
}

/// A node declaration of the graph.
final class GraphNodeSpec {
  /// Creates a node declaration.
  ///
  /// [type] defaults to [id] (spec_graph §2.1), [enabled] to `true` and
  /// [tags] to an empty list, matching the graph document defaults.
  const GraphNodeSpec({
    required this.id,
    String? type,
    this.enabled = true,
    this.tags = const <String>[],
  }) : type = type ?? id;

  /// Node id, unique within the graph.
  final String id;

  /// Node type resolved through the registered type descriptors.
  ///
  /// Equals [id] when the declaration omits `type` (spec_graph §2.1).
  final String type;

  /// Whether the node is part of the running graph (default `true`).
  ///
  /// A disabled node keeps its settings but is not instantiated (spec_graph
  /// §2.2, §3).
  final bool enabled;

  /// Optional identification tags (reserved for future use).
  final List<String> tags;
}

/// One validated connection between an output and an input.
final class GraphConnection {
  /// Creates a connection carrying [type] data.
  const GraphConnection({
    required this.from,
    required this.to,
    required this.type,
  });

  /// Source output.
  final GraphPortRef from;

  /// Destination input.
  final GraphPortRef to;

  /// Base data type of both ports.
  final PortType type;
}

/// Declared ports and events of one node type.
///
/// Until the node factory is registered (SPEC 15 step 3), the graph is
/// validated structurally against these descriptors. Construction validates
/// the type and port names in every build mode: names are non-empty and
/// dot-free, and port names are unique within each direction.
final class NodeKindDescriptor {
  /// Creates a descriptor for [type].
  ///
  /// Throws [ArgumentError] when [type] is empty or contains a dot, or when a
  /// port name is invalid or duplicated within its direction.
  NodeKindDescriptor({
    required this.type,
    List<PortSpec> inputs = const <PortSpec>[],
    List<PortSpec> outputs = const <PortSpec>[],
    Set<String> supportedEvents = const <String>{},
  }) : inputs = List<PortSpec>.unmodifiable(inputs),
       outputs = List<PortSpec>.unmodifiable(outputs),
       supportedEvents = Set<String>.unmodifiable(supportedEvents) {
    if (type.isEmpty || type.contains('.')) {
      throw ArgumentError.value(
        type,
        'type',
        'node type must be non-empty and dot-free',
      );
    }
    _validatePorts(inputs, 'input', type);
    _validatePorts(outputs, 'output', type);
  }

  /// Node type, for example `sound_device`.
  final String type;

  /// Declared inputs.
  final List<PortSpec> inputs;

  /// Declared outputs.
  final List<PortSpec> outputs;

  /// Events the node understands and processes (SPEC 5).
  final Set<String> supportedEvents;

  /// Returns the input named [name], or `null`.
  PortSpec? input(String name) {
    for (final port in inputs) {
      if (port.name == name) return port;
    }
    return null;
  }

  /// Returns the output named [name], or `null`.
  PortSpec? output(String name) {
    for (final port in outputs) {
      if (port.name == name) return port;
    }
    return null;
  }
}

/// A loaded graph with resolved connections and input subscriptions.
final class Graph {
  /// Creates an immutable graph.
  Graph({
    required List<GraphNodeSpec> nodes,
    required List<GraphConnection> connections,
    required Map<String, NodeKindDescriptor> kinds,
    required Map<String, Map<String, List<GraphPortRef>>> subscriptions,
  }) : nodes = List<GraphNodeSpec>.unmodifiable(nodes),
       connections = List<GraphConnection>.unmodifiable(connections),
       kinds = Map<String, NodeKindDescriptor>.unmodifiable(kinds),
       subscriptions =
           Map<String, Map<String, List<GraphPortRef>>>.unmodifiable({
             for (final node in subscriptions.entries)
               node.key: Map<String, List<GraphPortRef>>.unmodifiable({
                 for (final port in node.value.entries)
                   port.key: List<GraphPortRef>.unmodifiable(port.value),
               }),
           });

  /// Nodes in declaration order.
  final List<GraphNodeSpec> nodes;

  /// Validated connections in declaration order. Invalid links are absent.
  final List<GraphConnection> connections;

  /// Type descriptors used for validation, keyed by the node type string.
  final Map<String, NodeKindDescriptor> kinds;

  /// Subscriptions stored in the inputs: node -> input port -> outputs.
  ///
  /// Every declared input of a known node type is present, with an empty list
  /// when nothing is connected.
  final Map<String, Map<String, List<GraphPortRef>>> subscriptions;

  /// Returns the node with [id], or `null`.
  GraphNodeSpec? node(String id) {
    for (final node in nodes) {
      if (node.id == id) return node;
    }
    return null;
  }

  /// Returns the descriptor of [nodeId], or `null` for an unknown node.
  NodeKindDescriptor? descriptorOf(String nodeId) {
    final spec = node(nodeId);
    if (spec == null) return null;
    return kinds[spec.type];
  }

  /// Returns the outputs feeding [inputPort] of [nodeId].
  List<GraphPortRef> subscriptionsOf(String nodeId, String inputPort) =>
      subscriptions[nodeId]?[inputPort] ?? const <GraphPortRef>[];
}

/// Result of loading a graph.
final class GraphLoadResult {
  /// Creates a load result; [graph] is `null` when loading failed fatally.
  const GraphLoadResult({required this.report, this.graph});

  /// Structured errors and warnings.
  final GraphValidationReport report;

  /// The loaded graph, or `null` when the structure could not be read.
  final Graph? graph;
}

/// Rejects invalid or duplicate port names of one direction.
void _validatePorts(List<PortSpec> ports, String direction, String type) {
  final seen = <String>{};
  for (final port in ports) {
    final name = port.name;
    if (name.isEmpty || name.contains('.')) {
      throw ArgumentError.value(
        name,
        'ports',
        'node type "$type" $direction port names must be non-empty and '
            'dot-free',
      );
    }
    if (!seen.add(name)) {
      throw ArgumentError(
        'node type "$type" declares duplicate $direction port "$name"',
      );
    }
  }
}
