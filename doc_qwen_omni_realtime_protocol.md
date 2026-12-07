# Qwen-Omni-Realtime — inbound event protocol (probe notes)

Captured 2026-12-07 by `tool/check_proxy.py` through the aiui_services provider
proxy against the PRIMARY model `qwen3.8-omni-flash-realtime` (Qwen-Omni-Realtime,
OpenAI-Realtime-shaped protocol). This is a DIFFERENT dialect from Qwen-Audio-Live
(see `doc_qwen_audio_live_protocol.md`).

## Endpoint (DashScope / Alibaba Cloud Model Studio)

```
wss://{WorkspaceId}.{region}.maas.aliyuncs.com/api-ws/v1/realtime?model=qwen3.8-omni-flash-realtime
```

Same workspace host as the Live dialect; only the path differs (`/api-ws/v1/realtime`
vs `/api-ws/v1/live`). Singapore `ap-southeast-1`, Beijing `cn-beijing`.
Auth `Authorization: Bearer <DashScope key>`. (`maas.qwencloudapi.com` is a
QwenCloud domain, NOT used by DashScope.)

## Inbound event catalog (server → client)

| event `type` | meaning / payload |
| --- | --- |
| `session.created` | default session: `model`, `voice` (default `Tina`), `modalities:[text,audio]`, `input/output_audio_format:pcm`, `turn_detection:{type:server_vad, threshold, silence_duration_ms, interrupt_response, create_response, prefix_padding_ms}`, `input_audio_transcription:{model:qwen3-asr-flash-realtime}` |
| `session.updated` | ack of `session.update` → ready |
| `input_audio_buffer.speech_started` | `audio_start_ms`, `item_id` (VAD speech onset) |
| `input_audio_buffer.speech_stopped` | `audio_end_ms`, `item_id` (VAD end-of-speech) |
| `input_audio_buffer.committed` | `item_id` (buffer committed) |
| `input_audio_buffer.cleared` | after `input_audio_buffer.clear` |
| `conversation.item.created` | a conversation item (message / function_call) |
| `conversation.item.input_audio_transcription.delta` | user speech ASR: `text` (confirmed prefix) + `stash` (pending suffix), `language`, `emotion`, `obfuscation`; preview = `text`+`stash` |
| `conversation.item.input_audio_transcription.completed` | `transcript` (final user speech), `language`, `emotion` |
| `response.created` | `response` object, `status:in_progress`, `id`, `conversation_id` |
| `response.output_item.added` / `response.output_item.done` | output item lifecycle (message / function_call) |
| `response.content_part.added` / `response.content_part.done` | content part lifecycle |
| `response.audio.delta` / `response.audio.done` | reply audio (base64 24 kHz PCM16LE) |
| `response.audio_transcript.delta` | reply text fragment |
| `response.audio_transcript.done` | `transcript` (full reply text) |
| `response.done` | response finished: `status` (`completed`/`cancelled`/`failed`), `output` items (with `transcript`), and `response.usage` |
| `error` | server error (`type`,`code`,`message`,`param`) |

Observed counts for one turn: ~43 `conversation.item.input_audio_transcription.delta`,
1 `.completed`, 1 each of `response.created`/`output_item.*`/`content_part.*`/
`audio.delta`/`audio_transcript.delta`/`audio_transcript.done`/`response.done`.

## Usage (tokens) — `response.done.response.usage`

Present on a COMPLETED `response.done`:

```json
"usage": {
  "total_tokens": 377,
  "input_tokens": 336,
  "output_tokens": 41,
  "input_tokens_details": { "text_tokens": 228, "audio_tokens": 108 },
  "output_tokens_details": { "text_tokens": 9, "audio_tokens": 32 }
}
```

Fields: `total_tokens`, `input_tokens`, `output_tokens`,
`input_tokens_details{text_tokens,audio_tokens}`,
`output_tokens_details{text_tokens,audio_tokens}`. (A `response.done` with
`status:"cancelled"` — e.g. after a barge-in — carries NO `usage`.)

Live-verified example (completed response): `total_tokens 735`, `input_tokens 719`
(`text 691` + `audio 28`), `output_tokens 16` (`text 3` + `audio 13`).

## Barge-in

The second audio burst interrupted the first reply: `response.done` arrived with
`status:"cancelled"`, `status_details:{type:"cancelled", reason:"turn_detected"}`.
This is driven by server_vad `interrupt_response:true`; the client just keeps
appending `input_audio_buffer.append`.

## Decoding implications for a graph node

1. **User speech** ← concatenate `conversation.item.input_audio_transcription.delta`
   (`text`+`stash`) for the live preview and take `transcript` from `.completed` as
   the final "what the user said". This DOES provide user transcription (unlike Live).
2. **Reply audio** ← `response.audio.delta` (24 kHz PCM16LE).
3. **Reply text** ← `response.audio_transcript.delta` fragments; `.done.transcript`
   is the full text (use it as the final, no silence heuristic needed).
4. **Response boundary** ← `response.created` (start) and `response.done` (end).
5. **Usage** ← `response.done.response.usage` token fields (only when completed).
6. **Barge-in** is implicit in more `input_audio_buffer.append`; a `cancelled`
   `response.done` marks the interrupted turn.

## Raw evidence

- `[USER transcript]` (ASR) → `"Ответьте одним словом ОК в виде текста."`,
  `"Досчитайте на английском языке от одного."` (Russian, `emotion: neutral`).
- `[OUTPUT transcript]` → `"Окей"` (first turn, before the barge-in cancelled it).
- `[event counts]` (two-message barge-in run) → `conversation.item.created:3`,
  `conversation.item.input_audio_transcription.delta:43`,
  `conversation.item.input_audio_transcription.completed:1`,
  `input_audio_buffer.speech_started:2`, `speech_stopped:1`, `committed:1`,
  `response.created/output_item.*/content_part.*/audio.delta/audio.done/
  audio_transcript.delta/audio_transcript.done/done:1` each.
