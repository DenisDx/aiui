# Bug report: "Model connection failed" in server-full mode (server-side SQLite lock)

Status: draft
Approval: (pending)

## Summary

In "All processing on the server" (`server_full`) mode the voice panel shows
**"Model connection failed"** and no audio reaches the model. The client is not
the cause: the app connects to the server correctly, but the server refuses the
`/ws/v1/graph` session with **`STORAGE_ERROR: Account storage is unavailable`**
and closes with code `1008`. The underlying cause is a **stuck SQLite write
transaction on the server**: the database is locked for >5 s, so account
resolution (which writes the token's last-seen timestamp) fails and every
authenticated endpoint starts returning `INTERNAL_ERROR`.

This is **not** a DNS / model-reachability problem (an earlier hypothesis that
has been ruled out): the DashScope model is reachable — the `qwen_live_sound_llm`
node connects successfully, and the Xiaozhi interface keeps working.

## Reproduction

1. Open the app, switch to "All processing on the server" (`server_full`).
2. Start talking. The `aiui_graph` node opens a WebSocket to `/ws/v1/graph`.
3. The server waits ~5 s (its SQLite `busy_timeout`) and then refuses the
   upgrade:

   ```json
   {"ok": false, "error": {"code": "STORAGE_ERROR",
                            "message": "Account storage is unavailable.",
                            "details": {"info": "/info"}}}
   ```

   followed by a close frame `1008 reason="STORAGE_ERROR"`.
4. The client surfaces the refusal as a fatal `session.error`, the connection
   badge flips to the error state, and the UI shows "Model connection failed".

Verified 2026-12-13 with a raw WebSocket probe against
`ws://192.168.1.111:28083/ws/v1/graph` (subprotocols `aiui.v1` +
`aiui.auth.<base64url key>`): three consecutive attempts all returned the
`STORAGE_ERROR` refusal after ~5 s.

## Root cause (server-side)

The `aiui_services` SQLite database (`dev.db`) is stuck with a write lock held
by a transaction that never commits/releases. Evidence:

- `BEGIN IMMEDIATE` on `dev.db` fails with `OperationalError: database is locked`.
- `dev.db-wal` is ~4.1 MB and does not shrink (a checkpoint is stuck behind the
  held lock).
- `GET /api/v1/account` and `GET /api/v1/config` both return
  `{"ok": false, "error": {"code": "INTERNAL_ERROR", "message": "Unexpected server failure"}}`.
- The graph endpoint refuses with `STORAGE_ERROR` (close `1008`).
- `system.log` shows `sqlite3.OperationalError: database is locked` from the
  mail job worker (`mail/outbox.py` → `scrub_terminal_payloads`), retrying every
  ~10 s and escalating: ~3/hour baseline → **157 occurrences in the 04:00 UTC
  hour on 2026-12-13**.

The stuck writer blocks every other write, which cascades: account/token
resolution (a write) fails → graph sessions are refused → usage recording and
the mail worker fail and keep retrying, keeping the lock contended.

### What it is not

- **Not DNS.** The DashScope model endpoint
  (`wss://ws-mkhzdg7t1otxbp7x.ap-southeast-1.maas.aliyuncs.com/...`) resolves
  from the container, `qwen node connect` succeeds in the log, and Xiaozhi works.
- **Not the client.** The client connects, sends audio correctly (the AU codec
  and 48 kHz mono PCM16 are accepted), and only reports the state the server
  reports to it. The "Model connection failed" badge is the generic error-state
  label, not a description of the actual failure.

## Affected scope

- Server: `aiui_services` (`/ws/v1/graph`, account/config endpoints, mail worker,
  usage recording) while the lock is held.
- Client: no code defect. Only a UX nit — the badge shows "Model connection
  failed" even though the model is fine and the real problem is server storage.

## Recommended fix / next steps

1. **Immediate (server):** restart the `aiui-services` process to release the
   stuck transaction, then confirm `BEGIN IMMEDIATE` succeeds and the WAL
   checkpoints.
2. **Root (server):** find the code path that opens a write transaction and
   `await`s without committing/rolling back, leaving the write lock held. The
   `Database.session()` async context manager is the prime suspect (a caller that
   performs a write and then yields the event loop while the transaction is
   still open).
3. **Hardening (server):** ensure every write session commits or rolls back
   promptly and never `await`s a network call while holding the write lock;
   consider a longer `busy_timeout` only as a stopgap, not a fix.
4. **Client UX (optional):** surface the server's actual refusal (`STORAGE_ERROR`
   / "Account storage is unavailable") next to the badge instead of only the
   generic "Model connection failed".

## Acceptance

- `BEGIN IMMEDIATE` on `dev.db` succeeds and the WAL checkpoints after the fix.
- `/ws/v1/graph` returns `session.started` + `session.ready` again and a full
  voice round-trip works.
- No new "database is locked" errors in `system.log`.
