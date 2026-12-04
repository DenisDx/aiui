# aiui

aiui is a client with a voice interface, under active development: a universal
**harness** for neural networks and non-neural applications, built around a
**router** that connects graph nodes and owns the session, context and tools
(see `SPEC.md`). It is extended by **plugins** — separate git projects
assembled at build time — and embeds the
[aiset-flutter](https://github.com/DenisDx/aiset_flutter) settings library.
Stage 1 (the MVP defined in `SPEC.md` §1) is in progress.

> **Status (2026-12-04): placeholder UI; core data contracts, router,
> plugin SDK, built-in tools, MCP client and ContextBuilder landed.**
> The app builds and runs, but it is a placeholder Material shell — a
> single page showing only the app title. Implemented and covered by
> unit tests: the packet schemas in `schema/` with generated Dart
> classes, the JSON5 graph loader with validation, the core router
> (arrival checks, immediate cancel, epoch handling, ttl loop
> protection, bounded per-input delivery), the plugin SDK with the
> build-time plugin assembly, and the tool subsystem — built-in tools
> (Brave `web_search`/`web_fetch`, `memory_read`/`memory_write`),
> persistent task and memory stores (native files / Web IndexedDB),
> and the MCP client (Streamable HTTP transport, startup tool
> discovery with namespaced registration and allow-lists) with the
> Web same-origin preset — all wired by the app bootstrap. The
> session-scoped ContextBuilder now builds the initial context once
> at session start (codex + enabled tools + memory + pending task
> notifications), and the bootstrap owns the composition root that
> wires the tool runtime lifecycle. The router, tools and context are
> still not connected to a model or UI, so nothing in the running app
> calls them; no plugins ship yet, so the shell stays a placeholder.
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
> default, and the approval UI lands with the settings step).
>
> Also **not implemented yet**: the Qwen Audio model connection, voice
> input/output, the chat/settings UI, and the real graph nodes
> (local_chat, qwenaudio, local_sound). The app does not read `.env`
> (runtime key injection arrives with the settings step). What works
> today: build-time assembly via `tool/aiui.py`, the aiset-flutter
> dependency wiring, and the tests below.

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
- Fill `.env` with your own keys:
  - `BRAVE_API_KEY` — used by the built-in Brave `web_search`/`web_fetch`
    tools (native platforms only; see the status note above);
  - `DASHSCOPE_API_KEY` — for the upcoming Qwen Audio model connection.
- The app does **not** read `.env` yet — the keys reach the app with the
  settings step. Until then the Brave tools see an empty key and fail at
  call time with a clear error, never at startup. `.env` is git-ignored —
  never commit real keys.
- **Data location.** On native platforms the persistent task and memory
  stores are files under the platform data directory; set
  `AIUI_TASK_STORE_DIR` / `AIUI_MEMORY_STORE_DIR` to override (without a
  data directory the temporary directory is used, which is not durable).
  The Web build stores both in the browser's IndexedDB (compile-verified
  so far; browser verification lands with the UI).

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
flutter test               # project root: app shell, bootstrap, built-in tools, MCP client, HTTP port, aiset connection, package imports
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

## Project layout

| Path | Purpose |
| --- | --- |
| `SPEC.md` | Stage 1 specification (authoritative requirements) |
| `ARCHITECTURE.md` | binding project layout and component structure |
| `pubspec.base.yaml` | versioned pubspec template — edit this |
| `schema/` | language-neutral JSON Schemas for packets (envelope, audio, event) |
| `tool/aiui.py` | build-time assembly: `sync`, `run`, `build` |
| `tool/gen_schema.py` | generates the tracked Dart packet classes from `schema/` |
| `lib/main.dart` | placeholder app shell (`hk.emertech.aiui`) |
| `lib/app/bootstrap.dart` | app bootstrap: plugin registry and lifecycle, built-in tools, MCP discovery, platform task/memory stores |
| `lib/tools/` | built-in tools: Brave `web_search`/`web_fetch` (native only), `memory_read`/`memory_write`; `mcp/` — MCP client (Streamable HTTP) + Web `origin` preset |
| `lib/storage/` | platform store adapters: file (native), IndexedDB (Web) |
| `packages/aiui_sdk` | pure-Dart packet/Node contracts, generated packet classes, plugin SDK (registry, hooks, service overrides, UI slots, lifecycle) |
| `packages/aiui_core` | pure-Dart JSON5 graph loader + validation, router, tool subsystem (registry, runtime, task/memory stores), session-scoped ContextBuilder |
| `packages/aiset_flutter/` | external aiset clone (read-only, git-ignored) |
| `plugins/` | plugin projects, each a separate git repository (git-ignored) — none ship yet |

Plugins are **compile-time**: separate git projects cloned into
`plugins/`. `tool/aiui.py` discovers `plugins/*/plugin.yaml`, validates
the manifests — unique Dart-style ids, `api_version`, package names,
`requires` topological order — and generates the dependency and
registration code (`pubspec.yaml` and `lib/generated/plugins.g.dart`);
duplicate ids, `requires` cycles or other invalid manifests fail the
build with a clear error. At app start the bootstrap registers the
generated plugins and runs the plugin lifecycle. No plugins ship with
aiui yet; the demo plugin is planned (`SPEC.md` §12), and the mechanism
is specified in `SPEC.md` §11. The full folder layout is described in
`ARCHITECTURE.md`.
