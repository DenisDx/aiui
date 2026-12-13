# Server configuration UI — MCP servers editing, upload, reset

Status: completed
Approval: owner "теперь мы можем перейти к UI для серверной конфигурации…" (2026-12-13)

## Scope and requirements

Give the user a first, editable view of the per-account server config
(`/api/v1/config`, spec `spec_user_config.md` §8): load it into the local copy,
edit the **external MCP servers** list, upload with a server round-trip, and
reset to default.

- Merge the existing "Server settings" (address + account actions) section with
  the "Server configuration" placeholder into ONE "Server configuration" section
  shown in **every** mode (basic included).
- A collapsible subsection "External MCP servers" edits `server_config.mcp.servers`
  (array). One row per server: **address** (full URL) + **token** + remove.
  Add/remove rows; nothing is written until "Upload settings to server".
- "Upload settings to server" = save: PUT the full config content with the edited
  servers, then GET the stored config back and replace the local copy so the
  server's normalization/secret-masking is immediately visible.
- "Reset server config to default" = DELETE the user layer, then GET the fresh
  default template and replace the local copy.

### Server schema change (owner decision 2026-12-13)
`mcp.servers[]` becomes `{ name, address, key, enabled, functions, timeout }` where
**`address` is a single full URL** `scheme://host[:port][/path]` (e.g.
`https://search.example.com:8443/mcp`); the separate `port` field is removed.
`timeout` is an optional integer (per-server request timeout in seconds; empty →
omit, server default applies). The owner updates `aiui_services`
(`spec_user_config.md` §5 already documents it; the descriptor + `config.py` are
still pending); this proposal only adjusts the **client**. The client validates
`address` (http/https URL with host) on input and sends `timeout` only when a
positive integer is entered.

## Implementation plan

- [x] Server client: `AiuiServerClient.deleteServerConfig()` (DELETE
      `/api/v1/config` → `ServerConfigWrite`).
- [x] `ServerConfigSync.saveAndRefresh(content)`: PUT then GET then adopt the
      server-returned config (CAS; 409 → conflict).
- [x] `ServerConfigSync.reset()`: DELETE then GET then adopt the fresh default.
- [x] Merge `_ServerSettingsPanel` + `_ServerConfigPanel` into one always-visible
      `_ServerPanel`; plumb `ServerConfigSync` from the shell through
      `SettingsScreen`/`_CompactSettingsBody`.
- [x] MCP list editor + upload/reset buttons; local drafts (`name` derived from the
      URL hostname for new servers, preserved for existing ones; `address` = full
      URL; token mask `...` round-trips; `enabled`/`functions` preserved).
- [x] l10n (en + ru + zh + zh-Hans + yue) + `flutter gen-l10n`.
- [x] Tests: extend `server_config_client_test`, `server_config_sync_test`;
      rewrite `settings_server_config_panel_test`; update
      `settings_modes_test`/`server_settings_section_test` if they assert the
      old mode gating.

## Acceptance and verification

- Basic mode shows the merged "Server configuration" section (address + account +
  MCP list + upload/reset).
- Add/remove MCP rows; upload sends the full content and then reflects the
  server response (masked token shows `...`).
- Reset deletes and reloads the default config.
- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
