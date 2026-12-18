# Speaker recognition and multi-account Xiaozhi (client)

Status: draft

Client-side companion to `proposal_diarization.md` (the server work). This
document is the complete task for the aiui client. The client:

- runs speaker **enrollment** (records speaker embeddings together with audio);
- recognizes the speaker in the **local** (client-graph) scenario and injects
  the recognized speaker into the model context;
- provides the UI to **share** a Xiaozhi device across accounts;
- transfers server-side embeddings to the server through the universal file
  store, and stores local embeddings locally next to the client config.

Uses **sherpa-onnx** (Dart package) with the **CAM++** model; embeddings are
192-dim float vectors.

## 1. Universal file API (shared contract)

Server embeddings are not part of the config document. The client transfers
them through the universal per-account file store described in
`proposal_diarization.md` (the same filesystem-per-user pattern as memory and
skills):

- `GET /api/v1/assets` — list `{files:[{name, size, updated}]}`.
- `GET /api/v1/assets/{name}` — download raw bytes.
- `PUT /api/v1/assets/{name}` — upload/replace raw bytes (quota-enforced).
- `DELETE /api/v1/assets/{name}` — delete.

Speaker voices use the key `speakers/<speaker_id>`; each file is JSON
`{name, embeddings: [[...], ...]}`. Local (client-only) embeddings are stored
on the client next to the client config and are never sent to the server.

## 2. Client settings (toggles and levels)

The aiui client settings have three levels: **normal**, **advanced**, **full**.
The speaker-recognition UI (the toggle and everything below) appears from the
**advanced** level onward — it is hidden in **normal**.

Two independent toggles for "use voice recognition":

1. **Server** — the user's server config `voice_recognition.enabled` (edited via
   the existing config PUT). Controls server-side behavior (Xiaozhi routing).
2. **Client/local** — a client setting in the **sound** tab. Controls
   recognition in the client's local graph.

They are independent, but **at least one must remain on** — turning off the last
remaining one is refused (the UI disables/blocks it).

## 3. Enrollment (speaker-recognition screen)

A menu item opens the "speaker recognition" screen; the item is visible only
when either recognition toggle is on (otherwise hidden).

- **Voice list** — editable. Each voice has a **name** and a **storage** setting:
  `server` (only on the server), `local` (only on the client), `both` (default;
  on the server and on the client). `both` means two independent copies of the
  same vector: one uploaded via `/api/v1/assets`, one kept locally.
- **Activation** — a new voice is inactive until it has embeddings. To activate,
  record at least **3** embeddings with at least **15 s** of speech in total;
  **5** embeddings of **30 s** each are recommended. The client enforces the
  minimum before a voice becomes active (it is never matched while inactive).
- **"add sample"** — a separate popup. While recording, the sound is visualized
  through amplitude like the main screen, but **accumulating** (growing with
  time), not scrolling, so the user sees the recording lengthen. The recording
  stops when the user taps stop or after 30 s. The sample is then analyzed
  (noise, length, speech quality); if it passes, the embedding vector is added
  and the voice's embedding count increments; otherwise the sample is rejected
  with a message.
- **Per-voice actions** — two buttons per voice: **"add sample"** and **"erase
  all samples"**, plus a button to **delete the voice** itself.

## 4. Local recognition (client graph)

The element of the client graph responsible for recording/playback (the input
node) also runs speaker recognition, symmetric to the server:

- It buffers the first speech (wake word pre-roll + command), extracts a CAM++
  embedding, and matches it against the locally stored voices.
- It injects the result into the model context: the recognized **name** when a
  voice matches, or a `status` (`unknown_voice` / `too_short` / `no_speech`)
  otherwise — the same "speaker" payload the server uses (see
  `proposal_diarization.md`).
- Local recognition uses only voices whose `storage` is `local` or `both`.

In the local scenario the server is not involved (no routing): the model runs
on the client and simply learns who is talking.

## 5. Sharing a Xiaozhi device across accounts

- A device has a **"multi-account"** checkbox (on the primary account). When
  set, the device can be used by several accounts; the account that registered
  it is **primary**.
- From the primary account the user sets the list of accounts allowed to share
  the device, and the voice templates per user.
- **Share flow** (the same visual mechanism for both sides):
  1. On the primary account: "share device…" creates a **15-minute**, random
     **6-digit** code shown to the user, and the device appears in the
     recipient-side "unlinked devices" list.
  2. On the recipient account: the same binding UI as a normal device — add by
     entering the **code** or the **MAC**. Adding succeeds only when a share was
     created earlier for that device.
  3. Re-sharing invalidates the previous code (one active code per device).
- Routing then works as in the server proposal: recognized voice → that
  account's config; otherwise the primary account, or the connection is dropped
  if the primary account has "drop unrecognized voices" on. **Both** accounts
  must have voice templates for routing to work.

## 6. "Enable recognition" prompt

When sharing a device, or attaching a shared device, if the server-side
`voice_recognition.enabled` is off, the client shows a message that recognition
must be enabled for shared devices to work, with an **"enable"** button. Below
it, a line "you can skip this and do it later", where **"skip"** is a link that
closes the window. The "enable" button turns on the server config toggle
(`voice_recognition.enabled`, via the existing config PUT).

## 7. UI: chat panel auto-resize

Do not shrink the chat panel below the larger of **25% of the screen height**
and **200 px** during auto-resize.

## Acceptance and verification

- The recognition toggle appears in the sound tab at the **advanced** level and
  above; it is absent in **normal**.
- Both toggles cannot be off at once.
- A voice can be created (name + storage), but only becomes active after ≥3
  embeddings / ≥15 s of speech; the "add sample" popup shows accumulating
  amplitude, stops at 30 s or on tap, and accepts/rejects the sample.
- Server embeddings round-trip through `/api/v1/assets` (upload/list/download);
  local embeddings stay local; `both` uploads and keeps a local copy.
- The local graph input node injects the recognized speaker (name or status)
  into the model context.
- The share flow produces a 15-minute 6-digit code, and the recipient adds the
  device by code or MAC through the same binding UI.
- The "enable recognition" prompt (with enable/skip) appears when the server
  toggle is off.
- The chat panel is never resized below max(25% height, 200 px).
