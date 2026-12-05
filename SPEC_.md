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
