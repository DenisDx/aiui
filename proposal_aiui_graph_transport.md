# aiui_graph client transport (wire the server graph)

Status: completed
Approval: user instruction 2026-12-10 ("server now supports the new format"; see `/workspace/aiui_services/spec_server_graph.md`)

Results (2026-12-10): implemented (T49), reviewed (T50 → reject, 12 findings), fixed (T51, all
client-side findings; 923/923 tests, analyze clean, web build OK), and two follow-ups fixed (T52):
inbound server packets are restamped to the client session `sid`/`epoch`, and `RouterChatBackend`
reports the `aiui_graph` connection state for `server_full` (928/928 tests). The wire codec matches
the server envelope byte-for-byte.

## Scope and requirements

Implement the real `AiuisrvTransport`/`AiuisrvSession` for the `aiui_graph` boundary node
(`lib/nodes/node_aiui_graph.dart`), so the client can stream microphone audio + typed text to the
server's whole graph (`/ws/v1/graph`) and receive answer audio + text/status. This replaces the
`UnavailableAiuiGraphTransport` stub (ROADMAP TODO "server-side graph execution").

- Server contract: `spec_server_graph.md` (authoritative) + the server implementation
  `src/aiui_services/graph/{envelope,endpoint,router,node,llm_node}.py`.
- Out of scope: `aiui_live_sound_llm` (thin pipe), the server-config settings UI, and the
  `context_builder`/`tool_caller` server nodes (those run server-side).

## Wire protocol (fixed by the server)

- **Endpoint**: `GET /ws/v1/graph`, WebSocket. Subprotocols offered by the client:
  `["aiui.v1", "aiui.auth.<base64url api_key>"]` (base64url, unpadded — `=` is not a valid
  subprotocol token character).
- **Events** = JSON text frames with the aiui envelope (SPEC §4.1): `type="event"`, `kind`, `sid`,
  `ttl`, `epoch`, `seq`, `ts`, `src`, `payload` + optional `event_id`/`turn_id`/`response_id`.
  The client SDK's `EventPacket.toJson()/fromJson()` already match this shape.
- **Audio** = binary frames with a fixed 24-byte header + PCM bytes:
  `magic "AU"` (2) + `version 1` (1) + `flags` (1; bit0 `final`, bit1 `end`) + `epoch` (u32 BE) +
  `stream_id` (u32 BE) + `seq` (u32 BE) + `ts` (u64 BE ms) + bytes.
- **Stream descriptor** sent once as an `audio.start` event: `payload` = `{stream_id (u32), role,
  codec, sample_rate, channels, frame_ms, framing}`. The `audio.end` event (or an `end`-flagged
  binary frame) closes a stream.
- **Ingress (client → server)** allow-list: `text.input`, `cancel`, `audio.start`, `audio.end`
  events, plus binary audio. The server rewrites the client `src`/`sid` itself (`_normalize_event`),
  so the client sends its own node id as `src`.
- **Egress (server → client)**: first `session.started` (payload: sid, protocol, epoch, nodes,
  supported_events), then audio + `text.delta`/`text.final`/`transcript.*`/`response.*`/
  `session.error`/`session.ended`/`audio.gap`/`tool.status`.

## Design

- **Envelope codec** (`lib/nodes/aiui/aiui_wire.dart`, new): `encodeEvent`/`decodeEvent` (via
  `EventPacket.toJson`/`fromJson`), `encodeAudio`/`decodeAudio` (the 24-byte `AU` header + bytes),
  and stream-descriptor event build/parse. A per-session **string ↔ uint32 stream-id map** bridges
  the client SDK's string `streamId` and the wire's u32 `stream_id` (outbound and inbound directions
  are independent).
- **WebSocket transport** (`AiuisrvWsTransport` + `AiuisrvWsSession`), web (`dart:js_interop`) and
  native (`dart:io`) backends mirroring `lib/nodes/qwen/qwen_ws_transport_{web,io}.dart`. The
  transport takes `origin` (resolved server base) + `tokenProvider` (the current account API key,
  read at connect time) and offers the two subprotocols. `AiuisrvSession` implements the existing
  seam (`events`, `sendAudio`, `sendEvent`, `cancel`, `close`); `cancel()` sends a `cancel` event.
- **Sid mapping**: the server generates its own `sid`; the transport rewrites every inbound packet's
  `sid` to the client session sid (from `AiuisrvConnectRequest.sid`) so the router routes it to the
  right session. The outbound `session.started`/`session.error` are forwarded as events.
- **Wiring** (`lib/app/bootstrap.dart`): extend `AiuisrvConnectRequest`/the transport constructor to
  carry `origin` + `tokenProvider`; register the `aiui_graph` node with the real transport when a
  server origin resolves. The API key comes from `accountSession?.apiToken ??
  secrets.lookup(SecretNames.serverApiToken)` (the same source the shell uses).

## Implementation plan

- [ ] Add `lib/nodes/aiui/aiui_wire.dart` (envelope + audio codec + stream-id map) with unit tests
      (round-trip, header layout, stream-id mapping).
- [ ] Add `AiuisrvWsTransport`/`AiuisrvWsSession` (web + io) with a fake-WebSocket test.
- [ ] Extend `AiuisrvConnectRequest` (origin + token) and wire `NodeAIUIGraph` in bootstrap.
- [ ] Sid rewrite + `session.started`/`session.error` handling in the session/transport.
- [ ] Update `ROADMAP.md` (server graph is now real, not a stub) and `ARCHITECTURE.md`.

## Acceptance and verification

- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
- Codec round-trip and transport tests pass; the node still reports a clear error when no server is
  configured.
- (Live interop with the running server is a separate manual step, not part of this unit work.)
