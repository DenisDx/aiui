# aiui

aiui is a client with a voice interface, under active development: a universal
**harness** for neural networks and non-neural applications, built around a
**router** that connects graph nodes and owns the session, context and tools
(see `SPEC.md`). It is extended by **plugins** — separate git projects
assembled at build time — and embeds the
[aiset-flutter](https://github.com/DenisDx/aiset_flutter) settings library.
Stage 1 (the MVP defined in `SPEC.md` §1) is in progress.

> **Status (2026-12-04): prepared chat demo; core data contracts,
> router, plugin SDK, built-in tools, MCP client, ContextBuilder,
> local_chat, the qwenaudio and local_sound nodes, audio converters,
> the settings/configuration foundation, the settings UI, the
> theme/l10n layer and the demo plugin landed.**
> The app builds and runs; the shell home is the prepared-state chat
> demo — the full chat UI driven by a scripted stand-in for the model
> node, with no microphone or model connection. Implemented and covered by unit
> tests: the packet schemas in `schema/` with generated Dart classes,
> the JSON5 graph loader with validation, the core router (arrival
> checks, immediate cancel, epoch handling, ttl loop protection,
> bounded per-input delivery), the plugin SDK with the build-time
> plugin assembly, and the tool subsystem — built-in tools (Brave
> `web_search`/`web_fetch`, `memory_read`/`memory_write`), persistent
> task and memory stores (native files / Web IndexedDB), runtime
> tool-budget enforcement (concurrency, rate, volume and duration
> limits), and the MCP client (Streamable HTTP transport, startup
> tool discovery with namespaced registration and allow-lists) with
> the Web same-origin preset — all wired by the app bootstrap. The session-scoped
> ContextBuilder now builds the initial context once at session start
> (codex + enabled tools + memory + pending task notifications), and
> the bootstrap owns the composition root that wires the tool runtime
> lifecycle. The `local_chat` node with the chat presentation
> (composer, attachments, confirmation dialog) is implemented, and
> the `qwenaudio` node speaks the Qwen Audio Live dialect behind the
> `qwenConfig` seam — native direct WSS with Bearer auth, on the Web
> via a same-origin WS auth proxy (the reference proxy server itself
> is a follow-up). The qwenaudio node is **not yet live-wired to the
> shell**, so the running demo remains the local_chat prepared demo —
> its scripted backend bypasses the router, tools and context. The
> `local_sound` node (full-duplex capture with
> VAD and barge-in) is implemented together with the audio converters
> and the Web capture/playback backend (compile-verified;
> browser-runtime verification is pending, and native audio is an
> explicit unavailable stub). The settings/configuration foundation is
> implemented: one `aiui.config` document (typed schema, defaults,
> validation, version-gated migration) with platform storage,
> env/`.env` secret resolution, a headless save/load controller
> (export, import review, revision-checked commit) and injectable
> file-picker seams; the bootstrap derives tool enablement, the
> built-in tool config, Qwen config, MCP discovery and the secret
> provider from it. On top of it the settings UI has landed: the
> main menu offers Settings… (the generated settings tree), Save
> configuration… (json5 export labelled secret-stripped, with the
> stored/applied status reported), Load configuration… (preview →
> diff/review → confirm → commit) and MCP servers… — imported
> servers start unapproved and are approved there, while the
> same-origin Web `origin` preset is approved and active by
> default. Native file dialogs are implemented on Android; desktop
> is out of Stage 1. The theme and localization layer has landed
> too: semantic design tokens (spacing, palette, typography,
> geometry, density) are defined once and projected into Material 3
> and the aiset settings theme; the layout adapts
> compact/medium/expanded to the available space, not the platform;
> theme and locale changes apply live through the single
> `aiui.config` (an invalid change keeps the last working config);
> and all user-visible strings are localized from ARB bundles
> (en/ru/zh/zh-Hans/yue), with independent UI/STT/LLM/TTS language
> settings. The demo plugin (`plugins/demo` — a separate git project
> built through `tool/aiui.py`) has landed as well: it demonstrates
> the `context.build` hook (codex), a settings branch, a menu item +
> screen, the `get_current_time` tool, a theme preset and localized
> strings (en/ru/zh-Hans/yue).
>
> Platform policy for the web tools (user decision 2026-12-03,
> `SPEC_.md`): the Brave tools are **native-only** — in the Web build
> they are not registered and the Brave search option simply does not
> exist there; no error is raised. The `memory` tools work on all
> platforms. On the Web, search and URL retrieval are provided through
> the default same-origin MCP server preset (id `origin`, endpoint
> `/mcp` at the app's load origin) whenever that server offers
> `web-search`/`web-fetch`; an unreachable preset is non-fatal and
> never blocks startup. This path is verified by unit tests against a
> fake server plus a read-only live smoke; browser-runtime verification
> is still pending. Imported MCP servers never connect before user
> approval (SAFE-01; the shipped `origin` preset is an approved
> default — servers imported through the configuration stay
> unapproved until approved on the MCP servers screen, which
> landed in step 8b).
>
> Also **not implemented yet**: the `aiuisrv1` stub and the Stage-1
> acceptance (step 11). What works today: build-time assembly via
> `tool/aiui.py`, the aiset-flutter dependency wiring, the
> interactive prepared chat demo, the demo plugin, the settings UI,
> theming and localization, and the tests below.

## Prerequisites

- **Flutter 3.50 or newer** (Dart ≥ 3.14). The versioned pubspec requires
  Dart `^3.14.0`; verified with Flutter 3.50.1 / Dart 3.14.0. (The aiset
  clone itself declares a lower minimum: Flutter 3.47 / Dart 3.13.)
- **Python 3** for the `tool/` scripts (`aiui.py`, `gen_schema.py`) —
  standard library only, no pip packages (verified with Python 3.14.4).
- **git**.

## Setup

```sh
git clone <aiui-repository>
cd aiui
git clone https://github.com/DenisDx/aiset_flutter.git packages/aiset_flutter
cp .env.example .env
```

- The aiset-flutter clone lives **inside** the project as a read-only
  dependency. It is git-ignored: never modify it or commit it to the aiui
  repository.
- Plugins live under `plugins/` as separate git projects (git-ignored,
  like the aiset clone); `tool/aiui.py` assembles whichever are
  present. The demo plugin is one such project — its test is part of
  the root suite, so it must be present at `plugins/demo` for the
  full suite to pass.
- Fill `.env` with your own keys (or export them in the environment):
  - `BRAVE_API_KEY` — used by the built-in Brave `web_search`/`web_fetch`
    tools (native platforms only; see the status note above);
  - `DASHSCOPE_API_KEY` — used by the `qwenaudio` node (Qwen Audio
    Live dialect; see the status note above).
- On native platforms the app reads these keys from the process
  environment plus an optional `.env` file (path via `AIUI_ENV_FILE`,
  default `.env` in the working directory; environment values win over
  file values). A missing key never breaks startup — the affected tool
  fails with a clear error at call time. Key values are never logged and
  never exported with the configuration. `.env` is git-ignored — never
  commit real keys.
- The Web build holds no secrets by policy: the same-origin
  proxy/server supplies them, so there is nothing to fill in for the
  browser.
- **Configuration and data location.** The configuration is one
  `aiui.config` document. On native platforms it is stored as
  `settings.json5` in the platform's app-private data directory
  (override with `AIUI_CONFIG_FILE`; the file is created on the first
  save, with backup/last-known-good handling by the storage adapter).
  The same app-private directory hosts the persistent task and memory
  stores (`AIUI_TASK_STORE_DIR` / `AIUI_MEMORY_STORE_DIR` remain as
  overrides). The Web build keeps the configuration, tasks and memory
  in the browser's IndexedDB (compile-verified; a real-browser
  session passed in step 8b — full browser verification is still
  pending).

## Build and run

Dependency edits go in `pubspec.base.yaml`, the versioned template — never in
the generated `pubspec.yaml` or `lib/generated/plugins.g.dart`. Both
generated files are produced by the tool, are git-ignored, and are
reproducible from the template.

```sh
python3 tool/aiui.py sync     # generate pubspec.yaml + plugins.g.dart, pub get
python3 tool/aiui.py run -d chrome    # desktop run (needs a local Chrome)
# headless / container run; inside the flutterdev network open http://flutterdev:8080
# (from the host: the operator-mapped address, e.g. http://localhost:8080 if mapped):
python3 tool/aiui.py run -d web-server --web-hostname 0.0.0.0 --web-port 8080
python3 tool/aiui.py build web        # release build into build/web
```

`run` and `build` synchronise first and then forward their remaining
arguments verbatim to `flutter run` / `flutter build`. Web is the primary
Stage 1 platform; an Android platform shell is included.

## Tests

```sh
flutter test               # project root: app shell + chat demo, chat UI and nodes (local_chat, qwenaudio, local_sound), audio converters/backend, built-in tools, MCP client, HTTP port, settings foundation and UI, theme/l10n, demo plugin, aiset connection, package imports
cd packages/aiui_sdk && dart test
cd packages/aiui_core && dart test    # includes the router tests
python3 test/aiui_test.py             # assembly tool: manifests, ordering, generation
python3 test/gen_schema_test.py       # schema generator
```

Optionally, the aiset Web wiring can be compile-checked with
`flutter build web --target test/web/aiset_web_compile_check.dart`.

The tracked Dart packet classes
(`packages/aiui_sdk/lib/src/generated/packets.g.dart`) are generated from
the `schema/` JSON Schemas — unlike the `aiui.py sync` output, the file is
committed, so regenerate it explicitly after schema edits (`dart` must be
on PATH for formatting):

```sh
python3 tool/gen_schema.py           # regenerate the tracked packet classes
python3 tool/gen_schema.py --check   # verify the generated file is up to date
```

The generated ARB localizations (`lib/l10n/generated/`, configured by
`l10n.yaml`) are committed as well — regenerate them after editing the
`lib/l10n/app_*.arb` bundles:

```sh
flutter gen-l10n
```

## Project layout

| Path | Purpose |
| --- | --- |
| `SPEC.md` | Stage 1 specification (authoritative requirements) |
| `ARCHITECTURE.md` | binding project layout and component structure |
| `pubspec.base.yaml` | versioned pubspec template — edit this |
| `schema/` | language-neutral JSON Schemas for packets (envelope, audio, event) |
| `tool/aiui.py` | build-time assembly: `sync`, `run`, `build` |
| `tool/gen_schema.py` | generates the tracked Dart packet classes from `schema/` |
| `lib/main.dart` | app entry; shell home is the prepared chat demo (`hk.emertech.aiui`) |
| `lib/app/bootstrap.dart` | app bootstrap: plugin registry and lifecycle, the single `aiui.config` settings document, router composition root, built-in tools, MCP discovery, platform task/memory stores |
| `lib/settings/` | settings foundation: single `aiui.config` (schema, defaults, validation, migration), storage (native file / Web IndexedDB), env/`.env` secrets, save/load controller, file pickers (Web browser dialogs, native Android handler) |
| `lib/tools/` | built-in tools: Brave `web_search`/`web_fetch` (native only), `memory_read`/`memory_write`; `mcp/` — MCP client (Streamable HTTP) + Web `origin` preset |
| `lib/storage/` | platform store adapters: file (native, app-private data dir), IndexedDB (Web) |
| `lib/nodes/` | graph nodes: `local_chat` (chat commands, owned confirmations), `qwenaudio` (Qwen Audio Live adapter + transports), `local_sound` (capture/playback over the platform audio backend) |
| `lib/audio/` | audio converters (PCM formats, mono, windowed-sinc resampling) |
| `lib/presentation/` | chat UI: backend, presentation model, chat page, prepared demo page; app-shell menu, settings page, MCP-servers page; theme (semantic tokens, provider), adaptive layout, UI-content adapter |
| `lib/l10n/` | ARB localization bundles (en/ru/zh/zh-Hans/yue) + generated localizations |
| `packages/aiui_sdk` | pure-Dart packet/Node contracts, generated packet classes, plugin SDK (registry, hooks, service overrides, UI slots, lifecycle) |
| `packages/aiui_core` | pure-Dart JSON5 graph loader + validation, router, tool subsystem (registry, runtime, task/memory stores), session-scoped ContextBuilder |
| `packages/aiset_flutter/` | external aiset clone (read-only, git-ignored) |
| `plugins/` | plugin projects, each a separate git repository (git-ignored); the demo plugin lives at `plugins/demo` |

Plugins are **compile-time**: separate git projects cloned into
`plugins/`. `tool/aiui.py` discovers `plugins/*/plugin.yaml`, validates
the manifests — unique Dart-style ids, `api_version`, package names,
`requires` topological order — and generates the dependency and
registration code (`pubspec.yaml` and `lib/generated/plugins.g.dart`);
duplicate ids, `requires` cycles or other invalid manifests fail the
build with a clear error. At app start the bootstrap registers the
generated plugins and runs the plugin lifecycle. The aiui repository
ships no plugins itself; the demo plugin (`SPEC.md` §12) is a separate
git project at `plugins/demo`, and the mechanism is specified in
`SPEC.md` §11. The full folder layout is described in
`ARCHITECTURE.md`.
