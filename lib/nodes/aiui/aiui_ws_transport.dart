/// WebSocket transport for the `aiui_graph` node (`/ws/v1/graph`).
///
/// The transport owns the aiui event/audio wire protocol
/// (`spec_server_graph.md` §4, [aiui_wire.dart]) and adapts it to the
/// [AiuisrvTransport]/[AiuisrvSession] seam used by `NodeAIUIGraph`:
///
/// * events are JSON text frames, audio is the 24-byte `AU` binary frame;
/// * a client `AudioPacket(kind: 'start')` becomes an `audio.start` descriptor
///   event, `data` becomes a binary frame and `end` becomes an `audio.end`
///   event (or an `end`-flagged frame when it carries a data tail);
/// * inbound `audio.start`/binary frames are re-materialized as the SDK's
///   `AudioPacket(start/data/end)` stream the client graph plays, with the
///   cumulative `frameTs` reconstructed from the PCM byte count;
/// * a server refusal (`{"ok": false, "error": {...}}`) is surfaced as a
///   structured `session.error` instead of being dropped as a malformed event;
/// * every inbound packet's `sid` is rewritten to the client session id,
///   because the server generates its own.
///
/// **Buffering.** Outbound audio is queued behind a bounded buffer: a burst
/// that exceeds the bound drops the oldest data frames and reports one
/// `audio.gap` event. `cancel` discards stale queued audio and is written
/// immediately, ahead of the queue. Inbound packets are delivered normally, but
/// while the consumer has paused the subscription they are held in a bounded
/// queue and the oldest audio is dropped (also reported as `audio.gap`).
/// Binary frames that arrive before their stream descriptor are held in a small
/// per-stream backlog and replayed once the descriptor arrives.
library;

// The transport holds its configuration privately; the public named
// constructor parameters are the intentional API surface.
// ignore_for_file: prefer_initializing_formals

import 'dart:async';
import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';

import '../node_aiui_live_sound_llm.dart';
import 'aiui_wire.dart';
import 'aiui_ws_backend.dart';

/// Default bound on queued outbound binary audio frames.
const int aiuiMaxOutboundFrames = 64;

/// Default bound on queued outbound audio bytes.
const int aiuiMaxOutboundBytes = 512 * 1024;

/// Default bound on packets held while the inbound consumer is paused.
const int aiuiMaxPausedInboundPackets = 64;

/// Default bound on bytes held while the inbound consumer is paused.
const int aiuiMaxPausedInboundBytes = 1024 * 1024;

/// Default bound on binary frames held per stream before its descriptor.
const int aiuiMaxPendingBinaryFrames = 32;

/// Default bound on bytes held per stream before its descriptor.
const int aiuiMaxPendingBinaryBytes = 256 * 1024;

/// Connects `NodeAIUIGraph` to the server's whole graph over `/ws/v1/graph`.
final class AiuisrvWsTransport implements AiuisrvTransport {
  /// Creates a transport for [origin].
  ///
  /// [tokenProvider] is read at connect time and returns the account API key
  /// (never logged). [backendFactory] and the buffering bounds are injectable
  /// for tests.
  AiuisrvWsTransport({
    required Uri origin,
    required String? Function() tokenProvider,
    AiuisrvWsBackendFactory? backendFactory,
    Duration handshakeTimeout = const Duration(seconds: 15),
    int maxOutboundFrames = aiuiMaxOutboundFrames,
    int maxOutboundBytes = aiuiMaxOutboundBytes,
    int maxPausedInboundPackets = aiuiMaxPausedInboundPackets,
    int maxPausedInboundBytes = aiuiMaxPausedInboundBytes,
    int maxPendingBinaryFrames = aiuiMaxPendingBinaryFrames,
    int maxPendingBinaryBytes = aiuiMaxPendingBinaryBytes,
  }) : _origin = origin,
       _tokenProvider = tokenProvider,
       _backendFactory = backendFactory ?? createPlatformAiuisrvWsBackend,
       _handshakeTimeout = handshakeTimeout,
       _maxOutboundFrames = maxOutboundFrames,
       _maxOutboundBytes = maxOutboundBytes,
       _maxPausedInboundPackets = maxPausedInboundPackets,
       _maxPausedInboundBytes = maxPausedInboundBytes,
       _maxPendingBinaryFrames = maxPendingBinaryFrames,
       _maxPendingBinaryBytes = maxPendingBinaryBytes;

  final Uri _origin;
  final String? Function() _tokenProvider;
  final AiuisrvWsBackendFactory _backendFactory;
  final Duration _handshakeTimeout;
  final int _maxOutboundFrames;
  final int _maxOutboundBytes;
  final int _maxPausedInboundPackets;
  final int _maxPausedInboundBytes;
  final int _maxPendingBinaryFrames;
  final int _maxPendingBinaryBytes;

  @override
  Future<AiuisrvSession> connect(AiuisrvConnectRequest request) async {
    final origin = request.origin ?? _origin;
    final token = (request.tokenProvider ?? _tokenProvider)();
    if (token == null || token.isEmpty) {
      throw const AiuisrvUnavailableException(
        'no aiui server API token is configured; the aiui graph session was '
        'not opened',
      );
    }
    final backend = _backendFactory();
    try {
      await backend.connect(
        aiuiGraphUri(origin),
        aiuiSubprotocols(token),
        timeout: _handshakeTimeout,
      );
    } on Object {
      try {
        await backend.close();
      } on Object {
        // The connection never opened; the connect failure is the report.
      }
      throw const AiuisrvUnavailableException(
        'the aiui graph server is unreachable',
      );
    }
    return AiuisrvWsSession(
      backend: backend,
      sid: request.sid,
      maxOutboundFrames: _maxOutboundFrames,
      maxOutboundBytes: _maxOutboundBytes,
      maxPausedInboundPackets: _maxPausedInboundPackets,
      maxPausedInboundBytes: _maxPausedInboundBytes,
      maxPendingBinaryFrames: _maxPendingBinaryFrames,
      maxPendingBinaryBytes: _maxPendingBinaryBytes,
    );
  }
}

/// One connected `/ws/v1/graph` session.
final class AiuisrvWsSession implements AiuisrvSession {
  /// Creates a session over an already connected [backend].
  ///
  /// [sid] is the client session id; every inbound packet is stamped with it.
  /// The bounds are injectable so a test can exercise overflow with short
  /// bursts instead of hundreds of frames.
  AiuisrvWsSession({
    required AiuisrvWsBackend backend,
    required String sid,
    int maxOutboundFrames = aiuiMaxOutboundFrames,
    int maxOutboundBytes = aiuiMaxOutboundBytes,
    int maxPausedInboundPackets = aiuiMaxPausedInboundPackets,
    int maxPausedInboundBytes = aiuiMaxPausedInboundBytes,
    int maxPendingBinaryFrames = aiuiMaxPendingBinaryFrames,
    int maxPendingBinaryBytes = aiuiMaxPendingBinaryBytes,
    int Function()? clock,
  }) : _backend = backend,
       _sid = sid,
       _maxOutboundFrames = maxOutboundFrames,
       _maxOutboundBytes = maxOutboundBytes,
       _maxPausedInboundPackets = maxPausedInboundPackets,
       _maxPausedInboundBytes = maxPausedInboundBytes,
       _maxPendingBinaryFrames = maxPendingBinaryFrames,
       _maxPendingBinaryBytes = maxPendingBinaryBytes,
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch) {
    _subscription = backend.messages.listen(
      _onMessage,
      onError: _onError,
      onDone: _onDone,
    );
  }

  final AiuisrvWsBackend _backend;
  final String _sid;
  final int _maxOutboundFrames;
  final int _maxOutboundBytes;
  final int _maxPausedInboundPackets;
  final int _maxPausedInboundBytes;
  final int _maxPendingBinaryFrames;
  final int _maxPendingBinaryBytes;
  final int Function() _clock;
  final StreamIdMapper _streams = StreamIdMapper();

  /// Server stream descriptors, kept for the life of the session.
  final Map<String, AudioDescriptor> _descriptors = <String, AudioDescriptor>{};

  /// Streams already opened towards the client in the current phrase.
  final Set<String> _openStreams = <String>{};

  /// Cumulative PCM bytes per stream, used to reconstruct `frameTs`.
  final Map<String, int> _streamBytes = <String, int>{};

  /// Binary frames that arrived before their stream descriptor.
  final Map<String, List<AudioPacket>> _pendingBinary =
      <String, List<AudioPacket>>{};
  final Map<String, int> _pendingBinaryBytes = <String, int>{};

  /// Outbound frames waiting to be written, in protocol order.
  final List<_OutboundFrame> _outbound = <_OutboundFrame>[];
  int _outboundDataFrames = 0;
  int _outboundDataBytes = 0;
  int _droppedOutboundFrames = 0;
  int _droppedOutboundBytes = 0;
  int _reportedDroppedOutboundFrames = 0;
  int _reportedDroppedOutboundBytes = 0;
  bool _drainScheduled = false;

  /// Inbound packets held while the consumer has paused the subscription.
  final List<Packet> _pausedInbound = <Packet>[];
  int _pausedInboundBytes = 0;
  bool _paused = false;
  int _droppedInboundPackets = 0;
  int _droppedInboundBytes = 0;

  late final StreamController<Packet> _events = StreamController<Packet>(
    onPause: () => _paused = true,
    onResume: _resumeInbound,
  );
  StreamSubscription<Object>? _subscription;
  int _epoch = 0;
  bool _closed = false;
  bool _refusalReported = false;

  @override
  Stream<Packet> get events => _events.stream;

  @override
  Future<void> sendAudio(AudioPacket packet) {
    if (_closed) {
      return Future<void>.error(
        const AiuisrvWsException('the aiui graph session is closed'),
      );
    }
    switch (packet.kind) {
      case 'start':
        // The descriptor must be written before the stream's first frame, so
        // it shares the ordered outbound queue but is never dropped.
        return _enqueue(
          _OutboundFrame.text(encodeEvent(audioStartEvent(packet, _streams))),
        );
      case 'end':
        final data = packet.data;
        if (data != null && data.isNotEmpty) {
          // A data-bearing end is one `end`-flagged binary frame: the wire has
          // no other place for its tail bytes.
          return _enqueue(_OutboundFrame.audio(encodeAudio(packet, _streams)));
        }
        return _enqueue(
          _OutboundFrame.text(encodeEvent(audioEndEvent(packet, _streams))),
        );
      default:
        return _enqueue(_OutboundFrame.audio(encodeAudio(packet, _streams)));
    }
  }

  @override
  Future<void> sendEvent(EventPacket packet) {
    if (_closed) {
      return Future<void>.error(
        const AiuisrvWsException('the aiui graph session is closed'),
      );
    }
    return _enqueue(_OutboundFrame.text(encodeEvent(packet)));
  }

  @override
  Future<void> cancel() async {
    if (_closed) return;
    // Barge-in has priority over queued audio: stale frames are discarded and
    // the cancel is written now, never behind a backlog.
    _discardQueuedAudio();
    final event = EventPacket(
      sid: _sid,
      ttl: aiuiWireTtl,
      epoch: _epoch,
      seq: 0,
      ts: _clock(),
      src: 'client',
      kind: EventKinds.cancel,
      payload: const <String, Object?>{'reason': 'cancelled'},
    );
    final frame = _OutboundFrame.text(encodeEvent(event));
    try {
      _write(frame);
    } on Object {
      throw const AiuisrvWsException('the aiui graph transport is unavailable');
    }
  }

  @override
  Future<void> close() async {
    if (_closed) return;
    _closed = true;
    final subscription = _subscription;
    _subscription = null;
    try {
      await subscription?.cancel();
    } on Object {
      // Closing continues even when a cancellation fails.
    }
    _discardQueuedAudio();
    _outbound.clear();
    _pausedInbound.clear();
    _pendingBinary.clear();
    try {
      await _backend.close();
    } on Object {
      // Closing continues even when the backend close fails.
    }
    if (!_events.isClosed) unawaited(_events.close());
  }

  // --------------------------------------------------------------- outbound

  /// Appends [frame] to the ordered outbound queue and schedules the drain.
  Future<void> _enqueue(_OutboundFrame frame) {
    if (frame.audio && frame.bytes != null) {
      _admitDataFrame(frame);
    }
    _outbound.add(frame);
    _scheduleDrain();
    return frame.done.future;
  }

  /// Keeps queued data frames within the configured bound.
  ///
  /// Overflow drops the oldest data frame, because a live microphone stream
  /// prefers fresh audio over a growing lag; the loss is reported once per
  /// drain cycle as an `audio.gap` event.
  void _admitDataFrame(_OutboundFrame frame) {
    final size = frame.size;
    while (_outboundDataFrames >= _maxOutboundFrames ||
        _outboundDataBytes + size > _maxOutboundBytes) {
      final index = _outbound.indexWhere(
        (queued) => queued.audio && queued.bytes != null,
      );
      if (index < 0) break;
      final evicted = _outbound.removeAt(index);
      _untrack(evicted);
      _droppedOutboundFrames++;
      _droppedOutboundBytes += evicted.size;
      // The producer is not at fault; the frame was accepted and then dropped.
      if (!evicted.done.isCompleted) evicted.done.complete();
    }
    _outboundDataFrames++;
    _outboundDataBytes += size;
  }

  /// Discards queued audio (data, start and end frames) but keeps text events.
  void _discardQueuedAudio() {
    _outbound.removeWhere((frame) {
      if (!frame.audio) return false;
      _untrack(frame);
      if (!frame.done.isCompleted) frame.done.complete();
      return true;
    });
  }

  void _untrack(_OutboundFrame frame) {
    if (!frame.audio || frame.bytes == null) return;
    _outboundDataFrames = _outboundDataFrames > 0 ? _outboundDataFrames - 1 : 0;
    _outboundDataBytes -= frame.size;
    if (_outboundDataBytes < 0) _outboundDataBytes = 0;
  }

  void _scheduleDrain() {
    if (_drainScheduled || _closed) return;
    _drainScheduled = true;
    scheduleMicrotask(() => unawaited(_drain()));
  }

  /// Writes one queued frame per event-loop turn.
  ///
  /// Yielding keeps the drain from monopolizing the loop and lets a producer
  /// that does not await its sends build a backlog, which the bound then caps.
  /// Only one drain runs at a time: while it awaits, an enqueue is picked up by
  /// the next loop turn instead of starting a second writer.
  Future<void> _drain() async {
    while (!_closed && _outbound.isNotEmpty) {
      final frame = _outbound.removeAt(0);
      _untrack(frame);
      try {
        _write(frame);
        if (!frame.done.isCompleted) frame.done.complete();
      } on Object {
        if (!frame.done.isCompleted) {
          frame.done.completeError(
            const AiuisrvWsException('the aiui graph transport is unavailable'),
          );
        }
      }
      await Future<void>.microtask(() {});
    }
    _drainScheduled = false;
    _reportOutboundGap();
  }

  void _write(_OutboundFrame frame) {
    final bytes = frame.bytes;
    if (bytes != null) {
      _backend.sendBytes(bytes);
    } else {
      _backend.sendText(frame.text!);
    }
  }

  void _reportOutboundGap() {
    final frames = _droppedOutboundFrames - _reportedDroppedOutboundFrames;
    if (frames <= 0) return;
    final bytes = _droppedOutboundBytes - _reportedDroppedOutboundBytes;
    _reportedDroppedOutboundFrames = _droppedOutboundFrames;
    _reportedDroppedOutboundBytes = _droppedOutboundBytes;
    _emit(
      _noticeEvent(
        code: 'OUTBOUND_BACKPRESSURE',
        message:
            'the aiui graph connection could not keep up; $frames audio '
            'frame(s) were dropped',
        payload: <String, Object?>{
          'source': 'client_outbound',
          'dropped_frames': frames,
          'dropped_bytes': bytes,
        },
      ),
    );
  }

  // ---------------------------------------------------------------- inbound

  void _onMessage(Object message) {
    if (_closed) return;
    try {
      if (message is String) {
        _onText(message);
      } else if (message is Uint8List) {
        _onBinary(message);
      } else if (message is List<int>) {
        _onBinary(Uint8List.fromList(message));
      }
    } on FormatException {
      // A malformed server frame is dropped; the session stays usable.
    }
  }

  void _onText(String text) {
    final refusal = decodeRefusal(text);
    if (refusal != null) {
      _reportRefusal(refusal);
      return;
    }
    final packet = decodeEvent(text);
    if (packet.epoch > _epoch) _epoch = packet.epoch;
    if (packet.kind == aiuiAudioStartKind) {
      final parsed = parseAudioStartPayload(
        packet.payload ?? const <String, Object?>{},
        _streams,
      );
      if (parsed == null) {
        _emit(packet.copyWith(sid: _sid));
        return;
      }
      _openStream(parsed.descriptor, packet);
      return;
    }
    if (packet.kind == aiuiAudioEndKind) {
      _closeStreamFromEvent(packet);
      return;
    }
    _emit(packet.copyWith(sid: _sid));
  }

  /// Handles the one-time stream descriptor and replays held binary frames.
  void _openStream(AudioDescriptor descriptor, EventPacket start) {
    final streamId = descriptor.streamId;
    _descriptors[streamId] = descriptor;
    _openStreams.add(streamId);
    _streamBytes[streamId] = 0;
    _emit(
      _audioPacket(
        epoch: start.epoch,
        seq: start.seq,
        ts: start.ts,
        responseId: start.responseId,
        turnId: start.turnId,
        turnIdPresent: start.turnIdPresent,
        segmentId: start.segmentId,
        kind: 'start',
        streamId: streamId,
        descriptor: descriptor,
        frameTs: 0,
      ),
    );
    final backlog = _pendingBinary.remove(streamId);
    _pendingBinaryBytes.remove(streamId);
    if (backlog == null) return;
    for (final packet in backlog) {
      _emitBinary(packet, descriptor);
    }
  }

  void _closeStreamFromEvent(EventPacket end) {
    final rawId = end.payload?['stream_id'];
    if (rawId is! int) return;
    final streamId = _streams.fromWire(rawId);
    _dropPendingBinary(streamId);
    final descriptor = _descriptors[streamId];
    if (descriptor == null) return;
    final total = _streamBytes[streamId] ?? 0;
    _emit(
      _audioPacket(
        epoch: end.epoch,
        seq: end.seq,
        ts: end.ts,
        responseId: end.responseId,
        turnId: end.turnId,
        turnIdPresent: end.turnIdPresent,
        segmentId: end.segmentId,
        kind: 'end',
        streamId: streamId,
        descriptor: descriptor,
        frameTs: total,
      ),
    );
    _openStreams.remove(streamId);
    _streamBytes.remove(streamId);
  }

  void _onBinary(Uint8List frame) {
    final decoded = decodeAudio(frame, _streams);
    if (decoded.epoch > _epoch) _epoch = decoded.epoch;
    final streamId = decoded.streamId;
    if (streamId == null) return;
    final descriptor = _descriptors[streamId];
    if (descriptor == null) {
      _holdBinary(streamId, decoded);
      return;
    }
    _emitBinary(decoded, descriptor);
  }

  /// Converts a cumulative PCM byte count into the stream's `frameTs`.
  ///
  /// Mirrors `NodeQwenLiveSoundLLM._outFrameTs`: the timestamp is the playback
  /// position of the stream, derived from the declared codec, sample rate and
  /// channel count rather than from wall-clock arrival.
  int _frameTsFor(int bytes, AudioDescriptor descriptor) {
    final sampleRate = descriptor.sampleRate > 0
        ? descriptor.sampleRate
        : 16000;
    final channels = descriptor.channels > 0 ? descriptor.channels : 1;
    final bytesPerSample = switch (descriptor.codec) {
      'pcm_f32le' => 4,
      'pcm_s16le' => 2,
      _ => 1,
    };
    return bytes * 1000 ~/ (sampleRate * channels * bytesPerSample);
  }

  /// Holds one binary frame until its stream descriptor arrives.
  ///
  /// The server's audio queue can overtake its event queue, so the first frames
  /// of a phrase may reach the client before `audio.start`. The backlog is
  /// bounded; overflow drops the oldest frame and reports an `audio.gap`.
  void _holdBinary(String streamId, AudioPacket packet) {
    final held = _pendingBinary.putIfAbsent(streamId, () => <AudioPacket>[]);
    var bytes = _pendingBinaryBytes[streamId] ?? 0;
    final size = packet.data?.length ?? 0;
    while (held.length >= _maxPendingBinaryFrames ||
        bytes + size > _maxPendingBinaryBytes) {
      if (held.isEmpty) break;
      final evicted = held.removeAt(0);
      final evictedSize = evicted.data?.length ?? 0;
      bytes = bytes > evictedSize ? bytes - evictedSize : 0;
      _reportInboundGap(
        code: 'DESCRIPTOR_BACKLOG',
        message:
            'audio arrived before its stream descriptor and the backlog '
            'overflowed; a frame was dropped',
        droppedFrames: 1,
        droppedBytes: evictedSize,
        streamId: streamId,
      );
    }
    held.add(packet);
    _pendingBinaryBytes[streamId] = bytes + size;
  }

  /// Drops a held backlog that can never be played.
  void _dropPendingBinary(String streamId) {
    final held = _pendingBinary.remove(streamId);
    final bytes = _pendingBinaryBytes.remove(streamId) ?? 0;
    if (held == null || held.isEmpty) return;
    _reportInboundGap(
      code: 'DESCRIPTOR_MISSING',
      message: 'audio arrived without a stream descriptor; it was dropped',
      droppedFrames: held.length,
      droppedBytes: bytes,
      streamId: streamId,
    );
  }

  /// Emits the client audio model's `start`/`data`/`end` sequence.
  void _emitBinary(AudioPacket decoded, AudioDescriptor descriptor) {
    final streamId = descriptor.streamId;
    if (_openStreams.add(streamId)) {
      _streamBytes[streamId] = 0;
      _emit(
        _audioPacket(
          epoch: decoded.epoch,
          seq: decoded.seq,
          ts: decoded.ts,
          responseId: decoded.responseId,
          turnId: decoded.turnId,
          turnIdPresent: decoded.turnIdPresent,
          segmentId: decoded.segmentId,
          kind: 'start',
          streamId: streamId,
          descriptor: descriptor,
          frameTs: 0,
        ),
      );
    }
    final data = decoded.data;
    final position = _streamBytes[streamId] ?? 0;
    if (data != null && data.isNotEmpty) {
      _emit(
        decoded.copyWith(
          sid: _sid,
          src: 'server',
          kind: 'data',
          descriptor: descriptor,
          frameTs: _frameTsFor(position, descriptor),
          finalValue: null,
        ),
      );
      _streamBytes[streamId] = position + data.length;
    }
    if (decoded.kind == 'end' || decoded.finalValue == true) {
      final total = _streamBytes[streamId] ?? position;
      _emit(
        decoded.copyWith(
          sid: _sid,
          src: 'server',
          kind: 'end',
          descriptor: descriptor,
          frameTs: _frameTsFor(total, descriptor),
          finalValue: true,
          data: null,
        ),
      );
      _openStreams.remove(streamId);
      _streamBytes.remove(streamId);
    }
  }

  AudioPacket _audioPacket({
    required int epoch,
    required int seq,
    required int ts,
    String? responseId,
    String? turnId,
    bool? turnIdPresent,
    String? segmentId,
    required String kind,
    required String streamId,
    AudioDescriptor? descriptor,
    int frameTs = 0,
  }) => AudioPacket(
    sid: _sid,
    ttl: aiuiWireTtl,
    epoch: epoch,
    seq: seq,
    ts: ts,
    src: 'server',
    responseId: responseId,
    turnId: turnId,
    turnIdPresent: turnIdPresent,
    segmentId: segmentId,
    kind: kind,
    streamId: streamId,
    frameTs: frameTs,
    descriptor: descriptor,
    finalValue: kind == 'end' ? true : null,
  );

  void _emit(Packet packet) {
    if (_events.isClosed) return;
    if (_paused) {
      _holdPaused(packet);
      return;
    }
    _events.add(packet);
  }

  /// Delivers a terminal notice even when the consumer has paused.
  ///
  /// A refusal or an abnormal close ends the session, so a paused consumer must
  /// still receive the reason before the stream completes.
  void _emitNow(Packet packet) {
    if (_events.isClosed) return;
    _events.add(packet);
  }

  /// Holds one packet while the consumer is paused, within a fixed bound.
  void _holdPaused(Packet packet) {
    final size = _packetBytes(packet);
    while (_pausedInbound.length >= _maxPausedInboundPackets ||
        _pausedInboundBytes + size > _maxPausedInboundBytes) {
      final index = _pausedInbound.indexWhere(
        (held) => held is AudioPacket && held.kind == 'data',
      );
      if (index < 0 && _pausedInbound.isEmpty) break;
      final at = index < 0 ? 0 : index;
      final evicted = _pausedInbound.removeAt(at);
      final evictedSize = _packetBytes(evicted);
      _pausedInboundBytes -= evictedSize;
      if (_pausedInboundBytes < 0) _pausedInboundBytes = 0;
      _droppedInboundPackets++;
      _droppedInboundBytes += evictedSize;
    }
    _pausedInbound.add(packet);
    _pausedInboundBytes += size;
  }

  void _resumeInbound() {
    _paused = false;
    if (_events.isClosed) {
      _pausedInbound.clear();
      _pausedInboundBytes = 0;
      return;
    }
    if (_droppedInboundPackets > 0) {
      final frames = _droppedInboundPackets;
      final bytes = _droppedInboundBytes;
      _droppedInboundPackets = 0;
      _droppedInboundBytes = 0;
      _events.add(
        _noticeEvent(
          code: 'INBOUND_BACKPRESSURE',
          message:
              'the aiui graph consumer fell behind; $frames packet(s) were '
              'dropped',
          payload: <String, Object?>{
            'source': 'server_inbound',
            'dropped_frames': frames,
            'dropped_bytes': bytes,
          },
        ),
      );
    }
    while (_pausedInbound.isNotEmpty) {
      _events.add(_pausedInbound.removeAt(0));
    }
    _pausedInboundBytes = 0;
  }

  int _packetBytes(Packet packet) {
    final data = packet is AudioPacket ? packet.data?.length ?? 0 : 0;
    // A fixed envelope allowance keeps event floods bounded as well.
    return data + 256;
  }

  // ---------------------------------------------------------------- notices

  void _reportRefusal(Map<String, Object?> error) {
    _refusalReported = true;
    final code = _text(error['code']) ?? 'aiui_graph_refused';
    final message =
        _text(error['message']) ?? 'the aiui graph server refused the session';
    _emitNow(
      EventPacket(
        sid: _sid,
        ttl: aiuiWireTtl,
        epoch: _epoch,
        seq: 0,
        ts: _clock(),
        src: 'server',
        kind: EventKinds.sessionError,
        payload: <String, Object?>{
          'code': code,
          'message': message,
          'text': message,
          'fatal': true,
          'source': 'aiui_graph',
        },
      ),
    );
  }

  EventPacket _noticeEvent({
    required String code,
    required String message,
    required Map<String, Object?> payload,
  }) => EventPacket(
    sid: _sid,
    ttl: aiuiWireTtl,
    epoch: _epoch,
    seq: 0,
    ts: _clock(),
    src: 'server',
    kind: EventKinds.audioGap,
    payload: <String, Object?>{'code': code, 'message': message, ...payload},
  );

  void _reportInboundGap({
    required String code,
    required String message,
    required int droppedFrames,
    required int droppedBytes,
    String? streamId,
  }) {
    print('[aiui-ws] inbound gap: code=$code frames=$droppedFrames '
        'bytes=$droppedBytes streamId=$streamId');
    _emit(
      _noticeEvent(
        code: code,
        message: message,
        payload: <String, Object?>{
          'source': 'server_inbound',
          'dropped_frames': droppedFrames,
          'dropped_bytes': droppedBytes,
          'stream_id': ?streamId,
        },
      ),
    );
  }

  void _onError(Object error, StackTrace stackTrace) {
    if (_events.isClosed) return;
    _events.addError(
      const AiuisrvWsException('the aiui graph connection failed'),
      stackTrace,
    );
  }

  void _onDone() {
    if (_closed) return;
    if (!_refusalReported) {
      // The peer closed without a refusal frame. A non-normal close code names
      // the reason (a stable protocol code, never a credential or content).
      final code = _backend.closeCode;
      final reason = _backend.closeReason?.trim();
      if (code != null && code != 1000) {
        final description = reason == null || reason.isEmpty
            ? '$code'
            : '$code $reason';
        _emitNow(
          EventPacket(
            sid: _sid,
            ttl: aiuiWireTtl,
            epoch: _epoch,
            seq: 0,
            ts: _clock(),
            src: 'server',
            kind: EventKinds.sessionError,
            payload: <String, Object?>{
              'code': 'aiui_graph_closed',
              'message': 'the aiui graph session closed (close $description)',
              'text': 'the aiui graph session closed (close $description)',
              'fatal': true,
              'source': 'aiui_graph',
            },
          ),
        );
      }
    }
    unawaited(_events.close());
  }
}

/// One outbound frame: a JSON text event or a binary audio frame.
final class _OutboundFrame {
  _OutboundFrame.text(this.text)
    : bytes = null,
      audio = false,
      done = Completer<void>() {
    // A producer that does not await its send must not turn a write failure
    // into an unhandled asynchronous error.
    done.future.ignore();
  }

  _OutboundFrame.audio(this.bytes)
    : text = null,
      audio = true,
      done = Completer<void>() {
    done.future.ignore();
  }

  final String? text;
  final Uint8List? bytes;

  /// Whether this frame belongs to an audio stream (droppable on overflow).
  final bool audio;

  /// Completes when the frame was written or deliberately dropped.
  final Completer<void> done;

  int get size => bytes?.length ?? text?.length ?? 0;
}

String? _text(Object? value) =>
    value is String && value.isNotEmpty ? value : null;
