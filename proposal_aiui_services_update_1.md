# aiui_services server update 1 — protocol alignment with the client

Status: draft (proposal to the aiui_services server team)
Approval: —
Author: aiui coordinator, 2026-12-11

## Purpose

The aiui client now speaks the server's two new surfaces end-to-end:

- `GET /ws/v1/graph` (whole-graph voice: `aiui_graph` boundary, `context_builder`,
  `tool_caller`, `qwen_live_sound_llm`), implemented client-side in
  `lib/nodes/aiui/*` and `lib/nodes/node_aiui_graph.dart` (T49–T52);
- `GET`/`PUT /api/v1/config` (the per-account `server_config` branch sync with revision CAS),
  implemented client-side in `lib/server/server_config_sync.dart` (T53–T54).

While wiring the client against the actual server implementation
(`src/aiui_services/graph/*`, `src/aiui_services/api/config.py`), the review surfaced a
small set of server-side changes that are needed for correct end-to-end behaviour. They are
listed below in priority order. The wire codec itself already matches byte-for-byte; these are
semantics/naming/ordering items, not header-layout changes.

## 1. Input transcript: emit `transcript.partial`, not `transcript.delta` (HIGH)

- **Issue.** aiui `SPEC.md` §5 defines the input transcript as `transcript.partial` (a streaming
  **snapshot** of the current text) plus `transcript.final`. The client's `EventKinds` catalog and
  the chat presentation consume `transcript.partial`/`transcript.final`; there is no
  `transcript.delta`. The server emits `transcript.delta` instead, so the user's live speech
  transcript never appears in the UI (Omni final text does, because `transcript.final` is emitted).
- **Evidence.** `src/aiui_services/graph/llm_node.py`:
  - `session.input_transcript.delta` → `emit_event("transcript.delta", …)` (Audio-Live dialect);
  - `response.input_audio_transcription.delta`/`.done` → `transcript.delta` / `transcript.final`
    (Omni dialect).
- **Change.** Emit `transcript.partial` for the streaming preview and `transcript.final` for the
  confirmed transcript, with the `segment_id`/`turn_id`/`revision` correlation the SPEC describes.
  This is not a pure rename: Audio-Live deltas are **incremental**, so the server must accumulate
  them into a running snapshot before emitting each `transcript.partial`; Omni's `text + stash` is
  already a snapshot and maps directly.
- **Acceptance.** A Live and an Omni session each produce a stream of `transcript.partial` events
  (monotonically growing text) terminated by `transcript.final`; the client renders the preview.

## 2. Guarantee stream descriptor before binary audio (MEDIUM)

- **Issue.** `audio.start` (the stream descriptor) is enqueued on the boundary node's **event**
  queue while the binary audio frames go on its **audio** queue, and the two workers do not
  guarantee cross-port send order. A binary frame can therefore reach the client before its
  descriptor; the client's `NodeSoundDevice` drops descriptor-less frames, so the first chunks are
  lost nondeterministically.
- **Evidence.** `src/aiui_services/graph/router.py` (`start`, per-node queues and workers) and
  `src/aiui_services/graph/llm_node.py` (emits `audio.start`, then binary frames, which the router
  fans out onto separate queues).
- **Change.** At the `aiui_graph` boundary, deliver a stream's `audio.start` descriptor to the
  client **before** any data frame of that stream (e.g. send the descriptor through the client sink
  synchronously in the same task that starts the stream, or hold a small bounded per-stream binary
  backlog until the descriptor is sent). The client already holds its own pre-descriptor backlog as
  a fallback, but the server-side guarantee is the correct fix.
- **Acceptance.** Under load, the client never receives a data frame before its stream descriptor.

## 3. Return a server timestamp in `/api/v1/config` (LOW, optional)

- **Issue.** `GET /api/v1/config` returns `{config, revision, etag}` but no timestamp, so the client
  cannot show a server-authoritative "last saved" time in the sync-conflict dialog; it uses its own
  last-synced clock instead.
- **Evidence.** `src/aiui_services/api/config.py` (`get_config`/`put_config` responses).
- **Change.** Add `updated_at` (server ms) to the GET and PUT responses. Non-blocking: the client's
  revision CAS does not depend on it, so this is display-only.
- **Acceptance.** GET/PUT responses include a monotonic server `updated_at`.

## 4. Confirm the non-16 kHz input audio path (LOW, verification)

- **Issue.** The server advertises several PCM input sample rates but, in the inspected
  `llm_node.py`, base64-wraps the bytes and forwards them upstream without resampling; the
  provider's expectation for non-16 kHz input was not confirmed. This is a latent correctness risk
  once a device sends a non-16 kHz stream.
- **Evidence.** `src/aiui_services/graph/llm_node.py` (audio ingress path).
- **Change.** Confirm the provider contract for input sample rate and either resample server-side
  to the provider's expected rate or document/reject unsupported rates explicitly.
- **Acceptance.** A non-16 kHz stream is either resampled correctly or refused with a clear
  `session.error`, never sent upstream in a form the provider misreads.

## Out of scope

- Wire-format changes (the `AU` audio header, JSON event envelope, and subprotocol auth already
  match).
- Client-side items (backpressure, reconnect, `server_config` panel editor, live interop) are
  tracked separately in the aiui project.
