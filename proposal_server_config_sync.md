# Server-config branch + versioned sync

Status: completed
Approval: user approval 2026-12-10 (versioning refined to server `revision` string + CAS on 2026-12-11; `saved_at` = client "last synced" display time)

## Scope and requirements

Store the configuration we send to the server (the server graph `nodes`, and later `codices` /
`selection` / provider references) in a root key **`server_config`** of the client's AppConfig, and
keep it in sync with the server's per-account config. The server side already stores this in the
**user layer of the `shared` aiset document** (`/api/v1/settings/layered/*`, see `settings.py`).

- The `server_config` object holds the version fields (below) plus the config content.
- A **settings panel in mode 2 (advanced)** edits `server_config`; for now it is an empty/disabled
  placeholder (all controls disabled when not connected to a server).
- **Send**: on saving a change to the `server_config` branch, upload it to the server (when
  connected).
- **Sync**: on first connection and at app start, read the server config, compare versions, and
  overwrite local / upload / ask the user on conflict.

## Versioning (server revision + CAS)

The server already implements optimistic concurrency on `GET`/`PUT /api/v1/config`
(`src/aiui_services/api/config.py`), so the client uses it directly:

- **`revision`** (string) — the server's layer revision (the CAS token). `GET` returns it;
  `PUT` requires `expected_revision` and returns **409 `REVISION_CONFLICT`** on a mismatch
  (someone else wrote since we read). This is the version and the conflict detector.
- **`saved_at`** (int, ms) — the server's `updated_at` (epoch ms) returned by `GET`/`PUT`, stored as
  the authoritative "last saved" time; the client clock is only a fallback when the server reports
  none (an absent user layer). This field is informational, not part of the CAS.

## Sync decision (start / first-connect)

The client keeps the server `revision` and a **dirty** flag (unsynced local edits).

1. `GET /api/v1/config` → `{config, revision: s_rev}`.
2. If not dirty → **adopt** the server config (store `config` + `revision = s_rev`).
3. If dirty:
   - `PUT` with `expected_revision = local.revision`.
   - Success (fast-forward) → store the returned `revision`, clear dirty.
   - **409 `REVISION_CONFLICT`** → both changed → **ask the user**.

The conflict dialog asks in simple terms ("The settings on this device and on the server were both
changed. Which one do you want to keep?" — "Use this device's settings" / "Use the server's
settings"), with a **help button** showing the detail (the two revisions and what each choice does).
"Use this device's settings" re-`PUT`s with `expected_revision = s_rev` (adopting the server's
revision as the new base); "Use the server's settings" adopts the server config and discards local
edits.

## Server API

- `GET /api/v1/config` (bearer) → `{ok, document:"shared", config, revision, etag}` — the user layer.
- `PUT /api/v1/config` (bearer) → body `{config, expected_revision}`; validates + strips unknown
  keys, stores the user layer; returns `{ok, document, revision, etag}`; `409` on revision conflict,
  `428` when `expected_revision` is missing, `422` on validation, `401` on bad token. See
  `src/aiui_services/api/config.py`.

## Implementation plan

- [x] Add the `server_config` branch to the AppConfig descriptor (free-form `any` node with
      `revision`/`saved_at` known fields + a persisted `dirty` flag), and runtime accessors.
- [x] Add a server-config read/write client (`GET`/`PUT /api/v1/config` with revision CAS)
      alongside `aiui_server_client.dart`.
- [x] Sync logic: adopt / fast-forward upload / conflict-on-409 (never auto-resolved).
- [x] Settings panel (advanced mode) for `server_config` — empty/disabled placeholder for now.
- [x] Save hook: `ServerConfigSync.save(content)` marks dirty and uploads; adopt/upload store the
      server `revision` + clear dirty.
- [x] l10n (5 locales) + tests (sync outcomes, client 409 mapping, conflict dialog, shell wiring).

Results (2026-12-11): implemented (T53 + T54 shell conflict wiring); 951/951 tests, analyze clean,
web build OK. `ServerConfigSync` exposes `pendingConflict` (ChangeNotifier); the shell shows
`ServerConfigConflictDialog` once per conflict and resolves via `useDevice`/`useServer`. Remaining:
the panel editor is still a disabled placeholder (future UI), and live interop is a manual step.

## Acceptance and verification

- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
- Version-comparison matrix tested for all four outcomes; conflict dialog shows the help detail.
- (Live interop with the running server is a separate manual step.)
