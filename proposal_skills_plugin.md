# Skills plugin (server skills editor, stage 1)

Status: completed
Approval: user request 2026-12-16 ("Давайте сделаем новый плагин… На первом этапе делаем только редактор серверных скиллов")

## Scope and requirements

A new build-time plugin `skills`, part of the main repository (tracked in git like
the demo plugin), that manages a list of **skills** (reusable instruction files).
Skills are text/markdown files; in server mode they live on the server
(`/workspace/aiui_services/spec_skills.md`). The editor is a plugin.

Stage 1 = **server skills editor only**:
- Main-menu item "Skills" → a skills screen mirroring the codex screen:
  server/client toggle, a list of skills, and the same md editor — but **no
  default-skill selector** (meaningless for skills).
- Server skills are listed/added/edited/deleted through the server REST API.
- Client (local) skills, the `call_skill` tool hook and the context-builder hook
  are **deferred** (later stages; the toggle may be present but client skills are
  not editable yet).

Encapsulation: the plugin is a normal build-time plugin (disable/enable via
`plugins.skills.enabled` and `plugins/.aiuiignore`), importing only `aiui_sdk`.

## Architectural gap and decision

Plugins import only `aiui_sdk` (structurally: the app depends on the plugin, so
the plugin cannot import application sources). The SDK has no server/HTTP
abstraction, so a plugin cannot reach `/api/v1/skills` today. Decision: add a
**`ServerAccess` service to the SDK**, registered by the app, that exposes the
resolved server origin, the current account token, and a generic authenticated
JSON request.

## Design

### 1. SDK (`packages/aiui_sdk`)
Add to `contracts.dart` (and export):

```dart
/// Authenticated server access for plugins (origin + token + JSON requests).
abstract interface class ServerAccess {
  Uri? get origin;
  String? Function() get tokenProvider;
  Future<ServerJsonResponse> sendJson(String method, String path, {Map<String, Object?>? body});
}

final class ServerJsonResponse {
  const ServerJsonResponse({required this.statusCode, required this.body});
  final int statusCode;
  final Map<String, Object?> body; // decoded JSON object
}

final class ServerAccessException implements Exception {
  const ServerAccessException(this.code, this.message, {this.statusCode});
  final String code;       // e.g. 'SKILL_NOT_FOUND', 'UNAUTHORIZED', 'network_error'
  final String message;
  final int? statusCode;
}
```

`sendJson` authenticates with `tokenProvider()` (Bearer), decodes the
`{ok:true,…}/{ok:false,code,message}` envelope, returns the body on success and
throws `ServerAccessException` on error (401/4xx/5xx/transport). A missing
origin/token fails fast with a clear error.

### 2. App (`lib/app/bootstrap.dart`)
`registry.registerStandardService<ServerAccess>(...)` implemented as a thin
adapter over the existing `HttpClientPort` + resolved origin + account-session
token (reuse the `AiuiServerClient` envelope logic or a shared helper).

### 3. Skills plugin (`plugins/skills/`, tracked)
- `plugin.yaml` (`id: skills`, `api_version: 1`, `entrypoint: skills.dart`,
  `factory: createSkillsPlugin`, `requires: []`).
- `lib/skills.dart` — entrypoint (exports).
- `lib/src/skills_plugin.dart` — `SkillsPlugin`: `register` adds
  `MenuItem(id: 'skills.menu', labelKey: 'skills.menuTitle', route: 'skills', …)`
  + `registerScreen('skills', …)` + `registerLocalization`; `start` resolves
  `ServerAccess`.
- `lib/src/skills_screen.dart` — the screen (content, not a `Scaffold`; the shell
  wraps it): server/client toggle, list, add/edit/delete; server skills via the
  REST client; no default selector.
- `lib/src/skills_client.dart` — `SkillsClient` over `ServerAccess`:
  `list()`, `get(id)`, `put(id, description, text)`, `delete(id)` mapping to
  `GET/PUT/DELETE /api/v1/skills[/{id}]` with `skill_id` `^[a-z0-9_]{1,100}$`.
- `lib/src/skills_edit_dialog.dart` — the md editor (id + description + body with
  `MarkdownToolbar` + preview via `flutter_markdown_plus`), mirroring
  `CodexEditDialog` but no enabled/default fields.
- `lib/src/skills_l10n.dart` — namespaced ARB bundles (en/ru/zh/zh-Hans/yue).

### 4. `.gitignore`
Add `!/plugins/skills/` under the existing `/plugins/*` rule, beside
`!/plugins/demo/`.

## Acceptance and verification
- `python3 tool/aiui.py sync` discovers both `demo` and `skills`.
- The Skills screen lists server skills, and add/edit/delete round-trip against a
  fake `ServerAccess` (no live server).
- `flutter analyze` clean; focused widget tests for the screen/client/dialog;
  `flutter build web --debug` succeeds.
- Disabling via `plugins/.aiuiignore` (id `skills`) removes the menu item/screen.

Verified (2026-12-16):
- `python3 tool/aiui.py sync`: `2 plugin(s) discovered` (demo, skills); generated
  `pubspec.yaml`/`plugins.g.dart` include `skills_package`; `flutter pub get` OK.
- SDK tests (`packages/aiui_sdk`, `dart test`): 113 pass (incl. ServerAccess contracts).
- Plugin tests (`flutter test plugins/skills/test` from the root harness): 13 pass
  (plugin registration, client, screen list/add/edit/delete/unavailable/errors, dialog).
- Root adapter test `test/server_access_test.dart`: 3 pass.
- `flutter analyze` clean; `python3 test/aiui_test.py` 32 OK; `flutter build web --debug` OK.
- Deviations: skill id is read-only when editing an existing skill (the REST API has no
  rename; a new id would create a second skill); the from-file button takes an optional
  injected picker (no platform file picker is bundled into the plugin).
