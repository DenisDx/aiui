# Config sync: server config as the single source of truth for server voices + cross-device config

Status: completed
Approval: user instruction 2026-12-20 (design discussed across several turns; recorded as an
approved amendment in `SPEC_.md`).

## Scope and requirements

Two independent syncs must work clearly and quietly across multiple devices, with no manual
"save" buttons after the first explicit save, and must degrade gracefully when there is no server
or a temporary network failure.

1. **Server config** (`server_config` branch, the graph document) — already versioned with the
   server's CAS `revision` via `ServerConfigSync`. It holds the authoritative **list of speakers**:
   `voice_recognition.speakers.<speaker_id> = {name, embeddings?}`. The server reads the list from the
   config and never lists `/api/v1/assets` to find voices.
2. **General config** (the whole client config, stored as an encrypted file at
   `/api/v1/files/app_settings`) — synchronized by comparing a content hash and the **server**
   `updated_at` (not local clocks).

### Voice storage (the rework)

- The server config holds the authoritative **list**: `voice_recognition.speakers.<id> = {name,
  embeddings?}`. `name` is the display name; `embeddings` (optional) is inline vectors.
- The embedding **vectors** go to the asset store (recommended) at `/api/v1/assets/speakers.<id>`
  (JSON `{name, embeddings}`), or inline in the config entry. The client uses the recommended path:
  upload vectors to the asset store and write a `{name}` entry to the config list.
- `storage` (`server`/`local`/`both`) is a client-side concept in `diarization.voices`; it is not part
  of the server config list.
- Every voice mutation (add / rename / storage change / add sample / erase / delete) updates the
  config list through `ServerConfigSync` and the asset-store vectors.

### General-config comparison (replaces revision+timestamp)

The client stores, **outside the config**, `{saved_hash, saved_updated_at}` — the hash of the bytes
it last wrote/read and the server `updated_at` it last saw. `config_stored` is an in-memory flag:
`false` at startup, set `true` after the first successful upload or download. Decision:

- server unreachable / no token → nothing;
- no file (404) → nothing (do not create a copy until the user saves once);
- `!local_dirty && !server_newer` → nothing;
- `!local_dirty && server_newer` → silently adopt the server copy;
- `local_dirty && !server_newer` → push only when `config_stored` (else stay local, no popup);
- `local_dirty && server_newer` → true conflict → one popup ("another device changed this
  configuration") with "take from server" / "replace the server copy"; closing with X = take the
  server copy.

`local_dirty = hash(current local config) != saved_hash`; `server_newer = server.updated_at >
saved_updated_at`.

### When sync runs

- Always on opening a server-facing screen (settings, voices, codex editor, server devices …).
- A background throttle (`sync.check_interval_ms`, default 1 hour) applies only to background
  re-checks, not to explicit screen opens.
- The "last checked" timestamp is stored outside the config.

### Auto-save

- Voice mutations save `server_config` immediately (debounced ~ a few seconds), and the general
  config too when `config_stored` is true.

### Deletion propagation

- Deleting a voice on one device removes it from `server_config` and, via sync, from the other
  devices' `diarization.voices` (no more add-only ghost voices).

### Token

- The token protocol gains an optional `force_recreate` (server side); the client simply reuses its
  existing token instead of re-issuing it on every start.

## Implementation plan

- [x] **P1 — authoritative speaker list in `server_config`.** The config holds
  `voice_recognition.speakers.<id> = {name, embeddings?}`; `_syncServerVoices` reads the list from the
  config. Vectors stay in the asset store (recommended): `_uploadServerCopy` uploads
  `speakers.<id>` and writes `{name}` to the config list; `_deleteServerCopy` removes the entry and
  deletes the asset.
- [x] **P2 — general config sync by hash+updated_at.** Store `{saved_hash, saved_updated_at}`
  outside the config; add `config_stored`; implement the decision table and the conflict popup.
- [x] **P3 — orchestrator + auto-save + throttle + deletion.** One "sync on screen open" entry
  point (server config + general config + voices), debounced auto-save, background throttle, and
  deletion propagation.
- [x] **P4 — token reuse.** Verify the client does not force re-issue the account token; add the
  optional `force_recreate` proof field (default `false`).

## Acceptance and verification

- Adding a voice (or sample) on device A makes it appear on device B after opening the voices
  screen, without any manual save and without popups (when no concurrent edit happened).
- A concurrent edit on two devices produces exactly one conflict popup; "take from server" and
  "replace server" both work; closing with X takes the server copy.
- No server configured, or server unreachable, causes no errors and no popups; the app keeps working
  locally.
- Deleting a voice propagates to other devices.
- `server_config.voice_recognition.speakers` matches `diarization.voices` for `server`/`both`
  voices after every mutation.
- Existing tests (speaker screen, settings store/restore, `ServerConfigSync`) keep passing; new
  tests cover the decision table, conflict popup, auto-save debounce, and deletion propagation.

## Notes

- The **server** must be updated in parallel (user-owned): descriptor
  `voice_recognition.speakers` + the resolver reading voices from the config instead of the asset
  store. Until then the client writes the field but the server still lists the asset store.
