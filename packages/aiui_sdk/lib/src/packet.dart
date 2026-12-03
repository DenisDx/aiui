/// Common contract of aiui packets (SPEC 4.1).
library;

/// Fields shared by every packet that travels through the router and graph.
///
/// The concrete types are generated from `schema/*.schema.json` into
/// `src/generated/packets.g.dart`: [AudioPacket] and [EventPacket] implement
/// this interface. Nodes receive packets through this type; `audio` and
/// `event`-specific fields stay available through the concrete classes.
abstract interface class Packet {
  /// Session id; used to find the session object.
  String get sid;

  /// Loop counter; at 0 the packet is dropped with a warning.
  int get ttl;

  /// Response generation; stale packets are dropped.
  int get epoch;

  /// Sequence number within a stream.
  int get seq;

  /// Creation time in milliseconds.
  int get ts;

  /// Packet type: `audio` or `event`.
  String get type;

  /// Subtype: event name, or `start` / `data` / `end` for audio.
  String get kind;

  /// Source node.
  String get src;

  /// Fields received but not declared by the schema, preserved verbatim.
  Map<String, Object?> get extraFields;
}
