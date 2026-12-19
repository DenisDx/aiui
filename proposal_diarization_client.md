# Speaker recognition and multi-account Xiaozhi (client)

Status: in_progress

Client-side companion to `proposal_diarization.md` (the server work). This
document is the complete task for the aiui client. The client:

- runs speaker **enrollment** (records speaker embeddings together with audio);
- recognizes the speaker in the **local** (client-graph) scenario and attaches
  the recognized speaker to the model's audio packets;
- provides the UI to **share** a Xiaozhi device across accounts;
- transfers server-side embeddings to the server through the universal file
  store, and stores local embeddings inside the client config (base64).

Uses the **CAM++** speaker-embedding model (192-dim float vectors). One
service interface over `onnxruntime_core` with platform runtimes:

- **native** — the native runtime from `onnxruntime_binaries` (code asset);
- **web** — the `onnxruntime_web` WASM runtime.

Both backends compute the 80-bin Kaldi mel-filterbank (fbank) features and
CMVN in Dart first, then run the same model, so native and web produce
identical embeddings.

The microphone audio is resampled to PCM16LE 16 kHz before feature extraction.
Web support is **required** (not optional): the client ships primarily as
Flutter web.

## 1. Universal file API (shared contract)

Server embeddings are not part of the config document. The client transfers
them through the universal per-account file store described in
`proposal_diarization.md` (the same filesystem-per-user pattern as memory and
skills):

- `GET /api/v1/assets` — list `{files:[{name, size, updated}]}`.
- `GET /api/v1/assets/{name}` — download raw bytes.
- `PUT /api/v1/assets/{name}` — upload/replace raw bytes (quota-enforced).
- `DELETE /api/v1/assets/{name}` — delete.

Speaker voices use the flat name `speakers.<speaker_id>` (the store forbids `/`
in names); each file is JSON `{name, storage, embeddings: [[...], ...]}`.

The client's local embeddings (for `local`/`both` voices) use a **double
standard**:
- **no server configured** — the embeddings are stored in the client config as
  base64-encoded strings;
- **server configured** — the embeddings are uploaded to the universal store,
  and the config stores a `storage:<filename>` reference instead of the bytes.
  On config load the client resolves `storage:<filename>` entries by downloading
  the file from `/api/v1/assets/<filename>` and reading its embeddings.

The client's file-store client calls `/api/v1/assets` (list/get/put/delete).
The existing `/api/v1/files` client methods are the older encrypted-documents
store and are not reused for embeddings.

## 2. Client settings (toggles and levels)

The aiui client settings have three levels: **normal**, **advanced**, **full**.
The speaker-recognition UI (the toggle and everything below) appears from the
**advanced** level onward — it is hidden in **normal**.

Two independent toggles for "use voice recognition":

1. **Server** — the user's server config `voice_recognition.enabled` (edited via
   the existing config PUT). Controls server-side behavior (Xiaozhi routing).
2. **Client/local** — a client setting (`diarization.enabled`) that controls
   recognition in the client's local graph.

They are **fully independent** (any combination is allowed); the "at least one
must remain on" rule applies per voice storage (see §3), not to these toggles.

The client config also carries the local-recognition tuning fields, mirroring
the server's `voice_recognition.*` defaults, in a dedicated `diarization`
section:

- `diarization.enabled` (bool, default `false`) — the local toggle.
- `diarization.threshold` (float, default `0.65`) — cosine-similarity match
  threshold.
- `diarization.min_audio_seconds` (float, default `2.5`) — minimum speech audio
  before a recognition decision.
- `diarization.max_audio_seconds` (float, default `10`) — maximum speech audio
  buffered before forcing a fallback decision.

These are edited **only in the full settings mode**, through the aiset tree
editor. The first milestone implements `min_audio_seconds`; `threshold` and
`max_audio_seconds` are declared for later.

## 3. Enrollment (speaker-recognition screen)

A menu item opens the "speaker recognition" screen; the item is visible only
when either recognition toggle is on (otherwise hidden).

- **Voice list** — editable. Each voice has a **name** and a **storage** setting:
  `server` (only on the server), `local` (only on the client), `both` (on the
  server and on the client). A voice must select at least one storage — the last
  remaining one cannot be turned off. The default is `both` when a server is
  configured, `local` otherwise (there is no server to upload to). `both` means
  two copies of the same vectors: one uploaded via `/api/v1/assets`, one kept in
  the client config (base64). Turning a storage location off deletes that copy
  (for example `both` → `local` removes the server copy). The `speaker_id` is
  the voice's identity and is identical across its server and client copies (the
  storage setting is just which copy exists).
- **Activation** — a new voice is inactive until it has embeddings. To activate,
  record at least **3** embeddings with at least **15 s** of speech in total;
  **5** embeddings of **30 s** each are recommended. The client enforces the
  minimum before a voice becomes active (it is never matched while inactive).
- **"add sample"** — a separate popup. While recording, the sound is visualized
  through amplitude like the main screen, but **accumulating** (growing with
  time), not scrolling, so the user sees the recording lengthen. The recording
  stops when the user taps stop or after 30 s. The sample is then analyzed; in
  the first milestone only the minimum length is enforced, so a sample that is
  too short is rejected with a message. On success the embedding vector is added
  and the voice's embedding count increments. Noise and speech-quality checks
  are deferred to a later milestone.
- **"test recognition"** — a popup that records a short utterance, matches it
  against all enrolled voices, and shows the matched voice, confidence and
  recording duration (or "no voice recognized").
- **Per-voice actions** — two buttons per voice: **"add sample"** and **"erase
  all samples"**, plus a button to **delete the voice** itself. "erase all
  samples" clears the voice's embeddings, and "delete voice" removes the voice,
  from **every copy that exists** — the server copy via `DELETE
  /api/v1/assets/{name}` and the local copy in the client config — matching the
  voice's `storage` setting.

## 4. Local recognition (client graph)

The element of the client graph responsible for recording/playback (the input
node) also runs speaker recognition, symmetric to the server:

- It buffers the first speech (from VAD speech start to end-of-speech, capped by
  `max_audio_seconds`), extracts a CAM++ embedding, and matches it against the
  locally stored voices.
- It attaches the result to the audio packets flowing to the model (not the
  context builder): the recognized **name** when a voice matches, or a `status`
  (`unknown_voice` / `too_short` / `no_speech`) otherwise — the same "speaker"
  payload the server uses (see `proposal_diarization.md`). The graph is always
  the same, so no deferred build is needed: the speaker is simply present or
  absent on the packets, and the very first packet typically has none (the
  recognition window has not elapsed yet).
- Local recognition uses only voices whose `storage` is `local` or `both`.

In the local scenario the server is not involved (no routing): the model runs
on the client and simply learns who is talking.

## 5. Sharing a Xiaozhi device across accounts

- A device has a **"multi-account"** checkbox (on the primary account). When
  set, the device can be used by several accounts; the account that registered
  it is **primary**.
- From the primary account the user sets the list of accounts allowed to share
  the device, and the voice templates per user.
- **Share flow** (the same visual mechanism for both sides), over the server's
  Xiaozhi API:
  1. On the primary account: "share device…" calls `POST /api/v1/xiaozhi/share`
     and shows the returned **15-minute**, random **6-digit** code. The device's
     sharing flag is toggled with
     `PUT /api/v1/xiaozhi/devices/{mac}/multi-account`.
  2. On the recipient account: the same binding UI as a normal device — add by
     entering the **code** or the **MAC**; `POST /api/v1/xiaozhi/bind` accepts a
     `share_code` (redeemed into the allow-list). `GET /api/v1/xiaozhi/shared`
     lists the account's shared devices. Adding succeeds only when a share was
     created earlier for that device.
  3. Re-sharing invalidates the previous code (one active code per device).
- Routing then works as in the server proposal: recognized voice → that
  account's config; otherwise the primary account, or the connection is dropped
  if the primary account has "drop unrecognized voices" on. **Both** accounts
  must have voice templates for routing to work.

## 6. "Enable recognition" prompt

When sharing a device, or attaching a shared device, if the server-side
`voice_recognition.enabled` is off (the client reads it from the existing
config GET), the client shows a message that recognition must be enabled for
shared devices to work, with an **"enable"** button. Below it, a line "you can
skip this and do it later", where **"skip"** is a link that closes the window.
The "enable" button turns on the server config toggle
(`voice_recognition.enabled`, via the existing config PUT).

## Implementation plan

- [x] **Stage 1 — client config**: add the `diarization` branch (`enabled`,
  `threshold`, `min_audio_seconds`, `max_audio_seconds`) to the client config
  descriptor + defaults + getters; visible in the full-mode aiset tree editor.
- [x] **Stage 2 — embedding runtimes**: native and web both use
  `onnxruntime_core` (`onnxruntime_binaries` native code asset /
  `onnxruntime_web` WASM) with the shared Dart fbank frontend; CAM++ model
  bundled; `SpeakerEmbeddingService` facade with native/web backends (extract
  192-dim, match via mean-pooled cosine similarity).
- [x] **Stage 3 — enrollment screen**: voice list (name + storage), the
  "add sample" popup (accumulating amplitude, 16 kHz capture, length check),
  and per-voice add/erase/delete actions.
- [x] **Stage 4 — local recognition**: the `sound_device` node extracts an
  embedding from the first utterance, matches against local/`both` voices, and
  attaches the speaker (name or status) to the audio packets.
- [x] **Stage 5 — assets client**: `/api/v1/assets` list/get/put/delete methods
  (the server's universal file store is implemented; voices at `speakers.<id>`).
- [x] **Stage 6 — share + enable prompt**: the multi-account share flow over
  `POST /api/v1/xiaozhi/share`, `PUT …/devices/{mac}/multi-account`,
  `GET …/xiaozhi/shared`, `POST …/xiaozhi/bind` (`share_code`), and the
  "enable recognition" prompt.

## 7. Acceptance and verification

- The local-recognition toggle (`diarization.enabled`) appears from the
  **advanced** level onward; it is absent in **normal**. The `diarization`
  tuning fields are edited only in the **full** mode, through the aiset tree
  editor.
- A voice can be created (name + storage), but only becomes active after ≥3
  embeddings / ≥15 s of speech; the "add sample" popup shows accumulating
  amplitude, stops at 30 s or on tap, and accepts/rejects the sample.
- A voice's storage cannot be empty (server/local/both — at least one selected).
- Server embeddings round-trip through `/api/v1/assets` (upload/list/download);
  local embeddings stay in the client config (base64); `both` uploads and keeps
  a local copy.
- The local graph input node attaches the recognized speaker (name or status)
  to the audio packets sent to the model (the first packet has none).
- The share flow produces a 15-minute 6-digit code, and the recipient adds the
  device by code or MAC through the same binding UI.
- The "enable recognition" prompt (with enable/skip) appears when the server
  toggle is off.
