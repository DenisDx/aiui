/// The `tool_caller` graph node (spec_graph §4.4).
///
/// The node receives the model nodes' event output, watches for `tool.call`
/// messages and hands them to the shared [ToolRuntime] pipeline
/// (resolve/validate/hooks/confirmation/execute/result). It also consumes the
/// `confirmation.response` commands of the calls it started.
///
/// The runtime remains the single tool pipeline: its router sink keeps
/// broadcasting `tool.status`/`tool.result`/`task.*`/`confirmation.required` to
/// every node that declares the kind, while a secondary sink forwards the same
/// events through this node's `event_out`. That keeps the model and the chat
/// working and gives the graph `tool_caller -> context_builder` edge its
/// declared traffic.
///
/// This is a local core node; it never knows the router implementation.
library;

import 'dart:async';

import 'package:aiui_core/aiui_core.dart';
import 'package:aiui_sdk/aiui_sdk.dart';

/// The `tool_caller` node.
final class NodeToolCaller implements Node, HostedNode {
  /// Creates the node with a unique [id] over the shared [runtime].
  NodeToolCaller({required this.id, required this.runtime}) {
    _sink = _forward;
    runtime.addEventSink(_sink);
  }

  @override
  final String id;

  /// The shared tool execution pipeline.
  final ToolRuntime runtime;

  late final ToolEventSink _sink;

  NodeHost? _host;
  bool _disposed = false;

  @override
  String get type => 'tool_caller';

  @override
  final List<PortSpec> inputs = <PortSpec>[
    PortSpec('event_in', PortType.event),
  ];

  @override
  final List<PortSpec> outputs = <PortSpec>[
    PortSpec('event_out', PortType.event),
  ];

  @override
  final Set<String> supportedEvents = const <String>{
    EventKinds.toolCall,
    EventKinds.confirmationResponse,
  };

  @override
  final SettingsRef settings = SettingsRef('nodes.tool_caller');

  @override
  final NodeCapabilities capabilities = const NodeCapabilities(
    streamingInput: true,
    streamingOutput: true,
    cancellation: true,
    location: ExecutionLocation.local,
    resultTypes: <String>{
      EventKinds.toolStatus,
      EventKinds.toolResult,
      EventKinds.confirmationRequired,
      EventKinds.taskStarted,
      EventKinds.taskProgress,
      EventKinds.taskCompleted,
      EventKinds.taskFailed,
    },
  );

  @override
  final NodeExecution execution = NodeExecution(queueSize: 64);

  /// Binds the router host and forwards runtime events through `event_out`.
  @override
  void bindHost(NodeHost host) => _host = host;

  /// Stops forwarding runtime events; repeated calls are safe.
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    runtime.removeEventSink(_sink);
  }

  void _forward(RouterSession session, EventPacket event) {
    if (_disposed) return;
    _host?.emit(event, fromPort: 'event_out');
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (_disposed || packet is! EventPacket) return;
    final routerSession = _requireRouterSession(session);
    switch (packet.kind) {
      case EventKinds.toolCall:
        // The runtime owns cancellation, budgets and lifecycle; do not block
        // the node input branch for the whole call.
        unawaited(runtime.handleToolCall(routerSession, packet));
      case EventKinds.confirmationResponse:
        runtime.handleConfirmationResponse(routerSession, packet);
      default:
        // The runtime broadcasts the remaining tool lifecycle events; this
        // node only re-forwards them, it never handles them as input.
        return;
    }
  }

  RouterSession _requireRouterSession(SessionHandle session) {
    if (session is RouterSession) return session;
    throw StateError(
      'tool_caller node "$id" requires the router session log; '
      'received ${session.runtimeType}',
    );
  }
}
