# Qwen Audio Live — inbound event protocol (probe notes)

Captured 2026-12-07 by `tool/check_proxy.py` through the aiui_services provider
proxy, sending two speech WAVs in sequence (the second as a barge-in) and
logging every inbound event with its full payload (audio base64 elided).

## Models tested

| frontend model (`session.update.session.model`) | result |
| --- | --- |
| `qwen-audio-4.0-realtime-preview` | **works** — full duplex session, returns audio + text |
| `qwen-audio-3.1-realtime-flash` | **rejected** — `error: invalid_request_error / invalid_value` (not valid for this Live service) |

The URL always uses the service model `qwen-audio-3.1-live` (`?model=`); the
frontend model is only carried in `session.update`. Only the `-preview` frontend
is accepted today.

## Inbound event catalog (server → client)

| event `type` | direction | payload | observed count | notes |
| --- | --- | --- | --- | --- |
| `session.created` | S→C (once) | `session: {id, model, modalities, voice, input_audio_format, output_audio_format, turn_detection, object}` | 1 | `model` = service model `qwen-audio-3.1-live`; `voice` default `yunshu`; formats `pcm16` |
| `session.updated` | S→C (ack) | confirms `session.update` | 1 | marks the session ready |
| `session.output_audio.delta` | S→C (stream) | `delta` = base64 PCM, `start_ms`, `end_ms`, `event_id` | ~119 in ~12 s | model reply audio |
| `session.output_transcript.delta` | S→C (stream) | `delta` = text fragment, `start_ms`, `end_ms`, `event_id` | 24 | model reply subtitles |
| `session.input_transcript.delta` | S→C (per turn) | `delta` = **empty** `""`, `start_ms`, `end_ms`, `event_id` | 2 (one per spoken message) | user-speech transcription is **not returned** |
| `session.usage.updated` | S→C (every ~5 s) | `usage: {seconds: N}` | 4 | cumulative session seconds |

No other event types were observed (no `response.*`, no `session.delegation.created`,
no `session.event`, no `error` in a working session).

## Event details

### `session.output_audio.delta` — reply audio

- `delta` is base64-encoded **24 kHz, 16-bit, mono PCM** (little-endian), the
  same `pcm16` the session was configured with.
- Frames are ~160 ms (`start_ms`/`end_ms` advance in 160 ms steps after the
  first 80 ms frame): first `delta` ≈ 5120 base64 chars (80 ms), then ≈ 10240
  chars (160 ms). Sample math: 10240 b64 → 7680 bytes → 3840 samples → 160 ms
  @ 24 kHz.
- Each event carries `start_ms`/`end_ms` on the session timeline and a unique
  `event_id`.

### `session.output_transcript.delta` — reply subtitles

- `delta` is a UTF-8 text fragment; concatenating all deltas yields the reply
  text. Example run: first turn → `Окей.`; barge-in turn → `One, two, three,
  four, five, six, seven, eight, nine, ten.`
- `start_ms`/`end_ms` may be equal on the first fragment (`3760`/`3760`), then
  span the fragment window; they are not byte offsets — append by arrival order.
- There is **no final/complete event**: the client must treat the stream of
  `session.output_transcript.delta` as the reply text (a transcript is
  considered "final" by the client's own silence heuristic).

### `session.input_transcript.delta` — user-speech transcription

- Arrives **once per spoken turn** (2 for 2 messages), with `delta == ""` — the
  service does **not** transcribe the user's speech. `start_ms`/`end_ms` span
  the turn's audio window (e.g. `0→4110`, `6150→12020`).
- Consequently the model can **not** provide a "what the user said" transcript;
  a client that needs it must run its own local STT. Passing
  `input_audio_transcription` in `session.update` is rejected (`invalid_value`).

### `session.usage.updated` — usage

- `usage.seconds` is a **cumulative** session-total of seconds (5, 10, 15, …),
  sent every ~5 s. **No token counts** are reported by this Live endpoint —
  only time. (Token usage exists on the OpenAI-compatible chat endpoints, not on
  the realtime audio endpoint.)

## Barge-in behaviour

Sending a second audio burst (`session.input_audio.append`) ~2 s into the first
turn interrupts the reply: the first transcript stopped at `Окей.` and the model
immediately began the new turn (`One, … ten.`). The same `session.input_audio.append`
frames are used; there is no separate cancel event — the model switches turns on
the incoming audio itself (`turn_detection: duplex`).

## Decoding implications for a graph node

A node consuming this endpoint should:

1. **Audio out** ← concatenate `session.output_audio.delta` payloads (base64 →
   24 kHz PCM16) and resample to the local playback rate.
2. **Reply text** ← append `session.output_transcript.delta` fragments as
   `text.delta`, and emit a `text.final`/`transcript.final` from a local silence
   heuristic (the provider has none).
3. **Do not expect user transcription** — `session.input_transcript.delta` is
   empty; a separate local ASR is needed for "what the user said".
4. **Usage** ← `session.usage.updated.usage.seconds` (cumulative time, not
   tokens); reset on session start.
5. **Barge-in** is implicit in sending more audio; the node should clear the
   current reply on the next input turn.

## Raw transcript evidence (preview run)

- `[OUTPUT transcript]` → `Окей.One, two, three, four, five, six, seven, eight, nine, ten.`
- `[INPUT transcript]` → `""` (2 empty deltas)
- `[event counts]` → `input_transcript.delta: 2`, `output_audio.delta: 119`,
  `output_transcript.delta: 24`, `usage.updated: 4`
