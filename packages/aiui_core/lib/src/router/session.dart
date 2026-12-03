/// Router session state (SPEC 2, SPEC 6.3).
library;

import 'dart:collection';

import 'package:aiui_sdk/aiui_sdk.dart';

/// Stable kinds of entries in the session context log.
abstract final class SessionContextKinds {
  /// A tool result, success or error (SPEC 5, 7.1).
  static const String toolResult = 'tool.result';

  /// A completed task notification for the ContextBuilder (SPEC 7.4).
  static const String taskCompleted = 'task.completed';

  /// A failed task notification for the ContextBuilder (SPEC 7.4).
  static const String taskFailed = 'task.failed';
}

/// One entry appended to the session context log.
///
/// The log is the session-level context record until the ContextBuilder lands
/// (SPEC 15 step 5). Entries are append-only: a late `execute`/`task` result is
/// written with [stale] set and never starts a generation for an old epoch
/// (SPEC 7.3). [data] is untrusted tool output and is never interpreted as
/// policy.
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
}

/// Session handle owned by the router.
///
/// The session holds the current response generation used for stale-packet
/// checks, the bounded deduplication cache of delivered event ids, the
/// outbound sequence counter of router-generated events and the append-only
/// context log. The full context assembly arrives in step 5.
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

  /// Current response generation.
  @override
  int get epoch => _epoch;

  /// Append-only context log of this session (SPEC 7.1, 7.4).
  List<SessionContextEntry> get contextEntries =>
      List<SessionContextEntry>.unmodifiable(_contextEntries);

  /// Appends [entry] to the session context log.
  void appendContextEntry(SessionContextEntry entry) {
    _contextEntries.add(entry);
  }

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
