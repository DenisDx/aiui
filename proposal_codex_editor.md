# Codex editor rework — local + server, id/description, markdown

Status: approved
Approval: owner "пора привести в порядок план редактирования кодексов" (2026-12-13)

## Scope and requirements

Rework the codex editor into a proper editor over the REAL codex stores, with a
local/server toggle and a richer edit dialog.

### Data model
- **Local** (client config): `codices.default_id` + `codices.definitions[]` entries
  become `{id, description, instructions, enabled}` — `description` replaces
  `title`, `id` is editable.
- **Server** (`server_config` branch): `codices.<id>` = `{version, description,
  system_instructions}` and `selection.codex_id`. ID is the map key (editable =
  re-key). `description`/`system_instructions` already exist server-side.

### Behavior
- A toggle at the top: **Local / Server** codexes. Default on every open follows
  the working mode: server graph → Server, otherwise → Local.
- In Server mode, on every open, re-read the config from the server and overwrite
  the local copy when it differs (reuse the existing `ServerConfigSync`/`sync`).
- IDs: default to numbers; on create, take the largest existing numeric id + 1
  (both local and server). Reject a duplicate id.
- `description` is the display name (short). The body is the codex text.
- Default codex: a **dropdown** (not radio), sorted by id, each row showing the
  id + the start of the description (no wraps). In Server mode there is a
  "server default codex" entry that writes `selection.codex_id = "assistant_default"`.
  In Local mode the default writes `codices.default_id`.

### Edit dialog
- Fields: id, description, body (large, especially on small screens).
- Body: basic markdown toolbar (bold/italic/heading/list/code) and highlighting
  via a lightweight package (research and pick one; prefer small/no heavy deps).
  Buttons: copy, paste, "from file…" for the body.

### Help + docs
- A help button (question mark in the header) with a short explanation of what
  codexes are, that description/id are for the user, the body goes to the model,
  markdown is allowed, and the model can switch codexes mid-conversation.
- Briefly document the codex editing in `SPEC_.md`.

## Implementation plan

- [x] Local schema: `codices.definitions[]` → `{id, description, instructions, enabled}`; migrate `title`.
- [x] Codex editor screen with local/server toggle + server sync on open.
- [x] List + dropdown default (sorted by id, id + description preview), duplicate-id check, id auto-numbering.
- [x] Edit dialog (id, description, markdown body + toolbar + highlight + copy/paste/from-file).
- [x] Help button + l10n ×5 + `flutter gen-l10n`.
- [x] `SPEC_.md` note; tests.

## Acceptance and verification
- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
