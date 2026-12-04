/// Router session state (SPEC 2, SPEC 6.3).
library;

import 'dart:collection';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../context/context_builder.dart';

/// Stable kinds of entries in the session context log.
abstract final class SessionContextKinds {
  /// A tool result, success or error (SPEC 5, 7.1).
  static const String toolResult = 'tool.result';

  /// A completed task notification for the ContextBuilder (SPEC 7.4).
  static const String taskCompleted = 'task.completed';

  /// A failed task notification for the ContextBuilder (SPEC 7.4).
  static const String taskFailed = 'task.failed';

  /// An assistant answer kept in the history (SPEC 8).
  static const String assistantText = 'assistant.text';

  /// An interrupted assistant answer together with the played estimate.
  static const String interruptedAnswer = 'assistant.interrupted';

  /// An approximate estimate of the text that was actually played (SPEC 8).
  static const String playedEstimate = 'assistant.played_estimate';
}

/// One entry appended to the session context log.
///
/// The log is the session-level context record. The initial context is built
/// once by the ContextBuilder (SPEC 8); tool results and task notifications are
/// then appended here and the initial part is never rebuilt (cache
/// preservation). Entries are append-only: a late `execute`/`task` result is
/// written with [stale] set and never starts a generation for an old epoch
/// (SPEC 7.3). [data] is untrusted tool output and is never interpreted as
/// policy.
///
/// The interrupted-answer fields are part of the context model from step 5
/// (SPEC 8): [generatedText], [sentToTtsText] and [playedEstimate] stay
/// separate because generated text is not necessarily what was sent to TTS or
/// actually heard, and an estimate is never presented as exact. Their
/// producers arrive with the real nodes in steps 6–7.
final class SessionContextEntry {
  /// Creates a context entry.
  const SessionContextEntry({
    required this.kind,
    required this.epoch,
    required this.seq,
    required this.ts,
    this.callId,
    this.taskId,
    this.tool,
    this.data,
    this.isError = false,
    this.stale = false,
    this.interrupted = false,
    this.generatedText,
    this.sentToTtsText,
    this.playedEstimate,
  });

  /// Entry kind, one of [SessionContextKinds] or a future extension.
  final String kind;

  /// Session epoch the producing call belonged to.
  final int epoch;

  /// Event sequence number of the producing event.
  final int seq;

  /// Creation time in milliseconds.
  final int ts;

  /// Tool call id/ correlation id, when applicable.
  final String? callId;

  /// Task id, for task notifications.
  final String? taskId;

  /// Tool name, when applicable.
  final String? tool;

  /// Tool result or task result data.
  final Object? data;

  /// Whether the entry records an error.
  final bool isError;

  /// Whether the producing call belongs to an epoch older than the current
  /// session epoch. Such entries are recorded but must not trigger a new
  /// generation (SPEC 7.3).
  final bool stale;

  /// Whether this entry records an interrupted assistant answer (SPEC 8).
  final bool interrupted;

  /// Generated answer text (SPEC 8).
  final String? generatedText;

  /// Text actually sent to TTS (SPEC 8).
  final String? sentToTtsText;

  /// Approximate estimate of the text that was actually played (SPEC 8). It is
  /// never exact and must be presented as an estimate.
  final String? playedEstimate;
}

/// Session handle owned by the router.
///
/// The session holds the current response generation used for stale-packet
/// checks, the bounded deduplication cache of delivered event ids, the
/// outbound sequence counter of router-generated events, the session-scoped
/// service scope and the initial context built by the ContextBuilder (SPEC 8),
/// and the append-only context log.
final class RouterSession implements SessionHandle {
  /// Creates a session with [sid] and an initial [epoch].
  ///
  /// Throws [ArgumentError] when [sid] is empty, [epoch] is negative or
  /// [dedupCacheSize] is not positive.
  RouterSession({required this.sid, int epoch = 0, required int dedupCacheSize})
    : _epoch = epoch,
      _dedupCacheSize = dedupCacheSize {
    if (sid.isEmpty) {
      throw ArgumentError.value(sid, 'sid', 'session id must not be empty');
    }
    if (epoch < 0) {
      throw ArgumentError.value(epoch, 'epoch', 'epoch must not be negative');
    }
    if (dedupCacheSize <= 0) {
      throw ArgumentError.value(
        dedupCacheSize,
        'dedupCacheSize',
        'the deduplication cache must be bounded and non-empty',
      );
    }
  }

  /// Session id; equals the packet `sid`.
  @override
  final String sid;

  final int _dedupCacheSize;
  final LinkedHashSet<String> _seenEvents = LinkedHashSet<String>();

  int _epoch;
  int _outboundSeq = 0;
  bool _open = true;
  final List<SessionContextEntry> _contextEntries = <SessionContextEntry>[];
  final Set<String> _claimedTaskNotifications = <String>{};

  AiuiSessionScope? _sessionScope;
  ContextBuilder? _contextBuilder;
  ContextResult? _initialContext;
  Object? _initialContextError;
  Future<ContextResult?>? _contextReady;

  /// Current response generation.
  @override
  int get epoch => _epoch;

  /// Append-only context log of this session (SPEC 7.1, 7.4).
  List<SessionContextEntry> get contextEntries =>
      List<SessionContextEntry>.unmodifiable(_contextEntries);

  /// Registry scope holding this session's session-scoped services (PLG-09).
  AiuiSessionScope? get sessionScope => _sessionScope;

  /// The session-scoped ContextBuilder, when the router created one.
  ContextBuilder? get contextBuilder => _contextBuilder;

  /// The initial context built at session start, or `null` until ready.
  ContextResult? get initialContext => _initialContext;

  /// Failure of the initial context build, when it failed.
  Object? get initialContextError => _initialContextError;

  /// Completes with the initial context, or `null` when none was built.
  Future<ContextResult?> get contextReady =>
      _contextReady ?? Future<ContextResult?>.value();

  /// Attaches the session scope and the initial-context build (router only).
  ///
  /// The scope owns the session-scoped services and is disposed with the
  /// session. [ready] completes with the initial context or `null` when the
  /// build failed or the session closed first; its failure is recorded in
  /// [initialContextError] and is not rethrown from [contextReady].
  void bindContext({
    required AiuiSessionScope scope,
    required ContextBuilder builder,
    required Future<ContextResult?> ready,
  }) {
    _sessionScope = scope;
    _contextBuilder = builder;
    _contextReady = ready.then(
      (context) {
        _initialContext = context;
        return context;
      },
      onError: (Object error, StackTrace stackTrace) {
        _initialContextError = error;
        return null;
      },
    );
  }

  /// Disposes the session-scoped services and forgets the context (router
  /// only). Calling it twice is a no-op.
  void disposeContext() {
    final scope = _sessionScope;
    _sessionScope = null;
    _contextBuilder = null;
    if (scope != null && !scope.isDisposed) scope.dispose();
  }

  /// Appends [entry] to the session context log.
  void appendContextEntry(SessionContextEntry entry) {
    _contextEntries.add(entry);
  }

  /// Claims the task notification [taskId] for this session (R5-02).
  ///
  /// The initial context build and live task completion both deliver task
  /// notifications. Both paths call this before appending an entry, so exactly
  /// one log entry exists per task id even when a completion races the initial
  /// build. Returns `false` when the id was already claimed.
  bool claimTaskNotification(String taskId) =>
      _claimedTaskNotifications.add(taskId);

  /// Task ids that were delivered to this session's context log.
  Set<String> get claimedTaskNotifications =>
      Set<String>.unmodifiable(_claimedTaskNotifications);

  /// Whether the session still accepts packets.
  bool get isOpen => _open;

  /// Number of event ids currently remembered for deduplication.
  int get dedupCacheLength => _seenEvents.length;

  /// Increments the epoch by one (the `cancel` command, SPEC 6.3.3).
  void advanceEpoch() {
    _epoch++;
  }

  /// Adopts [candidate] when it is newer than the current epoch.
  ///
  /// `response.started` carries the new generation; adoption is monotonic so
  /// a late older event never moves the epoch backwards.
  void adoptEpoch(int candidate) {
    if (candidate > _epoch) _epoch = candidate;
  }

  /// Marks the session closed. Queued packets are purged by the router.
  void markClosed() {
    _open = false;
  }

  /// Returns the next sequence number of a router-generated event.
  int nextOutboundSeq() => ++_outboundSeq;

  /// Records [eventId] and reports whether it was already seen.
  ///
  /// The cache is bounded: when it exceeds its size, the oldest id is
  /// evicted (FIFO), so a very old re-delivery is accepted again. Unknown
  /// event fields and kinds never fail here.
  bool isDuplicateEvent(String eventId) {
    if (!_seenEvents.add(eventId)) return true;
    while (_seenEvents.length > _dedupCacheSize) {
      _seenEvents.remove(_seenEvents.first);
    }
    return false;
  }
}
