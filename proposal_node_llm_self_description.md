# NodeLLM self-description (`buildCodex` / `buildTools`)

Status: completed
Approval: user approval 2026-12-10 (chose the minimal "wrapper self-describes at connect time" option)

## Scope and requirements

Finalize the draft `NodeLLM` self-description interface from `spec_graph.md` §4.7 so the
model-specific codex + tool shaping lives **inside the model wrapper** (via polymorphism)
instead of in a free function the wrapper happens to call.

- Move the model-specific parts of `buildQwenInitialPrompt`
  (`lib/nodes/qwen/qwen_initial_context.dart`) into `NodeQwenLiveSoundLLM.buildCodex` /
  `buildTools`.
- **Behaviour-preserving**: the default voice path must produce the SAME instructions text and
  the SAME tool definitions it produces today. No change to the wire protocol or the voice flow.
- `NodeAIUILiveSoundLLM` (server stub) and any future wrapper implement the same interface, so
  `context_builder` / the router never enumerate model types.
- Out of scope: the voice/MCP server wiring (blocked on the server-side graph-execution function),
  and the plugin extraction of the model/tool wrappers (a separate future phase).

## Design

- **`NodeLLMContext`** — the read-only view handed to a wrapper while it describes itself:
  `history`, `memory`, `availableTools`, and the base `codex`.
- **`NodeLLM.buildCodex(NodeLLMContext) → CodexSpec`** — the model-specific codex (system
  instructions / response style / language policy). For Qwen this is the base codex with any
  Qwen-specific shaping.
- **`NodeLLM.buildTools(NodeLLMContext) → List<ToolSpec>`** — the tools this model wants offered
  (enabled-filter, dedup, JSON-serializable-parameter validation) — the part of
  `buildQwenInitialPrompt` that currently produces `tools`/`warnings`.
- **Wiring (minimal — "wrapper self-describes at connect time")**: the wrapper already pulls the
  global context snapshot at connection time; instead of calling `buildQwenInitialPrompt`, it
  wraps the snapshot in a `NodeLLMContext` and calls its OWN `buildCodex` / `buildTools`. The
  global `ContextBuilder` stays the single "base" source (base codex + all registry tools +
  memory + notifications). `context_builder` asking each wrapper (the fuller §4.7 vision) is
  deferred: the default graph has one active sound model, so the per-model ask has no benefit yet.
- **Type mapping**: reuse the existing SPEC §8 `CodexSpec` and `ToolSpec`. The Qwen wire tool
  shape (`QwenToolDefinition`, flat JSON) stays a Qwen-internal detail inside
  `NodeQwenLiveSoundLLM` (it converts the returned `ToolSpec`s). The memory / task-notification /
  tool-result section assembly is model-agnostic and stays a shared helper (not in the wrapper).

## Implementation plan

- [x] Add `NodeLLMContext` + `buildCodex` / `buildTools` to `NodeLLM` (`node_llm.dart`).
- [x] Move the codex/tool shaping out of `buildQwenInitialPrompt` into
      `NodeQwenLiveSoundLLM.buildCodex` / `buildTools`; keep the Qwen wire conversion.
- [x] `NodeAIUILiveSoundLLM`: implement the interface minimally (mirrors its stub).
- [x] Update the bootstrap context wiring (keep the snapshot provider).
- [x] Update `spec_graph.md` §4.7 — drop "draft proposal", document the finalized interface.
- [x] Tests: parity check — the produced instructions/tools equal the old
      `buildQwenInitialPrompt` output for representative inputs; add a test that a fake
      `NodeLLM` subclass's `buildCodex`/`buildTools` are invoked.

## Acceptance and verification

- Default voice path unchanged: `flutter test` green (incl. `qwenaudio_router_test`), no
  instruction/tool diff.
- No model-specific prompt/tool logic remains outside the wrapper subclass.
- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.

Results (2026-12-10): `flutter analyze` clean; `flutter test` 883/883 green;
`flutter build web --debug` OK. The parity test compares the sent `session.update`
instructions and tool list with the legacy builder for memory notes, task
notifications, tool results (including a stale entry), an unserializable tool schema,
a disabled tool, and a duplicate tool name; instructions, tools and warnings match.
`NodeLLMContext` exposes `baseCodex`, `memory`, `availableTools`, `notifications` and
`sessionLog` (no conversation history: the model owns its session); `buildTools`
filters enabled tools and deduplicates names, while the Qwen JSON-schema validation
stays in the wrapper's wire conversion.
