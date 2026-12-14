/// Wire codec for the aiui graph WebSocket (`/ws/v1/graph`).
///
/// The server protocol (`spec_server_graph.md` §4) carries three packet shapes
/// over one connection:
///
/// * an **event** — a JSON text frame with the aiui packet envelope, matching
///   the SDK's `EventPacket.toJson()/fromJson()`;
/// * an **audio frame** — a binary frame with a fixed 24-byte header followed
///   by PCM bytes (see [aiuiAudioHeaderSize]);
/// * an **`audio.start` event** — the one-time stream descriptor, whose
///   `stream_id` is a `uint32` on the wire. The client SDK identifies a stream
///   by a `String`, so [StreamIdMapper] bridges the two representations.
///
/// The header layout is fixed by the server:
///
/// ======  ====  =============================================
/// Offset  Size  Field
/// ======  ====  =============================================
/// 0       2     magic `"AU"`
/// 2       1     version (1)
/// 3       1     flags (bit 0 `final`, bit 1 `end`)
/// 4       4     epoch (uint32, big endian)
/// 8       4     stream id (uint32, big endian)
/// 12      4     sequence (uint32, big endian)
/// 16      8     timestamp in milliseconds (uint64, big endian)
/// 24      ...   audio bytes
/// ======  ====  =============================================
library;

import 'dart:convert';
import 'dart:typed_data';

import 'package:aiui_sdk/aiui_sdk.dart';

/// The aiui graph WebSocket subprotocol.
const String aiuiGraphProtocol = 'aiui.v1';

/// The `audio.start` stream-descriptor event kind.
const String aiuiAudioStartKind = 'audio.start';

/// The `audio.end` stream-close event kind.
const String aiuiAudioEndKind = 'audio.end';

/// Bytes of the fixed audio header before the PCM payload.
const int aiuiAudioHeaderSize = 24;

/// The only supported audio header version.
const int aiuiAudioVersion = 1;

/// Header flag: the producer marked this frame as the phrase's final one.
const int aiuiAudioFlagFinal = 0x01;

/// Header flag: this frame closes the stream.
const int aiuiAudioFlagEnd = 0x02;

/// Default envelope TTL used for locally decoded wire packets.
const int aiuiWireTtl = 8;

/// Builds the subprotocol list a client offers to `/ws/v1/graph`.
///
/// The server authenticates the universal API key through
/// `aiui.auth.<base64url key>` (base64url, unpadded). The key never appears in
/// the URL.
List<String> aiuiSubprotocols(String token) => <String>[
  aiuiGraphProtocol,
  'aiui.auth.${base64Url.encode(utf8.encode(token)).replaceAll('=', '')}',
];

/// Returns the graph WebSocket URL for an HTTP(S) server [origin].
///
/// [codexId] is the optional codex selected for the session start; when set it
/// is sent as the `codex_id` query parameter (the [Uri] constructor
/// percent-encodes it).
Uri aiuiGraphUri(Uri origin, {String? codexId}) {
  final scheme = switch (origin.scheme) {
    'https' => 'wss',
    'http' => 'ws',
    final other => other,
  };
  return Uri(
    scheme: scheme,
    host: origin.host,
    port: origin.hasPort ? origin.port : null,
    path: '/ws/v1/graph',
    queryParameters: codexId == null || codexId.isEmpty
        ? null
        : <String, String>{'codex_id': codexId},
  );
}

/// Encodes one event packet as a JSON text frame.
String encodeEvent(EventPacket packet) => jsonEncode(packet.toJson());

/// Decodes one JSON text frame into an event packet.
///
/// Throws [FormatException] when the frame is not a valid aiui event envelope.
EventPacket decodeEvent(String text) {
  final decoded = jsonDecode(text);
  if (decoded is! Map) {
    throw const FormatException('an event frame must be a JSON object');
  }
  return EventPacket.fromJson(Map<String, Object?>.from(decoded));
}

/// Returns the `error` object of a server refusal frame, or `null`.
///
/// A refused `/ws/v1/graph` upgrade is completed and then answered with one
/// `{"ok": false, "error": {"code", "message"}}` text frame before the peer
/// closes with code 1008. That frame is not an aiui event, so it must be
/// recognised before [decodeEvent]; otherwise the refusal would be dropped as a
/// malformed event.
Map<String, Object?>? decodeRefusal(String text) {
  final Object? decoded;
  try {
    decoded = jsonDecode(text);
  } on FormatException {
    return null;
  }
  if (decoded is! Map || decoded['ok'] != false) return null;
  final error = decoded['error'];
  if (error is! Map) return null;
  return Map<String, Object?>.from(error);
}

/// Encodes one audio data frame with the 24-byte `AU` header.
///
/// The packet's `String` stream id is mapped through [streams] to the wire
/// `uint32`. `finalValue` sets the `final` flag and `kind == 'end'` sets the
/// `end` flag.
Uint8List encodeAudio(AudioPacket packet, StreamIdMapper streams) {
  final streamId = packet.streamId ?? packet.descriptor?.streamId;
  if (streamId == null) {
    throw const FormatException('an audio frame needs a stream id');
  }
  final wireId = streams.toWire(streamId);
  final flags =
      (packet.finalValue == true ? aiuiAudioFlagFinal : 0) |
      (packet.kind == 'end' ? aiuiAudioFlagEnd : 0);
  final data = packet.data ?? Uint8List(0);
  final frame = Uint8List(aiuiAudioHeaderSize + data.length);
  frame[0] = 0x41; // 'A'
  frame[1] = 0x55; // 'U'
  frame[2] = aiuiAudioVersion;
  frame[3] = flags;
  final header = ByteData.sublistView(frame);
  header.setUint32(4, packet.epoch, Endian.big);
  header.setUint32(8, wireId, Endian.big);
  header.setUint32(12, packet.seq, Endian.big);
  // dart2js has no 64-bit integer accessors: write the timestamp as two
  // big-endian uint32 words (high word first). `~/`/`%` keep the words in
  // [0, 2^32) so `setUint32` never sees a negative value on the web.
  header.setUint32(16, packet.ts ~/ 0x100000000, Endian.big);
  header.setUint32(20, packet.ts % 0x100000000, Endian.big);
  frame.setRange(aiuiAudioHeaderSize, frame.length, data);
  return frame;
}

/// Decodes one binary frame into an audio packet.
///
/// The wire `uint32` stream id is mapped through [streams] to a `String`.
/// `kind` is `end` when the `end` flag is set and `data` otherwise;
/// `finalValue` is `true` only when the `final` flag is set.
AudioPacket decodeAudio(List<int> frame, StreamIdMapper streams) {
  final bytes = Uint8List.fromList(frame);
  if (bytes.length < aiuiAudioHeaderSize) {
    throw const FormatException('the audio frame is shorter than its header');
  }
  if (bytes[0] != 0x41 || bytes[1] != 0x55) {
    throw const FormatException('the audio frame has a wrong magic');
  }
  if (bytes[2] != aiuiAudioVersion) {
    throw const FormatException('unsupported audio header version');
  }
  final flags = bytes[3];
  final header = ByteData.sublistView(bytes);
  return AudioPacket(
    sid: '',
    ttl: aiuiWireTtl,
    epoch: header.getUint32(4, Endian.big),
    seq: header.getUint32(12, Endian.big),
    // dart2js has no 64-bit integer accessors; rebuild the timestamp from its
    // two big-endian uint32 words.
    ts: header.getUint32(16, Endian.big) * 0x100000000 +
        header.getUint32(20, Endian.big),
    src: '',
    kind: (flags & aiuiAudioFlagEnd) != 0 ? 'end' : 'data',
    streamId: streams.fromWire(header.getUint32(8, Endian.big)),
    frameTs: 0,
    finalValue: (flags & aiuiAudioFlagFinal) != 0 ? true : null,
    data: Uint8List.fromList(bytes.sublist(aiuiAudioHeaderSize)),
  );
}

/// Builds the `audio.start` descriptor event for a client audio start packet.
EventPacket audioStartEvent(AudioPacket packet, StreamIdMapper streams) {
  final descriptor = packet.descriptor;
  if (descriptor == null) {
    throw const FormatException('an audio start packet needs a descriptor');
  }
  final wireId = streams.toWire(descriptor.streamId);
  return EventPacket(
    sid: packet.sid,
    ttl: packet.ttl,
    epoch: packet.epoch,
    seq: packet.seq,
    ts: packet.ts,
    src: packet.src,
    eventId: packet.eventId,
    turnId: packet.turnId,
    turnIdPresent: packet.turnIdPresent,
    responseId: packet.responseId,
    segmentId: packet.segmentId,
    producerId: packet.producerId,
    correlationId: packet.correlationId,
    kind: aiuiAudioStartKind,
    payload: audioDescriptorPayload(descriptor, wireId),
  );
}

/// Builds the `audio.end` stream-close event for a client audio end packet.
///
/// A data-bearing end is sent as an `end`-flagged binary frame instead (see
/// [encodeAudio]); this event only carries the stream id of an empty tail.
EventPacket audioEndEvent(AudioPacket packet, StreamIdMapper streams) {
  final streamId = packet.streamId ?? packet.descriptor?.streamId;
  if (streamId == null) {
    throw const FormatException('an audio end packet needs a stream id');
  }
  return EventPacket(
    sid: packet.sid,
    ttl: packet.ttl,
    epoch: packet.epoch,
    seq: packet.seq,
    ts: packet.ts,
    src: packet.src,
    eventId: packet.eventId,
    turnId: packet.turnId,
    turnIdPresent: packet.turnIdPresent,
    responseId: packet.responseId,
    segmentId: packet.segmentId,
    producerId: packet.producerId,
    correlationId: packet.correlationId,
    kind: aiuiAudioEndKind,
    payload: <String, Object?>{'stream_id': streams.toWire(streamId)},
  );
}

/// Builds the `audio.start` payload for [descriptor] with a wire stream id.
Map<String, Object?> audioDescriptorPayload(
  AudioDescriptor descriptor,
  int wireStreamId,
) => <String, Object?>{
  'stream_id': wireStreamId,
  'role': descriptor.role,
  'codec': descriptor.codec,
  'sample_rate': descriptor.sampleRate,
  'channels': descriptor.channels,
  'frame_ms': descriptor.frameMs,
  'framing': descriptor.framing,
  if (descriptor.bitrate != null) 'bitrate': descriptor.bitrate,
};

/// Parses an `audio.start` payload into its wire id and client descriptor.
///
/// Returns `null` when the payload has no integer `stream_id`.
({int wireStreamId, AudioDescriptor descriptor})? parseAudioStartPayload(
  Map<String, Object?> payload,
  StreamIdMapper streams,
) {
  final rawId = payload['stream_id'];
  if (rawId is! int) return null;
  final descriptor = AudioDescriptor(
    streamId: streams.fromWire(rawId),
    role: _string(payload['role']) ?? 'mic',
    codec: _string(payload['codec']) ?? 'pcm_s16le',
    sampleRate: _int(payload['sample_rate']) ?? 16000,
    channels: _int(payload['channels']) ?? 1,
    frameMs: _int(payload['frame_ms']) ?? 20,
    framing: _string(payload['framing']) ?? 'raw',
    bitrate: _int(payload['bitrate']),
  );
  return (wireStreamId: rawId, descriptor: descriptor);
}

/// Maps client string stream ids to wire `uint32` ids, and back.
///
/// The outbound (client → server) and inbound (server → client) directions are
/// independent: a microphone stream and a TTS stream never share a number, and
/// each direction allocates from its own counter. Allocations are stable for
/// the life of one session, so repeated frames of a stream keep one wire id.
final class StreamIdMapper {
  final Map<String, int> _outbound = <String, int>{};
  final Map<int, String> _inbound = <int, String>{};
  int _nextOutbound = 1;

  /// Returns the wire id for a client [streamId], allocating one on first use.
  int toWire(String streamId) =>
      _outbound.putIfAbsent(streamId, () => _nextOutbound++);

  /// Returns the client id for a wire [wireId], allocating one on first use.
  String fromWire(int wireId) =>
      _inbound.putIfAbsent(wireId, () => 'wire-$wireId');

  /// Returns the already-allocated wire id for [streamId], or `null`.
  int? outbound(String streamId) => _outbound[streamId];

  /// Returns the already-allocated client id for [wireId], or `null`.
  String? inbound(int wireId) => _inbound[wireId];
}

String? _string(Object? value) => value is String ? value : null;

int? _int(Object? value) => value is int ? value : null;
