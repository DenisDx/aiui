# How aiui works

aiui is a Flutter client with a voice interface: a universal **harness** for
neural networks and other services. Its heart is a **router** that connects
graph **nodes** and owns the conversation **session**, the initial **context**
and the **tools**, executing tool calls itself. Nearly everything is extended
through compile-time **plugins**.

This page is the brief, human-readable summary of the implemented system.
The authoritative documents are [`SPEC.md`](../SPEC.md) (Stage 1
requirements) and [`ARCHITECTURE.md`](../ARCHITECTURE.md) (implemented
structure and data flows). To get a running app see
[build.md](build.md); to extend it see [plugins.md](plugins.md).

## The one configuration document

Everything persistent lives in a single configuration document,
`aiui.config` (JSON5), edited through the built-in settings UI. It carries
the Stage 1 branches: application, execution, providers, ui, audio,
barge_in, activation (reserved), codices, dialogue, speech_output, tools
(built-in tools, MCP servers, budgets), policies, diagnostics and plugins.
Values resolve as built-in defaults → plugin defaults → the user's own
values (the user wins). Native builds store it as `settings.json5` in the
app-private data directory; the Web build keeps it in the browser's
IndexedDB. The menu saves it to a JSON5 file (secret-stripped) and loads a
file back through a preview → diff → commit review. Theme and language
changes apply live — no restart, no session loss.

## The graph and the router

Functional blocks are **nodes** connected by a graph that describes only the
data flows — `audio` and `event` packets. Every packet carries an envelope
with correlation fields (session `sid`, generation `epoch`, sequence `seq`,
…); the schemas in [`schema/`](../schema/) are the single source of truth
for the wire format. The router validates each arriving packet, keeps
per-session state, and delivers packets to node inputs through bounded
queues. A `cancel` bumps the session epoch and purges stale packets
immediately — the mechanism behind **barge-in** (interrupting the spoken
answer by speech). A failing node handler is reported and the session
continues; one broken node does not stop the app.

## The built-in nodes (Stage 1)

| Node | Purpose |
| --- | --- |
| `sound_device` | Microphone capture and playback over the platform audio backend, with voice-activity detection and barge-in. Implemented for the Web (compile-verified; browser-runtime verification pending); native audio is an explicit unavailable stub. |
| `screen_chat` | Text chat: messages and attachments in, model events out, owned confirmation responses for tool prompts. |
| `qwen_live_sound_llm` | Voice dialog with the Qwen Audio model (Realtime dialect primary, Live also available): audio in/out, transcripts, tool calls. Native connects directly over WSS with Bearer auth; the Web build connects through the aiui_services provider-proxy pipe (the server side is still being reworked). |
| `aiui_live_sound_llm` | Server-backed node stub — not implemented yet. |

The app's home screen is the **voice workspace**: the live graph — microphone,
Qwen Audio, playback and the chat transcript — over the real router. Without a
configured voice model the home is the non-voice panel workspace (the
server-account panel with its account-state prompts plus the server-setup
prompt). The prepared chat demo remains only the fallback for a runtime that
could not build its graph at all.

## Tools

- **Built-in.** `web_search` and `web_fetch` (Brave Search / LLM Context)
  run on native platforms only — the Brave API sends no CORS headers, so in
  the Web build they are simply not registered and no error is raised.
  `memory_read` and `memory_write` work on every platform and persist their
  records.
- **MCP.** Tools from user-configured MCP servers (Streamable HTTP). They
  are discovered at startup, namespaced per server, and an imported server
  connects only after the user approves it; on the Web a same-origin
  `origin` preset (endpoint `/mcp`) is approved by default and can provide
  web search and page fetch when it offers them.
- **Safety.** Every tool can be disabled (`tools.<name>.enabled`). Tools
  that act with side effects (`execute`/`task` modes) ask for an explicit
  confirmation in the chat before running. Runtime budgets (concurrency,
  rate, volume, duration) are enforced per tool through `tools.budgets`.
- **Tasks.** Long-running calls become tasks: persisted across restarts,
  reported as interrupted rather than silently resumed, and their outcome is
  delivered to a later session.

## The context

Once per session the **ContextBuilder** assembles the initial request to
the model: the selected codex (system instructions), the declarations of
the enabled tools, memory records and pending task notifications. Plugins
can inspect or modify this through the `context.build` hook, or replace the
builder outright. In Stage 1 the context is built once; afterwards the
Qwen Audio model manages its own context.

## Plugins

Plugins are **compile-time** extensions: separate git projects cloned into
`plugins/` and assembled into the app build by `tool/aiui.py`. A plugin
hooks into typed extension points (`context.build`,
`tool.beforeCall`/`tool.afterCall`, `ui.theme`, …) or replaces services, UI
slots, themes, tools, settings branches, screens and menu items. The demo
plugin ([`plugins/demo`](../plugins/demo)) is part of the delivery,
exercises every extension point, and is the reference example — see
[plugins.md](plugins.md).

## Theme and languages

Appearance is defined once as **semantic design tokens** (spacing, palette,
typography, geometry, density) and projected into Material 3 and the
settings tree. Themes are chosen by configuration (built-in or plugin
presets), and a plugin gets the last word through the `ui.theme` hook. The
layout adapts to the available space (compact / medium / expanded), not to
the platform. All user-visible strings come from ARB bundles (en, ru, zh,
zh-Hans, yue); the UI language and the speech/model languages are
independent settings.

## Current status

Stage 1 (the MVP of [`SPEC.md`](../SPEC.md)) is in progress. Implemented
and unit-tested: the packet schemas, graph loader, router, plugin SDK with
build-time assembly, built-in tools, MCP client, ContextBuilder,
`screen_chat` with the chat UI, `qwen_live_sound_llm` (live-wired into the voice
workspace: with a `DASHSCOPE_API_KEY` and a configured workspace the app runs
the real mic ↔ model ↔ playback cycle), `sound_device` with the audio
converters, the settings foundation and UI, the theme/l10n layer, and the
demo plugin. Still pending: a verified live voice run in the browser (the
Web proxy path needs the still-reworked aiui_services server), the
`aiui_live_sound_llm` stub and the Stage 1 acceptance. The run-notes blockquote in
[`README.md`](../README.md) is the honest snapshot.
