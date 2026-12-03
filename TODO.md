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

- [x] **step2-router** (accepted 2026-12-03, independently re-verified): router/session/
      diagnostics in aiui_core; primary check before queueing (Packet.validate() — generated
      from x-checks, shared by fromJson and router); immediate cancel (epoch++/purge/
      response.cancelled); monotonic response.started epoch adoption; ttl decrement per hop,
      drop at 0 (A-12); event_id FIFO dedup (256); bounded per-input queues + 3 overflow
      policies; node errors → diagnostics, session continues. N1 CLOSED: exactlyOne
      attachment uri/data (wire + programmatic). Numeric bounds now schema x-checks minimum
      (F1 scope deviation accepted: single-source requirement). Checks: gen sha 168510e6…,
      Python 26/26, analyze clean, flutter 4/4, sdk 42/42, core 49/49 (+27 router tests).
      ARCHITECTURE rev 5. User commit 84d03d0 captured most of the tree; final router.dart/
      router_test.dart tidy-up awaits the user's commit.

- [x] **docs-readme-3** (accepted 2026-12-03): README status — «placeholder UI; core data
      contracts and router landed», router описан честно (не подключён к UI), таблица и
      тесты обновлены.

- [x] **step2-review** (accepted 2026-12-03): verdict **hold step 3**. Confirmed: R1 internal-kind
      filter missing on graph delivery (§5), R2 (high) close/reopen in-flight contamination,
      R3 synchronous pump prefix inside receive(cancel), H1 pump starvation risk (fix with R3),
      R4 diagnostic correlation fields (§13), R5 dropOldest attribution, T1 router-queue
      overflow tests, D1 docs (fixed by coordinator). Positives re-verified: immediate cancel,
      two-level stale checks, monotonic epoch, bounded queues/dedup, genuine A-12 loop test,
      shared validate(), no secret logging. N1–N5 still fixed. → **step2-fixes**.

- [x] **step2-fixes** (accepted 2026-12-03, independently re-verified): R1 internal-kind filter
      on graph delivery; R2 router-enforced reopen gate (StateError while draining) + new
      `Router.waitForSessionDrain(sid)` API; R3+H1 async-scheduled pumps, 16-unit quantum +
      Timer yield; R4 diagnostic correlation fields; R5 evicted-packet attribution; T1
      router-queue overflow/dedup tests. Core 49→73 (+24 regressions, 0 old tests adjusted);
      analyze clean, flutter 4/4, sdk 42/42, gen/Python unchanged. No SDK/schema change.
      ARCHITECTURE updated (R1 caveat removed, gate/quantum documented).

- [x] **step2-refix-review** (accepted 2026-12-03): verdict **ready_for_step_3**, another fix
      round not justified. R1–R4, T1 fixed; R5 fixed with low residual. Residuals folded into
      step 3: F2-01 (overflow diagnostic must derive sid/epoch/seq from evicted.packet, not
      session.epoch; regression with divergent epochs), F2-02 (document self-await deadlock
      caveat on waitForSessionDrain Dartdoc — ARCHITECTURE already updated by coordinator).

- [x] **step3-sdk** (accepted 2026-12-03, independently re-verified): plugin SDK per SPEC §11
      (registry/hooks/overrides/slots/scopes/freeze/lifecycle; PLG-01…09 covered), full
      tool/aiui.py (manifest validation, topology/cycles, real generation; 17 Python tests),
      lib/app/bootstrap.dart + shell wiring, F2-01/F2-02 closed. Decision accepted: aiui_sdk
      stays Flutter-free (opaque Object UI content; app layer supplies Widgets) to keep
      aiui_core pure Dart. Checks: analyze clean, flutter 5/5, sdk 70/70, core 76/76,
      Python 26+17, sync byte-identical (pubspec 020a5079…, plugins.g a64520fa…),
      build web OK. ARCHITECTURE rev 6.

- [x] **docs-readme-4** (accepted 2026-12-03): README — «core data contracts, router and
      plugin SDK landed»; устаревший абзац про отказ сборки с плагинами заменён реальным
      поведением; таблица и Tests (python3 test/aiui_test.py, gen_schema_test.py) обновлены.

- [x] **step3-review** (accepted 2026-12-03): verdict **hold step 4** — one focused
      public-contract fix round. Confirmed: P3-01 (high) Router is `final class`, must be
      `abstract interface class` + impl (SPEC 11.6); P3-02 (high) core registrations not
      reliably innermost at equal priority; P3-10 (high) no public tool enumeration
      (blocks ContextBuilder/DEMO-05); P3-03 pre-freeze service access caches incomplete
      chain; P3-04 copyWith cannot clear nullables + invalid ToolCallResult states;
      P3-05 downstream errors misattributed to pass-through plugins; P3-11 RegistryError
      lacks session correlation metadata; P3-06 start/dispose not exception-safe;
      P3-07 PLG-08 scanner weak; P3-08 aiui.py entrypoint validation holes; P3-09 manifest
      id not checked against plugin instance; T3-01 test gaps; D3-01 docs (fixed by
      coordinator). H3-01 timeout-budget semantics → clarify with P3-05. H3-02 contract
      completeness → tracked gaps. F2-01/F2-02 re-verified fixed. → **step3-fixes**.

- [x] **step3-fixes** (accepted 2026-12-03, independently re-verified): P3-01…P3-11, T3-01,
      H3-01 fixed with regressions. Router = abstract interface + RouterImpl (redirecting
      factory; external-implementation test); core-origin sentinel (core ALWAYS innermost,
      per SPEC 11.4 — coder interpretation accepted); services.get rejected pre-freeze;
      AiuiToolCatalog.resolvedTools; sentinel copyWith + sealed ToolCallResult; downstream
      hook-failure attribution + RegistryError sid/epoch/seq metadata; exception-safe
      start/dispose; PLG-08 via resolved AST (analyzer ^14.7.0 dev dep); aiui.py entrypoint/
      factory validation + manifest-id check. Checks: analyze clean, flutter 8/8, sdk 91/91,
      core 78/78, Python 26+25, sync byte-identical, build web OK. ARCHITECTURE rev 7.
      Bootstrap Router service is lazy (injected instance) until step-4 graph wiring.

- [x] **step3-refix-review** (accepted 2026-12-03): verdict — final micro-fix round. P3-01/02/03/
      06/07/09/10/11, T3-01, H3-01 fixed; P3-04/05/08 partial with concrete residuals:
      N3-01 (aiui.py accepts private `_factory` names and `$` in entrypoints → invalid Dart),
      N3-02 (plugin-thrown TimeoutException conflated with framework timeout → PLG-07
      attribution break), N3-03 (const Object() sentinel canonicalization collision in
      copyWith). → **step3-microfixes** (strictly these three). Afterwards: coordinator
      verification suffices; NO third review cycle (reviewer recommendation).

- [x] **step3-microfixes** (accepted 2026-12-03, independently re-verified; NO third review per
      reviewer recommendation): N3-01 (`_`-factories and `$` entrypoints rejected), N3-02
      (private _FrameworkTimeout vs plugin TimeoutException → hookException origin=plugin),
      N3-03 (private _Unset sentinel class in all 6 copyWith sites). Checks: Python 27/27,
      sdk 95/95, core 78/78, flutter 8/8, analyze clean, sync hashes unchanged, gen --check ok.
      **Step 3 fully closed.**

- [x] **step4a-tools** (accepted 2026-12-03, independently re-verified): ToolRegistry/
      TaskStore (interface/impl), ToolRuntime pipeline, router tool.call/confirmation.response
      interception, modes + barge-in semantics (A-08), enable flags (TOOL-01), confirmations
      (A-10 event level), beforeCall/afterCall hooks, session context log, task events,
      F-01 CLOSED (RegistryErrorSessionReporter → session.error via Router.publishEvent).
      SDK additions: ToolCall.epoch/cancellation; Router.publishEvent. Checks: analyze clean,
      flutter 10/10, sdk 95/95, core 103/103 (+25), Python 27+26, sync hashes unchanged,
      build web OK, PLG-08 green. ARCHITECTURE rev 8.

- [x] **step4a-review** (accepted 2026-12-03): verdict **hold 4b**, one focused fix round.
      Confirmed: R4-01 (high) confirmation.response forgeable by any node (no trusted-source
      authorization), R4-02 (high) cross-mode hook retargeting breaks A-08, R4-03 tool.status
      not internal-filtered, R4-04 child-task context notifications + unvalidated parent,
      R4-05 duplicate call_id overwrites pending confirmation, R4-06 validator fail-open
      holes + shallow argument check, R4-07 publishEvent no validation/src/true-result,
      R4-08 confirmation target placeholder. Contract risks: C4-01 late-result epoch policy,
      C4-02 TaskStore sync interface unfit for persistence, C4-03 shallow argument
      immutability, C4-04 uncooperative handler retention. T4-01 test gaps; D4-01 docs
      (fixed by coordinator). Queued-purge interpretation CONFIRMED SPEC-consistent
      («started» = accepted by ToolRuntime). → **step4a-fixes**.

- [x] **step4a-fixes** (accepted 2026-12-03, independently re-verified): R4-01…08, C4-01…04,
      T4-01 fixed with regressions (core 103→140). Mechanisms: ToolConfirmationTrust (default
      kind local_chat), same-mode+policy retarget constraint, duplicate_call/invalid_parent
      guards, child context exclusion, fail-closed validator declaration pass + deep-frozen
      args (json_value.dart, depth 64), publishEvent validate/stamp/actual-result, async
      TaskStore + store_error paths, request cancellation race, ToolSpec.target extractor,
      enable re-check, «started»=accepted boundary documented. C4-01 binding stale-envelope
      contract implemented. Checks: analyze clean, flutter 10/10, sdk 95/95, core 140/140,
      Python 27+26, sync hashes unchanged, gen --check ok, build web OK on aiset 6955131.
      ARCHITECTURE rev 9. No SPEC_.md entry needed (C4-01 implements existing §7.3; async
      TaskStore is internal design — documented in ARCHITECTURE).

- [x] **step4a-refix-review** (accepted 2026-12-03): verdict **ready for 4b** with N4-01…N4-04
      as mandatory first-slice acceptance items (no dedicated fix round justified).
      R4-01…08 verified fixed; residuals: N4-01 final post-hook result not frozen (shared
      mutable event/context/store object), N4-02 throwing target extractor leaves call
      unresolved + stale pending, N4-03 final overridden TaskStore never initialized /
      no flush on dispose, N4-04 TaskRecord lacks original epoch. Plus: default-kind trust
      test, same-mode retarget revalidation test. → folded into **step4b-1**.

## In progress

- [ ] **step4b-1** (coder): N4-01…04 + the two test additions; storage-operation timeout
      policy; persistent TaskStore (core storage port + file impl + stable ids + restart
      semantics; Web IndexedDB adapter in app layer via dart:js_interop).
- [ ] **step4b-2** (next): built-in tools — Brave web_search/web_fetch (§20.2 endpoint
      research), memory (read=request/write=execute), fake-HTTP tests; live A-04/A-05/A-06
      when keys available. Review of the whole 4b afterwards.

## Tracked gaps (accepted deferrals, with deadlines)

- [ ] ToolRuntime construction/disposal + router sink attachment (step4a-3) — at the step 5/6
      composition root; no runtime instance leaks timers meanwhile.
- [ ] JSON Schema validator subset extension for MCP tool schemas (step4a-4) — at 4c;
      unsupported constructs must keep failing explicitly.
- [ ] Stable persistent task-id generation + result-reference storage (step4a assumption) —
      at 4b persistent TaskStore.
- [ ] Full tool rate/volume budgets beyond concurrency/timeouts/result-size (SPEC 7.10) —
      with the settings/limits layer (step 8).
- [ ] Namespaced ARB/route/asset collision detection at build/freeze time (step3 F-02;
      SPEC 11.2) — with the demo plugin (step 10), before any real plugin ships.
- [ ] Opaque UI contract typing revisit (step3 F-03; H3-03) — presentation step 9: ONE
      checked Widget adapter + builder-error handling, not scattered casts.
- [ ] Contract completeness (step3-review H3-02): SettingsBranch schema/defaults/descriptors/
      validation/migrations (step 8), CodexSpec §8 fields (step 5), ProviderFactoryFn typing
      (provider steps) — before claiming full SPEC support / demo plugin.
- [ ] PLG-09 end-to-end with REAL service mappings (ContextBuilder per session, MemoryStore
      app) + Router-owned session scopes — when those services land (steps 4–5).
- [ ] NodeExecution required/timeout/retry/fallback semantics + `session.error` emission on
      node failure (SPEC §13; step2 F3) — due BEFORE real nodes (steps 6–7); address in
      step 4 or a dedicated node-execution task.
- [ ] `audio.gap` events for dropped audio (step2 F5; §5 MVP=no, but §6.1 requires dropped
      audio to be reported by event AND diagnostics) — with step 7 audio work; counters exist.
- [ ] Priority delivery for control events under multi-session saturation (step2 F4) —
      revisit when multi-session traffic becomes real; §6.3.7 network priority channel is
      an aiuisrv-protocol requirement (Stage 3).
- [ ] Optional router hardening tests (step2-refix-review coverage residuals, info):
      multiple concurrent draining handlers; exceptional close/reopen; close/cancel purging
      a not-yet-run or mid-quantum pump; dedup of router-queue-rejected events. Low priority.
- [ ] Optional SDK hardening tests (step3-refix-review residuals, info): service/slot
      core-priority ordering cases; fully nested lifecycle-failure combinations. Low priority.
- [ ] Step-6 integration assertion (step4a-refix-review assumption): real node wrappers
      (qwenaudio/local_chat) MUST stamp src themselves and ignore model-supplied envelope
      sources; model wrapper must not emit arbitrary confirmation events; verify default
      local_chat-kind trust end-to-end when real nodes land.

## Next (SPEC §15 order)
- [ ] Step 4b: built-in tools web_search/web_fetch (Brave; §20.2 endpoint research), memory
      store; persistent task store (storage port; platform adapter at step 8). After 4a review.
- [ ] Step 4c: MCP client (Streamable HTTP, tools/list, allow-lists, namespacing, import
      safety SAFE-01; MCP-01…04). Review after 4a and 4c (external integration trigger).
- [ ] Steps 5–11 per SPEC §15 (ContextBuilder → local_chat/qwenaudio → local_sound →
      aiset settings UI + save/load menu → presentation/theme/l10n → demo plugin →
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
  coordinator; current revision 8 (step 4a).