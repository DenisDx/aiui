/// Base contract of a graph node (SPEC 6.1).
library;

import 'packet.dart';

/// A connection type of a node port.
///
/// The wire and graph representation is the [wireName] text (`audio` or
/// `event`); see SPEC 6.1.
enum PortType {
  /// A stream of sound frames (SPEC 4.2).
  audio('audio'),

  /// Textual and structured JSON data (SPEC 4.3).
  event('event');

  const PortType(this.wireName);

  /// Text form used in the graph and in connection rules.
  final String wireName;

  /// Returns the port type for [name], or `null` when it is not a base type.
  static PortType? fromWireName(String name) {
    for (final type in values) {
      if (type.wireName == name) return type;
    }
    return null;
  }
}

/// Declaration of one node input or output.
///
/// Every input accepts many connections and every output may feed many
/// listeners (SPEC 1.5 decision 1); there is no per-port multiplicity flag.
///
/// Construction validates the name in every build mode (not only asserts):
/// names are non-empty and dot-free because graph links use ``node.port``.
/// The validated constructor is a factory, so instances are not `const`.
final class PortSpec {
  const PortSpec._(this.name, this.type, {this.tag});

  /// Creates a port with a [name], a base [type] and an optional [tag].
  ///
  /// Throws [ArgumentError] when [name] is empty or contains a dot.
  factory PortSpec(String name, PortType type, {String? tag}) {
    if (name.isEmpty) {
      throw ArgumentError.value(name, 'name', 'port name must not be empty');
    }
    if (name.contains('.')) {
      throw ArgumentError.value(
        name,
        'name',
        'port names must not contain a dot (graph links use node.port)',
      );
    }
    return PortSpec._(name, type, tag: tag);
  }

  /// Port name, unique within its direction for a node kind.
  final String name;

  /// Base data type carried by the port.
  final PortType type;

  /// Free-form tag used to distinguish variants of the same type.
  final String? tag;

  @override
  bool operator ==(Object other) =>
      other is PortSpec &&
      other.name == name &&
      other.type == type &&
      other.tag == tag;

  @override
  int get hashCode => Object.hash(name, type, tag);

  @override
  String toString() => 'PortSpec($name, ${type.wireName}, tag: $tag)';
}

/// Reference to the settings branch that configures a node.
///
/// Construction validates the path in every build mode; the validated
/// constructor is a factory, so instances are not `const`.
final class SettingsRef {
  const SettingsRef._(this.path);

  /// Creates a reference to the settings branch at [path].
  ///
  /// Throws [ArgumentError] when [path] is empty.
  factory SettingsRef(String path) {
    if (path.isEmpty) {
      throw ArgumentError.value(
        path,
        'path',
        'settings path must not be empty',
      );
    }
    return SettingsRef._(path);
  }

  /// Configuration path of the branch, for example `nodes.qwen_live_sound_llm`.
  final String path;

  @override
  bool operator ==(Object other) => other is SettingsRef && other.path == path;

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => 'SettingsRef($path)';
}

/// Where a node executes.
enum ExecutionLocation {
  /// In the application process.
  local,

  /// On a remote service.
  remote,

  /// Split between the application and a remote service.
  hybrid,
}

/// Declaration of what a node can do (SPEC 6.1).
///
/// A service name is not a capability: distinct functions are separate
/// capabilities, and a missing capability is never compensated by another
/// function of the same provider. Empty sets (and a null [maxDuration]) mean
/// the capability is undeclared.
final class NodeCapabilities {
  /// Creates a capability declaration.
  const NodeCapabilities({
    this.audioCodecs = const <String>{},
    this.sampleRates = const <int>{},
    this.channels = const <int>{},
    this.languages = const <String>{},
    this.streamingInput = false,
    this.streamingOutput = false,
    this.incrementalOutput = false,
    this.promptSupport = false,
    this.timestamps = false,
    this.cancellation = false,
    this.location = ExecutionLocation.local,
    this.resultTypes = const <String>{},
    this.maxDuration,
  });

  /// Accepted codec names (`pcm_s16le`, `opus`, ...).
  final Set<String> audioCodecs;

  /// Accepted sample rates in hertz.
  final Set<int> sampleRates;

  /// Accepted channel counts.
  final Set<int> channels;

  /// Supported language tags; empty means undeclared.
  final Set<String> languages;

  /// The node consumes a stream while it is being produced.
  final bool streamingInput;

  /// The node produces a stream while it is being produced.
  final bool streamingOutput;

  /// The node emits partial results before the final one.
  final bool incrementalOutput;

  /// The node accepts a user prompt or instructions.
  final bool promptSupport;

  /// The node reports timestamps for its results.
  final bool timestamps;

  /// The node supports cancellation of a running operation.
  final bool cancellation;

  /// Where the work happens.
  final ExecutionLocation location;

  /// Result types produced by the node.
  final Set<String> resultTypes;

  /// Maximum duration of one operation, when bounded.
  final Duration? maxDuration;
}

/// What happens to a new packet when an input queue is full (SPEC 6.1).
enum QueueOverflowPolicy {
  /// Drop the oldest queued packet and enqueue the new one.
  dropOldest,

  /// Drop the new packet.
  dropNewest,

  /// Reject the new packet with an error.
  reject,
}

/// Retry policy of a node operation (SPEC 6.1).
///
/// Construction validates its bounds in every build mode (not only asserts);
/// the validated constructor is a factory, so instances are not `const`.
final class RetryPolicy {
  const RetryPolicy._({
    required this.maxAttempts,
    required this.initialDelay,
    required this.backoffFactor,
  });

  /// Creates a retry policy.
  ///
  /// Throws [ArgumentError] when [maxAttempts] is below 1 or
  /// [backoffFactor] is below 1.
  factory RetryPolicy({
    int maxAttempts = 1,
    Duration initialDelay = Duration.zero,
    double backoffFactor = 1.0,
  }) {
    if (maxAttempts < 1) {
      throw ArgumentError.value(
        maxAttempts,
        'maxAttempts',
        'maxAttempts must be at least 1',
      );
    }
    if (!(backoffFactor >= 1.0)) {
      throw ArgumentError.value(
        backoffFactor,
        'backoffFactor',
        'backoffFactor must be at least 1',
      );
    }
    return RetryPolicy._(
      maxAttempts: maxAttempts,
      initialDelay: initialDelay,
      backoffFactor: backoffFactor,
    );
  }

  /// No retries.
  static const RetryPolicy none = RetryPolicy._(
    maxAttempts: 1,
    initialDelay: Duration.zero,
    backoffFactor: 1.0,
  );

  /// Total attempts, the first one included.
  final int maxAttempts;

  /// Delay before the second attempt.
  final Duration initialDelay;

  /// Multiplier applied to the delay after every attempt.
  final double backoffFactor;

  /// Whether a failed operation may be attempted again.
  bool get retries => maxAttempts > 1;
}

/// Execution properties of a node input (SPEC 6.1).
///
/// Unbounded queues are forbidden: [queueSize] is always positive, so an
/// overloaded analysis branch cannot delay capture, AEC or playback.
///
/// Construction validates [queueSize] in every build mode (not only asserts);
/// the validated constructor is a factory, so instances are not `const`.
final class NodeExecution {
  const NodeExecution._({
    required this.required,
    required this.timeout,
    required this.queueSize,
    required this.overflowPolicy,
    required this.retry,
    required this.fallbackNodeId,
  });

  /// Creates the execution properties of one input.
  ///
  /// Throws [ArgumentError] when [queueSize] is not positive.
  factory NodeExecution({
    bool required = false,
    Duration? timeout,
    int queueSize = 16,
    QueueOverflowPolicy overflowPolicy = QueueOverflowPolicy.dropOldest,
    RetryPolicy retry = RetryPolicy.none,
    String? fallbackNodeId,
  }) {
    if (queueSize <= 0) {
      throw ArgumentError.value(
        queueSize,
        'queueSize',
        'unbounded queues are forbidden (SPEC 6.1)',
      );
    }
    return NodeExecution._(
      required: required,
      timeout: timeout,
      queueSize: queueSize,
      overflowPolicy: overflowPolicy,
      retry: retry,
      fallbackNodeId: fallbackNodeId,
    );
  }

  /// Whether a failure of this node is a session error.
  ///
  /// An optional node never blocks a required route.
  final bool required;

  /// Timeout of one operation, when bounded.
  final Duration? timeout;

  /// Bounded input queue size.
  final int queueSize;

  /// What happens to a packet when the queue is full.
  final QueueOverflowPolicy overflowPolicy;

  /// Retry policy of the node operation.
  final RetryPolicy retry;

  /// Node id used when the operation cannot be completed.
  final String? fallbackNodeId;
}

/// Minimal session handle passed to [Node.onPacket].
///
/// The full session (context, tools, queue) is implemented by the router in
/// SPEC 15 step 2; the node contract only needs the session identity and the
/// current response generation.
abstract interface class SessionHandle {
  /// Session id; equals the packet `sid`.
  String get sid;

  /// Current response generation used for stale-packet checks.
  int get epoch;
}

/// Output-emission seam of a router-backed node (SPEC 6.1, SPEC 17.2).
///
/// A [HostedNode] receives one host from the router and emits packets through
/// it; the node never calls the router or knows its internals. The host stamps
/// the node's own [Node.id] as `src`, so a packet built by the node can never
/// impersonate another graph source, then validates and queues it through the
/// same ingress path as any incoming packet.
abstract interface class NodeHost {
  /// Routes [packet] as output [fromPort] of the bound node.
  ///
  /// The host replaces the packet source with the bound node's id and hands it
  /// to the router ingress, which applies the regular checks (schema,
  /// session, epoch, `ttl`, deduplication) and bounded delivery. [fromPort]
  /// names the declared output; when omitted, routing follows the packet's
  /// base type (Stage 1 nodes declare one output per type). An invalid port is
  /// rejected by the router, exactly as for an external packet.
  void emit(Packet packet, {String? fromPort});
}

/// The common ancestor of every graph object (SPEC 6.1).
///
/// Nodes describe their ports, the events they understand, their settings
/// branch and capabilities, and handle packets asynchronously. The core
/// creates implementations through the node factory (SPEC 15 step 3).
abstract interface class Node {
  /// Node id, unique within a graph.
  String get id;

  /// Node type, for example `sound_device` (spec_graph §2.1).
  String get type;

  /// Declared inputs.
  List<PortSpec> get inputs;

  /// Declared outputs.
  List<PortSpec> get outputs;

  /// Events the node understands and processes (SPEC 5).
  Set<String> get supportedEvents;

  /// Reference to the settings branch of this node.
  SettingsRef get settings;

  /// Declared capabilities.
  NodeCapabilities get capabilities;

  /// Execution properties of the node inputs.
  NodeExecution get execution;

  /// Handles one packet addressed to this node.
  Future<void> onPacket(Packet packet, SessionHandle session);
}

/// A [Node] that emits outbound packets through a router-bound [NodeHost].
///
/// This is an additive capability: [Node] keeps its contract, so existing and
/// external implementers stay valid. A node that implements this interface is
/// detected by the standard router when it provides the node and receives a
/// host through [bindHost] once, before any packet is delivered. A node
/// without this capability cannot emit and is otherwise unaffected.
abstract interface class HostedNode implements Node {
  /// Binds the host that routes this node's outbound packets.
  ///
  /// Called once by the router composition; the node uses [NodeHost.emit]
  /// afterwards. The node must not depend on the router implementation.
  void bindHost(NodeHost host);
}
