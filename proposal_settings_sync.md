# Server settings sync — store/restore, terminology, account UX

Status: approved
Approval: owner "еще нужно сделать загрузку конфига на сервер и чтение конфига с сервера" + "высоту ресайзнутых панелей тоже хранить" (2026-12-13)

## Scope and requirements

### A. Terminology (server config panel)
1. "Upload settings to server" → **"Update server settings"**.
2. "Reset server config to default" → **"Reset server settings to default"**.
(Unify on "settings"; no more "config" in these labels.)

### B. Store/restore the whole client config on the server
- Add, at the very bottom (before "Advanced settings"), two actions:
  - **"Store settings on server"** — hint: ALL settings are saved to the server and
    can be loaded later.
  - **"Restore settings from server"** — warning: current settings will be replaced
    by those previously saved on the server.
- Backend: the per-account encrypted file store (`/api/v1/files`, `docs/aiui_client_api.md` §4.5).
  `PUT /api/v1/files/{key} {source (base64), expected_revision}`; `GET /api/v1/files/{key}`;
  a fixed key (e.g. `app_settings`). Client adds `AiuiServerClient` methods for
  list/get/put files and uses them to store/restore the serialized `AppConfig`.

### C. Auto-offer to restore after sign-in
- After a successful sign-in (recovery key → recognized account), check whether the
  server has stored settings (GET the file; `FILE_EMPTY` = none). Only if present,
  show a popup offering to load them; on accept, replace current settings without a
  further warning (the popup already implies the replacement).

### D. Account tab collapsed in every mode
- The Account section in Settings starts collapsed in **all** modes (previously
  always-open in basic mode).

### E. Persist resized large-panel heights
- Store the user-resized height of the top/bottom large panels in the config
  (e.g. `ui.panels.top_height` / `ui.panels.bottom_height`) and restore them, so a
  manual resize survives a reload (currently `PanelHost._topHeight/_bottomHeight`
  are ephemeral state).

## Implementation plan
- [x] Rename the two server-config panel labels (l10n ×5).
- [x] `AiuiServerClient` file-store methods + models.
- [x] "Store settings on server" / "Restore settings from server" buttons + wiring.
- [x] Post-sign-in auto-offer popup (only when settings exist on the server).
- [x] Account section collapsed in all modes.
- [x] Persist large-panel heights (`ui.panels.top_height`/`bottom_height`).
- [x] l10n ×5 + `flutter gen-l10n`; tests.

## Acceptance and verification
- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
