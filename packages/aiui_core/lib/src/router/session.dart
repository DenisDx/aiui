/// Router session state (SPEC 2, SPEC 6.3).
library;

import 'dart:collection';

import 'package:aiui_sdk/aiui_sdk.dart';

/// Session handle owned by the router.
///
/// The session holds the current response generation used for stale-packet
/// checks, the bounded deduplication cache of delivered event ids and the
/// outbound sequence counter of router-generated events. The full context and
/// tools arrive in later steps.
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

  /// Current response generation.
  @override
  int get epoch => _epoch;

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
