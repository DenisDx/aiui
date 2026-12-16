# Adding a plugin

A plugin is a **compile-time** extension of aiui: a separate git project
cloned into `plugins/`. At build time `tool/aiui.py` discovers
`plugins/*/plugin.yaml`, validates every manifest, generates the root
`pubspec.yaml` and `lib/generated/plugins.g.dart`, and at app start the
bootstrap registers the generated plugins in a deterministic order. Nothing
is loaded at runtime, and `git pull` of aiui never touches the `plugins/`
folder.

The mechanism and the extension points are specified in
[`SPEC.md`](../SPEC.md) (section 11; the demo plugin in section 12); the SDK
contracts live in [`packages/aiui_sdk`](../packages/aiui_sdk). Build
commands: [build.md](build.md); the system overview:
[system.md](system.md).

## The plugin project

```
plugins/myplugin/
├── plugin.yaml        # manifest (see below)
├── pubspec.yaml       # a normal Dart/Flutter package
└── lib/myplugin.dart  # entrypoint exporting the factory
```

### The manifest — `plugin.yaml`

```yaml
id: myplugin              # unique, Dart-style identifier
api_version: 1            # the only SDK version supported today
entrypoint: myplugin.dart # relative to the plugin lib/, ends with .dart
factory: createPlugin     # exported top-level function returning AiuiPlugin
requires: []              # ids of plugins that must be assembled first
```

Invalid manifests fail the build with a clear error. Enforced rules:
unique ids and package names; `api_version` must be the integer `1`; the
entrypoint is a plain relative path under `lib/` (no backslashes, no URI
metacharacters); the factory must be a public, non-reserved Dart
identifier; `requires` must be acyclic. The assembly order is topological
by `requires`, then alphabetical by id, and that order is the tie-breaker
for equal priorities.

### The package — `pubspec.yaml`

```yaml
name: myplugin_package   # unique, lowercase
description: My aiui plugin.
publish_to: none

environment:
  sdk: ^3.14.0

dependencies:
  flutter:
    sdk: flutter
  aiui_sdk:
    path: ../../packages/aiui_sdk
```

### The plugin class

```dart
import 'package:aiui_sdk/aiui_sdk.dart';

AiuiPlugin createPlugin() => MyPlugin();

final class MyPlugin implements AiuiPlugin {
  @override
  String get id => 'myplugin';          // must match plugin.yaml

  @override
  void register(AiuiRegistry registry) {
    // Declare hooks, tools, settings, screens, themes, localizations…
    // Synchronous, exactly once, before the registry is frozen.
  }

  @override
  Future<void> start(AiuiContext context) async {
    // After every plugin has registered; services are available here.
  }

  @override
  Future<void> dispose() async {
    // On shutdown, in reverse order.
  }
}
```

A plugin imports only `aiui_sdk` (and Flutter) — never aiui application
sources.

## Extension points

Hooks are typed and chainable: a hook receives an immutable input with
`copyWith` and a `next` function, so it can observe, modify the input or
the result, or replace the behaviour by not calling `next`.

| Point | Purpose |
| --- | --- |
| `context.build` | Final assembly of the initial model request. |
| `context.update` | Context update — reserved in Stage 1. |
| `tool.beforeCall` | Modify or block a tool call before execution. |
| `tool.afterCall` | Modify a tool result. |
| `event.route` | Pre-process events before delivery. |
| `session.start` / `session.end` | Session lifecycle. |
| `ui.theme` | Programmatic change of design tokens; applied last. |

A failing or timed-out hook (default 5 s) is reported with the plugin id,
skipped, and the chain continues — one plugin cannot break the app.

Registry registrations (`registry.…`): `overrideService` (replace
`ContextBuilder`, `Router`, `ToolRegistry`, `MemoryStore`, `TaskStore`,
`ThemeProvider`, …; the factory receives the next-lower `base`),
`overrideWidget` (UI slots), `registerNode`, `registerTool`,
`registerSettings` (a branch in the one configuration), `registerScreen` +
`addMenuItem`, `registerTheme` (a selectable preset), `registerLocalization`
(namespaced ARB strings), `registerEventHandler`, `registerProvider`,
`registerCodex`. A higher priority means "outer" (runs earlier); the core
implementation is always innermost.

Every tool can be disabled by the user (`tools.<name>.enabled`), and tools
with side effects require an explicit confirmation before they run — pick
your tool's `mode` (`request`, `execute`, `task`) accordingly.

## The worked example: `plugins/demo`

The demo plugin is part of the aiui delivery — unlike external plugin
clones it is tracked in the repository — and it exercises every extension
point. Its sources are the reference for each piece:

- [`plugin.yaml`](../plugins/demo/plugin.yaml) — the minimal manifest:
  `id: demo`, `entrypoint: demo.dart`, `factory: createDemoPlugin`.
- [`lib/demo.dart`](../plugins/demo/lib/demo.dart) — the entrypoint:
  exports the factory and the plugin's public pieces.
- [`lib/src/demo_plugin.dart`](../plugins/demo/lib/src/demo_plugin.dart) —
  `DemoPlugin.register()` in one place: the `context.build` hook (replaces
  only the codex via `copyWith` and calls `next`, so the standard builder
  still adds tools and memory), the settings branch, the
  `get_current_time` tool, a menu item plus a codices screen, the "Demo"
  theme preset plus the `ui.theme` hook (adjusts one accent token), and the
  ARB bundles.
- [`lib/src/demo_settings.dart`](../plugins/demo/lib/src/demo_settings.dart)
  — `SettingsContribution` for the branch `plugins.demo.settings`:
  descriptor fragments, mounts and defaults.
- [`lib/src/demo_screen.dart`](../plugins/demo/lib/src/demo_screen.dart) —
  the codices editor screen: add, edit and delete codices, choose the
  active one, all applied through the one configuration pipeline.
- [`lib/src/current_time_tool.dart`](../plugins/demo/lib/src/current_time_tool.dart)
  — a `request`-mode tool: declaration schema and handler, with an
  injectable clock for deterministic tests.
- [`lib/src/demo_l10n.dart`](../plugins/demo/lib/src/demo_l10n.dart) —
  namespaced ARB bundles (en/ru/zh-Hans/yue).

The plugin's features follow its own settings branch
(`plugins.demo.settings.enabled`); the host-level on/off switch is
`plugins.demo.enabled`, applied at startup. The demo acceptance criteria
(DEMO-01…08) are in `SPEC.md` §12.5.

## Built-in skills plugin: `plugins/skills`

The `skills` plugin is the other tracked built-in plugin. It adds a "Skills"
menu item and a skills screen (server/client toggle, list and a markdown
editor, mirroring the codex screen but without a default-skill selector) for
managing per-account skills through the server REST API
(`/api/v1/skills`, see `spec_skills.md` in the server repository). It uses the
`ServerAccess` SDK service for authenticated JSON requests. Stage 1 implements
the server skills editor only; the `call_skill` tool and the context-builder
injection are deferred.

## Assembling

```sh
python3 tool/aiui.py sync     # validate manifests, generate, pub get
python3 tool/aiui.py run -d chrome
python3 tool/aiui.py build web
```

To add your plugin, clone it into `plugins/myplugin` and run `sync` (or
`run`/`build`, which synchronise first). To remove it, delete the folder
and sync again. External plugins are git-ignored, separate projects — the
aiui repository ships none itself, with the `demo` and `skills` plugins as the
tracked exceptions.

### Disabling plugins

To temporarily disable a plugin without deleting its folder, list its
manifest `id` (one per line) in `plugins/.aiuiignore`:

```
# Local, untracked: keep this file out of version control.
myplugin
other_plugin
```

Blank lines and `#` comments are ignored and surrounding whitespace is
trimmed. The file lives locally in `plugins/` and is untracked (the
`plugins/*` ignore rule covers it); a missing file changes nothing. A
disabled plugin is treated as absent for ordering and `requires` checks, so
disabling a plugin that another plugin `requires` fails the build with the
existing "requires unknown plugin" error. Run `sync` (or `run`/`build`)
after editing the file.
