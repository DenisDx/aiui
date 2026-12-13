# aiui client — thin-client voice graph in server graph mode

Status: completed (T62, 2026-12-13)
Approval: user instruction 2026-12-13 (server-team task `aiui_services/proposal_aiui_client_graph.md`)

## Scope and requirements

In server graph mode (`aiui_graph` → `/ws/v1/graph`) the client connects but sends
no microphone audio, so the model never answers and the server closes the session
after its 120 s idle timeout. Root cause: the client builds its **local** voice
graph from the account config's `nodes` branch, which currently holds the
**server** graph (`aiui_graph` / `qwen_live_sound_llm` / `context_builder` /
`tool_caller`) — it has no `sound_device` (microphone) or `screen_chat`
(display), so nothing reaches the `aiui_graph` node.

Fix: the client must use its **own fixed thin-client graph**
(`sound_device → aiui_graph → sound_device, screen_chat`) in server graph mode
and never load the server's `nodes` as the local graph. The server's `nodes`
describes the server's internal graph and is opaque to the client.

## Implementation plan

- [x] Add a client-side default for the thin-client graph
      (`aiui_graph → {sound_device, screen_chat}`, `sound_device → {aiui_graph}`,
      `screen_chat → {aiui_graph}`) — `lib/app/server_graph.dart`
      (`serverThinClientGraphNodes` + `isServerGraphMode`).
- [x] In `VoiceGraphBuilder.loadGraph()`, when the config's `nodes` branch has an
      enabled `aiui_graph` node, build from the fixed thin-client graph instead of
      the authored `nodes`. Keep the existing fallbacks otherwise (authored
      `nodes` → bundled `voice_graph.json5` asset).
- [x] Reuse the same thin-client graph constant in the Settings "Set mode"
      `server_full` preset (`settings_page.dart`) so the two stay in sync.
- [x] Tests: `aiui_graph` present → thin-client graph is built (sound/chat nodes
      captured); authored offline `nodes` still builds the offline graph;
      `enabled: false` does not select the thin-client graph.

## Deferred findings

- F1 (low): `VoiceGraphBuilder.configSignature()` still hashes the authored
  `appConfig.nodes`. In server mode the server's internal graph is opaque, so a
  server-synced `nodes` edit closes and rebuilds an identical thin-client graph
  (a needless session restart, not a wrong graph). Fix later by hashing
  `serverThinClientGraphNodes` when `isServerGraphMode(appConfig.nodes)`.

## Acceptance and verification

- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
- In server graph mode the client sends microphone audio to `/ws/v1/graph`
  (server logs received audio), and a full voice round-trip works.
