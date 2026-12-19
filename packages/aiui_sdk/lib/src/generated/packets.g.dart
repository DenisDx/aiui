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

int _readInt(Object? value, String field, String owner) {
  if (value is int) return value;
  if (value is double && value.isFinite && value == value.truncateToDouble()) {
    return value.toInt();
  }
  throw FormatException(
    '$owner.$field must be an integer, got ${value.runtimeType}',
  );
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
  /// Throws [FormatException] when a required field is missing, a value has the wrong type, an optional non-nullable field is explicitly null, or a schema rule (constant, enumeration, numeric bound or cross-field rule) is violated.
  factory AudioDescriptor.fromJson(Map<String, Object?> json) {
    final packet = AudioDescriptor(
      streamId: _readString(json["stream_id"], "stream_id", "AudioDescriptor"),
      role: _readString(json["role"], "role", "AudioDescriptor"),
      codec: _readString(json["codec"], "codec", "AudioDescriptor"),
      sampleRate: _readInt(
        json["sample_rate"],
        "sample_rate",
        "AudioDescriptor",
      ),
      channels: _readInt(json["channels"], "channels", "AudioDescriptor"),
      frameMs: _readInt(json["frame_ms"], "frame_ms", "AudioDescriptor"),
      framing: _readString(json["framing"], "framing", "AudioDescriptor"),
      bitrate: json.containsKey("bitrate")
          ? _readInt(json["bitrate"], "bitrate", "AudioDescriptor")
          : null,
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
    packet.validate();
    return packet;
  }

  /// Validates this value in every build mode.
  ///
  /// Enforces the schema constants, enumerations, numeric lower bounds, cross-field `x-checks` rules and recursively validates nested values. `fromJson` calls it, and runtime code calls it for programmatically constructed packets (the router primary check).
  ///
  /// Throws [FormatException] when a rule is violated.
  void validate() {
    final packet = this;
    if (!const <String>{
      "pcm_s16le",
      "pcm_f32le",
      "opus",
      "mulaw",
      "alaw",
      "mp3",
      "wav",
    }.contains(codec)) {
      throw FormatException(
        'AudioDescriptor.codec has unsupported value "$codec"',
      );
    }
    if (!const <int>{8000, 16000, 24000, 48000}.contains(sampleRate)) {
      throw FormatException(
        'AudioDescriptor.sample_rate has unsupported value ${sampleRate.toString()}',
      );
    }
    if (!const <int>{1, 2}.contains(channels)) {
      throw FormatException(
        'AudioDescriptor.channels has unsupported value ${channels.toString()}',
      );
    }
    if (!const <int>{10, 20, 40, 60}.contains(frameMs)) {
      throw FormatException(
        'AudioDescriptor.frame_ms has unsupported value ${frameMs.toString()}',
      );
    }
    if (!const <String>{"raw", "ogg", "rtp"}.contains(framing)) {
      throw FormatException(
        'AudioDescriptor.framing has unsupported value "$framing"',
      );
    }
    if (packet.bitrate != null && packet.bitrate! < 0) {
      throw FormatException("bitrate must not be negative");
    }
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

  /// Fields present in the JSON input but not declared by the schema. Unknown fields are preserved and re-emitted (SPEC 4.1).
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

/// One audio frame or stream boundary. `descriptor` is required when kind is `start`; `data` and `end` carry a top-level `stream_id`, and when both `stream_id` and `descriptor.stream_id` occur they must agree. `frame_ts` is required on every packet. These cross-field rules are declared language-neutrally as `x-checks` using wire field names and enforced by the generated `validate()` (called by `fromJson` and by runtime validation of programmatically constructed packets).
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
    this.turnIdPresent,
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
    this.streamId,
    required this.frameTs,
    this.descriptor,
    this.speech,
    this.data,
    this.extraFields = const <String, Object?>{},
  });

  /// Parses a [AudioPacket] from decoded JSON.
  ///
  /// Throws [FormatException] when a required field is missing, a value has the wrong type, an optional non-nullable field is explicitly null, or a schema rule (constant, enumeration, numeric bound or cross-field rule) is violated.
  factory AudioPacket.fromJson(Map<String, Object?> json) {
    final packet = AudioPacket(
      sid: _readString(json["sid"], "sid", "AudioPacket"),
      ttl: _readInt(json["ttl"], "ttl", "AudioPacket"),
      epoch: _readInt(json["epoch"], "epoch", "AudioPacket"),
      seq: _readInt(json["seq"], "seq", "AudioPacket"),
      ts: _readInt(json["ts"], "ts", "AudioPacket"),
      src: _readString(json["src"], "src", "AudioPacket"),
      eventId: json.containsKey("event_id")
          ? _readString(json["event_id"], "event_id", "AudioPacket")
          : null,
      turnId: json["turn_id"] == null
          ? null
          : _readString(json["turn_id"], "turn_id", "AudioPacket"),
      turnIdPresent: json.containsKey("turn_id") ? true : null,
      responseId: json.containsKey("response_id")
          ? _readString(json["response_id"], "response_id", "AudioPacket")
          : null,
      segmentId: json.containsKey("segment_id")
          ? _readString(json["segment_id"], "segment_id", "AudioPacket")
          : null,
      producerId: json.containsKey("producer_id")
          ? _readString(json["producer_id"], "producer_id", "AudioPacket")
          : null,
      revision: json.containsKey("revision")
          ? _readInt(json["revision"], "revision", "AudioPacket")
          : null,
      finalValue: json.containsKey("final")
          ? _readBool(json["final"], "final", "AudioPacket")
          : null,
      audioSpan: json.containsKey("audio_span")
          ? AudioSpan.fromJson(
              _readObject(json["audio_span"], "audio_span", "AudioPacket"),
            )
          : null,
      configRevision: json.containsKey("config_revision")
          ? _readInt(json["config_revision"], "config_revision", "AudioPacket")
          : null,
      commandId: json.containsKey("command_id")
          ? _readString(json["command_id"], "command_id", "AudioPacket")
          : null,
      correlationId: json.containsKey("correlation_id")
          ? _readString(json["correlation_id"], "correlation_id", "AudioPacket")
          : null,
      type: _readString(json["type"], "type", "AudioPacket"),
      kind: _readString(json["kind"], "kind", "AudioPacket"),
      streamId: json.containsKey("stream_id")
          ? _readString(json["stream_id"], "stream_id", "AudioPacket")
          : null,
      frameTs: _readInt(json["frame_ts"], "frame_ts", "AudioPacket"),
      descriptor: json.containsKey("descriptor")
          ? AudioDescriptor.fromJson(
              _readObject(json["descriptor"], "descriptor", "AudioPacket"),
            )
          : null,
      speech: json.containsKey("speech")
          ? _readBool(json["speech"], "speech", "AudioPacket")
          : null,
      data: json.containsKey("data")
          ? _readBytes(json["data"], "data", "AudioPacket")
          : null,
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
        "stream_id",
        "frame_ts",
        "descriptor",
        "speech",
        "data",
      }),
    );
    packet.validate();
    return packet;
  }

  /// Validates this value in every build mode.
  ///
  /// Enforces the schema constants, enumerations, numeric lower bounds, cross-field `x-checks` rules and recursively validates nested values. `fromJson` calls it, and runtime code calls it for programmatically constructed packets (the router primary check).
  ///
  /// Throws [FormatException] when a rule is violated.
  @override
  void validate() {
    final packet = this;
    if (type != "audio") {
      throw FormatException('AudioPacket.type must be "audio", got "$type"');
    }
    if (!const <String>{"start", "data", "end"}.contains(kind)) {
      throw FormatException('AudioPacket.kind has unsupported value "$kind"');
    }
    if (packet.ttl < 0) {
      throw FormatException("ttl must not be negative");
    }
    if (packet.epoch < 0) {
      throw FormatException("epoch must not be negative");
    }
    if (packet.seq < 0) {
      throw FormatException("seq must not be negative");
    }
    if (packet.ts < 0) {
      throw FormatException("ts must not be negative");
    }
    if (packet.revision != null && packet.revision! < 0) {
      throw FormatException("revision must not be negative");
    }
    if (packet.configRevision != null && packet.configRevision! < 0) {
      throw FormatException("config_revision must not be negative");
    }
    if ((packet.kind == "data" || packet.kind == "end") &&
        packet.streamId == null) {
      throw FormatException(
        "stream_id is required on audio data and end packets",
      );
    }
    if (packet.kind == "start" && packet.descriptor == null) {
      throw FormatException("descriptor is required on the audio start packet");
    }
    if (packet.streamId != null &&
        packet.descriptor?.streamId != null &&
        packet.streamId != packet.descriptor?.streamId) {
      throw FormatException(
        "top-level stream_id must equal descriptor.stream_id",
      );
    }
    if (packet.kind == "start" && packet.frameTs != 0) {
      throw FormatException("frame_ts must be 0 on the audio start packet");
    }
    if (packet.frameTs < 0) {
      throw FormatException("frame_ts must not be negative");
    }
    audioSpan?.validate();
    descriptor?.validate();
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

  /// Creation time in milliseconds; the same meaning for every packet type, including audio (SPEC_.md).
  @override
  final int ts;

  /// Source node.
  @override
  final String src;

  /// Unique event id, used for deduplication on re-delivery.
  @override
  final String? eventId;

  /// User utterance and the dialogue operations tied to it; may be null before activation.
  @override
  final String? turnId;

  /// Wire presence of the nullable [`turnId`] field.
  ///
  /// Canonical states:
  /// * `turnId == null` and `turnIdPresent == null`: the key was absent.
  /// * `turnId == null` and `turnIdPresent == true`: the key was an explicit JSON null.
  /// * `turnId != null`: the key is present with a value.
  ///
  /// Serialization writes the key when `turnId != null`
  /// or `turnIdPresent == true`; a false flag never hides a non-null value.
  final bool? turnIdPresent;

  /// Response the packet belongs to.
  @override
  final String? responseId;

  /// Stream segment the packet belongs to.
  @override
  final String? segmentId;

  /// Node or provider that produced the result.
  @override
  final String? producerId;

  /// Monotonic revision of a result that is updated.
  @override
  final int? revision;

  /// The producer has finished this result.
  @override
  final bool? finalValue;

  /// Interval on the source audio timeline.
  @override
  final AudioSpan? audioSpan;

  /// Configuration revision the packet was produced under.
  @override
  final int? configRevision;

  /// Command the packet answers.
  @override
  final String? commandId;

  /// Free correlation key linking a command to its answer.
  @override
  final String? correlationId;

  /// Packet type; always `audio`.
  @override
  final String type;

  /// Stream boundary or data frame.
  @override
  final String kind;

  /// Top-level stream id; required on `data` and `end`. On `start` the descriptor carries it; when both occur they must agree.
  final String? streamId;

  /// Frame position in milliseconds from stream start; 0 on the start packet. `ts` remains the packet creation time.
  final int frameTs;

  /// Stream descriptor; required on the first (start) packet.
  final AudioDescriptor? descriptor;

  /// Optional voice activity flag for this frame.
  final bool? speech;

  /// Frame payload, base64-encoded in JSON.
  final Uint8List? data;

  /// Fields present in the JSON input but not declared by the schema. Unknown fields are preserved and re-emitted (SPEC 4.1).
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
      if (turnId != null || (turnIdPresent ?? false)) "turn_id": turnId,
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
      if (streamId != null) "stream_id": streamId!,
      "frame_ts": frameTs,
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
    bool? turnIdPresent,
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
    Object? streamId = _unset,
    int? frameTs,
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
      turnIdPresent: identical(turnId, _unset)
          ? (turnIdPresent ?? this.turnIdPresent)
          : (turnIdPresent ?? (turnId != null)),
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
      streamId: identical(streamId, _unset)
          ? this.streamId
          : streamId as String?,
      frameTs: frameTs ?? this.frameTs,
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
    this.turnIdPresent,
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
  /// Throws [FormatException] when a required field is missing, a value has the wrong type, an optional non-nullable field is explicitly null, or a schema rule (constant, enumeration, numeric bound or cross-field rule) is violated.
  factory Envelope.fromJson(Map<String, Object?> json) {
    final packet = Envelope(
      sid: _readString(json["sid"], "sid", "Envelope"),
      ttl: _readInt(json["ttl"], "ttl", "Envelope"),
      epoch: _readInt(json["epoch"], "epoch", "Envelope"),
      seq: _readInt(json["seq"], "seq", "Envelope"),
      ts: _readInt(json["ts"], "ts", "Envelope"),
      type: _readString(json["type"], "type", "Envelope"),
      kind: _readString(json["kind"], "kind", "Envelope"),
      src: _readString(json["src"], "src", "Envelope"),
      eventId: json.containsKey("event_id")
          ? _readString(json["event_id"], "event_id", "Envelope")
          : null,
      turnId: json["turn_id"] == null
          ? null
          : _readString(json["turn_id"], "turn_id", "Envelope"),
      turnIdPresent: json.containsKey("turn_id") ? true : null,
      responseId: json.containsKey("response_id")
          ? _readString(json["response_id"], "response_id", "Envelope")
          : null,
      segmentId: json.containsKey("segment_id")
          ? _readString(json["segment_id"], "segment_id", "Envelope")
          : null,
      producerId: json.containsKey("producer_id")
          ? _readString(json["producer_id"], "producer_id", "Envelope")
          : null,
      revision: json.containsKey("revision")
          ? _readInt(json["revision"], "revision", "Envelope")
          : null,
      finalValue: json.containsKey("final")
          ? _readBool(json["final"], "final", "Envelope")
          : null,
      audioSpan: json.containsKey("audio_span")
          ? AudioSpan.fromJson(
              _readObject(json["audio_span"], "audio_span", "Envelope"),
            )
          : null,
      configRevision: json.containsKey("config_revision")
          ? _readInt(json["config_revision"], "config_revision", "Envelope")
          : null,
      commandId: json.containsKey("command_id")
          ? _readString(json["command_id"], "command_id", "Envelope")
          : null,
      correlationId: json.containsKey("correlation_id")
          ? _readString(json["correlation_id"], "correlation_id", "Envelope")
          : null,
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
    packet.validate();
    return packet;
  }

  /// Validates this value in every build mode.
  ///
  /// Enforces the schema constants, enumerations, numeric lower bounds, cross-field `x-checks` rules and recursively validates nested values. `fromJson` calls it, and runtime code calls it for programmatically constructed packets (the router primary check).
  ///
  /// Throws [FormatException] when a rule is violated.
  void validate() {
    final packet = this;
    if (packet.ttl < 0) {
      throw FormatException("ttl must not be negative");
    }
    if (packet.epoch < 0) {
      throw FormatException("epoch must not be negative");
    }
    if (packet.seq < 0) {
      throw FormatException("seq must not be negative");
    }
    if (packet.ts < 0) {
      throw FormatException("ts must not be negative");
    }
    if (packet.revision != null && packet.revision! < 0) {
      throw FormatException("revision must not be negative");
    }
    if (packet.configRevision != null && packet.configRevision! < 0) {
      throw FormatException("config_revision must not be negative");
    }
    audioSpan?.validate();
  }

  /// Session id; the router and every node use it to find the session.
  final String sid;

  /// Decreasing loop counter. At 0 the packet is dropped and a warning is logged.
  final int ttl;

  /// Response generation; stale packets are dropped.
  final int epoch;

  /// Sequence number within a stream.
  final int seq;

  /// Creation time in milliseconds; the same meaning for every packet type, including audio (SPEC_.md).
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

  /// Wire presence of the nullable [`turnId`] field.
  ///
  /// Canonical states:
  /// * `turnId == null` and `turnIdPresent == null`: the key was absent.
  /// * `turnId == null` and `turnIdPresent == true`: the key was an explicit JSON null.
  /// * `turnId != null`: the key is present with a value.
  ///
  /// Serialization writes the key when `turnId != null`
  /// or `turnIdPresent == true`; a false flag never hides a non-null value.
  final bool? turnIdPresent;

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

  /// Fields present in the JSON input but not declared by the schema. Unknown fields are preserved and re-emitted (SPEC 4.1).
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
      if (turnId != null || (turnIdPresent ?? false)) "turn_id": turnId,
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
    bool? turnIdPresent,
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
      turnIdPresent: identical(turnId, _unset)
          ? (turnIdPresent ?? this.turnIdPresent)
          : (turnIdPresent ?? (turnId != null)),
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
  /// Throws [FormatException] when a required field is missing, a value has the wrong type, an optional non-nullable field is explicitly null, or a schema rule (constant, enumeration, numeric bound or cross-field rule) is violated.
  factory AudioSpan.fromJson(Map<String, Object?> json) {
    final packet = AudioSpan(
      startMs: _readInt(json["start_ms"], "start_ms", "AudioSpan"),
      endMs: _readInt(json["end_ms"], "end_ms", "AudioSpan"),
      extraFields: _extraFields(json, const <String>{"start_ms", "end_ms"}),
    );
    packet.validate();
    return packet;
  }

  /// Validates this value in every build mode.
  ///
  /// Enforces the schema constants, enumerations, numeric lower bounds, cross-field `x-checks` rules and recursively validates nested values. `fromJson` calls it, and runtime code calls it for programmatically constructed packets (the router primary check).
  ///
  /// Throws [FormatException] when a rule is violated.
  void validate() {
    final packet = this;
    if (packet.startMs < 0) {
      throw FormatException("start_ms must not be negative");
    }
    if (packet.endMs < 0) {
      throw FormatException("end_ms must not be negative");
    }
  }

  /// Inclusive start offset in milliseconds.
  final int startMs;

  /// Exclusive end offset in milliseconds.
  final int endMs;

  /// Fields present in the JSON input but not declared by the schema. Unknown fields are preserved and re-emitted (SPEC 4.1).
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

/// A file, photo or video carried inside an event. Exactly one of `uri` and `data` is required; large content is referenced by `uri`.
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
  /// Throws [FormatException] when a required field is missing, a value has the wrong type, an optional non-nullable field is explicitly null, or a schema rule (constant, enumeration, numeric bound or cross-field rule) is violated.
  factory Attachment.fromJson(Map<String, Object?> json) {
    final packet = Attachment(
      id: _readString(json["id"], "id", "Attachment"),
      mime: _readString(json["mime"], "mime", "Attachment"),
      size: _readInt(json["size"], "size", "Attachment"),
      uri: json.containsKey("uri")
          ? _readString(json["uri"], "uri", "Attachment")
          : null,
      data: json.containsKey("data")
          ? _readBytes(json["data"], "data", "Attachment")
          : null,
      extraFields: _extraFields(json, const <String>{
        "id",
        "mime",
        "size",
        "uri",
        "data",
      }),
    );
    packet.validate();
    return packet;
  }

  /// Validates this value in every build mode.
  ///
  /// Enforces the schema constants, enumerations, numeric lower bounds, cross-field `x-checks` rules and recursively validates nested values. `fromJson` calls it, and runtime code calls it for programmatically constructed packets (the router primary check).
  ///
  /// Throws [FormatException] when a rule is violated.
  void validate() {
    final packet = this;
    if (((packet.uri != null ? 1 : 0) + (packet.data != null ? 1 : 0)) != 1) {
      throw FormatException("exactly one of `uri` and `data` is required");
    }
    if (packet.size < 0) {
      throw FormatException("size must not be negative");
    }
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

  /// Fields present in the JSON input but not declared by the schema. Unknown fields are preserved and re-emitted (SPEC 4.1).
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
    this.turnIdPresent,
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
  /// Throws [FormatException] when a required field is missing, a value has the wrong type, an optional non-nullable field is explicitly null, or a schema rule (constant, enumeration, numeric bound or cross-field rule) is violated.
  factory EventPacket.fromJson(Map<String, Object?> json) {
    final packet = EventPacket(
      sid: _readString(json["sid"], "sid", "EventPacket"),
      ttl: _readInt(json["ttl"], "ttl", "EventPacket"),
      epoch: _readInt(json["epoch"], "epoch", "EventPacket"),
      seq: _readInt(json["seq"], "seq", "EventPacket"),
      ts: _readInt(json["ts"], "ts", "EventPacket"),
      src: _readString(json["src"], "src", "EventPacket"),
      eventId: json.containsKey("event_id")
          ? _readString(json["event_id"], "event_id", "EventPacket")
          : null,
      turnId: json["turn_id"] == null
          ? null
          : _readString(json["turn_id"], "turn_id", "EventPacket"),
      turnIdPresent: json.containsKey("turn_id") ? true : null,
      responseId: json.containsKey("response_id")
          ? _readString(json["response_id"], "response_id", "EventPacket")
          : null,
      segmentId: json.containsKey("segment_id")
          ? _readString(json["segment_id"], "segment_id", "EventPacket")
          : null,
      producerId: json.containsKey("producer_id")
          ? _readString(json["producer_id"], "producer_id", "EventPacket")
          : null,
      revision: json.containsKey("revision")
          ? _readInt(json["revision"], "revision", "EventPacket")
          : null,
      finalValue: json.containsKey("final")
          ? _readBool(json["final"], "final", "EventPacket")
          : null,
      audioSpan: json.containsKey("audio_span")
          ? AudioSpan.fromJson(
              _readObject(json["audio_span"], "audio_span", "EventPacket"),
            )
          : null,
      configRevision: json.containsKey("config_revision")
          ? _readInt(json["config_revision"], "config_revision", "EventPacket")
          : null,
      commandId: json.containsKey("command_id")
          ? _readString(json["command_id"], "command_id", "EventPacket")
          : null,
      correlationId: json.containsKey("correlation_id")
          ? _readString(json["correlation_id"], "correlation_id", "EventPacket")
          : null,
      type: _readString(json["type"], "type", "EventPacket"),
      kind: _readString(json["kind"], "kind", "EventPacket"),
      payload: json.containsKey("payload")
          ? _readObject(json["payload"], "payload", "EventPacket")
          : null,
      attachments: json.containsKey("attachments")
          ? _readList(
              json["attachments"],
              "attachments",
              "EventPacket",
              (item) => Attachment.fromJson(
                _readObject(item, "attachments[]", "EventPacket"),
              ),
            )
          : null,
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
    packet.validate();
    return packet;
  }

  /// Validates this value in every build mode.
  ///
  /// Enforces the schema constants, enumerations, numeric lower bounds, cross-field `x-checks` rules and recursively validates nested values. `fromJson` calls it, and runtime code calls it for programmatically constructed packets (the router primary check).
  ///
  /// Throws [FormatException] when a rule is violated.
  @override
  void validate() {
    final packet = this;
    if (type != "event") {
      throw FormatException('EventPacket.type must be "event", got "$type"');
    }
    if (packet.ttl < 0) {
      throw FormatException("ttl must not be negative");
    }
    if (packet.epoch < 0) {
      throw FormatException("epoch must not be negative");
    }
    if (packet.seq < 0) {
      throw FormatException("seq must not be negative");
    }
    if (packet.ts < 0) {
      throw FormatException("ts must not be negative");
    }
    if (packet.revision != null && packet.revision! < 0) {
      throw FormatException("revision must not be negative");
    }
    if (packet.configRevision != null && packet.configRevision! < 0) {
      throw FormatException("config_revision must not be negative");
    }
    audioSpan?.validate();
    if (attachments != null) {
      for (final item in attachments!) {
        item.validate();
      }
    }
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

  /// Creation time in milliseconds; the same meaning for every packet type, including audio (SPEC_.md).
  @override
  final int ts;

  /// Source node.
  @override
  final String src;

  /// Unique event id, used for deduplication on re-delivery.
  @override
  final String? eventId;

  /// User utterance and the dialogue operations tied to it; may be null before activation.
  @override
  final String? turnId;

  /// Wire presence of the nullable [`turnId`] field.
  ///
  /// Canonical states:
  /// * `turnId == null` and `turnIdPresent == null`: the key was absent.
  /// * `turnId == null` and `turnIdPresent == true`: the key was an explicit JSON null.
  /// * `turnId != null`: the key is present with a value.
  ///
  /// Serialization writes the key when `turnId != null`
  /// or `turnIdPresent == true`; a false flag never hides a non-null value.
  final bool? turnIdPresent;

  /// Response the packet belongs to.
  @override
  final String? responseId;

  /// Stream segment the packet belongs to.
  @override
  final String? segmentId;

  /// Node or provider that produced the result.
  @override
  final String? producerId;

  /// Monotonic revision of a result that is updated.
  @override
  final int? revision;

  /// The producer has finished this result.
  @override
  final bool? finalValue;

  /// Interval on the source audio timeline.
  @override
  final AudioSpan? audioSpan;

  /// Configuration revision the packet was produced under.
  @override
  final int? configRevision;

  /// Command the packet answers.
  @override
  final String? commandId;

  /// Free correlation key linking a command to its answer.
  @override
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

  /// Fields present in the JSON input but not declared by the schema. Unknown fields are preserved and re-emitted (SPEC 4.1).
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
      if (turnId != null || (turnIdPresent ?? false)) "turn_id": turnId,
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
    bool? turnIdPresent,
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
      turnIdPresent: identical(turnId, _unset)
          ? (turnIdPresent ?? this.turnIdPresent)
          : (turnIdPresent ?? (turnId != null)),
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

  /// `text.note`.
  static const String textNote = "text.note";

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
    textNote,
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
