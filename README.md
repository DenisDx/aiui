# aiui

aiui is a client with a voice interface, under active development: a universal
**harness** for neural networks and non-neural applications, built around a
**router** that connects graph nodes and owns the session, context and tools
(see `SPEC.md`). It is extended by **plugins** — separate git projects
assembled at build time — and embeds the
[aiset-flutter](https://github.com/DenisDx/aiset_flutter) settings library.
Stage 1 (the MVP defined in `SPEC.md` §1) is in progress.

> **Status (2026-12-03): placeholder UI; core data contracts, router and
> plugin SDK landed.** The app builds and runs, but it is a placeholder
> Material shell — a single page showing only the app title. The core
> data contracts now exist: language-neutral packet schemas in `schema/`,
> generated Dart packet classes, the base `Node` contract and the JSON5
> graph loader with validation. The core router now exists — a packet
> queue with primary checks on arrival, immediate cancel and epoch
> handling, ttl loop protection, and bounded per-input delivery — pure
> Dart, covered by unit tests; it is not yet wired into the app shell.
> The plugin SDK (registry, hooks, service overrides, UI slots,
> lifecycle) and the full build-time plugin assembly are implemented and
> covered by tests; the app bootstrap runs the plugin lifecycle — no
> plugins ship yet, so the shell stays a placeholder. Voice input/output,
> the Qwen Audio connection, tools (web search, web fetch, MCP) and the
> settings UI are **not implemented yet**, and the app does not read
> `.env`. What works today: build-time assembly via `tool/aiui.py`, the
> aiset-flutter dependency wiring, and the tests below.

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
  - `BRAVE_API_KEY` — for the planned built-in `web_search` and `web_fetch`
    tools;
  - `DASHSCOPE_API_KEY` — for the planned Qwen Audio voice connection.
- The app does **not** read `.env` yet; the keys are for upcoming Stage 1
  features. `.env` is git-ignored — never commit real keys.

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
flutter test               # project root: app shell, aiset connection, package imports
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
| `lib/app/bootstrap.dart` | app bootstrap: plugin registry, generated registrations, lifecycle |
| `packages/aiui_sdk` | pure-Dart packet/Node contracts, generated packet classes, plugin SDK (registry, hooks, service overrides, UI slots, lifecycle) |
| `packages/aiui_core` | pure-Dart JSON5 graph loader with validation + router; tools/context next |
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
