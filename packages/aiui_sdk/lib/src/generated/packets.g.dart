// GENERATED CODE - DO NOT MODIFY BY HAND.
//
// Generated from schema/*.schema.json by tool/gen_schema.py.
// Reproduce with: python3 tool/gen_schema.py
//
// The schemas are the source of truth (SPEC 4.5, acceptance A-15).
// Unknown fields are preserved in `extraFields` and re-emitted.
// ignore_for_file: use_null_aware_elements

import 'dart:convert';
import 'dart:typed_data';

import '../packet.dart';

const Object _unset = Object();

String _readString(Object? value, String field, String owner) {
  if (value is String) return value;
  throw FormatException(
    '$owner.$field must be a string, got ${value.runtimeType}',
  );
}

String _readEnum(
  Object? value,
  Set<String> allowed,
  String field,
  String owner,
) {
  final text = _readString(value, field, owner);
  if (!allowed.contains(text)) {
    throw FormatException('$owner.$field has unsupported value "$text"');
  }
  return text;
}

int _readInt(Object? value, String field, String owner) {
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw FormatException(
    '$owner.$field must be an integer, got ${value.runtimeType}',
  );
}

int _readIntEnum(Object? value, Set<int> allowed, String field, String owner) {
  final number = _readInt(value, field, owner);
  if (!allowed.contains(number)) {
    throw FormatException('$owner.$field has unsupported value $number');
  }
  return number;
}

bool _readBool(Object? value, String field, String owner) {
  if (value is bool) return value;
  throw FormatException(
    '$owner.$field must be a boolean, got ${value.runtimeType}',
  );
}

Uint8List _readBytes(Object? value, String field, String owner) {
  if (value is! String) {
    throw FormatException(
      '$owner.$field must be a base64 string, got ${value.runtimeType}',
    );
  }
  try {
    return base64Decode(value);
  } on FormatException {
    throw FormatException('$owner.$field is not valid base64');
  }
}

Map<String, Object?> _readObject(Object? value, String field, String owner) {
  if (value is! Map) {
    throw FormatException(
      '$owner.$field must be an object, got ${value.runtimeType}',
    );
  }
  return <String, Object?>{
    for (final entry in value.entries) '${entry.key}': entry.value,
  };
}

List<T> _readList<T>(
  Object? value,
  String field,
  String owner,
  T Function(Object? item) parse,
) {
  if (value is! List) {
    throw FormatException(
      '$owner.$field must be a list, got ${value.runtimeType}',
    );
  }
  return <T>[for (final item in value) parse(item)];
}

String _readConst(Object? value, String expected, String field, String owner) {
  final text = _readString(value, field, owner);
  if (text != expected) {
    throw FormatException('$owner.$field must be "$expected", got "$text"');
  }
  return text;
}

Map<String, Object?> _extraFields(
  Map<String, Object?> json,
  Set<String> known,
) {
  return <String, Object?>{
    for (final entry in json.entries)
      if (!known.contains(entry.key)) entry.key: entry.value,
  };
}

/// Format and role of one audio stream within a session.
final class AudioDescriptor {
  /// Creates a [AudioDescriptor].
  const AudioDescriptor({
    required this.streamId,
    required this.role,
    required this.codec,
    required this.sampleRate,
    required this.channels,
    required this.frameMs,
    required this.framing,
    this.bitrate,
    this.extraFields = const <String, Object?>{},
  });

  /// Parses a [AudioDescriptor] from decoded JSON.
  ///
  /// Throws [FormatException] when a required field is missing or a value has the wrong type.
  factory AudioDescriptor.fromJson(Map<String, Object?> json) {
    return AudioDescriptor(
      streamId: _readString(json["stream_id"], "stream_id", "AudioDescriptor"),
      role: _readString(json["role"], "role", "AudioDescriptor"),
      codec: _readEnum(
        json["codec"],
        const <String>{
          "pcm_s16le",
          "pcm_f32le",
          "opus",
          "mulaw",
          "alaw",
          "mp3",
          "wav",
        },
        "codec",
        "AudioDescriptor",
      ),
      sampleRate: _readIntEnum(
        json["sample_rate"],
        const <int>{8000, 16000, 24000, 48000},
        "sample_rate",
        "AudioDescriptor",
      ),
      channels: _readIntEnum(
        json["channels"],
        const <int>{1, 2},
        "channels",
        "AudioDescriptor",
      ),
      frameMs: _readIntEnum(
        json["frame_ms"],
        const <int>{10, 20, 40, 60},
        "frame_ms",
        "AudioDescriptor",
      ),
      framing: _readEnum(
        json["framing"],
        const <String>{"raw", "ogg", "rtp"},
        "framing",
        "AudioDescriptor",
      ),
      bitrate: json["bitrate"] == null
          ? null
          : _readInt(json["bitrate"], "bitrate", "AudioDescriptor"),
      extraFields: _extraFields(json, const <String>{
        "stream_id",
        "role",
        "codec",
        "sample_rate",
        "channels",
        "frame_ms",
        "framing",
        "bitrate",
      }),
    );
  }

  /// Stream id within the session (microphone, TTS, echo reference for AEC).
  final String streamId;

  /// Stream role: mic, tts, ref, file, ...
  final String role;

  /// Codec; bit depth and endianness are part of the name.
  final String codec;

  /// Sample rate in hertz.
  final int sampleRate;

  /// Number of channels.
  final int channels;

  /// Frame duration in milliseconds.
  final int frameMs;

  /// Framing used for compressed formats.
  final String framing;

  /// Optional bitrate in bits per second (Opus and other compressed codecs).
  final int? bitrate;

  /// Fields present in the JSON input but not declared by the schema.
  /// Unknown fields are preserved and re-emitted (SPEC 4.1).
  final Map<String, Object?> extraFields;

  /// Serializes the value to JSON.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      ...extraFields,
      "stream_id": streamId,
      "role": role,
      "codec": codec,
      "sample_rate": sampleRate,
      "channels": channels,
      "frame_ms": frameMs,
      "framing": framing,
      if (bitrate != null) "bitrate": bitrate!,
    };
  }

  /// Returns a copy with the given fields replaced.
  AudioDescriptor copyWith({
    String? streamId,
    String? role,
    String? codec,
    int? sampleRate,
    int? channels,
    int? frameMs,
    String? framing,
    Object? bitrate = _unset,
    Object? extraFields = _unset,
  }) {
    return AudioDescriptor(
      streamId: streamId ?? this.streamId,
      role: role ?? this.role,
      codec: codec ?? this.codec,
      sampleRate: sampleRate ?? this.sampleRate,
      channels: channels ?? this.channels,
      frameMs: frameMs ?? this.frameMs,
      framing: framing ?? this.framing,
      bitrate: identical(bitrate, _unset) ? this.bitrate : bitrate as int?,
      extraFields: identical(extraFields, _unset)
          ? this.extraFields
          : extraFields as Map<String, Object?>,
    );
  }
}

/// One audio frame or stream boundary. `descriptor` is required when kind is `start`; the schema expresses this in prose because the code generator has no cross-field conditionals.
final class AudioPacket implements Packet {
  /// Creates a [AudioPacket].
  const AudioPacket({
    required this.sid,
    required this.ttl,
    required this.epoch,
    required this.seq,
    required this.ts,
    required this.src,
    this.eventId,
    this.turnId,
    this.responseId,
    this.segmentId,
    this.producerId,
    this.revision,
    this.finalValue,
    this.audioSpan,
    this.configRevision,
    this.commandId,
    this.correlationId,
    this.type = "audio",
    required this.kind,
    this.descriptor,
    this.speech,
    this.data,
    this.extraFields = const <String, Object?>{},
  });

  /// Parses a [AudioPacket] from decoded JSON.
  ///
  /// Throws [FormatException] when a required field is missing or a value has the wrong type.
  factory AudioPacket.fromJson(Map<String, Object?> json) {
    return AudioPacket(
      sid: _readString(json["sid"], "sid", "AudioPacket"),
      ttl: _readInt(json["ttl"], "ttl", "AudioPacket"),
      epoch: _readInt(json["epoch"], "epoch", "AudioPacket"),
      seq: _readInt(json["seq"], "seq", "AudioPacket"),
      ts: _readInt(json["ts"], "ts", "AudioPacket"),
      src: _readString(json["src"], "src", "AudioPacket"),
      eventId: json["event_id"] == null
          ? null
          : _readString(json["event_id"], "event_id", "AudioPacket"),
      turnId: json["turn_id"] == null
          ? null
          : _readString(json["turn_id"], "turn_id", "AudioPacket"),
      responseId: json["response_id"] == null
          ? null
          : _readString(json["response_id"], "response_id", "AudioPacket"),
      segmentId: json["segment_id"] == null
          ? null
          : _readString(json["segment_id"], "segment_id", "AudioPacket"),
      producerId: json["producer_id"] == null
          ? null
          : _readString(json["producer_id"], "producer_id", "AudioPacket"),
      revision: json["revision"] == null
          ? null
          : _readInt(json["revision"], "revision", "AudioPacket"),
      finalValue: json["final"] == null
          ? null
          : _readBool(json["final"], "final", "AudioPacket"),
      audioSpan: json["audio_span"] == null
          ? null
          : AudioSpan.fromJson(
              _readObject(json["audio_span"], "audio_span", "AudioPacket"),
            ),
      configRevision: json["config_revision"] == null
          ? null
          : _readInt(json["config_revision"], "config_revision", "AudioPacket"),
      commandId: json["command_id"] == null
          ? null
          : _readString(json["command_id"], "command_id", "AudioPacket"),
      correlationId: json["correlation_id"] == null
          ? null
          : _readString(
              json["correlation_id"],
              "correlation_id",
              "AudioPacket",
            ),
      type: _readConst(
        _readString(json["type"], "type", "AudioPacket"),
        "audio",
        "type",
        "AudioPacket",
      ),
      kind: _readEnum(
        json["kind"],
        const <String>{"start", "data", "end"},
        "kind",
        "AudioPacket",
      ),
      descriptor: json["descriptor"] == null
          ? null
          : AudioDescriptor.fromJson(
              _readObject(json["descriptor"], "descriptor", "AudioPacket"),
            ),
      speech: json["speech"] == null
          ? null
          : _readBool(json["speech"], "speech", "AudioPacket"),
      data: json["data"] == null
          ? null
          : _readBytes(json["data"], "data", "AudioPacket"),
      extraFields: _extraFields(json, const <String>{
        "sid",
        "ttl",
        "epoch",
        "seq",
        "ts",
        "src",
        "event_id",
        "turn_id",
        "response_id",
        "segment_id",
        "producer_id",
        "revision",
        "final",
        "audio_span",
        "config_revision",
        "command_id",
        "correlation_id",
        "type",
        "kind",
        "descriptor",
        "speech",
        "data",
      }),
    );
  }

  /// Session id; the router and every node use it to find the session.
  @override
  final String sid;

  /// Decreasing loop counter. At 0 the packet is dropped and a warning is logged.
  @override
  final int ttl;

  /// Response generation; stale packets are dropped.
  @override
  final int epoch;

  /// Sequence number within a stream.
  @override
  final int seq;

  /// Creation time in milliseconds.
  @override
  final int ts;

  /// Source node.
  @override
  final String src;

  /// Unique event id, used for deduplication on re-delivery.
  final String? eventId;

  /// User utterance and the dialogue operations tied to it; may be null before activation.
  final String? turnId;

  /// Response the packet belongs to.
  final String? responseId;

  /// Stream segment the packet belongs to.
  final String? segmentId;

  /// Node or provider that produced the result.
  final String? producerId;

  /// Monotonic revision of a result that is updated.
  final int? revision;

  /// The producer has finished this result.
  final bool? finalValue;

  /// Interval on the source audio timeline.
  final AudioSpan? audioSpan;

  /// Configuration revision the packet was produced under.
  final int? configRevision;

  /// Command the packet answers.
  final String? commandId;

  /// Free correlation key linking a command to its answer.
  final String? correlationId;

  /// Packet type; always `audio`.
  @override
  final String type;

  /// Stream boundary or data frame.
  @override
  final String kind;

  /// Stream descriptor; sent once in the first (start) packet.
  final AudioDescriptor? descriptor;

  /// Optional voice activity flag for this frame.
  final bool? speech;

  /// Frame payload, base64-encoded in JSON.
  final Uint8List? data;

  /// Fields present in the JSON input but not declared by the schema.
  /// Unknown fields are preserved and re-emitted (SPEC 4.1).
  @override
  final Map<String, Object?> extraFields;

  /// Serializes the value to JSON.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      ...extraFields,
      "sid": sid,
      "ttl": ttl,
      "epoch": epoch,
      "seq": seq,
      "ts": ts,
      "src": src,
      if (eventId != null) "event_id": eventId!,
      if (turnId != null) "turn_id": turnId!,
      if (responseId != null) "response_id": responseId!,
      if (segmentId != null) "segment_id": segmentId!,
      if (producerId != null) "producer_id": producerId!,
      if (revision != null) "revision": revision!,
      if (finalValue != null) "final": finalValue!,
      if (audioSpan != null) "audio_span": audioSpan!.toJson(),
      if (configRevision != null) "config_revision": configRevision!,
      if (commandId != null) "command_id": commandId!,
      if (correlationId != null) "correlation_id": correlationId!,
      "type": type,
      "kind": kind,
      if (descriptor != null) "descriptor": descriptor!.toJson(),
      if (speech != null) "speech": speech!,
      if (data != null) "data": base64Encode(data!),
    };
  }

  /// Returns a copy with the given fields replaced.
  AudioPacket copyWith({
    String? sid,
    int? ttl,
    int? epoch,
    int? seq,
    int? ts,
    String? src,
    Object? eventId = _unset,
    Object? turnId = _unset,
    Object? responseId = _unset,
    Object? segmentId = _unset,
    Object? producerId = _unset,
    Object? revision = _unset,
    Object? finalValue = _unset,
    Object? audioSpan = _unset,
    Object? configRevision = _unset,
    Object? commandId = _unset,
    Object? correlationId = _unset,
    String? kind,
    Object? descriptor = _unset,
    Object? speech = _unset,
    Object? data = _unset,
    Object? extraFields = _unset,
  }) {
    return AudioPacket(
      sid: sid ?? this.sid,
      ttl: ttl ?? this.ttl,
      epoch: epoch ?? this.epoch,
      seq: seq ?? this.seq,
      ts: ts ?? this.ts,
      src: src ?? this.src,
      eventId: identical(eventId, _unset) ? this.eventId : eventId as String?,
      turnId: identical(turnId, _unset) ? this.turnId : turnId as String?,
      responseId: identical(responseId, _unset)
          ? this.responseId
          : responseId as String?,
      segmentId: identical(segmentId, _unset)
          ? this.segmentId
          : segmentId as String?,
      producerId: identical(producerId, _unset)
          ? this.producerId
          : producerId as String?,
      revision: identical(revision, _unset) ? this.revision : revision as int?,
      finalValue: identical(finalValue, _unset)
          ? this.finalValue
          : finalValue as bool?,
      audioSpan: identical(audioSpan, _unset)
          ? this.audioSpan
          : audioSpan as AudioSpan?,
      configRevision: identical(configRevision, _unset)
          ? this.configRevision
          : configRevision as int?,
      commandId: identical(commandId, _unset)
          ? this.commandId
          : commandId as String?,
      correlationId: identical(correlationId, _unset)
          ? this.correlationId
          : correlationId as String?,
      kind: kind ?? this.kind,
      descriptor: identical(descriptor, _unset)
          ? this.descriptor
          : descriptor as AudioDescriptor?,
      speech: identical(speech, _unset) ? this.speech : speech as bool?,
      data: identical(data, _unset) ? this.data : data as Uint8List?,
      extraFields: identical(extraFields, _unset)
          ? this.extraFields
          : extraFields as Map<String, Object?>,
    );
  }
}

/// Fields shared by all packet types.
final class Envelope {
  /// Creates a [Envelope].
  const Envelope({
    required this.sid,
    required this.ttl,
    required this.epoch,
    required this.seq,
    required this.ts,
    required this.type,
    required this.kind,
    required this.src,
    this.eventId,
    this.turnId,
    this.responseId,
    this.segmentId,
    this.producerId,
    this.revision,
    this.finalValue,
    this.audioSpan,
    this.configRevision,
    this.commandId,
    this.correlationId,
    this.extraFields = const <String, Object?>{},
  });

  /// Parses a [Envelope] from decoded JSON.
  ///
  /// Throws [FormatException] when a required field is missing or a value has the wrong type.
  factory Envelope.fromJson(Map<String, Object?> json) {
    return Envelope(
      sid: _readString(json["sid"], "sid", "Envelope"),
      ttl: _readInt(json["ttl"], "ttl", "Envelope"),
      epoch: _readInt(json["epoch"], "epoch", "Envelope"),
      seq: _readInt(json["seq"], "seq", "Envelope"),
      ts: _readInt(json["ts"], "ts", "Envelope"),
      type: _readString(json["type"], "type", "Envelope"),
      kind: _readString(json["kind"], "kind", "Envelope"),
      src: _readString(json["src"], "src", "Envelope"),
      eventId: json["event_id"] == null
          ? null
          : _readString(json["event_id"], "event_id", "Envelope"),
      turnId: json["turn_id"] == null
          ? null
          : _readString(json["turn_id"], "turn_id", "Envelope"),
      responseId: json["response_id"] == null
          ? null
          : _readString(json["response_id"], "response_id", "Envelope"),
      segmentId: json["segment_id"] == null
          ? null
          : _readString(json["segment_id"], "segment_id", "Envelope"),
      producerId: json["producer_id"] == null
          ? null
          : _readString(json["producer_id"], "producer_id", "Envelope"),
      revision: json["revision"] == null
          ? null
          : _readInt(json["revision"], "revision", "Envelope"),
      finalValue: json["final"] == null
          ? null
          : _readBool(json["final"], "final", "Envelope"),
      audioSpan: json["audio_span"] == null
          ? null
          : AudioSpan.fromJson(
              _readObject(json["audio_span"], "audio_span", "Envelope"),
            ),
      configRevision: json["config_revision"] == null
          ? null
          : _readInt(json["config_revision"], "config_revision", "Envelope"),
      commandId: json["command_id"] == null
          ? null
          : _readString(json["command_id"], "command_id", "Envelope"),
      correlationId: json["correlation_id"] == null
          ? null
          : _readString(json["correlation_id"], "correlation_id", "Envelope"),
      extraFields: _extraFields(json, const <String>{
        "sid",
        "ttl",
        "epoch",
        "seq",
        "ts",
        "type",
        "kind",
        "src",
        "event_id",
        "turn_id",
        "response_id",
        "segment_id",
        "producer_id",
        "revision",
        "final",
        "audio_span",
        "config_revision",
        "command_id",
        "correlation_id",
      }),
    );
  }

  /// Session id; the router and every node use it to find the session.
  final String sid;

  /// Decreasing loop counter. At 0 the packet is dropped and a warning is logged.
  final int ttl;

  /// Response generation; stale packets are dropped.
  final int epoch;

  /// Sequence number within a stream.
  final int seq;

  /// Creation time in milliseconds.
  final int ts;

  /// Packet type: `audio` or `event`.
  final String type;

  /// Subtype: event name, or `start` / `data` / `end` for audio.
  final String kind;

  /// Source node.
  final String src;

  /// Unique event id, used for deduplication on re-delivery.
  final String? eventId;

  /// User utterance and the dialogue operations tied to it; may be null before activation.
  final String? turnId;

  /// Response the packet belongs to.
  final String? responseId;

  /// Stream segment the packet belongs to.
  final String? segmentId;

  /// Node or provider that produced the result.
  final String? producerId;

  /// Monotonic revision of a result that is updated.
  final int? revision;

  /// The producer has finished this result.
  final bool? finalValue;

  /// Interval on the source audio timeline.
  final AudioSpan? audioSpan;

  /// Configuration revision the packet was produced under.
  final int? configRevision;

  /// Command the packet answers.
  final String? commandId;

  /// Free correlation key linking a command to its answer.
  final String? correlationId;

  /// Fields present in the JSON input but not declared by the schema.
  /// Unknown fields are preserved and re-emitted (SPEC 4.1).
  final Map<String, Object?> extraFields;

  /// Serializes the value to JSON.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      ...extraFields,
      "sid": sid,
      "ttl": ttl,
      "epoch": epoch,
      "seq": seq,
      "ts": ts,
      "type": type,
      "kind": kind,
      "src": src,
      if (eventId != null) "event_id": eventId!,
      if (turnId != null) "turn_id": turnId!,
      if (responseId != null) "response_id": responseId!,
      if (segmentId != null) "segment_id": segmentId!,
      if (producerId != null) "producer_id": producerId!,
      if (revision != null) "revision": revision!,
      if (finalValue != null) "final": finalValue!,
      if (audioSpan != null) "audio_span": audioSpan!.toJson(),
      if (configRevision != null) "config_revision": configRevision!,
      if (commandId != null) "command_id": commandId!,
      if (correlationId != null) "correlation_id": correlationId!,
    };
  }

  /// Returns a copy with the given fields replaced.
  Envelope copyWith({
    String? sid,
    int? ttl,
    int? epoch,
    int? seq,
    int? ts,
    String? type,
    String? kind,
    String? src,
    Object? eventId = _unset,
    Object? turnId = _unset,
    Object? responseId = _unset,
    Object? segmentId = _unset,
    Object? producerId = _unset,
    Object? revision = _unset,
    Object? finalValue = _unset,
    Object? audioSpan = _unset,
    Object? configRevision = _unset,
    Object? commandId = _unset,
    Object? correlationId = _unset,
    Object? extraFields = _unset,
  }) {
    return Envelope(
      sid: sid ?? this.sid,
      ttl: ttl ?? this.ttl,
      epoch: epoch ?? this.epoch,
      seq: seq ?? this.seq,
      ts: ts ?? this.ts,
      type: type ?? this.type,
      kind: kind ?? this.kind,
      src: src ?? this.src,
      eventId: identical(eventId, _unset) ? this.eventId : eventId as String?,
      turnId: identical(turnId, _unset) ? this.turnId : turnId as String?,
      responseId: identical(responseId, _unset)
          ? this.responseId
          : responseId as String?,
      segmentId: identical(segmentId, _unset)
          ? this.segmentId
          : segmentId as String?,
      producerId: identical(producerId, _unset)
          ? this.producerId
          : producerId as String?,
      revision: identical(revision, _unset) ? this.revision : revision as int?,
      finalValue: identical(finalValue, _unset)
          ? this.finalValue
          : finalValue as bool?,
      audioSpan: identical(audioSpan, _unset)
          ? this.audioSpan
          : audioSpan as AudioSpan?,
      configRevision: identical(configRevision, _unset)
          ? this.configRevision
          : configRevision as int?,
      commandId: identical(commandId, _unset)
          ? this.commandId
          : commandId as String?,
      correlationId: identical(correlationId, _unset)
          ? this.correlationId
          : correlationId as String?,
      extraFields: identical(extraFields, _unset)
          ? this.extraFields
          : extraFields as Map<String, Object?>,
    );
  }
}

/// Interval on the source audio timeline in milliseconds.
final class AudioSpan {
  /// Creates a [AudioSpan].
  const AudioSpan({
    required this.startMs,
    required this.endMs,
    this.extraFields = const <String, Object?>{},
  });

  /// Parses a [AudioSpan] from decoded JSON.
  ///
  /// Throws [FormatException] when a required field is missing or a value has the wrong type.
  factory AudioSpan.fromJson(Map<String, Object?> json) {
    return AudioSpan(
      startMs: _readInt(json["start_ms"], "start_ms", "AudioSpan"),
      endMs: _readInt(json["end_ms"], "end_ms", "AudioSpan"),
      extraFields: _extraFields(json, const <String>{"start_ms", "end_ms"}),
    );
  }

  /// Inclusive start offset in milliseconds.
  final int startMs;

  /// Exclusive end offset in milliseconds.
  final int endMs;

  /// Fields present in the JSON input but not declared by the schema.
  /// Unknown fields are preserved and re-emitted (SPEC 4.1).
  final Map<String, Object?> extraFields;

  /// Serializes the value to JSON.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      ...extraFields,
      "start_ms": startMs,
      "end_ms": endMs,
    };
  }

  /// Returns a copy with the given fields replaced.
  AudioSpan copyWith({int? startMs, int? endMs, Object? extraFields = _unset}) {
    return AudioSpan(
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      extraFields: identical(extraFields, _unset)
          ? this.extraFields
          : extraFields as Map<String, Object?>,
    );
  }
}

/// A file, photo or video carried inside an event. Exactly one of `uri` and `data` is expected; large content is referenced by `uri`.
final class Attachment {
  /// Creates a [Attachment].
  const Attachment({
    required this.id,
    required this.mime,
    required this.size,
    this.uri,
    this.data,
    this.extraFields = const <String, Object?>{},
  });

  /// Parses a [Attachment] from decoded JSON.
  ///
  /// Throws [FormatException] when a required field is missing or a value has the wrong type.
  factory Attachment.fromJson(Map<String, Object?> json) {
    return Attachment(
      id: _readString(json["id"], "id", "Attachment"),
      mime: _readString(json["mime"], "mime", "Attachment"),
      size: _readInt(json["size"], "size", "Attachment"),
      uri: json["uri"] == null
          ? null
          : _readString(json["uri"], "uri", "Attachment"),
      data: json["data"] == null
          ? null
          : _readBytes(json["data"], "data", "Attachment"),
      extraFields: _extraFields(json, const <String>{
        "id",
        "mime",
        "size",
        "uri",
        "data",
      }),
    );
  }

  /// Attachment id within the message.
  final String id;

  /// MIME type of the content.
  final String mime;

  /// Content size in bytes.
  final int size;

  /// Reference to local or storage content.
  final String? uri;

  /// Inline content, base64-encoded in JSON.
  final Uint8List? data;

  /// Fields present in the JSON input but not declared by the schema.
  /// Unknown fields are preserved and re-emitted (SPEC 4.1).
  final Map<String, Object?> extraFields;

  /// Serializes the value to JSON.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      ...extraFields,
      "id": id,
      "mime": mime,
      "size": size,
      if (uri != null) "uri": uri!,
      if (data != null) "data": base64Encode(data!),
    };
  }

  /// Returns a copy with the given fields replaced.
  Attachment copyWith({
    String? id,
    String? mime,
    int? size,
    Object? uri = _unset,
    Object? data = _unset,
    Object? extraFields = _unset,
  }) {
    return Attachment(
      id: id ?? this.id,
      mime: mime ?? this.mime,
      size: size ?? this.size,
      uri: identical(uri, _unset) ? this.uri : uri as String?,
      data: identical(data, _unset) ? this.data : data as Uint8List?,
      extraFields: identical(extraFields, _unset)
          ? this.extraFields
          : extraFields as Map<String, Object?>,
    );
  }
}

/// All textual and structured data as JSON (analogue of OpenAI Realtime events).
final class EventPacket implements Packet {
  /// Creates a [EventPacket].
  const EventPacket({
    required this.sid,
    required this.ttl,
    required this.epoch,
    required this.seq,
    required this.ts,
    required this.src,
    this.eventId,
    this.turnId,
    this.responseId,
    this.segmentId,
    this.producerId,
    this.revision,
    this.finalValue,
    this.audioSpan,
    this.configRevision,
    this.commandId,
    this.correlationId,
    this.type = "event",
    required this.kind,
    this.payload,
    this.attachments,
    this.extraFields = const <String, Object?>{},
  });

  /// Parses a [EventPacket] from decoded JSON.
  ///
  /// Throws [FormatException] when a required field is missing or a value has the wrong type.
  factory EventPacket.fromJson(Map<String, Object?> json) {
    return EventPacket(
      sid: _readString(json["sid"], "sid", "EventPacket"),
      ttl: _readInt(json["ttl"], "ttl", "EventPacket"),
      epoch: _readInt(json["epoch"], "epoch", "EventPacket"),
      seq: _readInt(json["seq"], "seq", "EventPacket"),
      ts: _readInt(json["ts"], "ts", "EventPacket"),
      src: _readString(json["src"], "src", "EventPacket"),
      eventId: json["event_id"] == null
          ? null
          : _readString(json["event_id"], "event_id", "EventPacket"),
      turnId: json["turn_id"] == null
          ? null
          : _readString(json["turn_id"], "turn_id", "EventPacket"),
      responseId: json["response_id"] == null
          ? null
          : _readString(json["response_id"], "response_id", "EventPacket"),
      segmentId: json["segment_id"] == null
          ? null
          : _readString(json["segment_id"], "segment_id", "EventPacket"),
      producerId: json["producer_id"] == null
          ? null
          : _readString(json["producer_id"], "producer_id", "EventPacket"),
      revision: json["revision"] == null
          ? null
          : _readInt(json["revision"], "revision", "EventPacket"),
      finalValue: json["final"] == null
          ? null
          : _readBool(json["final"], "final", "EventPacket"),
      audioSpan: json["audio_span"] == null
          ? null
          : AudioSpan.fromJson(
              _readObject(json["audio_span"], "audio_span", "EventPacket"),
            ),
      configRevision: json["config_revision"] == null
          ? null
          : _readInt(json["config_revision"], "config_revision", "EventPacket"),
      commandId: json["command_id"] == null
          ? null
          : _readString(json["command_id"], "command_id", "EventPacket"),
      correlationId: json["correlation_id"] == null
          ? null
          : _readString(
              json["correlation_id"],
              "correlation_id",
              "EventPacket",
            ),
      type: _readConst(
        _readString(json["type"], "type", "EventPacket"),
        "event",
        "type",
        "EventPacket",
      ),
      kind: _readString(json["kind"], "kind", "EventPacket"),
      payload: json["payload"] == null
          ? null
          : _readObject(json["payload"], "payload", "EventPacket"),
      attachments: json["attachments"] == null
          ? null
          : _readList(
              json["attachments"],
              "attachments",
              "EventPacket",
              (item) => Attachment.fromJson(
                _readObject(item, "attachments[]", "EventPacket"),
              ),
            ),
      extraFields: _extraFields(json, const <String>{
        "sid",
        "ttl",
        "epoch",
        "seq",
        "ts",
        "src",
        "event_id",
        "turn_id",
        "response_id",
        "segment_id",
        "producer_id",
        "revision",
        "final",
        "audio_span",
        "config_revision",
        "command_id",
        "correlation_id",
        "type",
        "kind",
        "payload",
        "attachments",
      }),
    );
  }

  /// Session id; the router and every node use it to find the session.
  @override
  final String sid;

  /// Decreasing loop counter. At 0 the packet is dropped and a warning is logged.
  @override
  final int ttl;

  /// Response generation; stale packets are dropped.
  @override
  final int epoch;

  /// Sequence number within a stream.
  @override
  final int seq;

  /// Creation time in milliseconds.
  @override
  final int ts;

  /// Source node.
  @override
  final String src;

  /// Unique event id, used for deduplication on re-delivery.
  final String? eventId;

  /// User utterance and the dialogue operations tied to it; may be null before activation.
  final String? turnId;

  /// Response the packet belongs to.
  final String? responseId;

  /// Stream segment the packet belongs to.
  final String? segmentId;

  /// Node or provider that produced the result.
  final String? producerId;

  /// Monotonic revision of a result that is updated.
  final int? revision;

  /// The producer has finished this result.
  final bool? finalValue;

  /// Interval on the source audio timeline.
  final AudioSpan? audioSpan;

  /// Configuration revision the packet was produced under.
  final int? configRevision;

  /// Command the packet answers.
  final String? commandId;

  /// Free correlation key linking a command to its answer.
  final String? correlationId;

  /// Packet type; always `event`.
  @override
  final String type;

  /// Event name from the catalog; unknown names are carried unchanged.
  @override
  final String kind;

  /// Kind-specific JSON fields.
  final Map<String, Object?>? payload;

  /// Files, photos and video carried inside the event.
  final List<Attachment>? attachments;

  /// Fields present in the JSON input but not declared by the schema.
  /// Unknown fields are preserved and re-emitted (SPEC 4.1).
  @override
  final Map<String, Object?> extraFields;

  /// Serializes the value to JSON.
  Map<String, Object?> toJson() {
    return <String, Object?>{
      ...extraFields,
      "sid": sid,
      "ttl": ttl,
      "epoch": epoch,
      "seq": seq,
      "ts": ts,
      "src": src,
      if (eventId != null) "event_id": eventId!,
      if (turnId != null) "turn_id": turnId!,
      if (responseId != null) "response_id": responseId!,
      if (segmentId != null) "segment_id": segmentId!,
      if (producerId != null) "producer_id": producerId!,
      if (revision != null) "revision": revision!,
      if (finalValue != null) "final": finalValue!,
      if (audioSpan != null) "audio_span": audioSpan!.toJson(),
      if (configRevision != null) "config_revision": configRevision!,
      if (commandId != null) "command_id": commandId!,
      if (correlationId != null) "correlation_id": correlationId!,
      "type": type,
      "kind": kind,
      if (payload != null) "payload": payload!,
      if (attachments != null)
        "attachments": [for (final item in attachments!) item.toJson()],
    };
  }

  /// Returns a copy with the given fields replaced.
  EventPacket copyWith({
    String? sid,
    int? ttl,
    int? epoch,
    int? seq,
    int? ts,
    String? src,
    Object? eventId = _unset,
    Object? turnId = _unset,
    Object? responseId = _unset,
    Object? segmentId = _unset,
    Object? producerId = _unset,
    Object? revision = _unset,
    Object? finalValue = _unset,
    Object? audioSpan = _unset,
    Object? configRevision = _unset,
    Object? commandId = _unset,
    Object? correlationId = _unset,
    String? kind,
    Object? payload = _unset,
    Object? attachments = _unset,
    Object? extraFields = _unset,
  }) {
    return EventPacket(
      sid: sid ?? this.sid,
      ttl: ttl ?? this.ttl,
      epoch: epoch ?? this.epoch,
      seq: seq ?? this.seq,
      ts: ts ?? this.ts,
      src: src ?? this.src,
      eventId: identical(eventId, _unset) ? this.eventId : eventId as String?,
      turnId: identical(turnId, _unset) ? this.turnId : turnId as String?,
      responseId: identical(responseId, _unset)
          ? this.responseId
          : responseId as String?,
      segmentId: identical(segmentId, _unset)
          ? this.segmentId
          : segmentId as String?,
      producerId: identical(producerId, _unset)
          ? this.producerId
          : producerId as String?,
      revision: identical(revision, _unset) ? this.revision : revision as int?,
      finalValue: identical(finalValue, _unset)
          ? this.finalValue
          : finalValue as bool?,
      audioSpan: identical(audioSpan, _unset)
          ? this.audioSpan
          : audioSpan as AudioSpan?,
      configRevision: identical(configRevision, _unset)
          ? this.configRevision
          : configRevision as int?,
      commandId: identical(commandId, _unset)
          ? this.commandId
          : commandId as String?,
      correlationId: identical(correlationId, _unset)
          ? this.correlationId
          : correlationId as String?,
      kind: kind ?? this.kind,
      payload: identical(payload, _unset)
          ? this.payload
          : payload as Map<String, Object?>?,
      attachments: identical(attachments, _unset)
          ? this.attachments
          : attachments as List<Attachment>?,
      extraFields: identical(extraFields, _unset)
          ? this.extraFields
          : extraFields as Map<String, Object?>,
    );
  }
}

/// Stage 1 event catalog (SPEC 5). MVP yes and reserved/roadmap names are listed together; the catalog is informative for sending code and is not enforced when receiving, because unknown event names must be tolerated.
abstract final class EventKinds {
  /// `session.started`.
  static const String sessionStarted = "session.started";

  /// `session.error`.
  static const String sessionError = "session.error";

  /// `session.ended`.
  static const String sessionEnded = "session.ended";

  /// `speech.started`.
  static const String speechStarted = "speech.started";

  /// `speech.stopped`.
  static const String speechStopped = "speech.stopped";

  /// `text.input`.
  static const String textInput = "text.input";

  /// `text.delta`.
  static const String textDelta = "text.delta";

  /// `text.final`.
  static const String textFinal = "text.final";

  /// `transcript.partial`.
  static const String transcriptPartial = "transcript.partial";

  /// `transcript.final`.
  static const String transcriptFinal = "transcript.final";

  /// `annotation`.
  static const String annotation = "annotation";

  /// `thinking`.
  static const String thinking = "thinking";

  /// `response.started`.
  static const String responseStarted = "response.started";

  /// `response.completed`.
  static const String responseCompleted = "response.completed";

  /// `response.cancelled`.
  static const String responseCancelled = "response.cancelled";

  /// `cancel`.
  static const String cancel = "cancel";

  /// `playback.progress`.
  static const String playbackProgress = "playback.progress";

  /// `tool.call`.
  static const String toolCall = "tool.call";

  /// `tool.status`.
  static const String toolStatus = "tool.status";

  /// `tool.result`.
  static const String toolResult = "tool.result";

  /// `confirmation.required`.
  static const String confirmationRequired = "confirmation.required";

  /// `confirmation.response`.
  static const String confirmationResponse = "confirmation.response";

  /// `task.started`.
  static const String taskStarted = "task.started";

  /// `task.progress`.
  static const String taskProgress = "task.progress";

  /// `task.completed`.
  static const String taskCompleted = "task.completed";

  /// `task.failed`.
  static const String taskFailed = "task.failed";

  /// `attachment.added`.
  static const String attachmentAdded = "attachment.added";

  /// `context.compacted`.
  static const String contextCompacted = "context.compacted";

  /// `notice`.
  static const String notice = "notice";

  /// `config.changed`.
  static const String configChanged = "config.changed";

  /// `plugin.event`.
  static const String pluginEvent = "plugin.event";

  /// `audio.gap`.
  static const String audioGap = "audio.gap";

  /// `activation.detected`.
  static const String activationDetected = "activation.detected";

  /// `config.proposal`.
  static const String configProposal = "config.proposal";

  /// All catalogued values.
  static const Set<String> values = <String>{
    sessionStarted,
    sessionError,
    sessionEnded,
    speechStarted,
    speechStopped,
    textInput,
    textDelta,
    textFinal,
    transcriptPartial,
    transcriptFinal,
    annotation,
    thinking,
    responseStarted,
    responseCompleted,
    responseCancelled,
    cancel,
    playbackProgress,
    toolCall,
    toolStatus,
    toolResult,
    confirmationRequired,
    confirmationResponse,
    taskStarted,
    taskProgress,
    taskCompleted,
    taskFailed,
    attachmentAdded,
    contextCompacted,
    notice,
    configChanged,
    pluginEvent,
    audioGap,
    activationDetected,
    configProposal,
  };
}
