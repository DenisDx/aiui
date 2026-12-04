# AGENTS_.md — correction proposals for AGENTS.md

This file contains proposed corrections to the protected `AGENTS.md`. It is a proposal
only, NOT active instructions. One section per correction.

## Narrow the `local_` gitignore pattern so it does not exclude SPEC-named node sources

- Old text (AGENTS.md, «Local document overrides»): "Exclude all files and directories
  whose names start with `local_` from Git using the `.gitignore` pattern `local_*`."
- Reason: the unanchored `local_*` pattern matches basenames anywhere, so it also excludes
  the SPEC-named node implementations `lib/nodes/local_chat*.dart` and (later)
  `lib/nodes/local_sound*.dart` (SPEC §9.1–9.2, §17.3), which MUST be tracked. This
  collision was hit at step 6b: `git check-ignore` flagged `lib/nodes/local_chat_node.dart`.
- Recommended replacement: "Exclude the local replacement/correction documents from Git
  using a pattern that matches only those documents, e.g. `.gitignore` pattern
  `local_*.md` (local replacement files such as `local_AGENTS.md`, `local_SPEC.md`,
  `local_AGENTS_.md`, `local_SPEC_.md` are Markdown), or explicitly anchor `/local_*` if
  local overrides are restricted to the repository root."
- Status: applied to `.gitignore` (2026-12-04) as `local_*.md`; AGENTS.md itself is
  unchanged (protected) and awaits user consolidation.
