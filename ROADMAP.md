# aiui Roadmap

Future directions and deferred work. Entries here are **not implementation authorization**.
The binding Stage 1 requirements are in `SPEC.md`; the Stage 1 execution order is `SPEC.md` §15
(tracked near-term in `TODO.md`). The full deferred-items register is `SPEC.md` Appendix B —
it is authoritative and is not duplicated here.

## Stage 1 (current) — aiui MVP

Web-first Flutter client per `SPEC.md` v1.0.0: router/graph/packets, Qwen Audio Live voice
dialog, text + attachments, codex, tools (Brave web_search/web_fetch, memory, MCP), barge-in,
plugin SDK + demo plugin, aiset-flutter settings with json5 import/export, theming and
four-language UI infrastructure. Acceptance: `SPEC.md` §14.

## aiui + aiui services v1 — server-hosted Web mode (pulls forward parts of Stage 3)

Confirmed requirements recorded in `SPEC_.md` (2026-12-04). The server hosts the Flutter
Web app (app source as a separate git in the server tree) and the Web build runs a
connected mode: first-run wizard → default config through the load-origin server; graph on
the server with client tool relay; MCP (search + other tools) via a server-issued token; a
server proxy endpoint for DashScope model calls and Brave search/fetch (client passes
target + token; proxy sees but does not store keys — disclosure obligation stated to the
user); a balance screen (server-connected only) with the server-provided spending package
and mobile top-up via Google/Apple. This brings `aiui_client`/hybrid and the bridge into
the first aiui+aiui-services version for the Web build; standalone native mode remains.
Requests/contracts to the server team are exchanged via `aiui_services_request.md` (this
repo) ↔ an answers file in the server source dir; the server is developed separately at
`/workspace/aiui_services/`.

### TODO — server-side graph execution (`aiui_graph`)

`NodeAIUIGraph` (node type `aiui_graph`) is registered as a stub for the "smart speaker /
thin client" mode: the app is only a text+voice interface while STT, the model, tools and TTS
all run on the server. The node has no client-side tools or context and currently fails
explicitly with a non-fatal `aiui_graph_unavailable` error.

- **Prerequisite:** the server-side graph-execution function does not exist yet. It must
  accept microphone audio and typed text over one session and return answer audio plus
  text/status, running a whole graph on the server.
- Until it exists, `aiui_graph` must not be presented as usable. See `spec_graph.md`
  §NodeAIUIGraph and the aiui_services graph-execution roadmap.

## Stage 2 — ailang plugin (SPEC A.5, A.6 step 2)

Language-learning application built as an aiui plugin (separate git project in `plugins/`).
`ailang.md` is rewritten at the start of Stage 2. Word pools, exercises, pronunciation panel,
own codex/tools/settings. Plugin additions sit on `event` links only; sound streams unchanged.
Telegram/WhatsApp channels and proactive messages: Stage 2+.

## Stage 3 — aiuisrv server + client mode (SPEC A.4, A.8)

Python asyncio server sharing the envelope/event schemas (`schema/`): one working chain
input → ContextBuilder → main LLM → outputs, user accounts/balances, secp256k1 auth,
user storage, XiaoZhi/WebRTC/Asterisk endpoints. aiui gains `aiui_client`/`hybrid` execution
modes (keys reserved in Stage 1, SPEC §19); `aiui_live_sound_llm` stub becomes a real node.

## Stage 4 — bridge scheme (SPEC A.6 step 4)

aiuisrv as backend for ailang: server-side inference, plugin-specific tools called back on the
client; aiui↔aiuisrv protocol supports remote node/tool invocation (`call_id`, `sid` reserved).

## Cross-cutting deferred directions (see SPEC Appendix B for the full register)

- **Plugin extraction of model/tool wrappers** (planned phase): move the `NodeLLM` wrappers
  (`NodeQwenLiveSoundLLM`, and future text/other model wrappers) into plugins — a neural-network
  type is then added by a plugin without touching the app; later the tool wrappers and the tools
  themselves become plugins too, so third parties ship their own tools entirely outside the app.
  Prerequisite: derive a node's `NodeKindDescriptor` from its registered node (not hardcoded in
  bootstrap).
- Wake phrases / continuous listening / activation state machine (A.7); `barge_in.trigger = wake_phrase`.
- Classic STT → LLM → TTS pipeline nodes; parallel analyzers, several STTs, ResultResolver (A.9).
- Context compression/update for non-self-managing models; artifact store.
- Profiles and session overrides (A.11); `primary` settings flag and simple/advanced UI modes.
- Platforms after Web: Android first (cross-platform code from day one), then iOS, possibly desktop (A.10).
- Local STDIO MCP via native host/bridge; device-direct web_fetch fallback (explicitly not in v1).
- Traditional Chinese locale, RTL; translation of configuration descriptors; ru/zh-Hans/yue quality review.
- Diagnostics replay and per-platform numeric acceptance profiles (before release).
- **Per-app identity** (multi-app configs on one seed): consider extending the account identity from the
  pair `email : key` to a triplet `email : key : app_name`, so one e-mail can hold several per-application
  accounts while still using a single 12-word recovery seed. TBD — see the server file-storage amendment in
  `SPEC_.md`.