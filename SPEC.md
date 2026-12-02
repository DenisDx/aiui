# aiui — Stage 1 Specification (MVP)

**Version:** 1.0.0
**Status:** supersedes v0.3/v0.4 of this file, `aiui_spec_stage1.md` (v0.1) and `aiui_plugins_spec.md` (v0.2); incorporates all decisions of the discussion of 2026-12-01/02. v0.4 added: separation of interface and implementation (section 17), UI/theme/localization (section 16), usage-scenario coverage (section 18), wake-phrase roadmap, web fetch through Brave, extended barge-in options, and the requirements and usage paths of `local_voice_assistant_specification.md` and `aiuisrv.md`. v0.5 records the answers of 2026-12-02: Web-first platform confirmed, no fallback providers in Stage 1, English-only Stage 1 content with four-language UI support, theme-hook order confirmed, demo codex selection by array index.
**Source documents:** `README.md` (later amendments override earlier text), `aiui.md`, `aiuisrv.md`, `ailang.md` (obsolete, rewritten at the start of Stage 2), `local_voice_assistant_specification.md` (aivoice, the earlier specification of aiui; its requirements, usage paths and ideas are retained, its concrete formats, field names and API names are **not** adopted — they are "throw-away"; the same holds for the technical decisions of `aiuisrv.md`: a server is a server, aiui takes from it the ideas and usage paths), `aiset-flutter SPEC.md`, `aiui_plugins_spec.md`.

Keywords MUST / SHOULD / MAY are used in the usual normative sense.

---

## Table of contents

1. Purpose, scope, decisions
2. Terminology
3. Architecture
4. Packet envelope and data types
5. Events
6. Graph, nodes, router
7. Tools (built-in, MCP, tasks, confirmation)
8. ContextBuilder
9. Stage 1 nodes (incl. Qwen Audio integration)
10. Settings, configuration import/export
11. Plugin mechanism
12. Demo plugin
13. Non-functional requirements
14. Acceptance criteria
15. Implementation order
16. User interface: presentation, theming, localization
17. Separation of interface and implementation; modularity; repository; documentation
18. Usage scenarios and their coverage
19. Additional configuration keys reserved by Stage 1
20. Open questions
- Appendix A. The aiui / aiuisrv / ailang suite and roadmap (non-binding)
- Appendix B. Deferred-items register (nothing from the sources is dropped)

---

## 1. Purpose, scope, decisions

### 1.1. Purpose
aiui is a Flutter application (other languages possible in the future): a universal **harness** with a voice interface (plus video, photo, text) to neural networks and non-neural applications. A **router** is the heart of the application: it connects graph nodes, owns the session, context and tools, and executes tool calls itself. aiui is extended by **plugins** (compile-time, separate git projects) that can change almost everything; on top of aiui other applications (e.g. **ailang**, a language-learning app) are built as plugins.

### 1.2. Minimal working cycle (Stage 1 definition of done)
The user can talk to the Qwen Audio model by voice and receive voice answers; can send and receive text messages and files; can set the codex (system prompt) of the model; tools work (built-in web search, web fetch, memory, MCP tools); barge-in cancels the current response; configuration can be saved to and loaded from a JSON5 file; appearance (theme, colors, spacing, language) is configurable by the user and by plugins; a demo plugin demonstrates hooks, settings, UI, theme and a custom tool.

### 1.3. In scope for Stage 1
- Router, session, packet queue, `cancel`/`epoch` handling.
- Two base data types (`audio`, `event`) and the packet envelope. Attachments travel inside `event`.
- Base `Node` class, graph in json5, connection validation.
- Nodes: `local_sound`, `local_chat`, `qwenaudio`, `aiuisrv1` (stub).
- Tool registry; tool modes `request` / `execute` / `task`; confirmations; enable/disable of every tool.
- Built-in tools: web search (Brave), **web fetch**, memory.
- **MCP tools** from user-configured servers (array in settings), allow-lists, "use this server" switch.
- ContextBuilder executed once at session start (initial system request).
- Audio converters.
- Settings via aiset-flutter; **save/load configuration as a json5 file via the menu**.
- Plugin mechanism: hooks and replacements, priorities, compile-time assembly via `tool/aiui.py`.
- **Demo plugin** (section 12).
- **User interface foundation** (section 16): adaptive layouts, semantic design tokens, themes changeable both by configuration and by plugins, localization infrastructure (ARB) with four prepared UI languages (English, Russian, Chinese Simplified, Cantonese; **Stage 1 content is English-only** and English is the only language that must be complete and verified), accessibility basics.
- **Separation of interface and implementation** and modularity (section 17).
- Reserved configuration keys for later features (section 19), including the barge-in trigger option.
- Platforms: **Web is the primary Stage 1 platform** (confirmed); all code and components MUST be chosen as cross-platform from the start (Android is the first follow-up platform, then iOS, possibly Windows/macOS — see A.10).

### 1.4. Out of scope for Stage 1
- Server aiuisrv, user accounts and balances, the aiuisrv ↔ plugin bridge (Stages 3–4).
- ailang plugin (Stage 2; `ailang.md` is rewritten at the start of Stage 2).
- Artifact storage (planned, not in the first version; separate from the task store).
- Context compression and context updates for Qwen Audio (the model manages its own context in v1).
- `primary` field and simple/advanced UI modes of aiset-flutter ("not in the first version, for the future").
- Wake phrases and continuous listening (described in the roadmap, A.7; configuration keys are reserved), diarization.
- Classic STT → text-LLM → TTS pipeline nodes, parallel analyzers and result resolver (supported by the architecture, implemented later; A.9; confirmed not to be needed earlier).
- Fallback/alternative providers of tools (e.g. a device-direct page fetch): not in the first version.
- Translation of configuration descriptor titles/descriptions into other languages (English only in Stage 1; at most a few for demonstration).
- Authentication by secp256k1 key (needed only with a server).
- Graph patching by plugins (the graph is changed only through aiui settings).
- XiaoZhi, ESPHome, Wyoming, Asterisk protocols.

### 1.5. Decision log (answers to earlier open questions)

| # | Question | Decision |
|---|---|---|
| 1 | `multi` on outputs | All outputs **and all inputs** are multi. The `multi` property is removed. |
| 2 | `session.state` event | **Removed.** May be added later if needed. |
| 3 | Format of `primary` conditions | No `primary` configurations in the first version; future work. |
| 4 | Qwen Audio Live protocol | Tools are passed via the `session.update` event and executed asynchronously without stopping the voice dialog; the router MUST react to such events. A context management mechanism exists. In v1 the model manages its own context; ContextBuilder tools run once at start to build the initial system request. |
| 5 | Web storage | **IndexedDB** (configs are small). |
| 6 | Plugin override of the codex builder | Solved by the plugin mechanism (section 11): hook `context.build` and service replacement. |
| 7 | `blob` vs `event` with attachments | **`event` with attachments.** Audio may later also move to `event` with attachments. The `blob` type is not implemented. |
| 8 | Barge-in latency target | **2 seconds** for now; refined during testing. |
| 9 | Task store vs artifact store | **Two separate stores.** |
| 10 | Plugin folder name | `plugins/` (already renamed). |
| 11 | MCP tools | Added to Stage 1 (section 7.6). |
| 12 | Tool switches | Every tool can be disabled (section 7.7). |
| 13 | web_fetch | Added to Stage 1; implemented **through Brave** (to avoid browser CORS), see section 7.5. **No fallback/alternative provider in the first version.** |
| 14 | Wake phrase | Not in the MVP; described in the roadmap (A.7). May be used for barge-in: a **config option** chooses whether barge-in is triggered by any speech or strictly by the wake phrase (simpler, more reliable and better in noise). Key reserved in Stage 1 (section 19). |
| 15 | Theme and appearance | Foundation is in Stage 1: the theme can be changed both by configuration (`ui` branch) and by a plugin (section 16.3). Order confirmed: the `ui.theme` hook has the last word; a plugin that wants to follow the user's theme does it itself. |
| 16 | `local_voice_assistant_specification.md` (aivoice) | Earlier aiui specification; never discarded. Requirements, usage paths and ideas retained; its proposed formats are not used. |
| 17 | Interface vs implementation | A first-class principle (section 17): UI knows nothing about audio, protocols or providers; every module is defined by an interface and added by files, not by editing others. |
| 18 | Platform | Web-first with cross-platform components; Android next (confirmed). |
| 19 | Classic STT → LLM → TTS pipeline | Stays in the roadmap; not needed earlier (confirmed). |
| 20 | Languages | Stage 1 content is **English only**, but localization support is built in and the UI is prepared in four languages (en, ru, zh-Hans, yue) since it does not complicate the work; descriptor descriptions are not translated in Stage 1. |
| 21 | Demo plugin: selected codex | An **index in the array**; deleting a codex shifts indices and the default may change — acceptable for a demo. |

---

## 2. Terminology

| Term | Meaning |
|---|---|
| Router | Core: packet queue, session, ContextBuilder, tool registry, task store, tool execution. "The heart of aiui". |
| Graph | Connection scheme between nodes. Describes only data flows (`audio`, `event`). |
| Node | Object of the graph with inputs and outputs (endpoint, filter, converter, model wrapper). All nodes inherit from one ancestor `Node`. |
| Packet | Unit of data with an envelope. |
| Session | Object found by `sid`: state, context, current `epoch`, tasks. In practice the session *is* the context. |
| epoch | Generation number of the current response; used to drop stale packets. |
| Codex | System part of a request to the model (instructions, role, language policy). |
| Task | Long-running tool call whose result is stored and survives application restart. |
| Hook / Override | The two plugin extension mechanisms (section 11). |

---

## 3. Architecture

```
UI (Flutter)  <->  interface nodes (local_chat, settings)
                      |
Graph nodes:  local_sound -- audio --> qwenaudio -- audio --> local_sound
              local_chat  -- event --> router <-- event -- qwenaudio
                      |
ROUTER: packet queue | session | ContextBuilder | tool registry | task store
                      |
Tools: web_search (Brave), web_fetch, memory, MCP servers, [plugin tools]
```

Principles:
1. All elements (inputs, outputs, context_builder-related components, format converters, sound filters, text transformers) use **one mechanism** and descend from a single ancestor. Calls are **asynchronous**.
2. **Event processing is sequential, computation is parallel** (principle taken over from aiuisrv).
3. `ContextBuilder` and tool execution are parts of the router, not graph nodes. The graph describes only data flows.
4. aiui and aiuisrv MUST share the same data types, envelope and event formats (defined once in a language-neutral schema, see 4.5). Call formats and in-memory structures that are not sent over the network need not be compatible: Python code never calls Dart code and vice versa.
5. Heavy audio processing (capture, AEC, VAD, codecs) MUST NOT run in the same isolate as the router loop.
6. All tools are asynchronous.
7. **Interface and implementation are separated** everywhere (section 17): the presentation layer knows nothing about audio, protocols or providers; the core depends on interfaces; every provider, protocol, converter and node is a separate module with a documented API.
8. Appearance and language are configuration, not code (section 16).

---

## 4. Packet envelope and data types

### 4.1. Envelope (common to all types)

| Field | Type | Purpose |
|---|---|---|
| `sid` | string | Session id; the router and every node use it to find the session object (nodes receive `sid` and fetch the session themselves). |
| `ttl` | int | Decreasing counter against loops. May be reset in some cases (e.g. on LLM calls). At 0 the packet is dropped and a warning logged. |
| `epoch` | int | Response generation. |
| `seq` | int | Sequence number within a stream. |
| `ts` | int | Creation time (ms). |
| `type` | string | `audio` or `event`. |
| `kind` | string | Subtype (event name; for `audio`: `start` / `data` / `end`). |
| `src` | string | Source node. |

Optional correlation fields (used where meaningful; unknown fields are preserved and ignored): `event_id` (unique id of the event, used for **deduplication** on re-delivery), `turn_id` (user utterance and the dialogue operations tied to it; may be `null` before activation), `response_id`, `segment_id`, `producer_id` (which node/provider produced the result), `revision` (monotonic revision of a result that is updated), `final` (the producer has finished this result; it does not forbid a later decision of a resolver), `audio_span` (`start_ms`/`end_ms` on the source audio timeline), `config_revision`, `command_id`/`correlation_id` (link a command to its answer).

### 4.2. Type `audio`
A stream of sound frames. A complete phrase is a stream with the `final` flag; there is no separate "whole" type. `audio` is not necessarily PCM: universal converters are available to every node (e.g. `audio2pcm(packet)`); a node that needs a given format converts the incoming packet itself. Converter **nodes** (for traffic optimization when sending a stream outside, e.g. to aiuisrv, or to an external model) are added later. Converters follow two principles: unification and minimization of the number of conversions.

**Stream descriptor** is sent once in the first packet (`kind = start`); subsequent packets carry only `stream_id`. In-process the packet holds a reference to the descriptor. When the format changes, a new `stream_id` is created.

| Descriptor field | Values / notes |
|---|---|
| `stream_id` | Stream id within the session. A session has several streams: microphone, TTS, echo reference for AEC. |
| `role` | `mic`, `tts`, `ref`, `file`, … |
| `codec` | `pcm_s16le`, `pcm_f32le`, `opus`, `mulaw`, `alaw` (Asterisk); optionally `mp3`, `wav`. Bit depth and endianness are part of the name. |
| `sample_rate` | 8000, 16000, 24000, 48000. |
| `channels` | 1 or 2. |
| `frame_ms` | 10, 20, 40, 60. |
| `framing` | `raw`, `ogg`, `rtp` (for compressed formats). |
| `bitrate` | Optional (Opus and other compressed codecs). |

**Timeline and capture.** A single time scale is built from monotonic time and the **position of the source samples** (`source_sample_offset`); network and calendar timestamps never replace the audio position. After resampling or removal of pauses the mapping to the source scale is kept; gaps are reported with an `audio.gap` event and in diagnostics; transcripts, speakers and annotations are bound to source intervals. "Raw" capture is only what the application really receives: if the platform already applied processing (AEC/AGC/noise suppression), the signal MUST NOT be declared raw, and diagnostics show *requested* and *effective* capture settings. Detectors (VAD, wake) never destroy audio; cutting and skipping are done by separate explicitly configured nodes. Different consumers may receive different audio variants (`audio_variant`).

**Per-packet fields:** `seq`; `ts` (start of frame in samples or ms from stream start — needed for AEC and playback accounting); `final`; `epoch` (for TTS); `speech` (optional VAD flag); `data` (bytes).

### 4.3. Type `event`
All textual and structured data as JSON (analogue of OpenAI Realtime events). It replaces the earlier `aitext`, `aitextstream`, `aitexttool`, `aicontext`.

```json5
{ type: "event", kind: "text.delta", sid: "s1", epoch: 4, seq: 17, ts: 1764600000000,
  payload: { response_id: "r9", text: "Hello" } }
```

**Attachments.** Files, photos and video are carried **inside events** as an `attachments` list: `[{ id, mime, size, uri | data }]`. Large content is referenced by `uri` (local path or storage) rather than embedded. The separate type `blob` is dropped from Stage 1 (decision 7). Audio may later migrate to the same scheme.

### 4.4. Control signals
There is no separate `ctl` type. `cancel` is an `event` with priority (see 6.4).

### 4.5. Language-neutral schema
The envelope, audio descriptor and events are described once in JSON Schema (or a json5 schema) in a dedicated `schema/` directory. Dart classes (aiui) and Python classes (aiuisrv) are generated from it. Compatibility is required for serialized formats only.

---

## 5. Events

Column MVP: *yes* = implemented in Stage 1. (`session.state` is removed.)

| Event | MVP | Description |
|---|---|---|
| `session.started` | yes | Session opened. `sid`, capabilities of the parties (incl. `supported_events`). |
| `session.error` | yes | Code, text, source node, fatal flag. |
| `session.ended` | no | Session closed (by user, timeout or error). |
| `speech.started` | yes | User speech start (VAD). May trigger barge-in. |
| `speech.stopped` | yes | User speech end. |
| `text.input` | yes | Message typed by the user; may carry attachments. |
| `text.delta` | yes | Fragment of the model's text response (streaming). |
| `text.final` | yes | Complete text message. |
| `transcript.partial` | yes | Interim transcription of user speech. |
| `transcript.final` | yes | Final transcription. |
| `annotation` | yes | Additional data about an utterance (e.g. pronunciation scores per word/phoneme), linked to a transcript by id. |
| `thinking` | no | Fragment of model reasoning, display only. |
| `response.started` | yes | Model started a response: `response_id`, new `epoch`. |
| `response.completed` | yes | Response finished. |
| `response.cancelled` | yes | Response cancelled, with reason. |
| `cancel` | yes | Command to interrupt the current response (barge-in or stop button). Handled by the router immediately on receipt. |
| `playback.progress` | yes | How much sound was actually played per `epoch` and `stream_id`; ensures only the actually voiced part enters the context. |
| `tool.call` | yes | Model calls a tool: `call_id`, name, arguments. Intercepted by the router. |
| `tool.status` | yes | Tool progress for the UI ("searching the web…"). |
| `tool.result` | yes | Result: `call_id`, data or error. Goes into the session context. |
| `confirmation.required` | yes | A dangerous tool call needs confirmation: what exactly will be done. |
| `confirmation.response` | yes | User decision (allow / reject) with `call_id`. |
| `task.started` | yes | A long-running task started: `task_id`, tool, `parent`. |
| `task.progress` | no | Optional intermediate status. |
| `task.completed` | yes | Task finished; result stored in the task store (reference). The router adds a notification to the context. |
| `task.failed` | yes | Task failed or was cancelled. |
| `attachment.added` | yes | An attachment was added to the dialog without accompanying text (otherwise attachments ride inside `text.input` etc.). |
| `context.compacted` | no (reserved) | Context compressed. Not produced in v1 (Qwen Audio manages its own context). |
| `notice` | no | System message for the model or the user (e.g. "completed tasks are waiting"). |
| `config.changed` | no | Settings affecting the session changed (codex, voice, graph). |
| `plugin.event` | yes (reserved) | Generic envelope for plugin-specific data: `plugin_id`, `schema_version`, `payload`. Routed by the router to the handler registered by that plugin; with no handler it is safely ignored (or shown as "unsupported") and never stops the voice session. |
| `audio.gap` | no | A gap or dropped audio in a stream (overrun, overload); reflected in diagnostics. |
| `activation.detected` | no (roadmap) | Wake phrase detected: `phrase_id`, interval, `detector_id`, confidence if available (A.7). |
| `config.proposal` | no (roadmap) | A server proposes a settings change; it passes validation and permission checks before applying (A.8). |

Rules:
- `transcript.*` relates to user speech; `text.*` to model answers.
- `cancel` is a command; `response.cancelled` confirms execution. After `response.cancelled` nodes clear their queues for the current `epoch`.
- Every node declares `supported_events`: the events it understands and processes. A mismatch is a **warning at connection time, not a prohibition**. Internal router events (`tool.call`, `tool.result`, `confirmation.*`, `task.*`) are not delivered to ordinary nodes unless a node (e.g. a UI node) declares them explicitly.
- **Result semantics.** Results that get updated (`transcript.*`, `annotation`, `text.*`) support the operations `upsert`, `retract`, `finalize`, carry `revision` and are deduplicated by `event_id`; preliminary results replace each other by segment/revision and are never appended repeatedly. Unknown event types and unknown fields never terminate a session; size/rate limits and sequence checks are applied.
- **`annotation` payload kinds** (typed fields, not only prose; every annotation keeps producer, model/config version, audio variant, interval and an uncertainty status; confidence that a provider did not supply is never invented): `speaker_activity`, `speaker_identity`, `sound_event`, `prosody`, `pronunciation`, `accent_hypothesis`, `audio_quality`. Diarization and identification are distinct: a local `speaker_0` is not a registered person and is not carried between recordings automatically. Annotations are untrusted data and never change the system policy.
- The `status` event of the earlier draft is covered by `tool.status`, `response.*`, `speech.*`.

---

## 6. Graph, nodes, router

### 6.1. Node
The common ancestor of all objects. It describes:
- `id`, `kind`;
- `inputs[]` and `outputs[]`: `name`, `type` (`audio` / `event`), `tag`; **all inputs and all outputs are multi** (many sources may feed an input; many listeners may subscribe to an output);
- `supported_events[]`;
- `settings` — reference to a settings branch;
- `onPacket(packet, session)` — async handler;
- `capabilities` — a declaration of what the node can do (accepted audio formats, sample rates, channels, supported languages, streaming input/output, incremental output, prompt support, timestamps, cancellation, execution location, result types, duration limits). A service name is not a capability: different functions of one provider are separate capabilities/adapters, and a missing capability is never compensated by another function of the same provider. Incompatible connections are rejected or get an explicit adapter/converter; a batch-only service is not presented as native streaming;
- execution properties: `required` (a required node's failure is a session error; an optional node never blocks a required route), `timeout`, bounded input queue size, **overflow policy**, retry policy, fallback. Unbounded queues are forbidden; every input branch has its own queue, so an overloaded analytic branch cannot delay capture, AEC or playback; dropped audio is reported by an event and diagnostics.

Connection rules: ports connect when their `type` matches (`type` and `tag` are text fields; in Dart `type` may map to the transmitted object type). Subscriptions are stored **in the inputs** (an input holds the list of outputs it listens to). Packets carry `sid` (to route to the right session) and `ttl`. A mismatch of `supported_events` yields a warning only.

### 6.2. Graph
Stored in json5, edited through aiui settings (not by plugins). Example for Stage 1:

```json5
{
  nodes: [
    { id: "snd",  kind: "local_sound" },
    { id: "chat", kind: "local_chat" },
    { id: "qwen", kind: "qwenaudio" }
  ],
  links: [
    { from: "snd.audio_out",  to: "qwen.audio_in" },
    { from: "qwen.audio_out", to: "snd.audio_in"  },
    { from: "chat.event_out", to: "qwen.event_in" },
    { from: "qwen.event_out", to: "chat.event_in" },
    { from: "snd.event_out",  to: "qwen.event_in" }
  ]
}
```

The goal of the stage is a **"constructor"** that describes data routing compactly and unambiguously for the universal case. Port and link naming above is illustrative. The earlier example nodes of the README (`openai_endpoint`, `xiaozhi_endpoint`, `VAD_collector`, `context_builder`, `qwenaudio`, `openai_caller`, `tool_caller`) are examples only and are not required in the MVP; `context_builder` and `tool_caller` are NOT nodes (they belong to the router).

### 6.3. Router queue
1. The router keeps a packet queue.
2. **Primary check on arrival, before queueing:** validity, known type/event, `sid`, `ttl`. (Some processing always happens on receipt, at least to understand that the packet is valid and understood by the router.)
3. If the packet is a `cancel` it is handled right there: the session `epoch` is incremented, packets of the old `epoch` are removed from the queue, nodes are told to clear queues, `response.cancelled` is produced. A non-empty queue does not delay it.
4. Nodes additionally drop packets with a stale `epoch` (their own input queues may hold some).
5. Packets of the new `epoch` after cancel MUST NOT be dropped.
6. The router loop MUST NOT be blocked by heavy work (moved to isolates/native code).
7. Over a network the `cancel` event MUST use a channel that does not queue behind audio frames (separate channel or priority send); this is a requirement for the aiui↔aiuisrv protocol.

### 6.4. Barge-in
Source: `speech.started` during playback (decided by `local_sound`) or a stop button.
1. `cancel` is generated; the router performs 6.3.
2. `local_sound` stops playback immediately and clears its buffer by `epoch`, sends `playback.progress`; only the actually played part of the answer enters the context.
3. Pending tool calls are processed by their `mode` (7.3).
Target: playback stop within **2 seconds** of the interruption for Stage 1; refined during tests.

**Full-duplex requirement.** The main hands-free mode captures and detects speech *while* playing; half-duplex is only an explicitly marked fallback and never silently substituted. The interruption sequence is: confirmed user speech → immediately stop/duck current playback → clear the playback queue (including available platform buffers) → cancel TTS and its pending segments (when TTS is a separate stage) → cancel or invalidate the model generation → increase `epoch` → open/continue a new user utterance. Old callbacks and chunks are checked by `epoch` and ignored; the absence of remote cancellation never prevents local stopping of playback.
**Detection.** Barge-in uses speech *after AEC*, with a configurable minimum duration (`barge_in.min_speech_ms`) and confirmation; noise alone, residual echo or a notification sound must not unconditionally count as a new utterance; the beginning of the interrupting speech is kept in a pre-roll buffer and not lost during confirmation.
**Trigger option.** The configuration `barge_in.trigger` selects what may interrupt: `any_speech` (default; confirmed speech after AEC) or `wake_phrase` (strictly the wake phrase: simpler, more reliable and better in noise; requires the wake detector of the roadmap, A.7). In Stage 1 only `any_speech` is implemented; `wake_phrase` is accepted by the schema but reported as an unsupported capability, never silently ignored.
**Not rolled back.** An interruption does not roll back an already executed tool call; pending side-effecting calls are not started automatically after cancel (7.3); an uncertain outcome is never masked as "cancelled".
**Measurements** (diagnostics): onset → detection, detection → playback stop, residual duration in the audio device, share of false interrupts, share of missed interrupts. Target thresholds are fixed per platform in an acceptance profile; without a set threshold no latency is guaranteed.

---

## 7. Tools

### 7.1. Router handles tools
The LLM node emits `event/tool.call` as an ordinary subtype. The router intercepts it, finds the tool in the registry, executes it and puts `tool.result` back into the session context. Other nodes do not know about it. For the UI the router additionally emits `tool.status`. No `tool_caller` node and no `aitexttool` type exist.

### 7.2. Registry
The registry interface is identical in aiui and aiuisrv: `name`, `description`, `parameters` (JSON Schema), `mode`, confirmation policy, `enabled`. The format is close to MCP. Providers: built-in tools (7.4, 7.5), MCP servers (7.6), plugins, in the future device tools (XiaoZhi) and plugin tools such as the ailang word lists. All tools are asynchronous: a tool may be called while something else is being added to the stream to the user.

### 7.3. Tool `mode`

| mode | Meaning | On barge-in / connection loss |
|---|---|---|
| `request` | A call that can be cancelled without consequences. | Cancelled; result discarded (cheap, may be called again). |
| `execute` | A call that changes something (memory write, an MQTT command). | Not cancelled; completed; the result arrives at the router after execution. |
| `task` | A task: `task_id` is created immediately. | Not cancelled; only the user can cancel it via task-management tools. |

A result of an `execute` or `task` call that arrives after barge-in is written to the context/store but MUST NOT start a new generation for a stale `epoch`.

### 7.4. Tasks and the task store
- A task call returns `task_id` and status `started` immediately; `task.started` is emitted.
- On completion `task.completed` / `task.failed` is emitted; the result is saved in the **task store**, which persists across restarts (the user may close the app; nothing happens at completion, and on the next start the context receives information about completed tasks so the fast voice model can tell the user at a suitable moment).
- The notification is **appended** to the context; the initial part is not rebuilt (cache preservation).
- Task store v1: local persistent table: `task_id`, tool, state (`new`, `running`, `complete`, `error`), `parent`, timestamps, result reference. Tasks may have a parent task that waits for children; a task without a parent notifies the ContextBuilder of its session on completion; `archived` flag is raised when the task result was consumed by the ContextBuilder (it may then be deleted after a while). Unfinished tasks are resumed on start. Typical use: "call an external system (e.g. OpenClaw)", which may think for minutes.
- The **artifact store** (results of some tools, accessible via tools) is a separate, later component and is **not** merged with the task store.

### 7.5. Built-in tools
- **`web_search`** — Brave Search API; key stored as a secret in settings. Mode `request`.
- **`web_fetch`** — retrieves the readable content of a web page for the model **through the Brave Search API** (decision 13), which also avoids the browser CORS restriction in the Web build. Mode `request`. It uses the same Brave key as `web_search` (settings: key reference, optional country/language, token budget, result limits). Brave's *LLM Context* endpoint (`/res/v1/llm/context`) returns pre-extracted, relevance-ranked page content (text chunks, tables, code) instead of raw HTML, so no HTML-to-text conversion is needed in the client. **Caveat to be verified at implementation:** that endpoint is query-based (search + extraction) rather than an arbitrary "GET this URL" call, so for a given URL the tool formulates a URL/site-restricted query and returns the extracted chunks; pages that are not in the Brave index cannot be retrieved this way. Requirements: configurable timeout, maximum number of URLs/tokens/snippets per call, errors returned as `tool.result` errors, no secrets in logs. **There is no fallback or alternative provider in the first version** (a device-direct fetch is recorded in Appendix B as deferred).
- **`memory`** — saves and reads user notes in the local persistent store. Write is `execute`, read is `request`. Records: id, text, time; exportable to json5.

### 7.6. MCP tools
- Configured in settings as an **array of server objects** (`mcp.servers[]`), each with: `id` (name), **`enabled`** ("use this server", **default true**), `host` (server), `port`, `path`, `token` (secret, via credential reference/environment placeholder), optionally `tls` (https/http) and `timeout`, and **`allowed_tools[]`** — the list of permitted tools (**empty list = load all tools**).
- At application start the app MUST query each enabled server for its tool list (MCP `tools/list`), apply the allow-list, and register the tools in the tool registry. Registered MCP tools are included in the **initial (first) request** to the model and are served (called) by the router.
- Tool names are namespaced by server id to avoid collisions.
- An unreachable or failing server does not block startup: it is marked unavailable, a non-fatal `session.error` is emitted, the rest works.
- Default `mode` of an MCP tool: `execute` unless the tool declares itself read-only (then `request`); overridable per server in settings *(proposal)*.
- Transport: MCP Streamable HTTP is the primary target (the only one in the Web build). Local STDIO servers need a native runtime host or a bridge and come later; the Web client uses a bridge for local processes.
- MCP lifecycle: initialize/capabilities, discovery, allow-list, calls, timeouts, reconnect. Secrets/OAuth are handled separately from the exported configuration.
- **Import safety:** an imported or loaded configuration NEVER starts MCP connections or tools by itself; servers introduced by an import stay inactive until the user confirms them (an import grants no additional permissions).

### 7.7. Disabling tools
**Every tool can be switched off.**
- Built-in and plugin tools: besides their own settings, each has an **"enabled" flag, default true** (`tools.<name>.enabled`).
- Server tools (MCP): the server-level **"use this server"** flag (default true) plus the allow-list (7.6).
- Disabled tools are not registered, not shown to the model, and not included in the initial request.

### 7.8. Confirmation
For dangerous tools: `confirmation.required` → `confirmation.response` (inside `event`). The UI shows a dialog; a timeout counts as refusal. Refusal and timeout do not execute the call.

### 7.9. Barge-in and tools
The router cancels uncompleted `request` calls by `epoch`. For calls with side effects (`execute`, `task`) calls already made are not cancelled; their results arrive in the router after execution (see 7.3).

### 7.10. Tool safety rules
Tool calls pass: schema validation of arguments → (permissions) → confirmation if required → execution → validation of the result → delivery to the model. Mandatory: an allow-list of tools; arguments and results are validated; sensitive and side-effecting actions require confirmation showing the **exact target and payload**; limits on calls/time/volume; audit and visible execution; **no blind retry of non-idempotent operations**; tool results and imported settings are untrusted data and cannot change policies; a codex never replaces the runtime permission policy (a tool ban is enforced by the runtime, not only by an instruction to the model); exactly-once for external side effects is not promised without idempotency support; budget/rate limits apply to STT, analyzers, LLM, TTS and tools; after a reconnect already executed actions are not repeated without a check.

---

## 8. ContextBuilder

A part of the router; **lives inside the session** (the session is in effect the context). Three functions, which may be implemented as three objects:
1. **Initial context creation:** codex, list of available tools (built-in, plugin, MCP), memory (if enabled), states of stores (e.g. the artifact store, when it appears).
2. **Context update:** rebuilding that maximizes cache use (e.g. memory injected at the start is not changed later; new data is appended at the end).
3. **Context compression:** an important function; the interface is defined from the beginning.

**Context modes** (for models that need them; roadmap for non-self-managing models): `turn_based` (start after the user utterance is committed; the default for text LLMs; the end of an utterance is decided by an endpointing policy, not by any brief absence of speech), `speculative` (generation from a stable partial, cancel/restart on significant corrections), `continuous_session` (only for providers that support it — e.g. realtime audio models such as Qwen Audio Live, which is what Stage 1 uses). A context assembler continuously receives events, which does not mean an LLM API accepts new messages inside a running generation.
**Annotations in the context:** every annotation source is marked *required* or *optional* with a timeout; a slow optional analyzer never blocks the answer; late results are stored, update the UI and enter the next admissible context; an already spoken answer is not re-voiced automatically.
**Codex structure:** `id`, `version`, `system_instructions`, `role`, `response_style`, `language_policy`, `tool_policy_ref`, `context_policy_ref`. Two kinds are separated: `analysis_codex` (for an audio/omni model that describes sound, pronunciation etc.) and `assistant_codex` (for the main model). Codices live inside the single configuration object. The model receives system instructions, user transcript, audio context and tools as separate parts.
**Interrupted responses:** the history keeps an interrupted answer and the available estimate of the part actually spoken (an approximate estimate is never presented as exact); the UI distinguishes generated, sent-to-TTS and actually played text.

**Stage 1 (decision 4):** the Qwen Audio model manages its own context. Therefore ContextBuilder executes **only once at session start** to build the initial system request (codex + tools + memory); update and compression are not invoked (interfaces and the `context.update` hook remain reserved). The codex is not changed on the fly. The result is sent to the model through `session.update` (7.2/9.3).

---

## 9. Stage 1 nodes

### 9.1. `local_sound`
Captures microphone audio, plays audio, echo cancellation (AEC), pause detection (VAD), filtering.

| Port | Type | Description |
|---|---|---|
| input `audio_in` | audio | Sound to play. |
| output `audio_out` | audio | Microphone sound after AEC/VAD. |
| output `event_out` | event | `speech.started`, `speech.stopped`, `playback.progress`, `cancel` on interruption. |

Settings: device, VAD parameters, AEC, barge-in threshold. Requirements: the echo reference (what is being played) goes to AEC with `ts` marks; playback stops immediately and clears its buffer by `epoch`. Platforms: Web (browser AEC / WebRTC) and native (WebRTC APM / platform APIs). AEC receives the capture stream and a **render reference matching what is really played** (TTS/model audio, earcons and other application sounds); processing only the source TTS file without a link to real playback is insufficient as an architectural contract. Integration options (references, versions verified at implementation): WebRTC Audio Processing Module / AEC3 (native frontend through plugin/FFI), `flutter_webrtc` (WebRTC audio path; support of external playback must be checked), Android AcousticEchoCanceler for a given AudioRecord session, Apple AVAudioEngine voice processing, browser media capture `echoCancellation` (the real result depends on the environment). An AEC flag does not guarantee quality; accidental double AEC/AGC is forbidden and the *effective* processing is recorded in diagnostics; denoise and VAD do not replace AEC. Mandatory handling: device change, Bluetooth/headset, system interruptions, sample-rate change, loss of the reference; AEC may be switched off by policy for headphones but not on an unproven assumption that there is no echo. The node's own playback and earcons must not trigger the assistant (self-trigger tests, relevant once wake phrases exist). Suspension by the browser/OS is shown as unavailable/suspended; the UI never keeps displaying "listening" falsely. Heavy work and blocking operations never run on the UI/audio-callback thread; a transport for high-frequency PCM is chosen that avoids uncontrolled copies and GC pauses. The AEC/barge-in matrix of `local_voice_assistant_specification.md` remains the reference for later iterations.

### 9.2. `local_chat`
Dialog UI: shows messages and statuses (`text.*`, `transcript.*`, `tool.status`, `thinking`, `task.*`), allows typing text and sending files (attachments inside `text.input`).

| Port | Type | Description |
|---|---|---|
| input `event_in` | event | Everything to display. |
| output `event_out` | event | `text.input` (with attachments), `attachment.added`, `cancel`, `confirmation.response`. |

Shows confirmation dialogs of tool calls.

### 9.3. `qwenaudio`
Wrapper of the Qwen Audio Live model (README: Qwen-Audio-3.1-Live; exact model name and protocol to be confirmed at implementation).

| Port | Type | Description |
|---|---|---|
| input `audio_in` | audio | User sound. |
| input `event_in` | event | Text, codex, tool results (through the router). |
| output `audio_out` | audio | Voice answer. |
| output `event_out` | event | `transcript.*`, `text.*`, `response.*`, `tool.call`. |

Obligations (decision 4):
- Converts audio to the format required by the model (converters).
- Sends the **initial system request** (codex) and the **tool definitions through the `session.update` event**.
- Tools run **asynchronously without stopping the voice dialog**: the node and the router MUST receive and react to tool-call events arriving while audio keeps streaming, and return results according to the protocol.
- Supports cancellation of the response; reports `playback`/`response` events.
- Task-completion notifications and other new information are injected into the model session in a way supported by the protocol (to be verified).
- If the model keeps its own session and cannot be controlled, the logic is adapted for it without breaking the general logic of the application.

### 9.4. `aiuisrv1` (stub)
Sends audio and text input to aiuisrv and receives text and audio. Its interface resembles `qwenaudio`, but there are no tools and no context on the client side. Implemented as a stub with fixed ports; it cannot be tested in Stage 1 (no server).

---

## 10. Settings and configuration import/export

### 10.1. aiset-flutter
aiui keeps settings with **aiset-flutter** (separate git project; aiuisrv uses Python aiset). Requirements taken over from `aiui.md` and aiset-flutter `SPEC.md`:
- A configuration object with substitution and overriding of branches (needed for plugins and more). In aiui exactly one main `AppConfig` document is registered; UI, provider and plugin settings are branches of it; the main config is base, plugin defaults are update, so user values win (this aiui-specific convention is activated now; plugin settings live at `plugins.<id>.settings`).
- A generated tree UI for all settings.
- **Not in Stage 1:** the `primary` field and the simple/advanced modes (future; the descriptor extension `x-aiset-flutter` of the library supports it).
- UI registries and callbacks are never serialized into config data.
- Secrets (API keys, tokens) are not exported by default; a secret-stripped copy is labelled as such.

### 10.2. Storage
- **Web: IndexedDB** (decision 5). Native: private app storage or file via the aiset-flutter adapters. The storage backend is chosen explicitly; there is no hidden substitution.
- Memory, task store and similar data use a platform storage adapter (IndexedDB on Web).

### 10.3. Save / load configuration (new requirement)
The main menu MUST provide **"Save configuration…"** and **"Load configuration…"**:
- *Save* exports the configuration as a **json5 file** (aiset *Save As / Export*): comments and placeholders preserved; resolved environment values and secrets excluded unless an explicit secret policy is chosen; on Web it is a user-initiated download; on native the platform save/share dialog is used. Export does not change the revision, active settings or the authoritative source. Cancelling the file dialog is not an error and changes nothing.
- *Load* imports a json5 file as a candidate for the current document: size/encoding check, JSON5 parse, version check, descriptor and semantic validation, **diff and review, confirmation**, revision-checked commit, then application policy (live / reload / restart). An invalid or stale import changes neither the current source nor active settings and the candidate can be fixed without losing the working configuration. Import replaces the whole document by default; merge is a separate action with preview.
- aiset already implements loading with validation and export; **the task is only the user interface** (menu entries and dialogs wired to the library's public controller).
- User data (memory) SHOULD be exportable/importable as json5 as well (from `aiui.md`: ability to export the database and config as a json5 document and load it back).

### 10.4. Configuration semantics (from the earlier aiui specification)
- **One object.** All persistent application settings live in one JSON-compatible `AppConfig` edited by aiset-flutter. No independent persistent configurations for audio, models, profiles or MCP; logical splits are nested sections of the same object (`application`, `execution`, `providers`, `ui`, `audio`, `barge_in`, `activation` (reserved), `codices`, `dialogue`, `speech_output`, `tools` (incl. `mcp.servers[]`), `policies`, `diagnostics`, `plugins`, …). Specialized forms and wizards change the same object through the integration layer.
- **Pipeline.** `draft → validation → effective config → apply`; an invalid draft never breaks the running session; apply is atomic at the effective-config level and carries a `config_revision`. Settings are classified **live** (applied without restarting the subsystem), **turn-boundary** (applied between utterances) or **restart-required** (audio engine/provider re-creation). If applying fails the previous working configuration stays and the error is shown. A successful save is not a successful runtime apply: "stored" and "applied" are shown separately.
- **Secrets.** The object stores `credential_ref` references and non-secret settings; key and token values live in platform secure storage (or a backend) and are not exported by default. Secret storage is not a second source of functional settings.
- **Runtime data** (audio buffers, event history, queues, connections, state of running requests) is never put into `AppConfig`.
- **Versions.** `schema_version`, schema validation, migrations with a backup before migration, import/export of JSON, preservation of unsupported extensions without executing them. Import never starts MCP processes or tools without verification and user permission (7.6).
- **Descriptors** (titles/descriptions of settings): English only in Stage 1; the multilingual descriptor wrapper of aiset-flutter is available for later translation.
- **Profiles** (general values → active profile → temporary session overrides; the latter are not saved without an explicit command) are retained as roadmap (A.11). Changing a profile invalidates incompatible pending generations.
- **Validity rules** are explicit: contradictory settings are invalid rather than silently accepted (e.g. in the future `activation.mode = wake_phrase` with `continuous_listening = false`).
- Plugin settings: `plugins.<id>.enabled`, `plugins.<id>.settings`; a plugin never creates a second independent settings store; the main configuration has priority over the plugin's defaults.

---

## 11. Plugin mechanism

### 11.1. Principles
- Plugins are connected **at build time**: `tool/aiui.py` generates `lib/generated/plugins.g.dart`, which imports plugin factories and calls them in a fixed order. There is no runtime substitution; we simply assemble the code differently.
- Plugin priorities, replacements and hooks are defined **only in plugin code**; configuration cannot influence them.
- **All extension points are available to every plugin.** It is compile-time; security is not a concern.
- Everything is uniform: UI, router, ContextBuilder, tools, nodes and stores are extended by the same two mechanisms through one registry.
- Priority is optional; the default is `0`.
- A plugin can change the interface, add tools, node types, settings and screens. The graph itself is changed only through aiui settings.
- A plugin MAY register (full list of extension kinds): windows, pages, routes, tabs, navigation items and panels; content renderers and typed handlers of server events (`plugin.event`); configuration sections, defaults, schema/descriptors and migrations; provider adapters, audio processors and result renderers; codices, profiles and scenario templates; tools and MCP adapters; ARB localization resources, theme tokens/presets and assets; application identity/branding through a separate build profile. Overriding standard behaviour goes only through the explicit slots, hooks and services of this section (never through implicit import order). A missing extension point is fixed by extending the SDK in a general way, not by editing aiui for one product.
- Host-level product safety rules that are *not* extension points (and cannot be hidden by a plugin): microphone indicator, indicator of audio transmission and the emergency stop/mute controls. Hiding a settings section never cancels enforcement of tool permissions.

### 11.2. Plugin project and build
A plugin is a separate git project placed in `plugins/` (excluded from the aiui git repository, listed in `.gitignore`):

```sh
git clone <aiui-repository>
cd aiui
mkdir -p plugins
git clone <plugin-repository> plugins/myplugin
python tool/aiui.py run -d chrome
```

`git pull` of aiui in the outer directory does not touch plugins; the application functionality is determined by the plugin. Layout of aiui:

```
aiui/
├── plugins/                # not in the aiui git; each plugin = separate git project
│   └── myplugin/ { pubspec.yaml, plugin.yaml, lib/plugin.dart }
├── packages/aiui_sdk/      # extension contracts
├── lib/ { main.dart, generated/plugins.g.dart }
├── tool/aiui.py            # discovery, generation, running Flutter
├── pubspec.base.yaml       # versioned template
├── pubspec.yaml            # generated
└── .gitignore
```

`tool/aiui.py` algorithm: (1) find `plugins/*/plugin.yaml`; (2) read the manifest and `pubspec.yaml` of each plugin; (3) check uniqueness of ids and package names; (4) check API compatibility and inter-plugin dependencies; (5) generate the root `pubspec.yaml`; (6) generate `lib/generated/plugins.g.dart`; (7) run `flutter pub get`; (8) run `flutter run` / `flutter build` with the given arguments. Commands: `sync`, `run -d chrome`, `build web`, `build apk --release`.

Generation is reproducible and is not considered a manual edit of aiui. Conflicts and dependency cycles fail the build with a clear error. Native permissions and platform integration of a plugin are added through supported build contributions, not by hidden manual edits of aiui. Namespaced ARB keys, routes and assets: conflicts are detected at build time. Removing a plugin does not erase its user data without separate consent; runtime enable/disable (`plugins.<id>.enabled`) of a plugin already built in is not dynamic code loading, and an extension that cannot be disabled safely during a session requires ending the session or a restart; on disable/dispose, subscriptions, routes and pending tasks are removed. A plugin's handler failure is caught and logged and does not stop other subscriptions (full isolation from crashes or native memory faults is not guaranteed).

Manifest:
```yaml
id: myplugin
api_version: 1
entrypoint: plugin.dart
factory: createPlugin
requires: []
```

SDK contract (`aiui_sdk`):
```dart
abstract interface class AiuiPlugin {
  String get id;
  void register(AiuiRegistry registry);
  Future<void> start(AiuiContext context);
  Future<void> dispose();
}
```

### 11.3. Lifecycle
1. `aiui.py sync` generates `plugins.g.dart`.
2. At startup `register(AiuiRegistry)` is called for every plugin (synchronous).
3. After all plugins registered, the registry is **frozen**; later registration is an error.
4. `start(AiuiContext)` is called for each plugin; `dispose()` on shutdown.

**Plugin order** is deterministic: topological by `requires`, then alphabetical by `id`. It is the "order of description" used for equal priorities.

### 11.4. Priorities
- Integer, default `0`, optional parameter at registration.
- A larger number means "outer" (called earlier). The core's own implementation is always innermost.
- Equal priorities: plugin order (11.3), then registration order within the plugin.
- In debug mode the resulting chain of each point is written to the log at startup.

### 11.5. Mechanism 1 — hooks
A hook point is a typed constant in `aiui_sdk`:
```dart
const contextBuild = HookPoint<ContextInput, ContextResult>('context.build');
```
A hook receives the input and a `next` function:
```dart
registry.hook(contextBuild, (input, next) async {
  final r = await next(input);
  return r.copyWith(system: r.system + extra);
});
```

| Behaviour | How |
|---|---|
| Observe | Call `next(input)`, return the result unchanged. |
| Change input data | Call `next(input.copyWith(...))`: the next hook or the standard function receives the changed data. |
| Change the result | Call `next(...)` and modify what comes back. |
| Change both | Combine the above. |
| Replace completely | Do not call `next`; return your own result. The standard function and lower-priority hooks are not executed. |

**Changing one parameter.** The input of every point is an **immutable object** with all parameters the standard function receives and a `copyWith` method. A plugin changes only the needed field; all others stay as they were, and the standard builder (or the next plugin) runs with the modified data:
```dart
registry.hook(contextBuild, (input, next) => next(input.copyWith(
  systemPrompt: input.systemPrompt + '\nBe brief.',   // tools, memory, history untouched
)));
```
All points MUST define their input as such an object so that new parameters can be added without breaking plugins.

**Chain and errors.** Hooks run from higher to lower priority; the standard code runs last. Hooks may be async. An exception or timeout (default 5 s, configurable per point) is logged with the plugin `id`, published as a non-fatal `session.error`, the hook is skipped and the chain continues. Hooks are not placed on the audio-frame path; the minimal unit is an event, a call or a session.

### 11.6. Mechanism 2 — replacing objects
The core never creates a replaceable object directly; it obtains it from the registry.
- A replaceable type is declared `abstract interface class` (not `final`, not `sealed`).
- The core calls `services.get<T>()`; direct construction of a replaceable class in core code is prohibited (checked by a test or lint).
- Objects are created lazily on first access and live in their scope (11.7).

```dart
registry.overrideService<ContextBuilder>((base) => LangContextBuilder(base));
registry.overrideWidget('chat.window', (ctx, base) => MyChatWindow(ctx, base));
```
- The factory receives `base` — the implementation with the next lower priority (at the end of the chain, the core's standard object). A replacement may wrap `base` or ignore it.
- The replacement with the highest priority applies; the others form the `base` chain.
- UI is replaced through **slots**: the core builds a window through `slots.build('chat.window', ctx)`.
- Node types and tools: re-registering the same `kind`/name is a replacement with the same rules.

### 11.7. Service scopes

| Service | Scope | Comment |
|---|---|---|
| `ContextBuilder` | `session` | The context is part of the session; the session is effectively the context. |
| `MemoryStore` | `app` | Persistent. |
| `TaskStore` | `app` | Persistent. |
| `Router` | `app` | One router per application. |
| `ToolRegistry` | `app` | Shared registry. |
| `NodeFactory` | `app` | Factory of graph nodes. |
| `ThemeProvider` | `app` | Resolves design tokens from defaults, plugin presets, configuration and the `ui.theme` hook (16.3). |

A `session`-scope service is created for each new session and destroyed with it.

### 11.8. Initial extension points

Hooks:

| Point | Input → output | Purpose |
|---|---|---|
| `context.build` | build parameters → context | Final assembly of the initial context/system request. |
| `context.update` | context, event → context | Context update (reserved in v1). |
| `tool.beforeCall` | call → call or refusal | Modify or block a tool call. |
| `tool.afterCall` | result → result | Modify a tool result. |
| `event.route` | `event` packet → packet | Pre-processing of events before delivery (not for `audio`). |
| `session.start` / `session.end` | session → void | Session start and end. |
| `ui.theme` | theme tokens, brightness → theme tokens | Programmatic change of any design token after the configuration has been applied (16.3). |

Services: `ContextBuilder`, `Router`, `ToolRegistry`, `NodeFactory`, `MemoryStore`, `TaskStore`, `ThemeProvider`.
UI slots: `app.shell`, `app.menu`, `chat.window`, `chat.message`, `settings.page`, `confirmation.dialog`, plus screens registered through `registerScreen`.

Every point and slot has a stable name. Adding points does not break plugins; changing or removing requires a new SDK `api_version`.

### 11.9. Registry API
```dart
abstract interface class AiuiRegistry {
  void hook<I, O>(HookPoint<I, O> point, HookFn<I, O> fn, {int priority = 0});
  void overrideService<T>(T Function(T base) factory, {int priority = 0});
  void overrideWidget(String slot, SlotBuilder builder, {int priority = 0});
  void registerNode(String kind, NodeFactoryFn factory, {int priority = 0});
  void registerTool(ToolSpec spec, ToolHandler handler, {int priority = 0});
  void registerSettings(SettingsBranch branch);              // aiset-flutter branch
  void registerScreen(String route, ScreenBuilder builder);  // added for the demo plugin
  void addMenuItem(MenuItem item, {int priority = 0});       // added for the demo plugin
  void registerTheme(ThemePreset preset, {int priority = 0});          // palettes/tokens, selectable in settings (16.3)
  void registerLocalization(ArbBundle bundle);                          // namespaced ARB resources (16.5)
  void registerEventHandler(String pluginId, EventHandlerFn fn);       // handler of `plugin.event`
  void registerProvider(String kind, ProviderFactoryFn factory, {int priority = 0}); // STT/TTS/LLM/analyzer adapters
  void registerCodex(CodexSpec codex);                                  // codices/profiles/scenario templates
}
```
A plugin may add its own windows, extend the settings system with its own sections (including removing default ones by overriding the descriptor) and add UI. Plugin settings live at `plugins.<id>.enabled` and `plugins.<id>.settings` with schema/descriptor, defaults, validation and migrations.

---

## 12. Demo plugin

A demonstration and test plugin (`aiui_demo_plugin`, folder `plugins/demo`). It is a separate git project built through `tool/aiui.py`. It proves four mechanisms.

### 12.1. Intercepting context generation (hook demo)
The plugin subscribes to the hook `context.build`. When enabled, on the first (initial) request it **replaces the codex with its own**: the plugin changes only the `codex` field of the hook input via `copyWith` and calls `next`, so the standard builder still adds tools, memory and the rest. If the plugin flag is off, or the default codex is selected, it does nothing.

### 12.2. Settings (settings demo)
The plugin adds a branch `plugins.demo.settings` through aiset-flutter:
- `enabled` — the plugin's own on/off flag;
- `codices` — an array of long strings (user-defined codices);
- `selected` — which codex is used for new sessions: the **index of the element in the `codices` array** (`-1` = the default codex). Decision: because it is an index, deleting a codex shifts the indices and a different codex may become the selected one — acceptable, it is a demo.
The branch appears in the generated settings UI.

### 12.3. UI elements (UI demo)
- A menu item (via `addMenuItem`) in the main menu opens a **new screen** (via `registerScreen`).
- The screen allows editing the list of codices: **add, delete, edit each element** (long multi-line text), and **choose which codex is active** for new sessions (the default or one of the user's). The choice is stored in `selected` and takes effect in new sessions.
- Purpose: to test working with UI contributed by a plugin.

### 12.4. Custom tool (tools demo)
The plugin registers a simple tool, e.g. `get_current_time` (returns the current system time, optionally with a time-zone argument), mode `request`, with its own enabled flag. It MUST demonstrate the full mechanism: the tool is **inserted by the ContextBuilder into the initial context together with the codex**, is sent to the model, is called by the model, executed by the router, produces `tool.status`/`tool.result`, and can be switched off in settings.

### 12.4a. Theme and localization (SHOULD)
To test theme changes by a plugin (16.3) and plugin localization, the demo plugin also: (a) registers a theme preset "Demo" with its own palette via `registerTheme`, selectable in the settings (`ui.theme_preset`), and optionally subscribes to the `ui.theme` hook to adjust one token (e.g. the accent colour) while the plugin is enabled; (b) supplies its strings for the menu item and the screen through a namespaced ARB bundle (`registerLocalization`): English is required, Russian, Chinese (Simplified) and Cantonese are optional.

### 12.5. Demo acceptance

| ID | Criterion |
|---|---|
| DEMO-01 | With the plugin enabled and a user codex selected, the first request to the model contains that codex instead of the default; tools and memory are still included. |
| DEMO-02 | With the plugin disabled or the default codex selected, the request is unchanged. |
| DEMO-03 | The settings branch appears in the settings UI, is validated, saved, exported and imported with the configuration. |
| DEMO-04 | The menu item opens the screen; add / delete / edit of codices works and persists; the choice (an array index) applies to new sessions. |
| DEMO-05 | `get_current_time` appears in the initial request, the model can call it, the result is returned and spoken; disabling it removes it from the request. |
| DEMO-06 | The demo plugin is built without changes to aiui sources; `git pull` of aiui keeps building. |
| DEMO-07 | The "Demo" theme preset appears in the settings and, when selected, changes colours live without interrupting the session; the user's own `ui` values still override the preset's defaults; the `ui.theme` hook (if used) is applied last. |
| DEMO-08 | The plugin's screen and menu item are localized through its namespaced ARB bundle (English required) and follow the language switch live. |

---

## 13. Non-functional requirements

- **Latency:** the aiui contribution between the end of the user's speech and the first output sound is at most tens of ms; the rest depends on the model. Measured and shown in diagnostics.
- **Barge-in:** playback stops within 2 s of the interruption (initial target, refined by tests).
- **Reliability:** a node error must not crash the router; error → `session.error`; node restart by policy.
- **Bounded queues:** every queue has a size and an overflow policy; stale `audio` frames are dropped.
- **Security:** secrets (Brave key, MCP tokens) are not stored in clear text in exported json5; raw audio is not stored by default; plugins are trusted code.
- **Diagnostics:** event log with `sid`, `epoch`, `seq` and (where applicable) turn/response ids and `config_revision`. Metrics: audio overruns, queue depth, gaps, device changes; model first token / first sound and tool duration; barge-in detection→stop latency and false/missed interrupts; number of dropped stale packets and cancellation outcomes; provider costs and volume of transmitted audio when available. A diagnostic replay works only with data explicitly recorded by the user.
- **Privacy:** states *listening / armed / active / recording / cloud upload* are distinguishable in the UI; every branch shows who receives the audio and the retention policy; raw recording is off by default and a pre-roll buffer is not an archive; logs by default contain no keys, no full audio and no sensitive tool payloads; background continuous listening (roadmap) needs explicit consent and a visible way to stop; an error of an optional processor never ends the session.
- **UI testability:** presentation components are tested and demonstrated on prepared states without a real microphone or model connection.
- **Tests:** unit tests of the router (queue, cancel, ttl, epoch), audio converters, tool registry (modes, enable flags), MCP client against a fake server, hooks/overrides (priority and chain), config import/export; an integration scenario with a model emulator; contract tests of the schemas shared with Python.
- **Documentation:** `SPEC.md`, `ARCHITECTURE.md` (including the source-folder layout fixed per `AGENTS.md`), `ROADMAP.md`, `AGENTS.md` in the repository, plus `docs/` and in-app help (17.4). The test matrix covers target platforms, speaker/headset/Bluetooth, quiet and noisy environment, simultaneous speech and playback, device changes, network failures and slow providers; numeric thresholds are fixed in platform acceptance profiles before release.
- **Local data:** no keys, hosts or private paths in tracked files; machine-specific values via `.env` and `config.json5.example`-style templates.

---

## 14. Acceptance criteria

| ID | Criterion |
|---|---|
| A-01 | Voice dialog with Qwen Audio: speech → voice answer, with transcription in the chat. |
| A-02 | Text input and file sending (attachments inside events); answer arrives as text and sound. |
| A-03 | The codex is set in settings and applied to the model. |
| A-04 | Brave web search is called by the model; `tool.status` is shown during the call. |
| A-05 | `web_fetch` works through Brave (no CORS problem in the Web build), returns readable extracted content to the model; limits and errors work. |
| A-06 | Memory: the model stores and reads a record; the write is not cancelled on barge-in (`execute`). |
| A-07 | Barge-in: playback stops, stale packets are dropped, only the played part enters the context. |
| A-08 | `request` calls are cancelled on barge-in; `execute` and `task` are not. |
| A-09 | A task survives restart; on the next start a `task.completed` notification is added to the context. |
| A-10 | Confirmation of a dangerous tool is shown in the UI; refusal and timeout do not execute the call. |
| A-11 | The graph loads from json5; type mismatch blocks a connection; `supported_events` mismatch gives a warning. All inputs/outputs accept many connections. |
| A-12 | `ttl` loop protection works. |
| A-13 | Tools arrive and run through `session.update` asynchronously without interrupting the voice dialog. |
| A-14 | ContextBuilder runs once at session start (codex + tools + memory); no update/compression is invoked. |
| A-15 | Schemas of the envelope, audio descriptor and events are in a language-neutral format; Dart classes are generated from them. |
| A-16 | Works on Web (IndexedDB storage) and on one native platform. |
| MCP-01 | Servers are configured as an array (host, port, path, token, enabled, allowed list); the default of `enabled` is true. |
| MCP-02 | At startup tools are fetched from every enabled server; an empty allow-list loads all, a non-empty one filters. |
| MCP-03 | MCP tools are in the initial request, are called by the model and executed by the router; results return. |
| MCP-04 | A disabled or unreachable server does not break startup or other tools. |
| TOOL-01 | Every built-in and plugin tool has an `enabled` flag (default true); a disabled tool is absent from the request. |
| CFG-01 | "Save configuration…" writes a json5 file; secrets are excluded; cancel changes nothing. |
| CFG-02 | "Load configuration…" validates, shows a diff, asks for confirmation; invalid/stale files change nothing. |
| CFG-03 | A saved file can be loaded back into a clean installation with identical effective settings (except stripped secrets). |
| PLG-01 | Generation of `plugins.g.dart` is deterministic; plugin order is topological, then by `id`. |
| PLG-02 | After the registry is frozen, registration is an error. |
| PLG-03 | A hook with `next` extends a result; a hook without `next` fully replaces the standard function. |
| PLG-04 | A hook changes one input parameter via `copyWith`; the standard function receives it; other parameters are unchanged. |
| PLG-05 | Hook and replacement chains are ordered by priority (default 0); ties by plugin order. |
| PLG-06 | `overrideService`: the factory gets `base` with the next priority; the chain ends in the core's object. |
| PLG-07 | Hook errors and timeouts do not interrupt the operation; `session.error` is logged. |
| PLG-08 | The core never constructs replaceable types directly (test/lint). |
| PLG-09 | Scopes hold: `ContextBuilder` per session, `MemoryStore` one per application. |
| DEMO-01…08 | See 12.5. |
| UI-01 | Main scenarios are available in mobile Web, desktop browser and (as the app appears) mobile and desktop applications; layout is chosen by available space (compact/medium/expanded). |
| UI-02 | Resizing the window or changing orientation does not interrupt the session, recording or playback and does not lose typed text or selection. |
| UI-03 | Colours, spacing, typography, density, geometry, motion and language are changed through the single configuration object (`ui` branch) and applied live. |
| UI-04 | Standard components use shared design tokens; no hard-coded colours/spacing in components. |
| UI-05 | The presentation layer can be changed without changes to the core (tests with prepared states and no real providers). |
| UI-06 | Enlarged text does not hide critical actions; stop playback, mute microphone and end active mode are reachable in every layout. |
| UI-07 | An invalid theme never makes the app unmanageable; reset of all appearance, of one group, and cancel of unsaved edits are available. |
| UI-08 | A plugin changes the theme (preset and `ui.theme` hook) and the user config still wins over plugin defaults. |
| I18N-01 | On first run a supported system locale (or English fallback) is chosen; a manual choice persists after restart and has priority; "as in system" re-enables auto selection. |
| I18N-02 | Switching language updates the UI without losing the session, input or focus; UI language never silently changes STT/LLM/TTS languages. |
| I18N-03 | A missing translation falls back to the base resource, never showing a resource key; unsupported manual locale gives a visible fallback notice. |
| I18N-04 | The ARB set exists for English, Russian, Chinese (Simplified) and Cantonese; English is complete and verified; the other three are checked for key completeness, placeholders and message formatting (translation quality is not an acceptance condition in Stage 1). Configuration descriptor texts are English only. |
| SEP-01 | Widgets contain no network, audio-processing, agent-loop or permission logic; they use presentation models and typed commands. |
| SEP-02 | A new provider, protocol or node is added by adding files and one registration, without edits of unrelated existing files (checked with a sample provider). |
| BAR-01 | `barge_in.trigger = any_speech` works; `wake_phrase` is rejected as an unsupported capability (not silently ignored) until the wake detector exists. |
| SAFE-01 | Imported configuration with MCP servers does not connect or execute anything before user confirmation. |

---

## 15. Implementation order

Principle: from the first line of code the modules are written against interfaces (section 17), so that features of the roadmap are added as new files.

1. Schemas (envelope, `audio`, `event`), generation of Dart classes; base `Node`; graph from json5 and validation.
2. Router: queue, primary check, `ttl`, `epoch`, `cancel`; tests.
3. Plugin SDK skeleton (registry, hooks, overrides, `tool/aiui.py`) — early, so that core code is written against the registry from the start.
4. Tool registry, modes, enable flags, confirmations; `web_search`, `web_fetch`, `memory`; task store; MCP client.
5. ContextBuilder (initial context only).
6. `local_chat`, then `qwenaudio` (research of the Qwen Audio Live protocol: `session.update`, async tools, cancellation, audio formats).
7. `local_sound`: capture, playback, AEC, VAD, `playback.progress`, barge-in.
8. aiset-flutter integration (IndexedDB on Web), settings UI, configuration save/load menu.
9. Presentation layer: design tokens, theme provider (config + plugin), adaptive layouts, ARB localization infrastructure (English complete first, then the Russian, Chinese and Cantonese UI bundles), accessibility basics; prepared-state demo screens.
10. Demo plugin and its acceptance (hooks, settings, UI, tool, theme, localization).
11. `aiuisrv1` stub; documentation set (`docs/`); acceptance against section 14.

---

## 16. User interface: presentation, theming, localization

Source: `local_voice_assistant_specification.md` sections 15 and 21 (concrete field names there are illustrative; the **set of parameters and the requirements are retained**), aiset-flutter SPEC 47/48/40.

### 16.1. Adaptive layout
- The UI MUST be usable in a mobile browser, a mobile application, a desktop browser and a desktop application. Features are the same everywhere; differences of layout never change configuration, the semantics of actions or application logic.
- Layout is chosen mostly by **available space**, not by platform name: `compact` (one main area; extra panels as separate screens, tabs or drawers), `medium` (main area + optional secondary panel), `expanded` (navigation, dialogue and secondary panels at once). The breakpoint values are settings (`ui.layout.*`) with working defaults.
- The UI accounts for width/height, orientation, safe areas, on-screen keyboard, touch, mouse, keyboard, system text scaling and window resizing at run time. A layout change MUST NOT interrupt recording, playback or the session, reset typed text, the selected profile or section state, nor create reconnections or repeated requests.
- On wide screens text width is limited (`conversation_max_width`); extra space MAY show audio descriptions, tools and diagnostics.

### 16.2. Configuration of appearance (the `ui` branch of `AppConfig`)
All persistent appearance and language settings live in the `ui` branch of the single configuration object and are edited through aiset-flutter; there is no separate store of theme or locale. The UI uses **semantic design tokens** (e.g. `spacing.medium`), not unrelated numeric constants in components.

| Group | Parameters |
|---|---|
| Theme mode | `theme_mode`: `system`, `light`, `dark` (on Web also an explicit switch); `theme_preset` (id of a built-in or plugin preset). |
| Spacing | `none`, `extra_small`, `small`, `medium`, `large`, `extra_large`. |
| Palette | Roles `primary`/`on_primary`, `secondary`/`on_secondary`, `background`/`on_background`, `surface`/`on_surface`, `surface_variant`/`on_surface_variant`, `outline`, and state colours `info`, `success`, `warning`, `error`. Light and dark palettes are separate; missing values are inherited from the corresponding **built-in** theme (never from the opposite theme). |
| Typography | `base_font_size`, `text_scale`, `line_height`, `respect_system_text_scaling`; roles `heading`, `body`, `label`, `caption`, `monospace` (size, weight, line height; defaults derive from the base size). Arbitrary font choice is optional; a missing font falls back to fonts that cover the script. |
| Density | `comfortable`, `standard`, `compact` — consistently changes tokens and element sizes but never shrinks touch targets below a usable size; may differ for compact and expanded layouts. |
| Geometry | corner radii (`radius_small/medium/large`), `border_width`. |
| Layout | `medium_min_width`, `expanded_min_width`, `content_max_width`, `conversation_max_width`, `secondary_panel_width`. |
| Motion | `enabled`, `respect_system_reduced_motion`, `duration_scale`. |
| Conversation | message text size, `show_timestamps`, `show_speaker_labels`, `show_audio_descriptions`, `show_technical_details`. |
| Localization | `mode` (`system`/`manual`), `selected_locale`, `fallback_locale`, `follow_system_changes`. |

Example (json5; numbers illustrative, units are logical UI units):
```json5
ui: {
  theme_mode: "system", theme_preset: "default", density: "standard",
  spacing: { none: 0, extra_small: 4, small: 8, medium: 16, large: 24, extra_large: 32 },
  typography: { base_font_size: 16, text_scale: 1.0, line_height: 1.45, respect_system_text_scaling: true },
  geometry: { radius_small: 6, radius_medium: 12, radius_large: 20, border_width: 1 },
  layout: { medium_min_width: 720, expanded_min_width: 1200, content_max_width: 1440,
            conversation_max_width: 800, secondary_panel_width: 320 },
  palettes: {
    light: { primary: "#365FDB", on_primary: "#FFFFFF", secondary: "#526078", on_secondary: "#FFFFFF",
             background: "#F7F8FA", on_background: "#18202B", surface: "#FFFFFF", on_surface: "#18202B",
             surface_variant: "#E9EDF3", on_surface_variant: "#465163", outline: "#758195",
             info: "#2458B8", success: "#237A43", warning: "#8A5800", error: "#B3261E" },
    dark: {}
  },
  motion: { enabled: true, respect_system_reduced_motion: true, duration_scale: 1.0 },
  conversation: { show_timestamps: false, show_speaker_labels: true,
                  show_audio_descriptions: true, show_technical_details: false },
  localization: { mode: "system", selected_locale: null, fallback_locale: "en", follow_system_changes: true }
}
```
Integration with Flutter: standard elements use the ambient Material 3 `ThemeData`; aiui projects its tokens into a Material 3 `ColorScheme`/`TextTheme`. The aiset-flutter settings editor follows the same host theme (it supports theme tokens and renderer overrides independently, without resetting the draft).

### 16.3. Changing the theme: by configuration and by plugin (laid down from the start)
Both ways MUST exist:
1. **By configuration:** the user edits the `ui` branch (or chooses `theme_preset`).
2. **By a plugin**, through the plugin mechanism (section 11):
   - `registerTheme(ThemePreset)` — adds a preset (palettes, spacing, typography, geometry, density…) selectable in settings; a plugin may also supply its **defaults** for `ui` (plugin defaults are the *update* layer, the main config is the *base*, so user values win);
   - the hook `ui.theme` — a hook receiving the resolved tokens and brightness and returning (possibly modified) tokens: any token can be changed programmatically, with the usual `copyWith`/`next` semantics and priorities;
   - `overrideService<ThemeProvider>` and `overrideWidget(slot)` for deeper changes; application identity/branding goes through a build profile.

   **Resolution order of tokens (confirmed):** built-in defaults → plugin presets/defaults (by priority) → selected preset → user `ui` values → hook `ui.theme`. The hook deliberately has the last word, so a plugin can override the user's choice (e.g. a branded app); a plugin that wants to follow the user's theme simply reads the tokens it receives and keeps them. The result is recomputed live.

### 16.4. Applying changes, safety, accessibility
- Theme, fonts, spacing and language change **without restart and without interrupting the session**. A preview MAY use a temporary draft; saving goes through the common validation/apply mechanism of `AppConfig`. On invalid values the last working configuration is kept; the user can reset to defaults, reset one group, cancel unsaved changes; appearance can be reset without resetting models, tools and other settings.
- Validation of size and spacing ranges; no clipping of critical elements when text is enlarged; scrolling when space is short; visible keyboard focus; localized accessibility labels for significant states and actions; a warning for problematic colour combinations; support for reduced motion.
- States of listening, activation waiting, audio transmission, generation and playback are distinguished not only by colour but also by labels, icons or other visual features.
- Stop-playback, microphone-off and end-active-mode controls are available in all main layouts. Animations and audio visualization never block control and never affect audio processing.

### 16.5. Localization
- Multi-language UI through **ARB** (Application Resource Bundle) files; user-visible strings are never hard-coded in widgets. Localized: navigation, titles, buttons, hints; settings, validation errors; states of microphone, activation, models and tools; confirmation prompts, notifications, onboarding; accessibility labels, empty states, application error messages; formatted numbers, dates, times, durations and plurals. Not translated automatically: model ids, API fields, URLs, code, user codices and user content. Provider errors are wrapped in a localized application message with the technical detail available separately.
- **Stage 1 scope (decision 20):** the Stage 1 *content* is **English only** — English is the primary language, the fallback and the only one that must be complete and verified. The localization **support is built in**, and since it does not complicate the work the UI bundles are prepared in **four languages**: English (`en`), Russian (`ru`), Chinese Simplified (`zh-Hans`) and Cantonese (`yue`), for demonstrating the capability (a neural-network assisted translation is acceptable). The translation of configuration **descriptor titles and descriptions is not done** in Stage 1 (English only, or at most a few for demonstration; the multilingual descriptor wrapper of aiset-flutter makes later translation possible). Mini-help falls back explicitly to English where untranslated. Traditional Chinese MAY be added as a separate locale later. Adding a language MUST NOT require editing code; the set of languages is defined by the ARB files actually delivered. The language list shows autonyms.
- Modes: `system` (preferred locales of the system/browser) and `manual` (an explicitly chosen supported locale). On a clean first start a suitable system language is chosen automatically (at the first available runtime start; otherwise English). A manual choice is saved in the configuration, wins over the system, and survives restart and update; the user can return to "as in system". In `system` mode the language follows system changes when the platform reports them.
- Resolution: manual locale or the ordered list of preferred locales → exact supported match → configured language/script/region mappings (different scripts are not mixed without a rule; Chinese Simplified and Traditional are distinguished) → fallback locale (English). Tags follow BCP-47.
- An unsupported manual locale never gives an empty UI: fallback with a notification. A missing string uses the base resource, never an internal key. Layouts tolerate longer translations; for supported RTL locales text direction and mirroring are provided (an RTL translation is not required in the first version).
- **UI language, STT language, LLM answer language and TTS voice are independent settings**; changing the UI language never silently changes the others (a link only by an explicitly chosen policy). Switching language does not restart STT/LLM/TTS/MCP, does not change saved messages, transcripts and codices, keeps focus, input and the selected section where possible, and repeats no actions.
- **In-app help** has three layers: localized chrome; control hints (tooltip on long press/hover, also published for accessibility, never the sole label or state indicator); ARB-based mini-help explaining screens, sections, main actions and error classes. Developer Markdown guides are not bundled with the running application.

---

## 17. Separation of interface and implementation; modularity; repository; documentation

Source: `local_voice_assistant_specification.md` 21.3, 14, 26, 27.

### 17.1. Layers
```
Core Runtime / Services (router, session, context, tools, nodes, providers)
            ↕  typed state and commands
Presentation State / Commands (presentation models)
            ↕
UI Components / Layouts (widgets)
            ↑
Theme / Design Tokens / Localization
```
Rules:
- Widgets do **not** implement network protocols, audio processing, the agent loop or tool-permission rules. The UI gets state through defined presentation models and sends **typed commands**.
- Changing theme, language or layout requires no change in the core. One functional command is invoked from different views (button, menu, keyboard shortcut); mobile and desktop layouts share the same functional contracts.
- The UI does not depend on the physical placement of a provider adapter: the same UI works whether a function runs locally or on a server (standalone, connected backend, hybrid).
- Local view state is separated from the voice-session state. UI components can be demonstrated and tested on prepared states without a microphone or model connection.
- The audio engine, the router loop and heavy work run outside the UI thread/isolate (section 3, principle 5).

### 17.2. Interface vs implementation in the core and modularity
- Every extensible element — node, tool, provider (STT/TTS/LLM/analyzer), protocol/endpoint, converter, storage, theme source — is defined by an **interface** (`abstract interface class` in `aiui_sdk`/core) and one or more implementations in separate files. The core depends only on interfaces and obtains implementations from the registry (11.6).
- All routing variants (sound, text), protocol support and providers are made in **separate files with a documented API**, so that adding a new protocol of communication with a neural network or a new STT provider requires only added files plus one registration and minimal changes to existing files (acceptance SEP-02).
- Every module declares its capabilities (6.1) so that incompatible connections are found at connection time, not at runtime.
- The same principle is kept for aiuisrv; the shared part is the schemas (4.5).

### 17.3. Repository layout (proposal; the binding layout is fixed in `ARCHITECTURE.md`, as stated in `AGENTS.md`)
```
aiui/
├── AGENTS.md  SPEC.md  ARCHITECTURE.md  ROADMAP.md  README.md
├── docs/                    # human-readable docs (17.4)
├── schema/                  # language-neutral schemas (4.5)
├── packages/
│   ├── aiui_sdk/            # interfaces, registry, hook points, plugin contracts
│   └── aiui_core/           # router, session, context builder, tool registry, task store (pure Dart)
├── lib/
│   ├── app/                 # bootstrap, shell
│   ├── presentation/        # state, commands, layouts, components, theme, l10n
│   ├── nodes/               # local_sound, local_chat, qwenaudio, aiuisrv1, ...
│   ├── tools/               # built-in tools (web_search, web_fetch, memory), MCP client
│   ├── audio/               # engine, AEC, VAD, converters
│   ├── providers/           # STT/TTS/LLM/analyzer adapters
│   ├── protocols/           # endpoint/protocol adapters (later)
│   └── generated/           # plugins.g.dart
├── l10n/                    # ARB files (en, ru, zh-Hans, yue)
├── plugins/                 # not in git; plugin projects
├── tool/aiui.py
└── test/
```
Source folders are arranged by purpose; each folder has a short purpose statement in `ARCHITECTURE.md`.

### 17.4. Documentation
- Project documents: `SPEC.md` (this specification), `ROADMAP.md` (the plan with stages and a preliminary implementation plan per stage), `ARCHITECTURE.md` (first revision with the source-folder layout), `AGENTS.md` (the common codex for AI agents; not under git control, like `.env`).
- `docs/` (Markdown, user-facing): (1) a human-readable description of how the system works — an analogue of SPEC + ARCHITECTURE, with links but brief and clear; (2) instructions "how to clone and build the project" with examples, with prerequisites installation/configuration described separately; (3) instructions for adding plugins with examples.
- In-app help through ARB (16.5).

---

## 18. Usage scenarios and their coverage

All usage paths found in `local_voice_assistant_specification.md`, `aiuisrv.md`, `aiui.md`, `README.md` and `ailang.md` are listed; none is lost. "Design" means: the data types, router and plugin mechanism of this specification already allow it, the nodes/features come later.

| # | Scenario | Source | Stage 1 | Later |
|---|---|---|---|---|
| S1 | Talk to a realtime audio model by voice, with text chat, files and tools | README, aiui.md | **Yes** (`qwenaudio`) | — |
| S2 | Classic pipeline microphone → STT → text LLM + codex → TTS → playback ("one STT, one LLM, codex, one TTS" with no extra setup) | aivoice 1.1, aiui.md autonomous mode | Design (nodes `stt`/`llm`/`tts`, turn-based context) | Roadmap (A.6 step 5, A.9); confirmed: not needed earlier |
| S3 | Parallel analysis of the same audio: diarization, sound events, pronunciation assessment, audio-understanding models → `annotation` events used in the context | aivoice 4, aiui.md ("listen to this melody") | Design (`annotation` event, capabilities) | Stages 2–3, A.9 |
| S4 | Hands-free: always-listening app/site woken by a phrase | aivoice 7, 22.6 | Reserved keys | A.7 |
| S5 | Barge-in: interrupt the answer by speech (optionally only by the wake phrase) | aivoice 11 | **Yes** (`any_speech`) | `wake_phrase` trigger with A.7 |
| S6 | Web search, page fetch, memory, user-added MCP tools; every tool switchable; confirmation of dangerous actions | aivoice 13, README | **Yes** | STDIO MCP, A.8 |
| S7 | Long-running agent call (e.g. OpenClaw): immediate spoken "wait", result later, even after the app was closed | aiuisrv, README | **Yes** (`task` mode, task store, `task.completed`) | Server-side `call_agent`, A.4 |
| S8 | Specialized apps built by a plugin (language tutor: pronunciation panel, word-list tools, own codex, own settings, localized labels); server-sent plugin data | aivoice 23, ailang | **Yes** (plugin mechanism, demo plugin, `plugin.event`) | ailang (Stage 2) |
| S9 | Smart-speaker mode: aiui as thin client, server does STT/LLM/TTS (aiui-compatible server); hybrid with per-function ownership | aivoice 22, aiui.md client mode | Stub `aiuisrv1` | Stage 3, A.8 |
| S10 | Bridge: server runs inference, plugin-specific tools run on the client | README | Design (tool registry, `call_id`) | Stage 4 |
| S11 | English teacher via web app (pronunciation assessment, STT, TTS, word-list tools, memory) | aiuisrv scenarios, ailang | Design | Stages 2–3 |
| S12 | XiaoZhi backend; voice front end to OpenClaw with many devices (`sound_active`), phone client, Asterisk | aiuisrv scenarios | — (server) | Stage 3+, A.4 |
| S13 | Same UI in mobile Web / mobile app / desktop browser / desktop app; layout follows space | aivoice 21.1 | **Yes** (Web; cross-platform code) | Android, iOS, desktop |
| S14 | User customizes colours, themes, fonts, spacing and language; a plugin can too | aivoice 21, request | **Yes** (16) | — |
| S15 | Move configuration between devices (export/import json5); user data export | aiui.md, request | **Yes** (10.3) | — |
| S16 | Privacy-sensitive listening: local wake detection, no audio to the cloud while armed, visible states | aivoice 7, 16 | Design (states in UI) | A.7 |
| S17 | Urgent external interrupt (e.g. MQTT event) delivered to the model together with what was not yet played | aiuisrv | Design (`cancel`, `playback.progress`, priorities) | A.4 |
| S18 | Several simultaneous STTs and a result resolver (primary-with-fallback, first-final, preferred-provider, compare-and-resolve, manual-debug) | aivoice 6.1 | — | A.9 |
| S19 | Tool-assisted dialogue with agents that stream status chunks into the context | aiuisrv | Design (`task.progress`, `notice`) | A.4 |

---

## 19. Additional configuration keys reserved by Stage 1

These keys exist in the schema in Stage 1 so that the future roadmap features need no breaking schema change. A value that selects an unimplemented capability is **rejected as unsupported** (never silently ignored).

| Key | Stage 1 | Notes |
|---|---|---|
| `execution.mode` | `standalone` only | Values `aiui_client`, `hybrid` come with the server (A.8). The mode of processing is separate from where components are deployed. |
| `barge_in.enabled` | implemented | |
| `barge_in.mode` | `full_duplex` | Half-duplex only as an explicitly marked fallback. |
| `barge_in.trigger` | `any_speech` | `wake_phrase` reserved (6.4, A.7). |
| `barge_in.min_speech_ms` | implemented | Minimum confirmed speech duration. |
| `barge_in.cancel_generation` | implemented | |
| `activation.*` | reserved | `mode` (`open_mic`, `wake_phrase`, `push_to_talk`), `phrases[]`, `pre_roll_ms`, `cooldown_ms`, `first_command_timeout_ms`, `follow_up_window_ms`, `cloud_audio_while_armed`, `remove_trigger_from_transcript`, `continuous_listening` (A.7). In Stage 1 only the open-microphone behaviour exists. |
| `policies.confirm_side_effects` | implemented (default true) | |
| `policies.record_raw_audio` | implemented (default false) | |
| `policies.export_secrets` | implemented (default false) | |
| `diagnostics.enabled` | implemented | |
| `ui.*` | implemented | Section 16.2. |
| `plugins.<id>.*` | implemented | Section 11. |

---

## 20. Open questions

Resolved on 2026-12-02 (kept for the record): platform (Web-first, Android next); classic STT→LLM→TTS pipeline (stays in the roadmap); no fallback provider for `web_fetch`; Stage 1 content English-only with four-language UI support; theme-hook order; demo codex selection by array index.

1. Qwen Audio Live details to verify on day one: exact model name; how tool results and task notifications are injected into a live session; cancellation semantics; accepted audio formats; whether context management features are needed earlier.
2. `web_fetch` through Brave: confirm at implementation which Brave endpoint gives the best "fetch this URL" behaviour (LLM Context is query-based; pages absent from Brave's index cannot be retrieved).
3. Default `mode` for MCP tools (proposal in 7.6) and whether the per-tool override is needed in v1.
4. Barge-in latency target (2 s now) to be refined by testing and fixed per platform.
5. Whether audio moves to `event` with attachments (not excluded for the future).

---

# Appendix A. The aiui / aiuisrv / ailang suite and roadmap (non-binding)

This appendix describes the whole set of projects and the development plan from the README. **It is not a plan for immediate implementation.** It is a roadmap that helps to choose better ways to implement concrete Stage 1 features with their future development in mind.

## A.1. The three projects
`aiui`, `aiuisrv` and `ailang` form a meta-project whose parts develop simultaneously. Each can be used independently; aiui and ailang may also be used together with aiuisrv.

| Project | What it is |
|---|---|
| **aiui** | A Flutter program (possibly other languages in the future): a voice (plus video, photo, text) interface to neural networks and non-neural applications. Supports plugins that turn it into new applications. Settings: aiset-flutter. |
| **aiuisrv** | Server for aiui (Python, asyncio). Works in several modes and with other programs and interfaces (e.g. XiaoZhi); partly repeats aiui functionality. Settings: aiset (Python). |
| **ailang** | A language-learning application built **on top of aiui as a plugin** (a separate application, made by cloning aiui and adding a separate-git project to `plugins/`). Uses aiuisrv, or works standalone. |

aiui is the universal harness; ailang is an example of a useful modification through plugins. `git pull` of aiui in the outer directory delivers new aiui versions while the plugin defines the application.

## A.2. Common routing principle
Both aiui and aiuisrv use the same internal routing principle (described in section 6 and in `aiuisrv.md`): inputs, outputs, context builder, format converters, sound filters, text transformers all use one mechanism; calls are asynchronous; objects inherit from one ancestor; types and events match on both sides. The autonomous mode of aiui repeats the router of the server in Dart. The code differs, but the data types (and ideally the routing scheme itself) must match so that the same routing scheme can run on the client and on the server.

## A.3. Graph schemes from `aiui.md` and `aiuisrv.md` are binding for the future
**The schemes described in `aiui.md` and `aiuisrv.md` — data-flow graphs with STT, TTS, sound filters, analyzers (diarizators, pronunciation assessment, audio understanding), converters and the context builder — WILL be used.** They already exist in those documents and the Stage 1 architecture (typed ports, one node ancestor, router with ContextBuilder, graph in json5, converters) is designed so that they can be implemented without redesign. Summary:

**aiui.md — client mode routing**

| Client side | Transfer | Server side |
|---|---|---|
| Voice recording → silence removal, chunks | WebRTC | aiui-compatible server: STT input → agent with tools |
| Sound playback | ← WebRTC | aiui-compatible server: TTS output ← agent with tools |
| Settings editing UI ↔ config | REST API | server: client configuration |
| User data | REST API | server: client storage |
| Chat with AI | REST API | server: agent with tools |

**aiui.md — autonomous mode routing**
1. *Sound → text:* recording → silence removal, chunks → (WebSocket + HTTPS REST / WebRTC, WebSocket, …) → Azure Speech Pronunciation Assessment / SpeechSuper, or Qwen2-Audio / Qwen2.5-Omni / GPT-4o Audio / GPT-4o Realtime → text answer of the model with transcription and comments / word and phoneme scores.
2. *Main LLM:* transcribed text or chat + codex + tools → (OpenAI / messages / Ollama protocol) → remote model ↔ tool calls ↔ internal tool executor → final response.
3. *Text → sound:* text (possibly with extra information) → TTS.

Recorded sound may be sent to **two systems at once**: plain STT, and Pronunciation Assessment, so the app receives two inputs (one model gives text, another "hears" the sound and describes its features by a codex). This also applies beyond language learning, e.g. "listen to this melody and tell which instruments play".

**aiuisrv.md — server data flow**

```
inputs (text, MQTT events, voice / sounds: WebSocket+Opus, xiaozhi, ...)
   ↓ connection / optional converters
   ↓ STT1 | STT1 | Diarizator | Audio understanding | Pronunciation assessment | ...
   ↓
context builder  ──►  main LLM  ──►  answer (message) → notice detector → text out / sound out (TTS)
                                 └►  tool call (call_agent / other tools, async) → back to context builder
```

Further node classes of the server: **Endpoint** (one object for all users; creates a `connection` object; XiaoZhi WebSocket and MQTT+UDP, WebRTC, Asterisk ARI, ESPHome, Wyoming, "thousands of them"), **media converter** (unification, minimization of conversions; also used for TTS output), **text converter** (middleware for any action on text chunks, e.g. MQTT message formatting), **sound decoder** (STT, diarizators, speaker recognizers, omni LLMs with their own codex for language learning, Azure recognizers, VAD; one sound may be routed to several decoders), **LLM caller** (OpenAI protocol client first; streams text to lower latency and feed TTS), **Tools** (async; built-in classes — web search, web fetch, …; a common class for MCP tools; each has its own config section), **Agent** (async, non-real-time, reports status; ContextBuilder has the list of active agents and their statuses; the agent output always goes to the ContextBuilder).

**Omni-model routing** (e.g. Qwen3.8-Omni-Flash): the model input comes directly from the sound endpoint (with an optional sound2sound filter), the sound output goes directly to the endpoint, text data goes to the context builder together with the session history. Stage 1's `qwenaudio` node is exactly this case.

Conversion chains: `{endpoint} -(different types)-> {input to PCM} --(PCM)--> {sound preprocessor} --(PCM)--> {sound to text} --(text)--> {context builder}`; `{context builder} → {LLM caller} → {tools caller} → {context builder}`; `{context builder} → {LLM caller} → {TTS} → {endpoint}`.

## A.4. aiuisrv in detail (all requirements recorded)

**Role.** Optional backend for aiui. Not a multi-agent system, LangGraph or OpenClaw by default; a voice + text interface that can be a connection layer for OpenClaw-like agents. Duties: connect various voice devices and convert to text and back; solve the "wordy answers of agents" problem (long text goes to the text channel, voice gets a summary and an offer to retell in detail — the main LLM does this, the external agent runs as a task); give understandable latency while a slow agent works (e.g. "what meetings do I have today" → the main LLM calls the OpenClaw agent and says "let's see…", later summarizes the large answer by voice and sends the full text to the text channel, so the user feels they talk to OpenClaw itself); solve **multiple communication devices in one session** (ten XiaoZhi devices around the house; the answer goes to the connection that asked by voice and to all connected text chats as text). The main LLM may also be powerful enough to call tools directly (weather, `web_search`, `web_fetch`, files via MCP). Both scenarios must be possible (e.g. an English-learning system where the main LLM acts as a full agent and a coordinator/dispatcher of external agents via the Task system). The main scenario: voice-text adapter to an external agent called over the OpenAI protocol, MCP or A2A, where the main LLM tries to be a transparent layer. Multichannel (voice + text + images → voice + text + files); files created by child Tasks of external agents must be forwarded by the router to an output channel that supports files.

**Endpoints and protocols.** JSON over HTTP/HTTPS (REST) for aiui, default port 55080; WebRTC + Opus; WebSocket as an alternative.

| Interface | Clients | Priority |
|---|---|---|
| XiaoZhi WebSocket protocol | ESP32 with XiaoZhi firmware and compatible devices | First for ready ESP32 speakers |
| XiaoZhi MQTT + UDP | | Fourth |
| WebRTC (practically via LiveKit) | Browser, mobile, desktop; ESP32-S3/P4 with SDK | First, used in the own flutter/web UI |
| ESPHome Native API + Voice Assistant | ESPHome voice devices; Linux Voice Assistant | Third |
| Wyoming | Wyoming satellites and pipeline components | Fourth |
| Asterisk ARI + External Media | Phone connections via Asterisk | Second |

(The adapters must implement device identification and authorization, audio parameter negotiation, start/stop listening, response interruption, STT results and TTS events, and, as a second stage, MCP interaction with device tools — XiaoZhi moved device management to MCP; the old `iot` type is deprecated.)

**User identification.** Public key (ECDSA, secp256k1). Authorization: the client signs the salt it received; it then receives a session id. **Registration:** an unknown key → "no registration" (or "registration in progress") response; the client sends its email and repeats the public key; if the email is valid and the signed salt matches the key, the user is added in status "registration" and an email with a link containing a temporary code is sent (validity configurable, default 10 minutes); opening the link makes the user active; a repeat email is sent only after the code validity expired. **Anti-abuse:** remember the IP; a new registration from the same IP faster than the configured limit is answered with an error saying how long to wait. **Key change:** if the email is already registered, the user record goes to a key-change status, a new desired key is stored in a separate field (the old one keeps working), a warning email is sent; when the link is opened the old key is replaced by the new one, **the storage is cleared and all data reset**.
(aiui.md: the key is derived from a password with BIP-32 (HD) on secp256k1; the "mnemonic" salt is configurable, default `witnesskey`, 2048 iterations; entropy is 12 words optionally or SHA-256 of the password; path `m/0/0` by default, overridable in settings; passwords are never sent to the server; a session key is passed after login; the server may restore an account by email by replacing the public key.)

**User storage.** Every registered user may store files on the server with a total-size quota, key-value, **encrypted by the client** (the server only stores what it gets). Operations: list (items by name with size, last-modified date, backup list), get, delete, upload. Uploading an existing file keeps the previous one as a backup; backup chain length is a server setting; backups count toward the quota; when the limit is exhausted the oldest backups are erased. The server-side user config is separate, unencrypted, and the server works as REST backend for the aiset(-flutter) client.

**Balance and billing.** Users hold "points" (1 point ≈ 1 USD) used to pay for inference, speech recognition etc. At the end of any operation (closing a streaming LLM session, executing a `web_search` tool) a record goes into an operations table: charged amount, service id, token volume, start and end time; every object can call a `billing` API. Top-ups are recorded too. The admin UI has a window for topping up or charging off with a text reason; the admin's name is recorded.

**Domain model.** `user` → many `device`s (identifiers) → `session` (one user has many sessions, one is main; persistent, survives server restart, lazily created when a client connects; a device is bound to one session or none → main session) → `connection` (non-persistent: a concrete connection of a device; flags `sound`, `sound_active`, `text`). An unknown device is added to the connecting user; a device previously bound to another user is re-bound. **`sound_active`:** the connection from which the last user sound came; text answers go to all connections with `text`, sound only to `sound_active`; by default `sound_active` is removed from all other connections immediately when sound arrives from one; a non-zero removal delay lets several devices answer "in chorus"; streaming devices that always transmit what they hear can have playback activity "stuck" for a while. `task`: tasks belong to sessions (many per session), persistent or not by flag/type.
Objects: **Router** (one for the whole system; routing, task service, ContextBuilder checks), **TaskManager**, **User**, **Task** (`session`, `state` new/running/complete/error, `archived`, `result` json or text, `parent`, `children()`; a parent finishes only after its children; unfinished tasks are resumed at server start), **LLMRunner**, **ContextBuilder** (lives in the session).
ContextBuilder: accumulates data and decides whether to call the LLM (when external events arrived AND no LLMRunner request is running); API accepts input data with metadata (timestamps, block completion, STT block end), technical info from the downstream chain (TTS generated length/completion, LLM generation finished, whether a "slow" call such as TTS happened), and timer checks for postponed data; it may persist the last assembled context to the database (so an assembled-but-unsent context is not lost); inputs are textual and should have timecodes; mixed inputs are labelled by origin (OpenAI messages, perhaps `role`). Initial prompt, stored context (history) and memory (if enabled) also enter it. Contexts live independently of connections (persistent ones — always-on agents such as a Home Assistant MQTT listener — start with the server; idle non-persistent ones are unloaded by cron after a timeout).
**Async context compressor:** own LLM and codex; invoked when the context size exceeds a threshold; meanwhile the old context is used, and on the next LLM call the beginning is replaced by the compressed part up to the point passed to it.
**Sound messages problem:** large chunks of user recording must be closed when the user stops speaking (like pressing Enter); pauses may not be detectable (noise, continuous speech), so a separate module is expected; the TTS-side converter should signal whether a frame ended because of a long pause or because of reaching the maximum length.
**Barge-in and playback waiting:** no new request goes to the main LLM while playback is in progress (it may go slightly earlier to hide latency — a setting) except for barge-in or special interrupts (MQTT); TTS informs the ContextBuilder about stages (time until which playback lasts, queue length/emptiness); on interruption the accumulated block is sent to the LLM at once together with the information about **what was not yet played** of the previous message, so the model can deliver urgent information and return to the topic.
**Main LLM codex and modifiers:** the codex tells the model its text will be voiced (be brief) but allows modifiers (e.g. a sigh) and redirecting part of the stream to the text output (default channel is configurable, default: text). The **notice detector** decodes this stream (one input, two or more outputs: text for the user and various TTS). The special **`call_agent`** tool launches an asynchronous agent with parameters: agent name, request (text context), and text with modifiers to speak to the user ("wait", "I handed the task to agent XXX"). The model should be able to call any tool asynchronously and keep speaking at the same time. Agents may stream several chunks (e.g. status); everything an agent outputs goes to the shared ContextBuilder mixer and to the main LLM, which receives a stream of events (spoken words, sound information, text messages, asynchronous tool answers, other agents' answers, MQTT messages, user text) assembled in a block with the history.

**Configuration.** Json5 files; aiset edits the server config (`./config.json5`, keys/tokens in `.env` via `${}`; `.env.example` and `config.json5.example` are copied locally on install). Client configs live in the database per user and are edited through the API by the client app (aiset-flutter). Two configs per user: the **server-side** one (created by the server, the user does not see/edit it; edited in the server web UI with Python aiset; holds the list of available models with ids and billing costs, rights) and the **user** one (visible, editable); they are merged with the server one overlaid on top (alternative: the whole merged config is sent with server nodes read-only). The user part defines which modules are connected to the routing: ContextBuilder settings, main LLM codex and connection (built-in system id or own server/port/protocol/endpoint string/provider/model name), text middleware list (id), sound middleware list (input-side after Sound2TextEvents, output-side before TextEvents2Sound), Sound2TextEvents list (STT, diarizators; which sound middleware feeds them, which text middleware receives the output), TextEvents2Sound list (TTS; source), and an array of endpoints (type, key, settings, future: lists of connected sound middleware / Sound2TextEvents / TextEvents2Sound). Effectively a directed graph with different edge types and vertex types; format tags may be needed to know which input is compatible with which output. A chain is built per endpoint with copies of the selected objects.

**Web UI** (Python backend, HTML+JS front end, aiset integrated): dashboard (resources, active tasks, inference tasks, clients, active connections) with a full-width log viewer at the bottom (title, "scroll to end" and "refresh" checkboxes, refresh period, log selector, last 25 messages by default). Config editing for the server and for clients.
**Logging** (by analogy with the `aidir` project, same cron cleanup and configuration logic): system log, core log, a log per called LLM, a log of tool calls, a log of endpoints (connections, errors), others.
**Repository:** `AGENTS.md` (not in git), `.env` (not in git), documentation at the root.
**Aiuisrv V1:** working server with all configurations, editing of server and user server-configs, **one working chain** input → processing → ContextBuilder → main LLM → (router) → outputs (text and sound); input/output possibly via WebRTC with a simple test UI page returned by the server's web endpoint; no middleware at all in V1; one STT through a configurable external model (initially cpatonn/Qwen3-Omni-30B-A3B-Instruct-AWQ-4bit via vllm-omni or DashScope); optionally Qwen3.8-Omni-Flash-Realtime with the incoming endpoint connected directly. Choose the simplest variants first.

**Usage scenarios.**
1. *XiaoZhi backend:* the client configured the server routing earlier through the flutter app (xiaozhi API on, main LLM without agents, codex, memory, search in tools); the XiaoZhi device connects (WebSocket+Opus or MQTT+UDP) → STT (the only path) → ContextBuilder in the single session → TTS (or a tool) → endpoint.
2. *English teacher via the aiui web app:* Azure Speech Pronunciation Assessment → ContextBuilder; Azure Speech STT → ContextBuilder; Azure Neural TTS; main LLM with a special codex describing these three systems; memory; extra tools for word lists.
3. *Voice front end to OpenClaw with many devices:* OpenClaw reachable via `/v1/chat/completions`; endpoints: XiaoZhi (several devices), an aiui endpoint for the phone client, an Asterisk ARI endpoint (call the agent over SIP); the main LLM has a single tool `call_agent` (call external LLM while sending a voice message at the same time) used in all cases except when the answer is already known; normally one active connection (the phone); a call through Asterisk puts `sound_active` on the Asterisk connection; a XiaoZhi device does the same for itself; if two devices fire at once the last gets `sound_active`, with a non-zero timeout several answer in chorus.

## A.5. ailang in detail
A program for learning any foreign language with active use of AI; first a client-server application, initially web UI, later mobile/desktop apps (Flutter), channels Telegram/WhatsApp, the AI may write to the user on its own (e.g. via Telegram). Features: (1) text, voice and hybrid dialogue; (2) speech recognition by a native-audio LLM that also reports pronunciation errors (e.g. Gemini Flash/Pro, Qwen-Audio/Omni, GPT-4o Audio/Realtime) so the main model can correct them; (3) **word pools** per user ("to learn", "new now", "learning now", "to repeat", "learned for reinforcement") used in cards and dialogues — new words introduced carefully with explanations, "learning now"/"to repeat" actively used; (4) word-learning modes/exercises (10 cards with text → write translation, tap to voice; sound-only cards matched with 10 translations; list with translations and tap-to-voice plus short example texts; gamified exercises with scoring); (5) dialogue mode on a given or free topic; (6) channels; (7) proactive messages. Components: core (Python scripts, aiset settings, Docker, optional PostgreSQL/Redis, admin web UI, client UI backend), client WebUI (Flutter considered), optional Flutter apps, external main model (OpenAI/messages/Ollama protocol; fast and smart; current choice minimax 3.1 flash), STT with pronunciation/accent info and mixed-language phrases, TTS able to produce arbitrary sounds for phoneme explanation, optional Asterisk module. Tools for the model: add word to a list, remove word, get list, so the model sees what the user wants to learn and can add words that caused difficulty. "More than an English tutor": universal harness (aiui), replaces the *colloc*-like tool, may control arbitrary systems via MCP (multi-agent systems such as OpenClaw can serve as the "main model"); can work without the core. The older two-repository plan (aiui, then ailangui) is replaced: ailang is a plugin on aiui; `ailang.md` is rewritten at the start of Stage 2 (it contains a "STT/TTS" typo: voicing is TTS).

## A.6. Roadmap (from README)
1. **aiui minimal implementation (Flutter) — this specification.** Router, context work, tool calls; tools web search (Brave) and memory (this spec adds web fetch and MCP); nodes `local_sound`, `local_chat`, `qwenaudio`, `aiuisrv1` (for growth, cannot be tested yet). Minimal cycle: talk to Qwen Audio, send/receive text, set the codex, tools work.
2. **ailang minimal implementation on aiui** — tests the plugins and clarifies the task. The obsolete `ailang.md` is redone at the start. Own codex builder; tools such as word-list handling. **Important:** plugin additions must not change sound streams; all added functions sit on `event` links of the routing graph (sound goes directly to Qwen and back).
3. **Basic aiuisrv server.** Same functionality so that base aiui can connect by replacing `qwenaudio` with `aiuisrv1`; user accounting with token balances (first approximation); aiui in its web variant as the front end. The `event` format must be agreed between the applications so that they are called the same on aiuisrv and on aiui.
4. **Bridge scheme: aiuisrv as backend for ailang.** ailang sends audio and text input directly to aiuisrv, which processes it as it was processed locally; when plugin tools are called (not present on the server) the server calls them **on ailang** — the aiui↔aiuisrv protocol must let the server call nodes located on aiui and call tools. Inference, LLM communication and some tools run on the server if it can; plugin-specific tools run in the plugin and results go back to the server. Performance: audio takes only one extra hop (our server; assuming a fast server↔DashScope channel), tool calls are infrequent and either local to the server (web search) or small.
5. **Strengthen aiui** — new tools and graph nodes; the same on aiuisrv.

Design consequences already reflected in Stage 1: shared schemas and the `event` format; tool registry with the same interface and a `mode`; remote invocation of tools/nodes foreseen in the envelope (`call_id`, `sid`); events (not audio) as the only plugin surface; session/context ownership by the router.

## A.7. Wake phrases and hands-free listening (roadmap, not in the MVP)

Source: `local_voice_assistant_specification.md` section 7 and 22.6. The Android application or the web site must be able to be "woken" by a phrase while the microphone is continuously listened to.

- **Modes** (`activation.mode`): `open_mic`, `wake_phrase`, `push_to_talk`; manual activation is always available as a fallback. If wake phrases are enabled and the listening mode is running, the application continuously captures the microphone and feeds the detector, including during waiting and playback; disabling STT while waiting does not disable the wake detector. On explicit mute, user stop, revoked permission or an unavailable device listening stops and the UI says that activation is unavailable. No background listening is promised where the platform forbids it.
- **Phrases:** the user defines a list (language/variants, enabled flag, detector, actions). Arbitrary user phrases are a capability of the detector: if a separate keyword-spotting model is needed, the configurator says so. Two adapters: a **local keyword/phrase detector** (preferred, private) and a **STT-based phrase detector** (with an explicit warning about continuous audio transmission and cost when STT is remote). While armed, audio is not sent to cloud routes without an explicit user policy (`cloud_audio_while_armed: false` by default).
- **State machine:** `DISABLED → ARMED → ACTIVATING → ACTIVE → COOLDOWN → ARMED`; separately shown `MUTED`, `PERMISSION_DENIED`, `DEVICE_UNAVAILABLE`, `SUSPENDED`; activation state is not mixed with the model/playback states. Detection produces `activation.detected` (phrase id, interval, detector id, confidence if available).
- **Buffer and transition:** a bounded ring **pre-roll** buffer (configurable; in RAM by default, never written to disk). On activation: find the trigger-phrase boundary; open the allowed routes; deliver pre-roll and subsequent audio without duplicates or losses; optionally remove the trigger phrase from the command text; never cut a command spoken immediately after the phrase; optionally show/play an activation confirmation. Cooldown/debounce prevents repeated activation by one phrase; if the exact trigger boundary is unavailable the original audio is kept and the boundary is marked approximate.
- **Ending the active window:** timeout of the first command, idle timeout, follow-up window and an explicit end command; after deactivation the wake detector keeps working.
- **Wake phrase and barge-in (important):** after activation, interrupting an answer **does not require** the wake phrase by default — confirmed speech after AEC is enough. The configuration `barge_in.trigger` provides the option: `any_speech` (default) or `wake_phrase` (strictly the wake phrase; simpler, more reliable and better in noise; equal to `wake_required_during_playback: true` of the old schema). It must be clearly distinguished from standard hands-free barge-in. The assistant's own TTS and activation sounds must not re-activate it: a common render reference and self-trigger tests are used.
- **Server-side wake detection** is allowed only by explicit setting and consent (audio is then sent permanently; the UI shows permanent transmission separately from local listening); by default wake detection is local and inactive audio is not sent to the server; transmission starts after activation with the allowed pre-roll.
- Acceptance ideas: continuous listening in ARMED and during playback; phrase with an immediately following command is recognized without cutting the command; cooldown prevents duplicates; after the follow-up timeout the system returns to ARMED without cloud transmission when forbidden; permission revoke/suspension is shown (no false "listening"); own TTS and earcon do not self-trigger.

## A.8. aiui-compatible server and client mode (principles retained; formats are replaceable)

Source: `aiui.md`, `local_voice_assistant_specification.md` section 22, `aiuisrv.md`.

- **Execution modes:** `standalone` (the client manages the STT/analysis graph, the main LLM, tools and TTS through selected providers), `aiui_client` (the server performs the intermediate operations and returns a ready audio stream plus structured data; the app works as a "smart speaker with an extendable screen"; no local STT/LLM/TTS setup required; the server may use any internal implementation), `hybrid` (functions explicitly distributed). The mode is chosen in `AppConfig`; it is separate from where components are deployed. Local STT–LLM–TTS is not run in parallel in client mode unless a hybrid profile says so.
- **Ownership:** for each function — VAD, endpointing, wake detection, barge-in, agent/tools, TTS, storage — the owner (client or server) is explicit; two independent active logics must never create one turn or execute one tool. If the server lacks what full-duplex barge-in needs, the profile is declared incompatible or runs only after explicit consent to a limited mode — **no silent fallback to half-duplex**.
- **Transport:** audio as WebRTC media tracks (internal PCM frames need not match network packets; codec/sample-rate/channels belong to the media adapter); the client may pre-apply AEC and denoise (requested/effective settings recorded; no accidental double AEC/AGC); REST/HTTPS for requests/answers (session creation, capabilities, configuration, chat, user data, management; aiui.md: client configuration, client storage, chat with AI); operational JSON events through WebRTC DataChannel or WebSocket (SSE allowed one-way with commands via HTTPS); HTTPS may also carry WebRTC signaling; deployment defines signaling endpoint, ICE/STUN/TURN and protected access (secrets via `credential_ref`); a direct peer connection cannot be assumed to work in every network.
- **Capabilities** negotiated at session open: protocol version, audio capabilities, JSON transports, cancellation, server VAD/endpointing, wake handling, resumability, plugin protocols, configuration-management mode.
- **JSON events:** envelope fields as in 4.1 (plus `protocol_version`, `plugin_id`, `schema_version`); the audio interval carries a stream/timebase; JSON and media may arrive in a different order, so the JSON arrival time is never used as the exact playback position (if no reliable alignment exists the UI shows the binding as approximate); schema validation, size/rate limits, deduplication, sequence/revision, handling of unknown types and gaps; commands and answers linked by `command_id`/`correlation_id`. Server data is never executable UI code: nothing is installed, no process started, no permission changed and no tool executed automatically from JSON. Server transcripts/annotations are adapted to the same presentation contract, so the UI and plugins do not depend on where processing happens.
- **Barge-in in client mode:** the client keeps listening during playback; confirmed speech immediately stops current audio locally, clears queues and sends `response.cancel`; the client does not wait for the server ack to stop sound; the protocol must define a media boundary/response association and the safe moment to resume playback (a JSON epoch increase alone does not remove old sound from a jitter buffer); the server acknowledges and stops the old answer; the new user audio is not lost; tested with delayed JSON, media and repeated commands.
- **Configuration and storage:** all persistent client settings, endpoint, transport, plugin options and references to server profiles live in one `AppConfig`; server storage is an explicitly chosen replica of selected data, never a hidden parallel configuration; for synchronized sections an owner, revision, conflict policy and namespace are defined; a server proposal for a change (`config.proposal`) passes validation and permission checks; secrets and permissions are never overwritten by arbitrary server JSON. On connection loss the UI shows the state; playback of the old answer is not resumed automatically; reconnect does not repeat side effects; autonomous fallback runs only by explicit policy and prevents double processing.
- **Plugin data from the server:** `plugin.event` addressed by `plugin_id` + event/schema version; the host validates the envelope and routes the payload to the registered handler; the plugin defines payload schema and presentation (e.g. language tutor: word and phoneme scores → pronunciation panel, settings, localized labels, with no special teacher logic in the host); no handler → safely ignored/"unsupported", main audio continues; plugin/server compatibility is negotiated on session open; outgoing plugin commands use the common authenticated transport.
- **Authentication** is a separate design (see A.4 and `aiui.md`: BIP-32/secp256k1 key from password, signed salt, session key).

## A.9. Extended audio graph, analyzers and result resolution (roadmap)

Source: `local_voice_assistant_specification.md` sections 4–6, 8, 10; `aiuisrv.md`.

- **Node kinds** of the extended graph: AudioSource, AudioTransform (AEC, denoise, resampling, gain), AudioDetector (VAD, pauses, clipping, wake), AudioSegmenter, AudioProcessor (transcript and/or annotations), ResultResolver, ContextAssembler. These map to aiui nodes with typed ports; detectors never destroy audio.
- **Allowed routes:** capture → STT → text; capture → denoise → VAD/segmenter → STT → text; capture → diarization → descriptions; capture → analyzers → descriptions; capture → a service with combined capabilities → text + descriptions; capture → Audio/Omni LLM with an analysis codex → text + descriptions. Each processor MAY receive its own audio version; AEC, denoise, VAD, pause detection and segmentation are configured independently; for sound-event analysis the speech noise suppression/gating can be bypassed.
- **Several STTs:** candidate transcripts, a canonical transcript and the resolver decision; policies: `primary-with-fallback` (default), `first-final`, `preferred-provider`, `compare-and-resolve`, `manual-debug`; multiple STTs must not create repeated user utterances.
- **Main-model input:** separate system instructions, user transcript, audio context and tools; annotations/tool results are untrusted data.
- **Speech output chain:** text deltas → speech segmenter (stable phrases, Markdown handling; never one synthesis request per token) → TTS (adapters declare streaming text input and streaming audio output; batch-only TTS synthesizes per phrase) → playback controller. Each fragment has `response_id`, `epoch`, `speech_segment_id`, `sequence` and a link to its text span; playback order is kept even with parallel synthesis; queues are bounded and cleared at every level on stop.
- **The "sound message" problem** and endpointing: closing the input to the main model when the user finished a phrase; modules for pause-less speech; a signal from the converter before TTS whether a frame ended by a long pause or by reaching maximum length (aiuisrv.md).
- **Barge-in on a server pipeline:** no new request to the main model while playback is in progress (it may go slightly earlier to hide latency — a setting) except barge-in or special interrupts; TTS reports playback end time and queue state; on an interrupt the accumulated block goes to the model together with what was not played (see A.4).

## A.10. Platforms and phased plan (from the earlier aiui plan)

1. **Minimum working set:** aiset connected; speech-to-text (STT-only model); main text model; simple TTS; settings stored; **first version works on Web only**; audio capture, filtering and silence removal, routing implemented. Development takes into account from the start that the application will run on various platforms: cross-platform components (or sets convenient for joint use) are chosen.
2. **Android support and debugging.**
3. **iOS, possibly Windows and macOS** (to be done on other computers).
4. **MVP:** support for all described services is added.
5. **New version:** TBD.
Order of the earlier six technical stages (aivoice 19): configuration + core events + minimal STT–LLM–TTS; audio engine, AEC, bounded queues, epochs, playback accounting and mandatory full-duplex barge-in; wake phrases, continuous listening, pre-roll and the activation/follow-up state machine; parallel analyzer graph, resolver and context assembly; Brave/MCP, permissions, confirmations, audit; profiles, migrations, diagnostics and the full platform acceptance matrix. Barge-in and wake phrases are mandatory product functions, not optional future extras; the order defines development, not exclusion from the finished version. (In this specification the first model is Qwen Audio Live; the classic STT–LLM–TTS pipeline stays in the roadmap by decision.)

## A.11. Profiles (roadmap)
Profiles are sections of the same `AppConfig` with references and overrides: general values → active profile values → temporary session overrides (not saved without an explicit command); `active_profile_id`; allow-lists of tools per profile; a profile change invalidates incompatible pending generations.

---

# Appendix B. Deferred-items register

Everything below is mentioned in the sources, intentionally not in Stage 1, and MUST NOT be forgotten.

| Item | Source | Planned |
|---|---|---|
| `primary` flag and simple/advanced settings UI (conditions as json5 object path→value, `*`) | aiui.md, aiset-flutter | Future |
| Artifact store (results of some tools; access via tools), separate from the task store | README | After the first version |
| Context compression, context update with cache preservation | README, aiuisrv.md | When a non-self-managing model is used (Stage 3+) |
| Wake phrases, continuous listening, diarization, `aivoice` details (AEC, barge-in matrix) | local_voice_assistant_specification.md | Later iterations |
| Secp256k1 authentication, registration, key change, anti-abuse, user storage, billing | aiui.md, aiuisrv.md | Stage 3 |
| Server mode of aiui (WebRTC, REST: config, storage, chat) and aiui-compatible server | aiui.md | Stage 3 |
| Dual send of audio to STT and Pronunciation Assessment | aiui.md | Stages 2–3 |
| Converter nodes for traffic optimization | README | Future |
| Remote invocation of aiui nodes/tools by aiuisrv (bridge) | README | Stage 4 |
| Graph patching by plugins | discussion | Not planned (graph changes only via settings) |
| MCP facade/hooks execution in aiset-flutter (upstream not implemented) | aiset-flutter SPEC | When upstream implements |
| Audio as `event` with attachments | discussion | Possible future |
| Plugin-controlled replacement of `ContextBuilder` for ailang | discussion | Solved by 11.6 |
| XiaoZhi, ESPHome, Wyoming, Asterisk, LiveKit endpoints | README, aiuisrv.md | Stages 3+ |
| Telegram/WhatsApp channels and proactive AI messages | ailang.md | Stage 2+ |
| Word pools, card/exercise modes, gamification | ailang.md | Stage 2 |
| Export/import of user data (memory) as json5 | aiui.md | SHOULD in Stage 1 (10.3) |
| Wake phrases, activation modes/state machine, pre-roll, cooldown, local vs server detection | aivoice 7, 22.6 | Roadmap A.7 (keys reserved, section 19) |
| Barge-in trigger option `wake_phrase` | request | With A.7 |
| Classic STT → LLM → TTS pipeline nodes, speech segmenter, turn-based context | aivoice 1.1, 8, 10 | Roadmap A.9; confirmed not needed earlier |
| Parallel analyzers, several STTs, ResultResolver, annotation kinds, sound-event analysis | aivoice 4–6 | Roadmap A.9 |
| `aiui_client` / `hybrid` execution modes, ownership per function, capability negotiation, WebRTC/DataChannel, `config.proposal` | aivoice 22, aiui.md | Roadmap A.8 (Stage 3) |
| Profiles, session overrides, per-profile tool allow-lists | aivoice CFG-02, 13 | Roadmap A.11 |
| Local STDIO MCP servers via native host / bridge | aivoice 13 | After Stage 1 |
| Diagnostics replay of explicitly recorded data; platform acceptance profiles with numeric thresholds | aivoice 17, 18 | Before release |
| Traditional Chinese locale; RTL translations | aivoice 21.10 | Optional |
| Translation of configuration descriptor titles/descriptions (multilingual wrapper) | decision 20 | After Stage 1 |
| Quality review of the ru/zh-Hans/yue UI translations | decision 20 | After Stage 1 |
| Device-direct page fetch / any fallback provider for `web_fetch` | discussion | Not in the first version |
| Server-side items of `aiuisrv.md` not listed above (all of A.4: devices/connections, `sound_active`, `call_agent`, notice detector, modifiers, compressor, billing, registration, storage, web UI, logging, V1) | aiuisrv.md | Stage 3+ (server) |
