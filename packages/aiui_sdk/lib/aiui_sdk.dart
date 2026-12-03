/// Extension contracts for aiui.
///
/// This package is pure Dart and dependency-free, so plugins and the core
/// share the same data contracts without dependency cycles. It publishes:
///
/// * the language-neutral packet data types generated from `schema/`
///   (SPEC 4.5, acceptance A-15): [Packet], [AudioPacket], [EventPacket],
///   [AudioDescriptor] and the event catalog;
/// * the base [Node] contract and its port, capability and execution types
///   (SPEC 6.1).
///
/// The plugin, registry and hook-point contracts are introduced with the
/// plugin SDK (SPEC 11.2, 11.5).
library;

export 'src/generated/packets.g.dart';
export 'src/node.dart';
export 'src/packet.dart';

/// Version of the aiui SDK package.
const String aiuiSdkVersion = '0.1.0';
