# MCP server status panel on the main screen

Status: approved
Approval: owner "давайте добавим новую панель на главном экране — со списком MCP серверов и их состоянием" (2026-12-13)

## Scope and requirements

Add a standard panel to the main voice workspace that lists the account's MCP
sources and their connection state, refreshed when the session connects.

- Data: `GET /api/v1/mcp/status` (server `SPEC_.md` "MCP server status endpoint",
  already implemented in `aiui_services/api/mcp_status.py`). Response `servers[]`
  entries are `{name, label, address, status, error}` with `status` ∈
  `connected|failed|disabled|unconfigured|unknown` and `error` `null` or
  `{code, message, status?}`.
- Sources: `internal` (built-in tools, always connected), one per user MCP server
  (`name`+`address`), and `xiaozhi` (device tools).
- Panel renders every source except `disabled` and `unconfigured`.
- Status: `connected` → green check; `failed`/`unknown` → red cross (compact).
- Names: for user servers show the `address` with the URL scheme stripped and
  ellipsized; for `internal`/`xiaozhi` show the `label`.
- Long list scrolls vertically.
- On `failed`, a small "details" button opens a dialog with the server's `error`
  (`code`, `message`, `status`).
- Refresh on session connect (`connectionChanges` emits `connected`) plus one
  short delayed re-fetch so the server's context-build probe result is picked up.

### Owner follow-up (2026-12-13)
Also list the client's **local** MCP servers (`tools.mcp.servers[]`, `enabled &&
approved`) with their live discovery status (green/red from `McpToolProvider`
`connectedServers`/`unavailableServers`), distinguished from server sources by a
small per-row `local`/`server` badge.

## Implementation plan

- [x] `AiuiServerClient.fetchMcpStatus()` + client models `McpSourceStatus`/`McpSourceError` in `server_models.dart`.
- [x] `McpStatusController` (ChangeNotifier) with lazy `resolveOrigin`/`resolveApiToken`, `refresh()`, `visibleSources` filter.
- [x] `McpStatusPanel` widget (scroll, truncation, scheme strip, green/red icons, details dialog).
- [x] Register the panel (new `AiuiPanelIds.mcp`), plumb `McpStatusController` via bootstrap → runtime → shell → voice page.
- [x] Refresh on connection via `connectionChanges`.
- [x] l10n ×5 + `flutter gen-l10n`.
- [x] Tests (client parse, controller filter, panel widget).

## Acceptance and verification

- Panel shows connected (green) / failed (red + details) / unknown (red) sources,
  hiding disabled/unconfigured; names scheme-stripped and ellipsized; vertical
  scroll; details dialog shows code/message/status.
- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
