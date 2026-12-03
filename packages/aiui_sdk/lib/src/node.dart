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
final class PortSpec {
  /// Creates a port with a [name], a base [type] and an optional [tag].
  const PortSpec(this.name, this.type, {this.tag})
    : assert(name.length > 0, 'port name must not be empty');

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
final class SettingsRef {
  /// Creates a reference to the settings branch at [path].
  const SettingsRef(this.path) : assert(path.length > 0);

  /// Configuration path of the branch, for example `nodes.qwenaudio`.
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
/// function of the same provider. Empty sets mean "not declared".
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

  /// Supported language tags; empty means unrestricted or undeclared.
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
final class RetryPolicy {
  /// Creates a retry policy.
  const RetryPolicy({
    this.maxAttempts = 1,
    this.initialDelay = Duration.zero,
    this.backoffFactor = 1.0,
  }) : assert(maxAttempts >= 1, 'maxAttempts must be at least 1'),
       assert(backoffFactor >= 1.0, 'backoffFactor must be at least 1');

  /// No retries.
  static const RetryPolicy none = RetryPolicy();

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
final class NodeExecution {
  /// Creates the execution properties of one input.
  const NodeExecution({
    this.required = false,
    this.timeout,
    this.queueSize = 16,
    this.overflowPolicy = QueueOverflowPolicy.dropOldest,
    this.retry = RetryPolicy.none,
    this.fallbackNodeId,
  }) : assert(queueSize > 0, 'unbounded queues are forbidden (SPEC 6.1)');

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

/// The common ancestor of every graph object (SPEC 6.1).
///
/// Nodes describe their ports, the events they understand, their settings
/// branch and capabilities, and handle packets asynchronously. The core
/// creates implementations through the node factory (SPEC 15 step 3).
abstract interface class Node {
  /// Node id, unique within a graph.
  String get id;

  /// Node kind, for example `local_sound`.
  String get kind;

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
