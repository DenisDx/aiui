# Server tasks for aiui — Xiaozhi device management

Status: implemented (T56 menu/list + T57 code-auth and tokens_used, 2026-12-12)
Approval: user instruction 2026-12-12 ("добавим новый функционал - авторизацию по
коду для xiaozhi устройств (в том же окне, добавить второе поле и кнопку
"авторизировать по коду", ту что есть - переименовать в "авторизовать по MAC")")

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
{"code": "123456"}
```

or

```
POST /api/v1/xiaozhi/bind
{"mac": "02:00:00:00:00:01"}
```

Exactly one of the two fields is sent: the six-digit activation code the device
speaks/displays, or its MAC.

- `200` `{ "ok": true, "device_id": "<service id>", "mac": "02:00:00:00:00:01" }`
  — the pending device was linked to the caller's account. No token is returned:
  the device receives its own token through the OTA response.
- `404` error `DEVICE_NOT_FOUND` — the code/MAC is **not pending**: either the
  device never contacted the server, or it is already bound to another account.
  The app shows a single message "no request from this device" in both cases (no
  enumeration of other people's devices).
- `422` error `VALIDATION_ERROR` — neither field or both fields were sent, or
  the code is not exactly six decimal digits.

The device must have contacted the server at least once (its first `POST
/xiaozhi/ota/`) before it can be authorized — otherwise both the MAC and the
code are unknown.

### 2. List bound devices

```
GET /api/v1/xiaozhi/devices
```

- `200` `{ "ok": true, "devices": [ {"mac": "02:00:00:00:00:01", "client_id": "...", "last_seen_at": "...", "tokens_used": 0 } ] }`
  — the caller's bound devices, newest first. `last_seen_at` is the device's last
  contact time (ISO-8601) and may be `null`. `tokens_used` is the total model
  tokens this device has consumed (integer, starts at `0`), so the device list
  can show it next to the MAC/last-seen time. It is a per-device counter; the
  account's overall balance and metering are separate and unchanged.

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

2. **Authorize device** — opening the second entry shows a popup with **two
   separate input fields** and **two action buttons** (user decision
   2026-12-12, which extends this paragraph beyond the single submit
   first written here):
   - **"Код" / "Code"** — the six-digit activation code the device
     speaks/displays; and
   - **"MAC"** — the device MAC (format `xx:xx:xx:xx:xx:xx`).
   - **"Авторизовать по коду" / "Authorize by code"** and
     **"Авторизовать по MAC" / "Authorize by MAC"** — the button the user
     presses **is** the choice of credential, so the app never has
     to guess which field was meant and the "both fields filled"
     ambiguity cannot arise from the UI.
   Pressing a button validates **only its own field** (six decimal digits, or the
   MAC pattern) and calls `POST /api/v1/xiaozhi/bind` with
   `{"code": "<six digits>"}` or `{"mac": "<mac>"}` — the request body carries
   **exactly one** key, and the other field's content is ignored, never sent.
   On `200` show success and refresh the device list; on `404` show "no request
   from this device" (the device has not contacted the server or is bound to
   another account); on `422` point out the invalid input. While a request is
   in flight **both** buttons and both fields are disabled, so two binds cannot
   race.
   **Server status (verified in `aiui_services` on 2026-12-12, no server work
   needed):** `POST /api/v1/xiaozhi/bind` already accepts
   `code` xor `mac` (`XiaozhiBindRequest` raises on neither/both), validates
   the code as exactly six decimal digits (`normalize_activation_code`), and
   resolves it through `XiaozhiDeviceStore.bind_by_code`; unknown, already
   bound and ambiguous codes all answer `404 DEVICE_NOT_FOUND` with the
   same non-enumerable message as MAC. `422 VALIDATION_ERROR` covers the
   field/code-shape errors. Only the aiui client (`bindDevice(String mac)`
   and the dialog) is MAC-only today.

3. **Connected devices** — opening the first entry shows the list from
   `GET /api/v1/xiaozhi/devices` (MAC + last-seen time). Each row has a **remove**
   action; deleting asks for confirmation and then calls
   `DELETE /api/v1/xiaozhi/devices/{mac}`, refreshing the list on success.

## Notes

- Both credentials stay available: MAC (lowercased, trimmed) and the six-digit
  activation code are alternative ways to identify the same pending device.
- The device's first contact (and token delivery) is handled entirely by the
  server via the Xiaozhi OTA flow; the app only drives bind/list/delete.
- No Xiaozhi-device MCP tools are surfaced to the app in this iteration.
