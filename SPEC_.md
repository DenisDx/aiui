# SPEC_.md — approved amendments to SPEC.md

Accumulated approved amendments for later consolidation into `SPEC.md` by the user or a
separate external process. For the explicitly identified provisions below, these amendments
take precedence over the corresponding baseline provisions; all unaffected baseline
provisions remain effective. This file is not a development plan.

## Uniform packet `ts` (creation time); audio frame position in a separate field

Affected: SPEC.md §4.1 (envelope field `ts`), §4.2 (per-packet fields)
Approval: user decision 2026-12-03 — explicit answer to the coordinator's question resolving
the §4.1/§4.2 ambiguity (chosen option: "ts = creation, отдельное поле фрейма")
State: implemented
Change: `ts` in the packet envelope is the packet **creation time in milliseconds** for all
packet types, including `audio`. The §4.2 per-packet definition "`ts` (start of frame in
samples or ms from stream start — needed for AEC and playback accounting)" is replaced: the
audio frame position is carried by a new per-packet field **`frame_ts`** — integer
milliseconds from stream start (0 at stream start), required on audio packets. The
"in samples" unit variant is not used in Stage 1; mapping to the source sample scale remains
the responsibility of the timeline mechanism (`source_sample_offset`, §4.2). The stream
descriptor rules and the continuation `stream_id` rule of §4.2 are unchanged.
Reference: core-step1 finding F1; step1-review; implementation task step1-fixes
(schema/audio.schema.json, tool/gen_schema.py, generated classes, tests).

## Web search/fetch via same-origin MCP; Brave built-ins are native-only

Affected: SPEC.md §7.5 (web_search/web_fetch; decision 13 CORS rationale), §7.6 (MCP
defaults), §14 (A-04, A-05)
Approval: user decision 2026-12-03 — explicit answer to the coordinator's CORS question:
Brave tools work everywhere except the Web build; Web search is provided through MCP
(part of the first version) via a server preset BY DEFAULT at the same origin the Web
version was loaded from, offering `web-search` and `web-fetch`; no error is raised — the
Brave search setting simply does not exist in the Web build.
State: implemented (2026-12-03: native-only Brave registration in step4b-fixes; MCP
Streamable HTTP client + Web same-origin `origin` preset in step4c-mcp, verified by
fake-server tests and a read-only live initialize/tools/list smoke against a real MCP
server; browser-runtime verification of the Web path remains a tracked QA item)
Change:
- The Brave Search API sends no CORS headers (research-verified 2026-12-03); the §7.5
  rationale «through Brave to avoid browser CORS» holds only for avoiding direct page
  fetches, NOT for the Brave API call itself.
- The built-in Brave `web_search`/`web_fetch` tools are registered on NATIVE platforms
  only. In the Web build they are not registered and their settings are absent (no
  call-time error). The `memory` tools remain on all platforms.
- The Web default configuration presets an MCP server at the SAME ORIGIN from which the
  app was loaded, providing `web-search` and `web-fetch` tools; with that server connected,
  search and URL retrieval work on Web. An unreachable preset server follows MCP-04
  (non-fatal, does not block startup). Import safety (SAFE-01) is unchanged: the preset is
  a shipped default, not an imported permission.
- A-04/A-05 acceptance: native via the Brave built-ins; Web via the same-origin MCP server.
Reference: step4b-2 finding F1 (Brave no-CORS research); implementation: step4b-fixes
(platform-conditional registration) + step4c (MCP client + Web default preset).

## Qwen Audio Live transport: native direct WSS; Web via same-origin transparent WS proxy; selectable region (default Singapore)

Affected: SPEC.md §9.3 (qwenaudio), §20.1 (open question resolved), §1.3 (platforms)
Approval: user decisions 2026-12-04 — transport option «Same-origin WS proxy preset»
chosen; region «selectable, default Singapore»; key-handling design proposed by the user
(client-held key passed to a transparent proxy, not stored server-side) and confirmed by
the coordinator with the security caveats below.
State: partially implemented (2026-12-04: Live-dialect adapter + qwenaudio node + native
Bearer WSS + Web same-origin proxy CLIENT transport, region default Singapore, local
cancel — step6c-qwenaudio; the reference WS proxy for dev/acceptance and the Realtime
fallback dialect remain follow-ups)
Change:
- Model/protocol (§20.1 resolved by research 2026-12-04): service `qwen-audio-3.1-live` at
  `/api-ws/v1/live` on workspace domains `{WorkspaceId}.{region}.maas.aliyuncs.com`;
  frontend `session.model` = `qwen-audio-4.0-realtime-preview` (default and the ONLY
  frontend model verified for Stage 1; `qwen-audio-3.1-realtime-flash` is rejected as
  unverified until validated live — coordinator decision 2026-12-04, H6C-01);
  `turn_detection: duplex`, `delegation: client`.
  The adapter is protocol-agnostic and also supports the `qwen-audio-3.1-realtime-*`
  dialect at `/api-ws/v1/realtime` (OpenAI-shaped events) as a fallback.
- Native targets: direct WSS with the `Authorization: Bearer` handshake header.
- Web build: browser WebSocket cannot set headers; the Web default configuration presets a
  SAME-ORIGIN WS auth-proxy endpoint (provided by the server hosting the Web version,
  analogous to the MCP preset). The proxy is a TRANSPARENT RELAY: the DashScope key is
  stored on the CLIENT, passed to the proxy per connection in the first WS message (never
  in the URL), attached by the proxy to the upstream handshake, held in memory only for
  the session lifetime, and NEVER stored server-side. Security requirements: TLS (wss)
  mandatory; auth material never logged; documented trust caveat — the proxy operator can
  observe the key (same trust boundary as the hosting server). A minimal reference proxy
  for development/acceptance ships with aiui tooling; production hosting provides its own
  equivalent. An unreachable proxy follows the non-fatal startup rule (MCP-04 analogue).
- Region is a user setting, DEFAULT Singapore (ap-southeast-1); Beijing (cn-beijing)
  selectable; WorkspaceId is a setting.
- The Live dialect has no `response.cancel` and no final transcript events: the adapter
  synthesizes response boundaries and emits `response.cancelled` locally (SPEC §6.4 already
  requires local playback stopping regardless of remote cancellation); transcript finals
  are derived by documented heuristics.
Reference: qwen-protocol-research 2026-12-04 (official Alibaba Model Studio docs; full
report in session ses_dbfaeb778ffecn4yxgnhzCZGfZ); implementation: step 6c.

## aiui services v1: server-hosted Web client, first-run wizard, server-executed graph with client tool relay

Affected: SPEC.md §1.2–1.3 (scope), §18 S9/S10, A.6/A.8, §19 (`execution.mode`
reservation — Stage 1 was «standalone only»)
Approval: user instruction 2026-12-04 (message defining the server-hosted Web mode,
wizard, relay, MCP token provisioning, proxy and balance screen)
State: confirmed requirement (not yet implemented)
Change:
- The server serves the Flutter Web app; the app source is added to the server's source
  tree as a separate git.
- First-run wizard: when the app runs in a browser and finds no local configuration store,
  it switches to a setup wizard with multilingual explanatory text (localization resources)
  that explains the system and offers to configure it or accept the defaults («OK»).
  On OK a default configuration is created, preconfigured to work through the server the
  app was loaded from: the GRAPH runs on the SERVER (microphone audio is sent straight to
  the server, which returns the audio stream); TOOL calls are relayed to the CLIENT (the
  client holds a connection to the server and executes server-issued tool calls); search
  tools are served by the server's MCP (the token is obtained from the server during
  setup, and other tools also arrive through that MCP).
- This introduces the connected (`aiui_client`/hybrid) mode into the first
  aiui + aiui-services version for the server-hosted Web build, extending the §19
  reservation accordingly (the standalone native mode remains for local operation).
Reference: `aiui_services_request.md` (requests/contracts channel) + server repo
`/workspace/aiui_services/` (separate development); client wizard/relay to be scheduled in
the aiui plan.

## Server proxy for model and Brave calls + key-disclosure contract

Affected: SPEC.md §7.5 (web_search/web_fetch), §9.3 (qwenaudio/model calls), new section
Approval: user instruction 2026-12-04 (server proxy endpoint; client passes target +
token; explicit key-disclosure obligation)
State: confirmed requirement (not yet implemented)
Change:
- The server exposes a proxy endpoint. When the app is loaded from the server (CORS
  allowed), a request carrying the model request and the token is proxied to DashScope
  (the target DashScope endpoint is also supplied by the client). The same endpoint can
  proxy Brave search/fetch requests. The proxy call contract (wire format, auth, target
  selection, error mapping) must be specified and agreed.
- Disclosure obligation (stated in the server specification AND in aiui for the user):
  using this proxy requires the client to hand over the DashScope and Brave keys, and the
  server proxy will see them. The proxy does NOT store them, but clients must trust the
  operator.
- In later versions the server will itself provide MCP websearch/fetch and a server-side
  graph with model calls, removing the need for this proxy; in the FIRST aiui + aiui
  services version the Web client uses exactly this proxy, with the stated consequences.
Reference: `aiui_services_request.md` §3.3 (proxy contract draft); server repo
`/workspace/aiui_services/`.

## Balance screen and spending package

Affected: SPEC.md §18 (new scenario), new section (user accounts/billing surfaced to the
client)
Approval: user instruction 2026-12-04 (balance screen gated on server connection; package
exposes balance + per-tool/model spending; mobile top-up via Google/Apple); refined
2026-12-05 (billing format deferred to Phase 2 — server team decides; client shows balance +
spending summary + top-up channels)
State: confirmed requirement (not yet implemented)
Change:
- A balance screen is available ONLY when the client is connected to an aiui-compatible
  server.
- The client shows: the user's total balance, and a summary of what funds were spent on
  (since the beginning and/or since a counter reset the user can initiate).
- A top-up path must be provided — via the website, and via the mobile apps through their
  platform marketplaces (Google Play / Apple App Store). Mobile top-up opens platform billing
  in strict compliance with the billing policy (format to be decided by the server team).
- The detailed billing format (fields, «§3.3.1» source) is decided by the server team at
  Phase 2; the client does not fix it now.
Reference: `aiui_services_request.md` §2.7/§3.5 (balance package contract); server answer Q6
(`/workspace/aiui_services/aiui_request.md`): balance via `GET /account` + `GET /account/ledger`;
implementation to be scheduled (Phase 2).

## Demo plugin is part of the main delivery (not a separate git project)

Affected: SPEC.md §12 (demo plugin packaging — "It is a separate git project built through
`tool/aiui.py`")
Approval: user instruction 2026-12-05 (the demo is functionally a full plugin but is part of the
main aiui delivery, not an external git project)
State: implemented
Change:
- The demo plugin (`plugins/demo`, id `demo`, package `aiui_demo_plugin`) is tracked IN the aiui
  repository and ships with the main delivery; it is NOT an external/separate git project. The
  `.gitignore` therefore excludes `/plugins/*` but re-includes `/plugins/demo/`. Other (real)
  plugins remain external clones, git-ignored. DEMO-06 is interpreted accordingly: the demo is
  self-contained under `plugins/demo` and built through `tool/aiui.py` without changing aiui app
  sources; it is always present, so `git pull` keeps building.
Reference: step10-demo-plugin (accepted 2026-12-05).
## Built-in theme presets (Signal / Aurora / Ember)

Affected: SPEC.md §16.3 (theme presets, `ui.theme_preset`)
Approval: user instruction 2026-12-05 (theme names are in a draft .json; add them as app themes)
State: implemented
Change:
- Three built-in theme presets ship with the app: `signal` (blue), `aurora` (violet-cyan),
  `ember` (amber-teal), each with a light and a dark palette layered over a shared base.
- They are loaded from a tracked asset `assets/themes.json` (format per `spec_ui_theme.md`) and
  selectable via `ui.theme_preset` (a free string; preset ids are runtime-discovered, not a static
  enum). The built-in default remains `default`.
- Preset names are localized (en/ru/zh/zh-Hans/yue): `themeSignal`/`themeAurora`/`themeEmber`.
Reference: `spec_ui_theme.md` (theme format); `local_draft_aiui_themes.json` (source draft).

## Debug-only secrets (no secrets compiled into release builds)

Affected: SPEC.md §10.4 (secrets), §4.2/§9.3 (key access)
Approval: user instruction 2026-12-05
State: implemented
Change:
- API keys (DashScope, Brave) are NEVER compiled into a release APK or Web build. They are
  debug/test-only and are injected at runtime.
- Native: keys come from the process environment plus `.env` (`AIUI_ENV_FILE` override) — already
  implemented (CredentialRefSecretsProvider).
- Web: the Web build holds no secrets by policy; for local debugging the keys are injected at
  runtime from a loaded debug config (see the next amendment).

## Debug config injection (local debugging)

Affected: SPEC.md §10.3 (save/load config), new debug workflow
Approval: user instruction 2026-12-05
State: implemented
Change:
- For local debugging, a config artifact (the one `aiui.config` json5) may be exported, edited to
  include the needed settings and secrets, and loaded into the running app ("Load configuration…").
- A Python helper performs the secret injection (reads a config template + secrets from a secure
  source and writes the debug config), so agents never view or edit the secret-bearing config by
  hand, and must not read it without asking.
- The debug config MAY carry raw secret values (a debug-only path); the production config keeps
  `credential_ref` references and never stores raw secrets. Raw secrets must never reach a release
  build, an export, a log, or shared memory.

## Debug CORS for local addresses

Affected: SPEC.md §7.6 / §18 (web↔server connectivity); server §18.1/§19 (origin handling)
Approval: user instruction 2026-12-05
State: partially implemented (client side; server-side CORS/origin-allowlist pending)
Change:
- In DEBUG builds (not release), the client may connect to a server on a LOCAL address — loopback
  (127.0.0.0/8), `localhost`, and RFC1918 private ranges (e.g. 192.168.x.x) — on a DIFFERENT port
  than the app origin, so web and mobile apps can be debugged against a local server on the same
  machine or LAN.
- The server, in its development mode, allows CORS from those local origins for HTTP and accepts
  them for WebSocket; production keeps strict origin validation.
- Production deployment remains same-origin (the server serves the web build); this is a dev-only
  convenience, never enabled in release builds.

## Authentication: cipher-agnostic post-quantum keys (ML-DSA-65 + ECDSA P-384) with a per-user key list

Affected: SPEC.md §7.6 (Authentication), §A.4 (User identification), §1.4 (deferred item
«Authentication by secp256k1 key»), Appendix B (deferred register «Secp256k1 authentication … Stage 3»)
Approval: user instruction 2026-12-06 — move off the secp256k1 curve to a cipher-agnostic scheme
(ML-DSA-65 + ECDSA P-384) with a new domain-separated challenge-response and a per-user key list.
State: partially implemented (client side 2026-12-07; server side per `spec_aiui_user_auth.md`)
Change:
- Authentication moves off **secp256k1** (the BIP-32/secp256k1 password-derived key of `aiui.md`) to a
  **cipher-agnostic** scheme: the wire protocol fixes the format, not a single algorithm, and every key
  declares its own algorithm. The first supported algorithms are **ML-DSA-65** (post-quantum
  signature) and **ECDSA P-384** (classical). Client libraries: Flutter `pqcrypto` (pure Dart —
  ML-DSA, SLH-DSA); JavaScript `@noble/post-quantum`; Python `liboqs-python`.
- **Challenge-response.** The server sends a 32-byte `nonce` (challenge lifetime 30 s, config).
- The client signs a **domain-separated** structure, not the raw nonce:
  `aiui-auth|<alg>|<identifier>|<nonce>|<timestamp>` — the algorithm id, the base58check **identifier**
  derived from the public key, the 32-byte nonce, and the signing time. This supersedes the earlier
  `myapp-auth-v2 … origin …` wording; the exact format is pinned by `spec_aiui_user_auth.md` §6 and
  `docs/aiui_client_api.md` §3.3.
- The client posts the proof to `POST /api/v1/auth/proof` as
  `{alg, public_key, nonce, signature, timestamp, intent, email?}` with `intent ∈ token | register`
  (supersedes the earlier `{key_id, alg, sig}` shape).
- The server stores, per user, a **list of keys** `{key_id, alg, public_key, status}`, so keys can be
  rotated and migrated without a protocol change: add a new key, revoke an old one via status.
- The single-public-key user record and the BIP-32/secp256k1 derivation are replaced by this key list;
  the registration and key-change flows of §A.4 follow the same key-list model.
Reference: refined contract `/workspace/aiui_services/spec_aiui_user_auth.md`; key derivation
`/workspace/aiui/spec_auth_key_derivation.md`; client implementation steps T2–T5 (2026-12-07).

## Qwen Web proxy: aiui_services provider-proxy pipe (subprotocol auth) replaces the first-message relay

Affected: SPEC_.md «Qwen Audio Live transport» (the Web proxy bullet); SPEC.md §9.3 (qwenaudio)
Approval: user instruction 2026-12-06 — adapt the Web transport to the aiui_services provider-proxy
contract (`aiui_services/docs/aiui_proxy_contract.md`) and add a configurable server API token.
State: implemented (2026-12-06; client side)
Change:
- The Web build connects to the aiui_services provider-proxy **pipe**, NOT the earlier first-message
  transparent relay. This replaces the «first WS message carries the key» provision of the «Qwen Audio
  Live transport» amendment.
  URL: `{ws|wss}://{server}/ws/v1/proxy/dashscope/api-ws/v1/live?aiui_base={wss upstream origin}&model={service model}`.
  `provider`=`dashscope`; `{upstream_path}`=`api-ws/v1/live`; `aiui_base` is the upstream origin
  (`wss://{workspaceId}.{region}.maas.aliyuncs.com`, or the explicit base) and `model` the live service
  model, both forwarded upstream. There is **no separate auth/ready frame**: after the upgrade the proxy
  forwards all text and binary frames unchanged in both directions.
- Credentials ride in WebSocket **subprotocol tokens** (a browser cannot set WS headers):
  `aiui.v1, aiui.auth.<base64url server API token>, aiui.key.<base64url DashScope key>` (base64url,
  padding stripped). No credential ever appears in the URL.
- A new server credential `AIUI_SERVER_API_TOKEN` (the stable per-account API token) is configurable
  via `debug.server_api_token_ref` (default `AIUI_SERVER_API_TOKEN`); the DashScope key stays
  `DASHSCOPE_API_KEY`. Native is unchanged: direct WSS with `Authorization: Bearer <DashScope key>`.
Reference: `/workspace/aiui_services/docs/aiui_proxy_contract.md` (§2, §4); implementation
`step-proxy-contract` (accepted 2026-12-06).

## Qwen frontend model: free-text input, two verified ids, unverified = warning

Affected: SPEC_.md «Qwen Audio Live transport» (the H6C-01 model-verification provision); SPEC.md §9.3
Approval: user instruction 2026-12-06 (the model field must be a free string; allow ids not in the list)
State: implemented
Change:
- `providers.qwen.model` is a FREE-TEXT field (no closed enum). The two documented frontend models are
  `qwen-audio-4.0-realtime-preview` (default) and `qwen-audio-3.1-realtime-flash`.
- Any other well-formed model id (letters/digits/`.`/`-`/`_`) is ACCEPTED and the provider is NOT
  disabled. An id outside the two verified ids yields a non-fatal `qwen_model_unverified` warning instead
  of the previous hard config error (H6C-01 is superseded by this).
Reference: `step-width-drag-and-model-string` (accepted 2026-12-06).

## Primary voice model: Qwen-Omni-Realtime (qwen3.8-omni-flash-realtime)

Affected: SPEC.md §9.3 (qwenaudio); SPEC_.md «Qwen Audio Live transport» (model + endpoint)
Approval: user instruction 2026-12-07 — the final primary model is `qwen3.8-omni-flash-realtime`
(Qwen-Omni-Realtime / Real-time multimodal); the earlier `qwen-audio-4.0-realtime-preview` is a
temporary instance kept for now (not deleted).
State: implemented (2026-12-07; config + dual-dialect wire adapter; live end-to-end against the
Realtime endpoint still to be confirmed in a browser run)
Change:
- The primary voice model is **`qwen3.8-omni-flash-realtime`** over the Qwen-Omni-Realtime protocol
  (OpenAI-Realtime-shaped), NOT the Qwen-Audio-Live dialect. `qwen-audio-4.0-realtime-preview`
  (Live) stays available; `qwen-audio-3.1-realtime-flash` (Realtime voice-conversation family) is not
  accepted by the Live service.
- Endpoint: `wss://{workspaceId}.{region}.maas.aliyuncs.com/api-ws/v1/realtime?model=qwen3.8-omni-flash-realtime`
  (Singapore `ap-southeast-1`, Beijing `cn-beijing`) — the SAME Alibaba Cloud/DashScope workspace host as
  the Live dialect, only the path (`/api-ws/v1/realtime`) and query differ; auth
  `Authorization: Bearer <DashScope key>`. `providers.qwen.workspace_id` is therefore REQUIRED for BOTH
  dialects. An explicit `base_url` replaces only the host. Web proxy:
  `{ws|wss}://{server}/ws/v1/proxy/dashscope/api-ws/v1/realtime?aiui_base=wss://{workspaceId}.{region}.maas.aliyuncs.com&model={frontend model}`.
- Protocol (client events): `session.update` (`modalities: [text, audio]`, `voice`, `turn_detection:
  {type: server_vad, silence_duration_ms, interrupt_response, create_response}`); audio via
  `input_audio_buffer.append`; commit/clear via `input_audio_buffer.commit`/`.clear`.
- Inbound events include, notably: `conversation.item.input_audio_transcription.delta` (`text` +
  `stash`) / `.completed` (`transcript`) — the USER's speech transcription (the built-in ASR
  `qwen3-asr-flash-realtime`); `response.audio.delta` / `response.audio_transcript.delta`/`.done` —
  the reply audio and text; and `response.done` with `response.usage` (token accounting).
- Usage comes from `response.done.response.usage`: `total_tokens`, `input_tokens`, `output_tokens`,
  `input_tokens_details{text_tokens,audio_tokens}`, `output_tokens_details{text_tokens,audio_tokens}`.
  This replaces the Live `session.usage.updated` seconds-only metric.
Reference: `doc_qwen_audio_live_protocol.md` (Live probe); Alibaba Cloud Model Studio
(Qwen-Omni-Realtime WebSocket access: Singapore
`wss://{WorkspaceId}.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/realtime?model=qwen3.8-omni-flash-realtime`,
server events). Endpoint correction: user instruction 2026-12-07.

## Panel workspace (ui.panels)

Affected: SPEC.md §16.1/§16.4 (adaptive layout / main workspace)
Approval: user instruction 2026-12-07 (panel-view main screen; spec_panel_view.md)
State: implemented
Change:
- The main workspace is a reorderable/hideable panel grid of TWO kinds: STANDARD panels (fixed
  height `H`=180, adaptive width 1.5H–2H, flex-wrap; single full-width column below
  `ui.layout.medium_min_width`) and LARGE panels (full width, own height, height-resizable by a drag
  edge) — `debug` (top) and `chat` (bottom).
- Stage-1 panels: `record` (mic/connect + a 50–3000 Hz spectrum + a left-scrolling waveform),
  `tokens_turn`, `tokens_total`, `server`; plus one **conditional prompt panel** — `server_config`
  (shown when `server.endpoint` is empty; a "server not configured" prompt with a Setup action).
  A plugin may contribute panels through a registration seam.
- The `server` panel is account-state-driven: with no recovery key it shows a "create key" action,
  with a key but no registration a "register" action, and otherwise the account data or an error.
- The voice panels (`record`/`tokens_turn`/`tokens_total`/`chat`/`debug`) require a configured voice
  model; the non-voice panels (`server`, `server_config`) render without a model in a dedicated
  non-voice panel workspace (`PanelWorkspacePage`) when the voice graph is absent, so the aiui.services
  server panel is not gated on the voice model.
- Standard panels drag-reorder via a header handle; `×` hides; hidden panels reopen from a header icon
  row. Order/hidden persist in `ui.panels` (`order` + `hidden`).
Reference: `spec_panel_view.md`.

## Server file storage: save a named file per account (per-app configs)

Affected: SPEC.md §A.4 «User storage» (the upload/save operation), new client scenario
Approval: user instruction 2026-12-07 — save-file client function; three per-user limits;
base64-in-JSON transfer; multi-app rationale
State: confirmed requirement (not yet implemented)
Change:
- A connected client can save a **named file** on the server; it is stored per account.
- Transfer is **base64 inside JSON**: the request carries the file body (base64) and its name.
- The name is an **arbitrary string** (any characters; quotes are JSON-escaped). The name is never used as
  a filesystem path. Storage is either in the database, or — preferred — a **per-account directory** (keyed
  by the account's row id) in which each file's on-disk name is a safe encoding (e.g. base58) of the
  client-supplied name; the original name is returned verbatim for display.
- The server enforces **three per-account limits**: a maximum single-file size, a maximum total size of all
  stored files, and a maximum number of files. Exact values are server configuration; the client surfaces
  the server's limit rejections.
- Purpose and rationale: storing **configuration files**. The client names a file after the application, so
  a user keeps the configs of ALL aiui-derived applications on one server, identified by the SAME 12-word
  recovery seed (one identifier = one account). aiui_services serves many applications, all built on aiui
  but with different names; the file name disambiguates them.
Reference: future triplet identity `email : key : app_name` noted in `ROADMAP.md`.

## Server endpoint is a user setting (default aiui.services)

Affected: SPEC_.md «aiui services v1» (server = the load origin), SPEC.md §18 (endpoint/bootstrap)
Approval: user instruction 2026-12-07 — the server address must be in settings, default `aiui.services`
State: implemented (2026-12-07)
Change:
- The aiui_services server endpoint is a user-facing setting **`server.endpoint`** (an origin
  `scheme://host[:port]`, default **`https://aiui.services`**), editable in Settings. The client resolves the
  account/auth/stats origin as: debug `debug.server_base_url` → `server.endpoint` → the Web load origin
  (fallback when the endpoint is empty). It is no longer derived from the Qwen proxy origin.

## Settings UI: three modes (basic / advanced / full)

Affected: SPEC.md §A.11 (simple/advanced UI modes, previously "Future")
Approval: user instruction 2026-12-09
State: implemented (2026-12-09)
Change:
- The Settings screen has three progressive-disclosure modes (session-level, not persisted, default
  **basic**): **basic** — Account plus two collapsed sections ("Quick model preset", "Appearance and
  language") and an "Advanced settings" button; **advanced** — adds the Danger zone, save/load
  configuration, "Switch to simple mode", and an inline "All settings" link; **full** — the complete aiset
  tree editor, entered via the "All settings" link behind a risk-warning dialog ("OK, I understand the
  risk" / "Cancel"), with "Return to simple mode" that goes straight back to basic.
- The `settings.page` plugin slot is narrowed accordingly: it supplies the full aiset tree editor, which
  the full-mode "All settings" panel renders (so a plugin can still override the editor), and covers the
  unusable-document repair path; it no longer replaces the whole settings screen.

## Graph configuration structure: plugin settings live in `nodes`; providers in one place

Affected: SPEC.md §6.2 (graph), §10 (configuration); `spec_graph.md` §7–§8
Approval: user instruction 2026-12-09 — a general rule, stated as a strong recommendation
State: confirmed requirement (not yet implemented)
Change:
- **Strong recommendation** for the configuration layout:
  - All **graph-node** configuration — including the nodes whose types are contributed by plugins —
    lives in the dedicated **`nodes`** branch, keyed by the node id: `nodes: { <id>: { … } }`. A
    plugin's graph nodes (their `type`/`enabled`/`tags`/`outputs` and type-specific fields) are its
    entries here.
  - A **more complex plugin** that adds settings beyond the graph, or one that substantially reshapes
    the application, is free to create its own top-level configuration sections wherever it wants. The
    `nodes` rule governs only the graph-node wiring it contributes, not the plugin's own settings.
  - **Providers** are kept in a single, separate top-level **`providers`** section
    (`providers: { … }`): every provider (endpoint, credentials, region, model) is declared in one
    place, and a node's `provider` field refers to it by name. Providers are not duplicated across
    node entries.
Reference: `spec_graph.md` §7 (Configuration) and §8 (Related configuration).

## Settings rework: mode presets, providers/AI-models editor, MCP servers

Affected: SPEC.md §16/A.11 (settings UI), SPEC_.md «Settings UI: three modes»; `spec_graph.md` §7
Approval: user instruction 2026-12-10 (detailed UI spec: remove Quick Model Preset; add Set Mode / AI Providers / MCP servers tabs; equal-width buttons; help on every panel)
State: implemented (2026-12-10; T37–T40 — Set Mode tab, AI Providers tab, MCP servers tab, cleanup)
Change:
- **Remove the "Quick model preset" tab**; its controls fold into the new "Set Mode" and "AI providers and AI models" tabs.
- **"Set Mode" tab (advanced/full)** — three global working-preset buttons, each confirmed in a help popup:
  - `offline` — "Offline work, own AI models" (professional mode; needs own providers/models). Leaves the
    graph untouched, sets `aiui_live_sound_llm.enabled=false` if present, disables the aiui MCP.
  - `local_model_server` — "Local processing, model on the server": the basic graph (one
    `aiui_live_sound_llm` model + one `tool_caller`); enables the aiui MCP, leaves other MCP servers.
  - `server_full` — "All processing on the server" (the recommended target mode): graph
    `{aiui_graph → [sound_device, screen_chat]; sound_device → [aiui_graph]; screen_chat → [aiui_graph]}`;
    disables ALL MCP servers. The app works as a terminal.
  The active preset is detected from the graph and lightly highlighted; all buttons stay clickable and
  always show the confirmation popup.
  Note (2026-12-10, user decision): the *shipped* default graph (`assets/voice_graph.json5`) keeps the
  direct model `qwen_live_sound_llm` (detects as `offline`) as the functional out-of-the-box default.
  "server_full" is the recommended target mode; its `aiui_graph` boundary now speaks the server's
  `/ws/v1/graph` protocol (implemented 2026-12-10, T49–T52), so the shipped default can move to
  `server_full` once that path is live-verified.
- **"AI providers and AI models" tab** — a simplified `providers` editor: "Add provider" (template choice:
  `qwen audio`, `qwen audio international`, `other`); each provider shows `id` (fixed), `enabled`, `url`,
  `api_key`, `model`, and a free-form JSON field for the remaining settings.
- **"MCP servers" tab** — a "use MCP from the AIUI server" toggle (disabled when no server) plus a list of
  MCP servers (address+endpoint, token, imported-function list, "use this server" flag). The list UI is a
  placeholder for now; the data model is specified and added later.
- **Equal-width buttons**: save/load configuration, "Delete all settings on this device", the mode-switch
  and token actions use one consistent width group.
- **Help on every panel**: each settings panel gets a help button with a short explanation of what it
  configures and how it works.

## Server config: `server_config` root branch + versioned sync

Affected: SPEC.md §10 (configuration) — a new root configuration branch
Approval: user instruction 2026-12-10 (server config storage + versioned sync); versioning refined to server `revision` + CAS on 2026-12-11
State: implemented (2026-12-11; T53 + T54)
Change:
- The configuration sent to the server (the server graph `nodes`, and later `codices`/`selection`/
  provider references) is stored in a dedicated root **`server_config`** branch of the client config —
  a free-form object whose reserved metadata fields are `revision`, `saved_at` and `dirty` (the rest
  is content and round-trips).
- Versioning uses the **server's revision + CAS**: the client reads `GET /api/v1/config` (returns
  `{config, revision}`), stores the `revision`, and writes `PUT /api/v1/config` with
  `expected_revision`; a mismatch returns `409 REVISION_CONFLICT`.
- Sync on start and on first connect: adopt the server copy when the local branch is clean,
  fast-forward upload when dirty, and on conflict ask the user (keep the device's settings vs keep the
  server's settings, with a help detail).
Reference: `proposal_server_config_sync.md`.

## Codex editor: local and server codexes

Affected: SPEC.md §8 (ContextBuilder/codex), §16 (settings UI); `spec_user_config.md` §2 (server `codices`, `selection.codex_id`)
Approval: owner "пора привести в порядок план редактирования кодексов" (2026-12-13)
State: implemented (2026-12-13; proposal_codex_editor.md)
Change:
- A codex is the model's role and initial instructions. A **Codex editor** is reachable from the main
  menu and edits either store:
  - **Local**: client `codices.definitions[]` entries are `{id, description, instructions, enabled}`
    (`description` is the display name); `codices.default_id` selects the default. A legacy `title` is
    read as the description and replaced on save.
  - **Server**: the synced `server_config` branch, `codices.<id> = {version, description,
    system_instructions}`; `selection.codex_id` selects the default. `assistant_default` is the
    server's always-valid default codex and is offered as a fixed dropdown entry.
- The editor defaults to Server when the working graph is the server graph and to Local otherwise. In
  Server mode it re-reads the account config on open and adopts the server copy; Server mode requires
  an authenticated account.
- Codex ids are editable (duplicates and empty ids are rejected); new ids default to the largest
  numeric id + 1. The default codex is a sorted dropdown showing the id and a one-line description.
- The body supports basic markdown with an insert toolbar, a rendered preview, and copy/paste/load
  from file.
Reference: `proposal_codex_editor.md`.

## Server config is the single source of truth for server voices

Affected: SPEC.md §10 (configuration) — extends the `server_config` branch; supersedes the
`proposal_diarization.md` wording «server voices live in the universal file store».
Approval: user instruction 2026-12-20 (the server must not read voices from the store; it reads the
user's server config as the only source of truth).
State: confirmed requirement (not yet implemented)
Change:
- The user's server config document (`GET/PUT /api/v1/config`) is the authoritative **list of
  speakers**: `voice_recognition.speakers.<speaker_id> = {name, embeddings?}`. The server discovers
  voices **only** from this list — it never lists `/api/v1/assets` to find voices, so an absent asset
  store does not matter for the voice list.
- A voice's embedding **vectors** may be stored in either place: **inline** in the config entry's
  `embeddings` array, or — the **recommended** path — in the asset store at
  `/api/v1/assets/speakers.<speaker_id>` (JSON `{name, embeddings}`), which keeps the config document
  small. A voice entry with no inline `embeddings` resolves its vectors from its asset file; a voice
  with neither is simply inactive.
- The client writes its server voices (storage `server`/`both`) as a `{name}` entry in the synced
  `server_config` branch and uploads the vectors to the asset store (the recommended path), on every
  voice mutation (add / rename / storage change / add sample / erase / delete).
- The `storage` setting (`server`/`local`/`both`) is a client-side concept (in `diarization.voices`)
  and is not part of the server config list. The client may keep anything it wants in its own client
  config; the server reads only the server config (the list) plus the asset store (vector data).
Reference: `proposal_config_sync.md`, `proposal_diarization.md` (server, authoritative).
