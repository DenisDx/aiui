/// Extension contracts for aiui.
///
/// This package is pure Dart and Flutter-free, so plugins, the application and
/// the pure-Dart core share the same data contracts without dependency cycles.
/// It publishes:
///
/// * the language-neutral packet data types generated from `schema/`
///   (SPEC 4.5, acceptance A-15): [Packet], [AudioPacket], [EventPacket],
///   [AudioDescriptor] and the event catalog;
/// * the base [Node] contract and its port, capability and execution types
///   (SPEC 6.1);
/// * the plugin SDK (SPEC 11): the [AiuiPlugin] lifecycle, the [AiuiRegistry]
///   (`hook`, `overrideService`, `overrideWidget`, node/tool/UI/theme/
///   localization registrations), typed [HookPoints], service scopes, UI slot
///   names and the supporting tool, settings, codex and provider contracts.
///
/// UI contracts deliberately carry opaque content values instead of Flutter
/// `Widget`s: `aiui_core` imports this package and must stay pure Dart. The
/// application layer supplies and consumes Flutter widgets as that content.
library;

export 'src/contracts.dart';
export 'src/generated/packets.g.dart';
export 'src/hooks.dart';
export 'src/node.dart';
export 'src/packet.dart';
export 'src/plugin.dart';
export 'src/registry.dart';
export 'src/version.dart';
