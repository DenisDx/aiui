# SPEC_.md — approved amendments to SPEC.md

Accumulated approved amendments for later consolidation into `SPEC.md` by the user or a
separate external process. For the explicitly identified provisions below, these amendments
take precedence over the corresponding baseline provisions; all unaffected baseline
provisions remain effective. This file is not a development plan.

## Uniform packet `ts` (creation time); audio frame position in a separate field

Affected: SPEC.md §4.1 (envelope field `ts`), §4.2 (per-packet fields)
Approval: user decision 2026-12-03 — explicit answer to the coordinator's question resolving
the §4.1/§4.2 ambiguity (chosen option: "ts = creation, отдельное поле фрейма")
State: implemented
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

## Web search/fetch via same-origin MCP; Brave built-ins are native-only

Affected: SPEC.md §7.5 (web_search/web_fetch; decision 13 CORS rationale), §7.6 (MCP
defaults), §14 (A-04, A-05)
Approval: user decision 2026-12-03 — explicit answer to the coordinator's CORS question:
Brave tools work everywhere except the Web build; Web search is provided through MCP
(part of the first version) via a server preset BY DEFAULT at the same origin the Web
version was loaded from, offering `web-search` and `web-fetch`; no error is raised — the
Brave search setting simply does not exist in the Web build.
State: implemented (2026-12-03: native-only Brave registration in step4b-fixes; MCP
Streamable HTTP client + Web same-origin `origin` preset in step4c-mcp, verified by
fake-server tests and a read-only live initialize/tools/list smoke against a real MCP
server; browser-runtime verification of the Web path remains a tracked QA item)
Change:
- The Brave Search API sends no CORS headers (research-verified 2026-12-03); the §7.5
  rationale «through Brave to avoid browser CORS» holds only for avoiding direct page
  fetches, NOT for the Brave API call itself.
- The built-in Brave `web_search`/`web_fetch` tools are registered on NATIVE platforms
  only. In the Web build they are not registered and their settings are absent (no
  call-time error). The `memory` tools remain on all platforms.
- The Web default configuration presets an MCP server at the SAME ORIGIN from which the
  app was loaded, providing `web-search` and `web-fetch` tools; with that server connected,
  search and URL retrieval work on Web. An unreachable preset server follows MCP-04
  (non-fatal, does not block startup). Import safety (SAFE-01) is unchanged: the preset is
  a shipped default, not an imported permission.
- A-04/A-05 acceptance: native via the Brave built-ins; Web via the same-origin MCP server.
Reference: step4b-2 finding F1 (Brave no-CORS research); implementation: step4b-fixes
(platform-conditional registration) + step4c (MCP client + Web default preset).