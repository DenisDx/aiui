/// The `context_builder` graph node (spec_graph §4.3).
///
/// The node is the model-facing context owner. It builds the first-message
/// context (codex, enabled tools, memory and pending task notifications) per
/// session through an injected [NodeContextSource] that delegates to the
/// existing core `ContextBuilder`, and it keeps the per-session conversation
/// history and tool results that arrive on `event_in`. The result is cached and
/// rebuilt only when new history or tool updates arrive.
///
/// Inputs are classified by the source node's type (spec_graph §4.3):
/// `tool_caller` packets are tool results/task notifications and update the
/// context state; `screen_chat` packets are chat history and are included in
/// the next build. The built context is emitted once on `event_out` as a
/// `context.build` event for model wrappers that consume context from the graph
/// (the Stage-1 Qwen wrapper pulls the same cached result through
/// [contextFor] at connection time).
library;

import 'package:aiui_sdk/aiui_sdk.dart';

/// Event kind emitted when the initial context of a session is ready.
///
/// The name is not part of the generated event catalogue yet (SPEC 5 allows
/// unknown kinds to be tolerated); the Stage-1 model wrappers pull the context
/// through [NodeContextBuilder.contextFor] instead of handling the event.
const String contextBuildEventKind = 'context.build';

/// Builds the initial context of one session.
///
/// Implementations delegate to the core `ContextBuilder` (codex + tools +
/// memory + task notifications) and return `null` when the session is unknown.
typedef NodeContextSource =
    Future<ContextResult?> Function(String sid, int epoch);

/// Resolves the type of a graph source node id.
typedef NodeSourceTypeResolver = String? Function(String nodeId);

/// The `context_builder` node.
final class NodeContextBuilder implements Node, HostedNode {
  /// Creates the node.
  ///
  /// [source] builds the first-message context for a session; [sourceType]
  /// tells a `tool_caller` result apart from `screen_chat` history;
  /// [clock] is injectable for tests.
  NodeContextBuilder({
    required this.id,
    required this.source,
    this.sourceType,
    int Function()? clock,
  }) : _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  @override
  final String id;

  /// Optional resolver of the source node type (graph node id -> node type).
  final NodeSourceTypeResolver? sourceType;

  /// Builds the first-message context of a session.
  final NodeContextSource source;

  final int Function() _clock;
  final Map<String, _SessionContext> _sessions = <String, _SessionContext>{};
  NodeHost? _host;
  int _seq = 0;

  static const Set<String> _toolKinds = <String>{
    EventKinds.toolCall,
    EventKinds.toolStatus,
    EventKinds.toolResult,
    EventKinds.confirmationRequired,
    EventKinds.confirmationResponse,
    EventKinds.taskStarted,
    EventKinds.taskProgress,
    EventKinds.taskCompleted,
    EventKinds.taskFailed,
  };

  static const Set<String> _historyKinds = <String>{
    EventKinds.textInput,
    EventKinds.textDelta,
    EventKinds.textFinal,
    EventKinds.textNote,
    EventKinds.transcriptPartial,
    EventKinds.transcriptFinal,
    EventKinds.thinking,
    EventKinds.responseStarted,
    EventKinds.responseCompleted,
    EventKinds.responseCancelled,
  };

  @override
  String get type => 'context_builder';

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
    EventKinds.textInput,
    EventKinds.textDelta,
    EventKinds.textFinal,
    EventKinds.textNote,
    EventKinds.transcriptPartial,
    EventKinds.transcriptFinal,
    EventKinds.thinking,
    EventKinds.responseStarted,
    EventKinds.responseCompleted,
    EventKinds.responseCancelled,
    EventKinds.toolCall,
    EventKinds.toolStatus,
    EventKinds.toolResult,
    EventKinds.confirmationRequired,
    EventKinds.confirmationResponse,
    EventKinds.taskStarted,
    EventKinds.taskProgress,
    EventKinds.taskCompleted,
    EventKinds.taskFailed,
    EventKinds.sessionError,
    EventKinds.contextCompacted,
    contextBuildEventKind,
  };

  @override
  final SettingsRef settings = SettingsRef('nodes.context_builder');

  @override
  final NodeCapabilities capabilities = const NodeCapabilities(
    streamingInput: true,
    streamingOutput: true,
    location: ExecutionLocation.local,
    resultTypes: <String>{contextBuildEventKind},
  );

  @override
  final NodeExecution execution = NodeExecution(queueSize: 64);

  /// Binds the router host used to emit the built context.
  @override
  void bindHost(NodeHost host) => _host = host;

  /// Returns the cached context of [sid], building it once on first use.
  ///
  /// Concurrent callers share one build. A build failure is rethrown and the
  /// session keeps no context, so a later call retries (matching a lost session
  /// context, not a fabricated one).
  Future<ContextResult?> contextFor(String sid, {int epoch = 0}) {
    final state = _sessions.putIfAbsent(sid, _SessionContext.new);
    final ready = state.result;
    if (ready != null && !state.stale) return Future<ContextResult?>.value(ready);
    final building = state.building;
    if (building != null) return building;
    final future = _build(sid, epoch, state);
    state.building = future;
    return future;
  }

  /// The last build failure of [sid], or `null`.
  Object? contextErrorFor(String sid) => _sessions[sid]?.error;

  /// Conversation history recorded for [sid], in arrival order.
  List<EventPacket> historyFor(String sid) =>
      List<EventPacket>.unmodifiable(_sessions[sid]?.history ?? const []);

  /// Tool results and task notifications recorded for [sid].
  List<EventPacket> toolUpdatesFor(String sid) =>
      List<EventPacket>.unmodifiable(_sessions[sid]?.toolUpdates ?? const []);

  Future<ContextResult?> _build(
    String sid,
    int epoch,
    _SessionContext state,
  ) async {
    try {
      final built = await source(sid, epoch);
      final result = built == null ? null : _withRecordedState(built, state);
      state
        ..result = result
        ..epoch = epoch
        ..error = null
        ..stale = false;
      if (result != null) _emitContext(sid, result, state);
      return result;
    } catch (error) {
      state.error = error;
      rethrow;
    } finally {
      state.building = null;
    }
  }

  /// Merges recorded history and tool updates into a freshly built context.
  ///
  /// The initial request still comes from the core builder; the node adds what
  /// arrived after the session started, so a later build (for example after a
  /// model reconnect or a retry) includes the conversation and tool results.
  ContextResult _withRecordedState(
    ContextResult built,
    _SessionContext state,
  ) {
    final history = <Object?>[
      ...built.history,
      for (final event in state.history) _packetRecord(event),
    ];
    final toolUpdates = <Object?>[
      for (final event in state.toolUpdates) _packetRecord(event),
    ];
    return built.copyWith(
      history: history,
      extra: <String, Object?>{...built.extra, 'tool_updates': toolUpdates},
    );
  }

  Map<String, Object?> _packetRecord(EventPacket event) => <String, Object?>{
    'kind': event.kind,
    'src': event.src,
    'seq': event.seq,
    if (event.payload != null) 'payload': event.payload,
  };

  void _emitContext(String sid, ContextResult result, _SessionContext state) {
    if (state.emitted) return;
    final host = _host;
    if (host == null) return;
    state.emitted = true;
    host.emit(
      EventPacket(
        sid: sid,
        ttl: 16,
        epoch: state.epoch,
        seq: ++_seq,
        ts: _clock(),
        src: id,
        kind: contextBuildEventKind,
        payload: <String, Object?>{
          'session_id': sid,
          'system': result.system,
          'tools': <String>[for (final tool in result.tools) tool.name],
          'memory_entries': result.memory.length,
          'history_entries': result.history.length,
          'notifications': result.notifications.length,
          'mode': result.mode.wireName,
        },
      ),
      fromPort: 'event_out',
    );
  }

  @override
  Future<void> onPacket(Packet packet, SessionHandle session) async {
    if (packet is! EventPacket) return;
    final state = _sessions.putIfAbsent(packet.sid, _SessionContext.new);
    final type = sourceType?.call(packet.src);
    // Tool results are recognised by the tool_caller source type first, then by
    // their own kinds; chat history by the screen_chat source type.
    if (type == 'tool_caller' || _toolKinds.contains(packet.kind)) {
      if (_toolKinds.contains(packet.kind)) {
        final identity =
            packet.payload?['call_id'] ?? packet.payload?['task_id'] ?? '';
        // The runtime broadcasts its events and the tool_caller node also
        // forwards them through the graph edge; record each logical event once.
        final key = '${packet.kind}|${packet.seq}|$identity';
        if (state.seenToolEvents.add(key)) {
          state.toolUpdates.add(packet);
          state.stale = true;
        }
      }
      return;
    }
    if (type == 'screen_chat' || _historyKinds.contains(packet.kind)) {
      if (_historyKinds.contains(packet.kind)) {
        state.history.add(packet);
        state.stale = true;
      }
      return;
    }
    // Unknown sources/kinds are display or lifecycle noise; keep them out of
    // the context state.
  }
}

final class _SessionContext {
  ContextResult? result;
  Future<ContextResult?>? building;
  Object? error;
  int epoch = 0;
  bool emitted = false;
  bool stale = false;
  final List<EventPacket> history = <EventPacket>[];
  final List<EventPacket> toolUpdates = <EventPacket>[];
  final Set<String> seenToolEvents = <String>{};
}
