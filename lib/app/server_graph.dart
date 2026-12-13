/// The client's own voice graph for server graph mode (spec_graph §4.8).
///
/// In server graph mode the account configuration's `nodes` branch describes the
/// server's internal graph (`aiui_graph`, `qwen_live_sound_llm`, ...), which is
/// opaque to the client. The client builds this fixed thin-client graph instead:
/// microphone audio reaches `aiui_graph`, and answer audio/text come back to
/// `sound_device`/`screen_chat`. Both `VoiceGraphBuilder.loadGraph` and the
/// Settings `server_full` preset use this constant, so the two cannot drift.
library;

/// Node id of the server graph pipe (`/ws/v1/graph`).
const String serverGraphNodeId = 'aiui_graph';

/// The fixed thin-client graph used when [serverGraphNodeId] is present.
const Map<String, Object?> serverThinClientGraphNodes = <String, Object?>{
  serverGraphNodeId: <String, Object?>{
    'outputs': <String>['sound_device', 'screen_chat'],
  },
  'sound_device': <String, Object?>{'outputs': <String>[serverGraphNodeId]},
  'screen_chat': <String, Object?>{'outputs': <String>[serverGraphNodeId]},
};

/// Whether [nodes] declares server graph mode.
///
/// Server graph mode needs an `aiui_graph` node entry that is not disabled
/// (`enabled` defaults to `true`). Returns `false` for a missing or malformed
/// entry, so the authored `nodes` branch stays the graph source.
bool isServerGraphMode(Map<String, Object?> nodes) {
  final entry = nodes[serverGraphNodeId];
  if (entry is! Map) return false;
  return entry['enabled'] != false;
}
