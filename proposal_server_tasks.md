# Server tasks for aiui — Xiaozhi device management

Status: implemented (T56, 2026-12-11)
Approval: user instruction 2026-12-11 ("start implementing proposal_server_tasks.md")

## Purpose

The aiui app gains a **"Server"** menu (in the main navigation, labelled "Server"
or "Функции сервера") that manages the Xiaozhi voice devices bound to the current
account. The devices themselves are ordinary ESP32 speakers; the aiui app is only
their control panel (list, authorize, remove). The server-side feature is specified
in `proposal_xiaozhi.md`.

## Protocol the aiui app uses (server contract)

All calls use the existing universal credential — `Authorization: Bearer <API key>`
(no new auth scheme) — against `https://<server>`.

### 1. Authorize / bind a device

```
POST /api/v1/xiaozhi/bind
{"mac": "02:00:00:00:00:01"}
```

- `200` `{ "ok": true, "device_id": "<service id>", "mac": "02:00:00:00:00:01" }`
  — the pending device was linked to the caller's account and its token issued.
- `404` error `DEVICE_NOT_FOUND` — the MAC is **not pending**: either the device
  never contacted the server, or it is already bound to another account. The app
  shows a single message "no request from this device" in both cases (no
  enumeration of other people's devices).

The device must have contacted the server at least once (its first `POST
/xiaozhi/ota/`) before it can be authorized — otherwise the MAC is unknown.

### 2. List bound devices

```
GET /api/v1/xiaozhi/devices
```

- `200` `{ "ok": true, "devices": [ {"mac": "02:00:00:00:00:01", "client_id": "...", "last_seen_at": "..." } ] }`
  — the caller's bound devices, newest first. `last_seen_at` is the device's last
  contact time (ISO-8601) and may be `null`.

### 3. Remove a device

```
DELETE /api/v1/xiaozhi/devices/{mac}
```

- `200` `{ "ok": true }` — the binding is removed and the device token invalidated.
- `404` `DEVICE_NOT_FOUND` — not the caller's device (or unknown).

## UI tasks

1. **"Server" menu item** — add to the main navigation (label "Server" or
   "Функции сервера"). For now it holds exactly two entries:
   - **"Connected Xiaozhi devices"** (Подключенные xiaozhi устройства).
   - **"Authorize Xiaozhi device…"** (Авторизация xiaozhi устройства…).

2. **Authorize device** — opening the second entry shows a popup with a single
   text field for the **MAC** (format `xx:xx:xx:xx:xx:xx`). On submit the app
   calls `POST /api/v1/xiaozhi/bind` with the MAC. On `200` show success and
   refresh the device list; on `404` show "no request from this device" (the
   device has not contacted the server or is bound to another account).

3. **Connected devices** — opening the first entry shows the list from
   `GET /api/v1/xiaozhi/devices` (MAC + last-seen time). Each row has a **remove**
   action; deleting asks for confirmation and then calls
   `DELETE /api/v1/xiaozhi/devices/{mac}`, refreshing the list on success.

## Notes

- MAC input is normalized (lowercased, trimmed) before sending.
- The device's first contact (and token issuance) is handled entirely by the
  server via the Xiaozhi OTA flow; the app only drives bind/list/delete.
- No Xiaozhi-device MCP tools are surfaced to the app in this iteration.
