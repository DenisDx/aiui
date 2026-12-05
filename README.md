# aiui

aiui is a voice-and-text AI client built around a graph **router** that connects
nodes and owns the session, context and tools. It works in two ways:

- **Standalone** — talk to a Qwen Audio model by voice, send text and files, and
  use tools (Brave web search, web fetch, memory, MCP servers). Everything — the
  model codex, tools, voice and appearance — lives in one settings document
  (`aiui.config`, saved/loaded as json5).
- **As a base for plugins** — plugins are separate git projects assembled at
  build time. A plugin adds tools, node types, settings, screens, themes and
  localizations, turning aiui into a different application without touching the
  core. The bundled demo plugin (`plugins/demo`) demonstrates the whole mechanism.

## What you can do

- Voice dialog with Qwen Audio: speech → spoken answer + transcript in the chat.
- Text and file input; answers arrive as text and sound.
- Tools: `web_search`, `web_fetch` (Brave, native platforms), `memory_read`/`memory_write`,
  and MCP servers (on the Web, search/fetch go through the same-origin MCP preset).
- Barge in to interrupt and cancel the current answer.
- Configure everything in one document — codex, tools, voice, appearance — and
  export/import it as json5. The theme format (colors, typography, platform tags)
  is specified in `spec_ui_theme.md`.

> A prepared chat demo runs out of the box with no keys or model. Live voice
> needs your DashScope key + workspace (see below).

## Install and configure

Prerequisites: **Flutter 3.50+** (Dart ≥ 3.14), **Python 3**, **git**.

```sh
git clone <aiui-repository>
cd aiui
git clone https://github.com/DenisDx/aiset_flutter.git packages/aiset_flutter
cp .env.example .env
```

- The aiset-flutter clone is a read-only, git-ignored dependency.
- **Keys** (native platforms): `DASHSCOPE_API_KEY` (Qwen Audio Live) and
  `BRAVE_API_KEY` (web search/fetch) in `.env` (or the environment; override the
  `.env` path with `AIUI_ENV_FILE`). The Web build holds no secrets — the
  same-origin server/proxy supplies them.
- **Qwen voice**: enable it and set the workspace/region in settings, or via
  `.env`: `AIUI_QWEN_ENABLED=true`, `AIUI_QWEN_WORKSPACE_ID=…`,
  `AIUI_QWEN_REGION=ap-southeast-1`.
- **Configuration**: one `aiui.config` document — native `settings.json5` in the
  app-private data dir (`AIUI_CONFIG_FILE` override), Web IndexedDB.

Full build and setup: `docs/build.md`.

## Add a plugin

Plugins are separate git projects under `plugins/`, each with a `plugin.yaml`
manifest and a Dart entry point; `tool/aiui.py` discovers and assembles them at
build time. The demo plugin at `plugins/demo` is a complete, working example.

Full guide: `docs/plugins.md`.

## Useful commands

```sh
python3 tool/aiui.py sync                # generate pubspec.yaml + plugins.g.dart, pub get
python3 tool/aiui.py run -d chrome       # desktop run (needs a local Chrome)
python3 tool/aiui.py run -d web-server --web-hostname 0.0.0.0 --web-port 8080
python3 tool/aiui.py build web           # release build into build/web

flutter test                             # app tests
(cd packages/aiui_sdk && dart test)
(cd packages/aiui_core && dart test)

python3 tool/gen_schema.py               # regenerate packet classes from schema/
python3 tool/gen_schema.py --check       # verify generated classes are up to date
flutter gen-l10n                         # regenerate localizations from lib/l10n/*.arb
```

Edit dependencies in `pubspec.base.yaml`, never in the generated `pubspec.yaml`
or `lib/generated/plugins.g.dart`.

## Where things are

- `SPEC.md` — Stage 1 requirements.
- `ARCHITECTURE.md` — component layout and data flows.
- `spec_ui_theme.md` — theme format (colors, typography, platform tags).
- `docs/` — system overview, build guide, plugin guide.
- `plugins/demo` — the demo plugin.
