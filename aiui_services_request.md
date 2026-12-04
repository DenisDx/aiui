# aiui services — requests and integration notes

Channel between the **aiui** client (this repository) and the **aiui services** server
(developed separately at `/workspace/aiui_services/`). Requests and integration contracts
for the server team go into this file; the server team answers in a file placed in its own
source directory (`/workspace/aiui_services/`). Everything here mirrors the approved
product amendments in `SPEC_.md` (see References). Contracts marked **(DRAFT)** are
proposals pending mutual agreement; **(OPEN)** items need a server-team decision.

Status: **not implemented** — the server is a separate repository; this file is the request
channel, not aiui code.

## 1. Context and boundaries

- aiui is a Flutter client (Web-first, cross-platform) with a voice/text interface. It runs
  **standalone** (local graph, local tools) on native targets and, for the Web build loaded
  from the server, in a **connected mode** backed by aiui services (see `SPEC_.md`
  amendment «aiui services v1»).
- The server and the client share the language-neutral packet schema in `schema/`
  (envelope, audio, event — `SPEC.md` §4.5). Serialized-format compatibility is required;
  in-memory structures need not match (`SPEC.md` §3 principle 4). The server must generate
  Python classes from these schemas equivalently to aiui's Dart generation.
- The server is not part of Stage 1's `aiuisrv` scope (`SPEC.md` §1.4, A.4) — this file
  covers a **minimal v1 service layer** that hosts the app, proxies calls and relays tools,
  while the full `aiuisrv` (accounts, billing, endpoints, server-side graph) remains later.

## 2. Requests to the server team

### 2.1 Host the Flutter Web app
The server serves the built Flutter Web app. The aiui source is added to the server's
source tree as a **separate git** (like the `plugins/` pattern: the app is a distinct
project, pulled independently). The build pipeline must produce and serve the app so that
the client's own origin equals the server origin (same-origin assumptions below depend on
this).

### 2.2 First-run wizard + default configuration through the load origin
When aiui runs in a browser and finds no local configuration store, it shows a multilingual
setup wizard (text lives in aiui localization resources) and offers «configure» or «accept
defaults (OK)». On OK the client creates a default configuration preconfigured to work
through the server it was loaded from. The server must therefore expose the connection
parameters the client needs to bootstrap this default config:
- the client↔server connection endpoint(s) (relay + audio, §3.2);
- the MCP endpoint + how to obtain the MCP token (§2.4);
- the proxy endpoints (§2.5, §2.6);
- the balance endpoint (§2.7).
These should be discoverable from the load origin (e.g. well-known paths or a manifest).

### 2.3 Connected mode: server-executed graph + client tool relay
In connected mode the **graph runs on the server**: microphone audio is sent straight to
the server and the server returns the audio stream. **Tool calls are relayed to the
client**: the client keeps a connection to the server and executes server-issued tool
calls, sending results back. This maps to aiui's reserved `aiui_client`/hybrid execution
mode and to the bridge scheme (`SPEC.md` §19, A.8, A.6 step 4). The relay contract must
reuse the shared `event`/`tool.*` event kinds (§3.2).

### 2.4 MCP provisioning (search and other tools)
Search tools (and other tools) are served by the server's **MCP**. The client obtains the
MCP token from the server **during setup** (§2.2) and connects to the server's MCP endpoint.
The server must expose: the MCP endpoint URL, the token-issuance flow, and token
lifecycle (expiry/renewal — **OPEN**).

### 2.5 WebSocket auth proxy (Qwen Audio Live, Web)
Browser `WebSocket` cannot set the `Authorization` header that DashScope requires at
handshake (research 2026-12-04; `SPEC_.md` «Qwen Audio Live transport»). The server
provides a **same-origin transparent WS relay**: the browser connects to the server's WS
endpoint; the client sends the DashScope key in the **first WS message** (never in the
URL); the relay attaches it to the upstream DashScope handshake, then relays frames both
ways. The key lives only in the relay's memory for the session and is never stored or
logged; TLS is mandatory. Contract draft in §3.4.

### 2.6 HTTP proxy for model calls and Brave
The server exposes a proxy endpoint. When the app is loaded from the server (CORS
allowed), a request carrying the model request and the token is proxied to **DashScope**
(the target DashScope endpoint is also supplied by the client). The same endpoint can
proxy **Brave** search/fetch requests. Contract draft in §3.3.

**Key-disclosure obligation (binding, stated to the user in both the server docs and
aiui):** using this proxy requires the client to hand over the DashScope and Brave keys,
and the server proxy **will see them**. The proxy does **not** store them, but clients must
trust the operator. In later versions the server provides MCP websearch/fetch and a
server-side graph with model calls, removing the need for this proxy; the **first** aiui +
aiui services version uses exactly this proxy.

### 2.7 Balance and spending package (+ billing)
A **balance screen** exists in aiui, available only when connected to an aiui-compatible
server. The server provides a **spending package** exposing:
- the current balance in conventional dollars;
- a breakdown of spending by tools and models.
Both Web and mobile builds show a top-up button; on mobile it opens platform billing
(Google Play / Apple App Store) in strict compliance with the billing policy referenced as
«§3.3.1» (**OPEN** — source document to be supplied). Contract draft in §3.5.

## 3. Integration contracts

### 3.1 Shared schemas (binding)
`schema/envelope.schema.json`, `schema/audio.schema.json`, `schema/event.schema.json`
(JSON Schema 2020-12, `additionalProperties: true`). Cross-field rules are declared via the
language-neutral `x-checks` extension and must be honoured by the Python generator too
(SPEC_.md amendment on `ts`/`frame_ts`; step4c work). Compatibility is required for
serialized formats only.

### 3.2 Client↔server connection (relay + audio) — DRAFT
The connected-mode connection carries: audio (mic up / server audio down) and event
envelopes (server → client: `tool.call`, task/status; client → server: `tool.result`,
`confirmation.*`, `text.input`). Proposed shapes:
- Audio: reuse the `audio` packet descriptor (§4.2) — mic PCM 16k up; server audio 24k down
  (matches Qwen Audio Live formats). Transport to be agreed (**OPEN**: WebSocket media vs
  WebRTC vs the server's preferred channel).
- Events: the shared `event` envelope; tool calls arrive as `event/tool.call` (namespaced
  `call_id`/`sid` per §4.1), results as `event/tool.result`. The client must handle
  server-issued calls exactly as its router handles local ones, and must stamp its own
  `src` (never trust a model/server-supplied source).
- Cancellation: reuse `cancel`/`response.cancelled` semantics; the client stops local
  playback immediately regardless of a server ack (§6.4).
- Authentication of the connection: **OPEN** (the full secp256k1 scheme is `SPEC.md` A.4
  Stage-3 material; v1 needs a simpler agreed mechanism — propose one).

### 3.3 LLM / Brave proxy contract — DRAFT
Endpoint: `POST {origin}/proxy/llm` (model) and `POST {origin}/proxy/brave` (search/fetch),
or one endpoint with a `kind` discriminator — **OPEN** for the server team to confirm.
Request (JSON):
```json5
{
  "target": "https://dashscope.aliyuncs.com/...", // upstream base/endpoint chosen by the client
  "token": "<api key>",                            // never logged, memory-only on the server
  "path": "/api/v1/...",                           // upstream path to append (model) or fixed for Brave
  "method": "POST",
  "headers": { /* optional passthrough; the proxy adds Authorization itself */ },
  "body": { /* the model request or the Brave query */ }
}
```
Response: the proxy returns the upstream status + body verbatim (JSON), plus a normalized
error envelope for proxy-level failures (bad target, upstream unreachable, auth rejected).
Requirements: TLS mandatory; auth material never logged or stored; no response caching of
credential-bearing content; a per-request size/timeout bound. The client selects the
upstream (DashScope region/workspace or Brave) and supplies its own token.

### 3.4 WS auth proxy (Qwen Audio Live) — DRAFT
Browser connects to `wss://{origin}/proxy/live` (same origin). First client→server message:
```json5
{ "type": "auth", "target": "wss://{WorkspaceId}.ap-southeast-1.maas.aliyuncs.com/api-ws/v1/live?model=qwen-audio-3.1-live", "token": "<key>" }
```
The relay opens the upstream WSS with `Authorization: Bearer <token>`, then relays frames
bidirectionally until either side closes. Requirements: TLS; token memory-only, never
logged; upstream target validated against an allowlist of DashScope workspace domains
(region selectable, default Singapore). Region/workspace are client settings.

### 3.5 Balance package — DRAFT
Server endpoint (e.g. `GET {origin}/balance`) returning:
```json5
{ "balance_usd": 12.34, "currency": "USD",
  "spending": [ { "category": "tool", "name": "web_search", "amount_usd": 0.11 }, 
                { "category": "model", "name": "qwen-audio-3.1-live", "amount_usd": 2.10 } ] }
```
Top-up on mobile goes through platform billing (Google Play / Apple App Store) per policy
«§3.3.1»; the server must provide the product/entitlement mapping so the client can render
the correct top-up items (**OPEN** — billing details).

## 4. Open questions for the server team
1. Client↔server connection authentication for v1 (§3.2) — propose a minimal scheme.
2. Relay/audio transport choice (WebSocket media vs WebRTC) for the connected mode.
3. MCP token issuance, scope and expiry/renewal (§2.4).
4. Confirm the proxy/relay guarantees: no key storage, no auth logging, TLS enforcement.
5. Confirm the proxy endpoint shape (single endpoint + `kind`, or separate paths, §3.3).
6. Balance package fields + the billing policy «§3.3.1» source document.
7. Discovery: agreed well-known paths or a manifest for §2.2 bootstrap parameters.
8. Region/workspace handling for the DashScope proxy (Singapore default; Beijing selectable;
   WorkspaceId) — does the proxy need the workspace, or only the client's target?

## 5. References
- `SPEC_.md` amendments (2026-12-04): «aiui services v1…», «Server proxy for model and
  Brave calls…», «Balance screen and spending package», «Qwen Audio Live transport…».
- `SPEC.md` §4.5 (shared schemas), §19 (execution.mode), A.4/A.8 (server/client mode),
  A.6 step 4 (bridge).
- Server repository: `/workspace/aiui_services/` (separate development; answers in a file
  placed there).
