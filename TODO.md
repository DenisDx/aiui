# TODO — near-term tasks

Authoritative Stage 1 plan: `SPEC.md` §15 (implementation order) and §14 (acceptance).
This file tracks only the current actionable state; it does not duplicate the SPEC checklist.

## Done

- [x] **skeleton-1** (accepted 2026-12-02, independently re-verified): Flutter skeleton
      `hk.emertech.aiui` (web+android), `packages/aiui_sdk` + `packages/aiui_core` placeholders,
      `pubspec.base.yaml` + path deps/override to the aiset clone, `tool/aiui.py` (sync/run/build,
      deterministic), `.env.example` + empty `.env` (`BRAVE_API_KEY`, `DASHSCOPE_API_KEY`),
      aiset connection smoke tests. Checks: sync byte-identical twice, `flutter analyze` clean,
      `flutter test` 4/4, package tests 1+1, `flutter build web --debug` OK (coder).
      Clone `packages/aiset_flutter/` @ 4d927c6 clean. Binding layout: `ARCHITECTURE.md` rev 1.
      Accepted limitations: plugin registration emits only after SDK step 3 (F1);
      `flutter/material` kept for aiset compatibility (F2); analyzer excludes the clone (F3);
      manifest YAML subset parser until step 3 (F4).

- [x] **docs-readme-1** (accepted 2026-12-02): README.md — реальные инструкции сборки/запуска,
      честный статус-каркас; уточнено связывающее требование Dart ^3.14.0 → Flutter 3.50+;
      комментарий контейнерного URL исправлен по runbook (http://flutterdev:8080 внутри сети).

- [x] **core-step1** (accepted 2026-12-02, independently re-verified): `schema/{envelope,audio,event}.schema.json`
      + deterministic `tool/gen_schema.py` → tracked `packages/aiui_sdk/lib/src/generated/packets.g.dart`;
      Packet/Node/SessionHandle contracts in aiui_sdk; graph loader + validation in aiui_core
      (JSON5 via aiset_core). Checks: gen --check up-to-date (sha f4881f3b…), analyze clean,
      flutter test 4/4, sdk 20/20, core 14/14. A-11/A-15 covered. Accepted info-findings:
      F2 warning rule documented (confirm at step 3), F3 bounds/cross-field validation → router
      step 2, F5 generator separate from sync (tracked output, --check documented).
      OPEN: F1 — `ts` semantics (§4.1 creation ms vs §4.2 audio frame start) — user decision pending.

- [x] **docs-readme-2** (accepted 2026-12-03): README refreshed — status «placeholder UI; core
      data contracts landed», schema/ + gen_schema.py rows, regeneration/--check commands.
- [x] **step1-review** (accepted 2026-12-03): confirmed defects R1 (high: no top-level audio
      `stream_id`), R2 (explicit-null handling), R3 (assert-only invariants), R4 (generator
      hardening); contract risks C1 (Packet lacks correlation getters), C2 (duplicate links),
      C3/C4 (doc/descriptor validation); T1 test gaps. R1/R2 spot-verified by coordinator.
      All dispatched to coder as **step1-fixes**. C2 decision (coordinator): exact-duplicate
      links are deduplicated (first occurrence kept), distinct fan-in/fan-out preserved.
- [x] **ts decision** (user 2026-12-03): `ts` = creation ms for all packets; audio frame
      position → new required `frame_ts` (ms from stream start). Recorded in `SPEC_.md`
      (confirmed requirement); implementation in step1-fixes.

- [x] **step1-fixes** (accepted 2026-12-03, independently re-verified): R1–R4, C1–C4, T1 fixed
      with regression tests + SPEC_.md ts amendment implemented (uniform ts=creation ms;
      required audio `frame_ts`; top-level `stream_id` on data/end; x-dart-checks cross-field
      rules enforced in fromJson). Checks: gen --check ok (sha 1541c804…), generator Python
      tests 16/16, analyze clean, flutter 4/4, sdk 33/33, core 21/21. SPEC_.md State →
      implemented; ARCHITECTURE rev 3. API note: PortSpec/SettingsRef/RetryPolicy/NodeExecution
      now non-const validated factories (ArgumentError). User commit cfacb41 «skeleton»
      contains part of the tree; the rest of step1-fixes awaits the user's commit.

- [x] **step1-refix-review** (accepted 2026-12-03): verdict **ready_for_router_step_2**; R1–R4,
      C1–C4, T1 re-verified fixed. New non-blocking findings: N1 (attachment uri/data
      exactly-one not machine-declared → explicit in step-2 acceptance), N2 (x-dart-checks
      paths use Dart names → neutral wire names + x-checks before Python generation),
      N3 (dedup display-string key collision), N4 (nested check-path member validation),
      N5 (turnIdPresent=false can hide a value). N2–N5 → step1-followups; N1 → step 2.

- [x] **step1-followups** (accepted 2026-12-03, independently re-verified): N2 `x-checks` with
      wire-name paths (old keyword rejected), N3 structural dedup key, N4 per-segment path
      validation (class-typed nesting only), N5 turn_id non-hiding serialization + presence
      matrix. Checks: gen --check ok (sha e14d565b…), Python 21/21, analyze clean,
      flutter 4/4, sdk 36/36, core 22/22. ARCHITECTURE rev 4.

## In progress

- [ ] **step2-router** (coder): SPEC §15 step 2 — router queue, primary check, ttl, epoch,
      cancel; session registry; bounded per-input delivery with overflow + stale-epoch drop;
      N1 attachment uri/data exactly-one (shared x-checks rule + wire + programmatic
      enforcement). Acceptance A-12 + §6.3 behaviours.

## Next (SPEC §15 order)
- [ ] Step 3: Plugin SDK skeleton — registry, hooks, overrides, full `tool/aiui.py` (SPEC §11).
- [ ] Steps 4–11 per SPEC §15 (tools/MCP/task store → ContextBuilder → local_chat/qwenaudio →
      local_sound → aiset settings UI + save/load menu → presentation/theme/l10n → demo plugin →
      aiuisrv1 stub + docs + acceptance).

## Waiting on user

- [ ] `.env` with Qwen Audio Live (DashScope?) and Brave keys — user places them himself
      (template `.env.example` from skeleton-1). Needed for live acceptance A-01…A-13;
      until then development uses a model emulator.
- [ ] Qwen Audio Live exact model name/endpoint confirmation (SPEC §20.1) — research at
      implementation of `qwenaudio` (step 6), with the user's access.

## Standing rules

- Commits are made **only by the user** (instruction 2026-12-02). Agents never commit/push.
- `ARCHITECTURE.md` (binding source-folder layout, SPEC §17.3–17.4) is maintained by the
  coordinator; current revision 3 (step 1 + fixes).