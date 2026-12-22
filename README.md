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
  `end_call` (end a voice call), and MCP servers (on the Web, search/fetch go through the
  same-origin MCP preset).
- Barge in to interrupt and cancel the current answer.
- Configure everything in one document — codex, tools, voice, appearance — and
  export/import it as json5. The theme format (colors, typography, platform tags)
  is specified in `spec_ui_theme.md`.

> The app runs out of the box with no keys or model: without a configured voice
> model the workspace opens on the non-voice panels (the server-account panel,
> whose content follows the account state, plus the server-setup prompt while
> `server.endpoint` is empty). The live voice
> graph (mic ↔ Qwen Audio ↔ playback + transcript) is wired and uses the real
> router; live voice needs your DashScope key + workspace, a secure context for
> the microphone, and (on the Web) the proxy/server (see below).

## Install and configure

Prerequisites: **Flutter 3.50+** (Dart ≥ 3.14), **Python 3**, **git**.

```sh
git clone <aiui-repository>
cd aiui
git clone https://github.com/DenisDx/aiset_flutter.git packages/aiset_flutter
cp .env.example .env
```

- The aiset-flutter clone is a read-only, git-ignored dependency.
- **Keys** (native platforms): `DASHSCOPE_API_KEY` (Qwen Audio) and
  `BRAVE_API_KEY` (web search/fetch) in `.env` (or the environment; override the
  `.env` path with `AIUI_ENV_FILE`). The Web build holds no secrets — the
  same-origin server/proxy supplies them.
- **Account (server integration)**: when the app has a server origin (the
  `server.endpoint` setting — default `https://aiui.services` — or the Web load
  origin, or `debug.server_base_url` on debug builds), a start
  screen appears once if no recovery key is stored: create a new 12-word
  recovery key or enter an existing one. You can optionally register the key on
  the server with your e-mail (start screen → New user, or the Account section
  in Settings: register / sign in / show the words / replace them; the
  registration dialog's "enter your recovery key" wording is a link that opens
  the key-entry flow). Every account window also has a **?** help button with a
  short explanation of the recovery key, the registration or the server. The
  **Server settings** section (advanced mode) edits the server address and
  manages the account token — shown only as a masked value with a copy action —
  through register / get-token / refresh-token buttons that follow the account
  state; the same state drives the `server` panel (no key → "create key",
  unregistered key → "register", signed in → the account balance and recent
  ledger, or an explicit error). The 12 words
  are the only secret and are kept in a separate local document, never in the
  exportable configuration. Settings also has a **Danger zone** — "Delete all
  settings on this device": after a confirmation (which lets you view and copy
  the words first) it removes only local device data — the stored recovery key,
  the account session, the task and memory stores — and resets the configuration
  to the first-run skeleton; the start screen then offers a fresh key. The
  aiui_services server this client speaks to is
  still being reworked; until it is reachable, these windows show an explicit
  error instead of account data.
- **Qwen voice**: enable it and set the workspace/region in settings, or via
  `.env`: `AIUI_QWEN_ENABLED=true`, `AIUI_QWEN_WORKSPACE_ID=…`,
  `AIUI_QWEN_REGION=ap-southeast-1`.
- **Recording panel**: the voice chat shows a compact strip with a mic start/stop
  toggle, a model-connection badge with a hang-up/reconnect button, a "Heard:" line for your
  transcribed speech, an instant FFT spectrum and a scrolling ~5 s amplitude waveform.
- **Diagnostics**: `diagnostics.model_events_log` (default off, release-capable) shows a live log
  of every event from the model, plus a per-session usage readout (session seconds). The log has a
  live include/exclude filter (`word`/`+word` include, `-word` exclude, quotes keep spaces,
  case-insensitive), word-wrap and truncation toggles, and a copy-all button.
- **Layout**: `ui.layout.max_width_px` (default 600) + `ui.layout.width_percent` (default 100)
  control the central working-area width (100 = full width; else pixel threshold then percent
  share with a pixel floor). At 100 the message column is uncapped (full width); below 100 it is
  capped at `conversation_max_width` (800) and centered. The recording panel stacks vertically on
  narrow screens (320 px floor, 360 px clean). When the percent branch is active, the central area's
  right edge is draggable to resize it for the session (not persisted). The width share/threshold
  are also editable in the Appearance panel.
- **Settings screen**: three session-level modes, never persisted. **Basic** —
  the Account block, the collapsed "Sound" section (playback/recording device
  selection and a speaker/microphone test), the collapsed "Appearance and language"
  section and an "Advanced settings" button. **Advanced** — adds, in order, "Set mode" (three
  working presets: Offline work, own AI models / Local processing, model on
  the server / All processing on the server; each confirmed in a help popup
  and applied by changing the graph `nodes` and/or the `tools.mcp.use_aiui`
  flag), "AI providers and AI models" (a simplified `providers` editor with
  add-provider templates), "MCP servers" (a "Use MCP from the AIUI server"
  toggle plus a placeholder server list), the Server settings section,
  save/load configuration, the danger zone, a "Switch to simple mode" button
  and an inline "All settings" link. **Full** — the complete settings tree
  editor behind the "All settings" link, entered after a risk-confirmation
  dialog, with the storage id/revision line (selectable/copyable) and
  "Collapse all"/"Expand all" buttons; "Return to simple mode" goes straight
  back to basic. Action buttons are equal-width and every panel has a help
  button; theme/density/language edits apply even on configs without a
  top-level `ui`, and the appearance controls use a responsive 4/2/1-column
  grid. A change to the graph/model (Set mode or a provider model) is applied
  when the Settings screen closes: the voice graph and the workspace are rebuilt
  from the new configuration without restarting the app.
- **Main screen (panels)**: the workspace is a reorderable/hideable panel grid — standard panels
  (fixed height, adaptive width) for recording, turn/total tokens, the server account and the
  server-setup prompt (only while `server.endpoint` is empty), and large height-resizable panels
  for the debug log (top) and the chat (bottom). Panels drag-reorder, hide via `×` and reopen from header
  icons; order/hidden persist in `ui.panels`. Without a configured voice model the same grid
  without the voice panels is the main screen.
- **Qwen model**: `providers.qwen.model` is a free-text field. The PRIMARY model is
  `qwen3.8-omni-flash-realtime` (Qwen-Omni-Realtime, workspace-less endpoint); `qwen-audio-4.0-realtime-preview`
  (Live) is kept as a temporary instance; other well-formed ids are accepted with a non-fatal warning.
  Realtime reports token usage (`response.done.usage`); Live reports session seconds.
- **Settings**: the settings sections share an 840 px form column (they start
  collapsed and open on demand; Account is open by default, and on wide
  screens so are Set mode and the Server section), theme palette roles are
  listed (editable), and "Reset theme" clears nested theme overrides instead
  of pinning defaults.
- **Configuration**: one `aiui.config` document — native `settings.json5` in the
  app-private data dir (`AIUI_CONFIG_FILE` override), Web IndexedDB.

Full build and setup: `docs/build.md`.

## Add a plugin

Plugins are separate git projects under `plugins/`, each with a `plugin.yaml`
manifest and a Dart entry point; `tool/aiui.py` discovers and assembles them at
build time. The demo plugin at `plugins/demo` is a complete, working example.

Full guide: `docs/plugins.md`.

## Debugging against a local server

For local debugging you can point the app at a server on your machine/LAN and inject
secrets without putting them into the build:

- `python3 tool/inject_debug_secrets.py <config.json5>` writes the keys from the
  environment/`.env` into a `debug_secrets` section (it never prints the values).
- `debug.server_base_url` (debug builds only) overrides the same-origin target so the
  web app can talk to a local server on a different port.
- Both are debug-only: release builds ignore them and always strip `debug_secrets` on
  export/import. Secrets never ship in a release APK/web build.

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
- `TEST.md` — how to run the test suites.
- `spec_ui_theme.md` — theme format (colors, typography, platform tags).
- `docs/` — system overview, build guide, plugin guide.
- `plugins/demo` — the demo plugin.
