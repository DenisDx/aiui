# Graph, nodes, router

This document is the authoritative description of the aiui **graph**: the set of
node objects that emit and consume typed event streams (audio and otherwise),
how they are configured, and how the **router** builds and runs the graph from
that configuration. It extends and refines `SPEC.md` §6 (Graph, nodes, router)
and §9 (Stage 1 nodes); where the two differ, this document wins for the graph
and node configuration, and the changes are listed in §9.

## 1. Core idea

- The system is a set of **node** objects. Each node emits and receives
  **streams of events of different types**, including audio streams.
- Some nodes do their work **locally**, some **on a server** — including the
  aiui services server. The aiui services server may itself run a graph built on
  the same principles, but that is opaque to the client: from the client's point
  of view the server is a single **wrapper node**.
- The **router** wires the nodes together and moves packets between them (the
  routing runtime of `SPEC.md` §6.3 — sessions, epochs, TTL, bounded per-input
  queues, deduplication — is unchanged).

## 2. Node identity and configuration

### 2.1. Identity

Every node has a **name** (its key) and a **type**.

- **`id`** — the node's instance key, unique within the graph, and the key of
  its entry in the `nodes` configuration object. It is recommended that the id
  be **globally unique** so that ids stay unique when graphs are combined
  (locally and with a server); when a type is used more than once, the id is the
  type with an index appended (e.g. `tool_caller1`).
- **`type`** — the class of the node: it decides which class the router
  instantiates (or resolves) for this node. In the current code this is `kind`.
  **`type` may be omitted for compactness, in which case `type` equals the
  node's `id`.**
- Most types have exactly one instance in a graph. A few are **singletons**: a
  type that may appear only once (for example `sound_device` — the one audio
  device).

### 2.2. Common settings

Every node carries these common properties:

| Field | Meaning | Default |
|---|---|---|
| `enabled` | Whether the node is used. | `true` |
| `outputs` | Array of nodes this node **sends** events to. | `[]` |
| `tags` | Optional list of tags identifying the node (reserved for future use). | `[]` |

- `enabled` is a mandatory property of every type, but it defaults to `true` and
  may be omitted. `enabled: false` is a **temporary** switch-off (it keeps the
  node's settings); a permanent removal is simply deleting the object from
  `nodes`. For example the bundled `qwen_live_sound_llm` is present but
  `enabled: false`, so a user can switch to their own model by just setting it
  `true` (and turning the server node off) without re-entering the whole object.
- Removing a node, or setting `enabled: false`, disconnects everything it
  produced or consumed. Removing `sound_device`, for instance, means no device
  sound at all.
- `tags` is a plain list of strings (`["aaa", "bbb", …]`) a node may carry for
  **identification**. It is not used yet — reserved for future routing, grouping
  or filtering.

Type-specific settings (a recording device name, a provider, a model, and so on)
are additional fields on the same object and are described per type in §4.

### 2.3. Outputs (producer-declared sinks)

The graph is declared **on the producer side**: each node lists the nodes it
*sends* its events to. This follows the "sink" model — a producer describes
where it fans out, and a receiver simply accepts what arrives.

- An `outputs` entry is a reference to the destination node's **id**, normally a
  plain string (`"sound_device"`).
- Each entry may instead be a **universal object with fields** (`to` plus
  optional annotations) so the routing can be disambiguated. A destination that
  needs to tell several inputs apart does so by the **source node's type**; a
  node may also carry a `tags` list (§2.2) for future identification.
- `outputs` lists *where* events go, not *which* events: which port carries a
  packet is resolved by the port types (audio vs event) and by each receiver's
  `supported_events`, exactly as in `SPEC.md` §6.1. Example: a model's `event`
  output fans out to both `screen_chat` (text/status) and `tool_caller`
  (tool calls); each consumer filters by event subtype.

> **Decision.** `outputs` is canonical ("a tool reads from X" is less convenient
> to author than "this producer sends to X"). The router still stores
> subscriptions **in the inputs** internally (`SPEC.md` §6.1), so the runtime is
> unchanged; the settings UI may show the derived input view for readability.

## 3. Graph construction

- The configuration holds a `nodes` branch (§7): one peer object per node,
  keyed by the node `id`.
- The router resolves each `outputs` entry to the referenced node, validates the
  connection (the receiver must understand the source's event types; type
  mismatch blocks the link, a `supported_events` mismatch is a warning — as in
  `SPEC.md` §6.1), and stores the subscription **in the input** (an input holds
  the list of outputs it listens to).
- The same node may send to several receivers; the same receiver may be fed by
  several producers. A receiver decides by the source node's type which input
  carries what.
- A node with `enabled: false` is not instantiated; its settings are preserved.

## 4. Node types

A **type** maps to a class the router instantiates. All possible types are
declared in the **descriptor** (§7.2) so the settings UI can offer templates;
every node is optional.

### 4.0. Class hierarchy

All nodes derive from one ancestor **`Node`** (the common base of `SPEC.md`
§6.1). `NodeLLM` itself implements `Node`, and every **model wrapper**
implements `NodeLLM`; every other node implements `Node` directly.

```
Node
 ├─ NodeSoundDevice          (sound_device)
 ├─ NodeScreenChat           (screen_chat)
 ├─ NodeContextBuilder       (context_builder)
 ├─ NodeToolCaller           (tool_caller)
 ├─ NodeAIUIGraph            (aiui_graph)
 └─ NodeLLM                  (model-wrapper base, §4.7)
     ├─ NodeAIUILiveSoundLLM (aiui_live_sound_llm)
     ├─ NodeQwenLiveSoundLLM (qwen_live_sound_llm)
     └─ …                    (future wrappers, e.g. a text-only model)
```

`Node` carries what every node shares: `id`, `type`, `tags`, `enabled`,
`outputs`, the typed ports (`audio`/`event`), `supported_events`, `capabilities`
and the execution properties (`required`, timeout, queue, overflow, retry,
fallback) of `SPEC.md` §6.1. `NodeLLM` adds the model-specific surface (§4.7).

### 4.1. `sound_device` — NodeSoundDevice

Wraps the device audio system: a microphone (capture), a speaker (playback),
and the local speech/playback bookkeeping (VAD, barge-in, progress). **Singleton**
— one per graph.

- `enabled` (default `true`).
- `recording` / `playback` — optional device names; when absent, the current
  system default capture/playback devices are used.
- `outputs` — the model nodes it sends microphone audio to (`audio_out`). It
  also emits `event_out` (speech detection, `playback.progress`, `cancel` for
  barge-in, `audio.gap`, `session.error`); the router handles `cancel` and the
  `playback.progress`/`speech.*` events feed barge-in and the context. Playback
  audio is *received* from the model nodes' `audio_out`.

This node essentially already exists (`local_sound`); here it only gains its
settings surface.

### 4.2. `screen_chat` — NodeScreenChat

Wraps the main-screen chat. It declares `outputs` — where it sends typed text
(the model nodes) and chat history (the context builder). Display is *received*
from the model nodes' text/status output. Pure presentation plus typed text back
into the graph.

### 4.3. `context_builder` — NodeContextBuilder

Builds the context for the model. This is the first-message builder: it puts the
codex, the available-tool list and memory into the initial request (in Stage 1
the model manages its own context, so the builder runs once per session; the
`context.update`/compression hooks stay reserved — `SPEC.md` §8).

- It receives chat history and tool results, and distinguishes them by the
  source node's type (`NodeToolCaller` results are tool results).
- It **does not need an `llm_type` field**: it sees which model wrapper it is
  connected to (not the model itself, but the wrapper class — e.g.
  `NodeAIUILiveSoundLLM`), and talks to that wrapper through the `NodeLLM`
  interface (§4.7). The wrapper itself answers everything the builder needs to
  know.
- Settings may be overridden per node. In the future several `context_builder`
  instances may serve different LLMs with different codices; not yet.

### 4.4. `tool_caller` — NodeToolCaller

Executes tool calls. It receives the model nodes' output and, when it sees a
`tool.call`, executes the tool and returns the result to the context builder.

- The class is `tool_caller`; a node id is normally `tool_caller` but may get an
  index (`tool_caller1`) when several instances (different tool sets for
  different models) are needed.

### 4.5. `aiui_live_sound_llm` — NodeAIUILiveSoundLLM

Wraps a Qwen-live-compatible sound+text→sound+text model **called through the
aiui services server**. This is the default model node. A `NodeLLM`
implementation.

- It receives microphone audio (from `sound_device`) and context (from
  `context_builder`); its `outputs` are the sound device (audio), the chat
  (text/status) and the tool caller (tool calls).

### 4.6. `qwen_live_sound_llm` — NodeQwenLiveSoundLLM

Wraps a Qwen-live-compatible model **called directly** (the client's own
provider credentials). Functionally identical to `NodeAIUILiveSoundLLM`; the only
difference is that one calls the local model and the other goes through aiui
services. A `NodeLLM` implementation.

- `provider` — a provider from the **Providers** section (e.g. `Qwen Audio
  Live`).
- `model` — the model id (e.g. `qwen-audio-4.0-realtime-preview`).
- `enabled: false` in the default graph — it is present so a user can switch to
  their own model by just enabling it (and entering region / API key / workspace
  id in the provider), then disabling `aiui_live_sound_llm`.

### 4.7. `NodeLLM` — the model-wrapper interface

All model wrappers (`NodeAIUILiveSoundLLM`, `NodeQwenLiveSoundLLM`, and future wrappers
such as a text-only `AIUITextModelLLM`) implement one interface **`NodeLLM`**.
Its purpose is to **unify the graph's communication with the wrapped model**: the
rest of the graph — especially `context_builder` — talks to a model through the
`NodeLLM` interface and never through model-specific knowledge.

- **No switch-case over model types.** `context_builder` does not enumerate
  models. It calls `NodeLLM` methods, and polymorphism (interface
  implementation) dispatches to the right wrapper. A new model type only adds a
  new wrapper implementation; the builder and the router stay unchanged.
- The wrapper **describes itself**. It answers, at minimum:
  - *capability queries* — "can you accept an image?", "do you stream?",
    "which media do you accept?", and so on;
  - *self-description* — "build your own codex and tool list; here is a
    reference to me" (the wrapper returns its codex and the tools it wants,
    model-specifically).
- All model-specific details live inside the wrapper implementation: media kinds,
  prompt/codex shape, tool sets, streaming and cancellation behaviour. The
  builder only asks, never hard-codes.
- The wrapper also owns its **outputs** (where it fans out), so one object is
  the complete truth about a model: what it can do, what it needs, and where it
  sends.

#### Interface

The wrapper receives a read-only [NodeLLMContext] and returns its codex and
tool list. Streaming, cancellation, sample rates and execution location stay on
`Node.capabilities` (`SPEC.md` §6.1) and are **not** duplicated here.

```dart
/// Media kinds a model wrapper can consume as input.
enum NodeLLMMedia { text, audio, image }

/// One initial session-log entry projected for a model wrapper.
final class NodeLLMContextEntry {
  const NodeLLMContextEntry({
    required String kind,
    String? taskId,
    String? callId,
    String? tool,
    Object? data,
    bool isError = false,
    bool stale = false,
  });
}

/// The read-only view a wrapper receives while it describes itself.
final class NodeLLMContext {
  /// The base (global) codex selected for the session.
  final CodexSpec baseCodex;

  /// Memory notes rendered by the application layer.
  final List<String> memory;

  /// Tools registered in the registry, for the wrapper to choose from.
  final List<ToolSpec> availableTools;

  /// Pending task notifications from `ContextResult`.
  final List<ContextTaskNotification> notifications;

  /// Initial session-log entries from the router session.
  final List<NodeLLMContextEntry> sessionLog;
}

/// Interface of every model wrapper. Implements [Node] (§4.0).
abstract interface class NodeLLM implements Node {
  /// Media kinds the wrapped model accepts as input.
  Set<NodeLLMMedia> get acceptedMedia;

  /// Convenience for `acceptedMedia.contains(kind)` ("can you accept an image?").
  bool accepts(NodeLLMMedia kind);

  /// Builds the model-specific codex (system instructions, response style,
  /// language policy) from [context].
  CodexSpec buildCodex(NodeLLMContext context);

  /// Returns the tools this model wants offered, chosen from
  /// [NodeLLMContext.availableTools].
  List<ToolSpec> buildTools(NodeLLMContext context);
}
```

The default graph uses the minimal "wrapper self-describes at connect time"
form: the wrapper receives the base context, builds its own codex and tool
list, and a model-agnostic assembly step merges the memory, task-notification
and tool-result sections into the final instructions. Conversation history is
not part of the context because the model keeps its own running session in
Stage 1. The fuller form in which `context_builder` asks each connected wrapper
for its description is deferred: the default graph has one active sound model,
so the per-model ask has no benefit yet.

### 4.8. `aiui_graph` — NodeAIUIGraph

Wraps the **entire graph** that lives on the aiui services server (except the
interface). This is the "smart speaker / thin client" mode: the app is only a
text+voice interface — microphone audio and typed text go to the server, the
server runs its whole graph (STT, model, tools, TTS), and the answer audio and
text/status come back. The client holds no tools, no context and no model for
this node.

- Ports: `audio_in`, `event_in` (inputs); `audio_out`, `event_out` (outputs).
- A core node (not a plugin): it is the boundary to the server's graph
  execution.
- **Stub for now.** The server-side graph-execution function does not exist yet,
  so the node fails explicitly rather than fabricating a response (see the
  ROADMAP TODO for the server function).

Its minimal graph is a three-node loop:

```json5
nodes: {
  aiui_graph:  { outputs: ["sound_device", "screen_chat"] },
  sound_device: { outputs: ["aiui_graph"] },
  screen_chat:  { outputs: ["aiui_graph"] },
}
```

## 5. Graph examples

These three graphs use the `outputs` form: a node declares only *where it sends*
its events. `type` and `enabled` are omitted wherever their defaults (the node
`id`, and `true`) apply, and are written out where they matter.

### 5.1. Default graph (server model, own model present but off)

```json5
nodes: {
  // The one audio device (microphone + speaker). `sound_device` is a
  // SINGLETON: it may appear at most once. `type` and `enabled` are both
  // omitted — type defaults to the node id, enabled defaults to true.
  sound_device: {
    // Where the microphone audio goes: both model nodes. Playback is
    // *received* from a model's audio output, so it is not declared here.
    outputs: ["aiui_live_sound_llm", "qwen_live_sound_llm"],
  },

  // The default model wrapper: a Qwen-live-compatible sound+text model run
  // THROUGH the aiui services server. The client holds no provider key.
  aiui_live_sound_llm: {
    // Fan-out by port type: audio to the speaker, text/status to the chat,
    // tool calls to the tool caller. Each receiver filters by event subtype.
    outputs: ["sound_device", "screen_chat", "tool_caller1"],
  },

  // The direct-model wrapper: the same shape, but it calls the provider
  // directly with the client's own credentials. Present but OFF, so a user
  // can switch to it without re-entering the whole object.
  qwen_live_sound_llm: {
    provider: "Qwen Audio Live",           // a provider from the Providers section
    model: "qwen-audio-4.0-realtime-preview",
    enabled: false,                        // switch on to use your own model
    outputs: ["sound_device", "screen_chat", "tool_caller1"],
  },

  // The chat on the main screen: sends typed text to the models and the chat
  // history to the context builder; displays text/status from the models.
  screen_chat: {
    outputs: ["aiui_live_sound_llm", "qwen_live_sound_llm", "context_builder"],
  },

  // Builds the first-message context (codex + tools + memory). It sees which
  // model wrapper it feeds and asks that wrapper (NodeLLM) what it needs —
  // there is no llm_type field and no switch over model types.
  context_builder: {
    outputs: ["aiui_live_sound_llm", "qwen_live_sound_llm"],
  },

  // Executes tool calls. The id is `tool_caller1`; the `type` (the class) is
  // `tool_caller`, so a second instance could be `tool_caller2`.
  tool_caller1: {
    type: "tool_caller",
    outputs: ["context_builder"],          // tool results go back into the context
  },
}
```

### 5.2. Switched to the user's own model

Exactly the same graph, with only the two `enabled` flags changed. Every
connection stays the same because both model wrappers are wired identically —
this is the operation the model switcher performs in the advanced UI.

```json5
nodes: {
  sound_device: {
    outputs: ["aiui_live_sound_llm", "qwen_live_sound_llm"],
  },
  aiui_live_sound_llm: {
    enabled: false,                        // server model switched OFF
    outputs: ["sound_device", "screen_chat", "tool_caller1"],
  },
  qwen_live_sound_llm: {
    provider: "Qwen Audio Live",
    model: "qwen-audio-4.0-realtime-preview",
    enabled: true,                         // own model switched ON
    outputs: ["sound_device", "screen_chat", "tool_caller1"],
  },
  screen_chat: {
    outputs: ["aiui_live_sound_llm", "qwen_live_sound_llm", "context_builder"],
  },
  context_builder: {
    outputs: ["aiui_live_sound_llm", "qwen_live_sound_llm"],
  },
  tool_caller1: {
    type: "tool_caller",
    outputs: ["context_builder"],
  },
}
```

### 5.3. Several instances and a second model wrapper (forward-looking)

Illustrates two points that are not in the default graph: **multiple instances
of one type** (two `tool_caller`s, whose ids get the index) and **a new
`NodeLLM` implementation** (a future text-only model wrapper). The router and
`context_builder` treat the new wrapper through `NodeLLM` exactly like the sound
ones, so nothing else changes.

```json5
nodes: {
  sound_device: {
    outputs: ["aiui_live_sound_llm"],
  },
  aiui_live_sound_llm: {
    outputs: ["sound_device", "screen_chat", "tool_caller1"],
  },
  // A future text-only model wrapper — another NodeLLM implementation. It plugs into
  // the same graph with the same kinds of outputs.
  aiui_text_model_llm: {
    type: "aiui_text_model_llm",
    outputs: ["screen_chat", "tool_caller2"],
  },
  screen_chat: {
    outputs: ["aiui_live_sound_llm", "aiui_text_model_llm", "context_builder"],
  },
  context_builder: {
    outputs: ["aiui_live_sound_llm", "aiui_text_model_llm"],
  },
  // Two instances of the tool_caller class: the id is type + index.
  tool_caller1: { type: "tool_caller", outputs: ["context_builder"] },
  tool_caller2: { type: "tool_caller", outputs: ["context_builder"] },
}
```

The server tool path (`aiui_mcp`, the node that runs `web_search`/`web_fetch`
through the server MCP) joins the default set together with
`aiui_live_sound_llm` and `sound_device`; it is specified together with the
server MCP integration.

Both LLM nodes in §5.1/§5.2 are wired to the same producers and consumers, so
turning one on and the other off switches models without touching anything else.
Technically a user may edit the config and leave both enabled, in which case
both models run at once.

## 6. Local vs server nodes

- A local node runs its work in the app (e.g. `sound_device`, `screen_chat`,
  `context_builder`, `tool_caller`, `qwen_live_sound_llm`).
- A server node is a thin client pipe to the aiui services server
  (`aiui_live_sound_llm`); the server owns the model, the tools and the context
  for that node, and exposes them as a single wrapper. The client sees only the
  node's typed inputs/outputs.
- The server's own internal graph is out of scope: for the client it is one
  wrapper node.

## 7. Configuration

### 7.1. `nodes` branch

The graph lives in a dedicated **`nodes`** configuration branch: a set of
peer objects, each the settings of one node, keyed by the node `id`. Every node
is optional; a type with no entry is simply absent from the graph.

### 7.2. Descriptor

All possible node types are declared in the **descriptor**, with per-type
settings schemas and ready-made **templates** so the settings UI can offer
ready-made objects (a user fills a few fields of a new node instead of authoring
a raw object). Direct config editing is a rare, debug-level path; the primary UI
is the second-level tabs (connecting one's own LLM, entering built-in provider
keys, and so on).

## 8. Related configuration

- **Providers** — a separate section describing provider endpoints
  (`Qwen Audio Live`, and others later); an LLM node's `provider` field refers
  to it.
- **Server** — a separate root object describing the aiui services server (the
  target of the `aiui_live_sound_llm` wrapper).
- **Audio** — the device/audio settings; `sound_device` is also affected by the
  `Audio` branch, though the node itself is only the graph-facing wrapper.

## 9. Reconciliation with `SPEC.md`

These are the changes this document makes relative to `SPEC.md` §6–§9:

1. **Graph is declared via `outputs` (producer sinks), not explicit `links`.**
   `SPEC.md` §6.2 shows `nodes[]` + `links[]`; here each node declares its
   `outputs[]` and the router derives the links. The internal model is unchanged
   (subscriptions live in inputs — already stated in `SPEC.md` §6.1).
2. **`context_builder` and `tool_caller` become graph nodes.**
   `SPEC.md` §7.1 ("no `tool_caller` node") and §8 ("NodeContextBuilder is part of
   the router") move: they are ordinary nodes (`context_builder`,
   `tool_caller`) with explicit `outputs`. The router's tool interception
   (`SPEC.md` §7.1) is re-described as the `tool_caller` node's behaviour.
3. **Model wrappers share the `NodeLLM` interface** (which itself implements `Node`,
   §4.0). Model-specific knowledge is moved into the wrapper implementation;
   `context_builder` talks to a model only through the `NodeLLM` interface
   (capability queries and self-description), never through a switch over model
   types.
4. **Node `enabled` flag and `tags` list.** Added as common properties
   (`enabled` default `true`; `tags` reserved for future identification); a
   node may be switched off without deleting its settings.
5. **Node type naming.** The class is named **`type`** (config field `type`,
   current code `kind`); it defaults to the node `id`. `SPEC.md` uses `kind`.
6. **Node inventory.** `SPEC.md` §9 names `local_sound`, `local_chat`,
   `qwenaudio`, `aiuisrv1`. This document's types are the user-facing names:
   `sound_device`, `screen_chat`, `context_builder`, `tool_caller`,
   `aiui_live_sound_llm` (the server wrapper, formerly `aiuisrv1`),
   `qwen_live_sound_llm` (the direct model, formerly `qwenaudio`). The `Node`
   base class and typed ports of `SPEC.md` §6.1 are unchanged.

Open questions to resolve during implementation:

- The exact fields of a universal `outputs` entry.
