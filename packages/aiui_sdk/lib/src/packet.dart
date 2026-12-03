/// Common contract of aiui packets (SPEC 4.1).
library;

import 'generated/packets.g.dart' show AudioSpan;

/// Fields shared by every packet that travels through the router and graph.
///
/// The concrete types are generated from `schema/*.schema.json` into
/// `src/generated/packets.g.dart`: [AudioPacket] and [EventPacket] implement
/// this interface. Nodes receive packets through this type; generic router and
/// node code reads the common envelope and correlation fields here without
/// downcasting. `audio` and `event`-specific fields stay available through the
/// concrete classes.
///
/// Optional correlation fields are `null` when absent. A field whose JSON type
/// allows `null` (`turn_id`) additionally records whether the key was present
/// in the serialized input on the concrete class (`turnIdPresent`).
abstract interface class Packet {
  /// Session id; used to find the session object.
  String get sid;

  /// Loop counter; at 0 the packet is dropped with a warning.
  int get ttl;

  /// Response generation; stale packets are dropped.
  int get epoch;

  /// Sequence number within a stream.
  int get seq;

  /// Creation time in milliseconds; the same meaning for every packet type.
  int get ts;

  /// Packet type: `audio` or `event`.
  String get type;

  /// Subtype: event name, or `start` / `data` / `end` for audio.
  String get kind;

  /// Source node.
  String get src;

  /// Unique event id, used for deduplication on re-delivery.
  String? get eventId;

  /// User utterance and the dialogue operations tied to it; may be null before
  /// activation.
  String? get turnId;

  /// Response the packet belongs to.
  String? get responseId;

  /// Stream segment the packet belongs to.
  String? get segmentId;

  /// Node or provider that produced the result.
  String? get producerId;

  /// Monotonic revision of a result that is updated.
  int? get revision;

  /// Whether the producer has finished this result (JSON key `final`).
  bool? get finalValue;

  /// Interval on the source audio timeline.
  AudioSpan? get audioSpan;

  /// Configuration revision the packet was produced under.
  int? get configRevision;

  /// Command the packet answers.
  String? get commandId;

  /// Free correlation key linking a command to its answer.
  String? get correlationId;

  /// Fields received but not declared by the schema, preserved verbatim.
  Map<String, Object?> get extraFields;

  /// Validates the packet against the schema rules in every build mode.
  ///
  /// The generated packet classes enforce JSON types in `fromJson`, but a
  /// packet constructed programmatically can still violate semantic rules:
  /// constants, enumerations, numeric lower bounds, cross-field rules
  /// (`x-checks`, for example exactly one of attachment `uri`/`data`) and
  /// nested values. The router calls this method on arrival, before queueing,
  /// so both paths share one validator generated from the same schemas.
  ///
  /// Throws [FormatException] when a rule is violated.
  void validate();
}
