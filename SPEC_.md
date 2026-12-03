# SPEC_.md — approved amendments to SPEC.md

Accumulated approved amendments for later consolidation into `SPEC.md` by the user or a
separate external process. For the explicitly identified provisions below, these amendments
take precedence over the corresponding baseline provisions; all unaffected baseline
provisions remain effective. This file is not a development plan.

## Uniform packet `ts` (creation time); audio frame position in a separate field

Affected: SPEC.md §4.1 (envelope field `ts`), §4.2 (per-packet fields)
Approval: user decision 2026-12-03 — explicit answer to the coordinator's question resolving
the §4.1/§4.2 ambiguity (chosen option: "ts = creation, отдельное поле фрейма")
State: confirmed requirement (not yet implemented)
Change: `ts` in the packet envelope is the packet **creation time in milliseconds** for all
packet types, including `audio`. The §4.2 per-packet definition "`ts` (start of frame in
samples or ms from stream start — needed for AEC and playback accounting)" is replaced: the
audio frame position is carried by a new per-packet field **`frame_ts`** — integer
milliseconds from stream start (0 at stream start), required on audio packets. The
"in samples" unit variant is not used in Stage 1; mapping to the source sample scale remains
the responsibility of the timeline mechanism (`source_sample_offset`, §4.2). The stream
descriptor rules and the continuation `stream_id` rule of §4.2 are unchanged.
Reference: core-step1 finding F1; step1-review; implementation task step1-fixes
(schema/audio.schema.json, tool/gen_schema.py, generated classes, tests).