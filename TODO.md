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
      kind screen_chat), same-mode+policy retarget constraint, duplicate_call/invalid_parent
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

- [x] **step4b-1** (accepted 2026-12-03, independently re-verified): N4-01…04 closed +
      default-kind trust & same-mode retarget revalidation tests; storage timeout policy
      (10 s default, validated); persistent TaskStore: DurableTaskStore snapshot base,
      FileTaskStore (atomic+.bak), IndexedDbTaskStore (lib/storage/, js_interop, conditional
      factory; compile-verified only), TaskRecord.epoch required/persisted, restart marking
      (interrupted, no auto-resume), Random.secure ids, bootstrap final-store init/flush
      ordering. Checks: analyze clean, flutter 16/16, sdk 95/95, core 158/158, Python 27+26,
      sync hashes unchanged, build web OK. ARCHITECTURE rev 10.

- [x] **step4b-2** (accepted 2026-12-03, independently re-verified): built-in tools in
      lib/tools/ — Brave web_search/web_fetch (research-confirmed endpoints; snippet caps
      local — Brave removed its params 2026-07-31), memory_read/memory_write + MemoryStore
      service (in-memory/durable/file/IndexedDB `aiui_memory`), json5 export/import,
      HTTP/secrets/config seams, ToolExecutionException (secret-free, 500-char cap).
      Checks: analyze clean, flutter 40/40, sdk 95/95, core 165/165, Python 27+26, sync
      hashes unchanged, build web OK. ARCHITECTURE rev 11. F1 HIGH (Brave no-CORS) →
      **RESOLVED by user decision 2026-12-03**: Brave built-ins native-only; Web
      search/fetch via same-origin MCP server preset by default (MCP in Stage 1).
      Recorded in SPEC_.md (confirmed requirement); implementation: step4b-fixes
      (conditional registration) + 4c (preset).

- [x] **step4b-review** (accepted 2026-12-03): verdict **fix round before 4c**. N4-01…04
      re-verified closed. Confirmed: R4B-01 (high) Brave token forwarded across redirects
      (Dart copies X-Subscription-Token), R4B-02 (high) file-store data-loss windows
      (delete-on-rename-failure, backup rotation), R4B-03 operators_fallback missing
      (unrelated pages as fetch result), R4B-04 HTTP timeout per-phase not end-to-end,
      R4B-05 flush before plugin disposers, R4B-06 late-timeout phantom record writes,
      R4B-07 local search result cap, R4B-08 memory trim after confirmation, R4B-09
      task-id generator failure unresolved, R4B-10 docs (fixed by coordinator), T4B-01
      test gaps; H4B-01 multi-writer risk → coordinator decision: document/enforce
      single-writer ownership in Stage 1, multi-tab support later. Interrupted-as-error
      notification interpretation CONFIRMED defensible. → **step4b-fixes**.

- [x] **docs-readme-5** (accepted 2026-12-03): README — built-ins/stores implemented and
      registered; Web policy per SPEC_.md (interim wording «conditional registration in
      progress» — drop after step4b-fixes); MCP preset explicitly not implemented yet;
      .env/data-location notes; layout table updated.

- [x] **step4b-fixes** (accepted 2026-12-03, independently re-verified): R4B-01…09 + T4B-01
      fixed with regressions; H4B-01 single-writer documented + advisory OS lock; platform
      policy IMPLEMENTED (Brave native-only via capability seam; memory everywhere).
      Mechanisms: no redirect following (io+web), shared FileSnapshotBackend (backup
      rotation, restore-before-write, failure propagation), operators_fallback=false +
      same-host filter, end-to-end HTTP deadline, disposePlugins→flush→services order,
      TaskStore.discard late-write reconciliation, local result cap, exact-text memory,
      id-generator failure handling. SDK/API additions: AiuiPluginHost.disposePlugins,
      TaskStore.discard, SnapshotBackend.restoreSnapshot. Checks: analyze clean,
      flutter 55/55, sdk 95/95, core 182/182, Python 27+26, sync hashes unchanged,
      build web OK. ARCHITECTURE rev 12; SPEC_.md state → partially implemented
      (preset at 4c). Documented residual windows: process-exit before reconciliation
      discard; discard-write failure (diagnosed).

- [x] **docs-readme-6** (accepted 2026-12-03): interim-оговорка убрана; Web-политика описана
      как реализованная (Brave native-only, memory везде); MCP-preset по-прежнему честно
      «not implemented yet». После 4c — обновить MCP-предложения.

- [x] **step4b-refix-review** (accepted 2026-12-03): verdict **ready_for_step_4c**, no third
      fix round. R4B-01…09/T4B-01/H4B-01/platform policy re-verified. Residuals → 4c phase-0:
      N4B-01 (medium: disposePlugins public lifecycle guards — started-state, shared future,
      reject start-after-dispose), N4B-02 (web_fetch filter must compare port+scheme, not
      host only — coordinator decision: strict matching), N4B-03 (stub platform: lazy HTTP
      client so memory-only bootstrap starts), N4B-04 (docs — fixed by coordinator).

- [x] **step4c-mcp** (accepted 2026-12-03, independently re-verified): phase-0 N4B-01…03
      closed; MCP Streamable HTTP client (JSON-RPC/SSE, session/protocol headers, version
      negotiation, lifecycle, DELETE dispose), config/approval seam (SAFE-01: unapproved
      by default), startup discovery + sanitized namespacing + mode mapping (readOnlyHint→
      request else execute; per-server override; execute→confirmation), allow-lists,
      MCP-04 non-fatal unavailable, retry policy (no blind side-effect retries), Web
      `origin` preset (/mcp, Uri.base/injectable), lazy HTTP client, validator extended
      (allOf/anyOf/oneOf/local $ref; fail-closed otherwise). Live read-only smoke vs real
      MCP server OK (protocol 2025-06-18, 4 tools). Checks: analyze clean, flutter 80/80,
      sdk 98/98, core 191/191, Python 27+26, sync hashes unchanged, build web OK.
      ARCHITECTURE rev 13; **SPEC_.md platform amendment → implemented**. Step 4 complete
      pending review.

- [x] **docs-readme-7** (accepted 2026-12-03): README — MCP client + Web `origin` preset
      documented as implemented/wired; platform policy present tense; SAFE-01
      approve-before-connect; browser-runtime caveat honest; 7 root suites listed.

- [x] **step4c-review** (accepted 2026-12-03): verdict **fix round before step 5**.
      N4B-01…03 re-verified fixed; pagination/approval/preset/namespacing/redirects/
      validator positively verified. Confirmed: R4C-01 (high) session-404 replays execute/
      task calls unchecked (§7.10 violation), R4C-02 server error text not secret-redacted
      (token reflection), R4C-03 unbounded response reads + SSE-open-after-response loses
      valid results, R4C-04 tools/list without negotiated capability (MCP MUST),
      R4C-05 task-mode override skips confirmation, R4C-06 outputSchema discarded /
      structuredContent+content variants unvalidated, T4C-01 test gaps. → **step4c-fixes**.

- [x] **step4c-fixes** (accepted 2026-12-03, independently re-verified): R4C-01…06 + T4C-01
      fixed with regressions (app 80→105, core 191→192). Mechanisms: 404 re-init + replay
      only read-only (execute/task → uncertain_outcome, never replayed); McpSecretRedactor
      (all server tokens + BRAVE_API_KEY; code-only JSON-RPC errors); sendStreaming with
      4 MiB default cap + early completion on matching SSE id; capability gate (empty set
      without tools capability); confirmation for task-mode too; outputSchema/
      structuredContent/content-variant validation → invalid_result. Assumptions accepted:
      mimeType optional per MCP schema; outputSchema without structuredContent accepted;
      redaction at provider boundary (client internal). Checks: analyze clean,
      flutter 105/105, sdk 98/98, core 192/192, Python 27+26, sync hashes unchanged,
      build web OK. ARCHITECTURE rev 14. No SPEC_.md change (implements §7.6/7.10).

- [x] **step4c-refix-review** (accepted 2026-12-03): verdict **another bounded fix round**
      (round 2, final default). R4C-01/04/05 fixed; R4C-03 fixed with low residual.
      Open: N4C-01 (medium) redaction bypasses — raw inputSchema/name/target reach catalog/
      confirmation/model; string error.code accepted; trim mismatch; N4C-02 (medium) MCP
      result-shape gaps vs official schema (content required, boolean isError, resource_link
      name, outputSchema root type, explicit null); N4C-03 id-only response matching + CR-only
      SSE; N4C-04 ToolExecutionException.code spoofable; N4C-05 over-claiming tests;
      N4C-06 redaction expansion amplification. → **step4c-fixes2** (all six). ARCHITECTURE
      redaction claim softened to current truth. After round 2: coordinator verification;
      remaining blockers → escalate to user (two-round limit).

- [x] **step4c-fixes2** (accepted 2026-12-04, independently re-verified; final default round):
      N4C-01…06 closed with genuine regressions (app 105→124, core 192→195). Declaration-tree
      redaction complete (inputSchema keys/name/target; raw name only in closure; collision
      checks on redacted name); integer-only JSON-RPC codes; raw+trimmed secret forms;
      MCP result shapes enforced (content required, boolean isError, resource_link name,
      outputSchema root object → discovery-time server failure, explicit null rejected);
      shape-aware response matching; CR/LF/CRLF SSE; handler-code allowlist; non-expanding
      redaction + 1 MiB post-redaction bound. Checks: analyze clean, flutter 124/124,
      sdk 98/98, core 195/195, Python 27+26, sync hashes unchanged, build web OK.
      ARCHITECTURE rev 15 (full redaction claim restored). User commit 5548fc5 «4b/4c»
      captured the code; final test tweaks uncommitted. **Step 4 fully closed pending
      final verification.**

- [x] **step4c-final-verify** (accepted 2026-12-04): N4C-01…06 all CLOSED with genuine
      regressions; ARCHITECTURE rev 15 verified, no overstatement; NO new blockers,
      no escalation. **STEP 4 FULLY CLOSED** (MCP-01…04, SAFE-01, TOOL-01, A-08, A-10
      event level; live A-04/A-05/A-06 pending keys).

- [x] **step5-context** (accepted 2026-12-04, independently re-verified): session-scoped
      ContextBuilder (initial once; codex+enabled tools+memory+pending notifications;
      context.build hook; update/compress explicit UnsupportedError; modes enum);
      CodexSpec §8 complete (H3-02 CLOSED); PLG-09 REAL mappings CLOSED (router session
      scope via registry); ToolRuntime composition-root lifecycle CLOSED (step4a-3);
      MCP-04 open-session bridge test CLOSED; ComposableRouter (public Router unchanged);
      interrupted-answer fields. Checks: analyze clean, flutter 126/126, sdk 104/104,
      core 207/207, Python 27+26, sync hashes unchanged, build web OK. ARCHITECTURE rev 16.
      Known narrow edge (documented): session close during in-flight initial build can
      archive consumed notifications before append — optional hardening test.

- [x] **docs-readme-8** (accepted 2026-12-04): README статус — ContextBuilder в landed-списке,
      composition root описан, not-implemented = Qwen Audio/voice/chat-settings UI/real nodes;
      строка aiui_core исправлена («context next» убрано).

- [x] **step5-review** (accepted 2026-12-04): verdict **fix round before step 6**. A-14/PLG-09
      genuine; positives confirmed. Confirmed: R5-01 (high) notification ack two-write crash
      window + ack-before-finalization (loses completions, §7.4/A-09), R5-02 (race) duplicate
      task notification (live append vs initial build), R5-03 (high) bootstrap never resolves
      final registry Router (plugin full replacement unwired), R5-04 (high) closeSession
      disposal-before-cleanup breaks reopen gate on disposer failure (R2 class), R5-05
      shutdown doesn't close sessions / drain execute-task / track all timers, C5-01
      ContextResult drops CodexSpec metadata (step 6 needs it), T5-01 test gaps.
      → **step5-fixes**.

- [x] **step5-fixes** (accepted 2026-12-04, independently re-verified): R5-01…05 + C5-01 +
      T5-01 fixed with regressions (app 126→132, sdk 104→105, core 207→221). Mechanisms:
      atomic post-finalization markArchived (at-least-once, failure leaves pending) +
      session task-id claim dedup; bootstrap resolves FINAL Router after freeze, requires
      ComposableRouter else explicit StateError; exception-safe closeSession (finally-style
      cleanup, reopen gate always entered) + open rollback; shutdown closes sessions →
      bounded shared 2 s drain (interrupted marking, late results fenced) → plugins → flush
      → MCP → services; ALL runtime timers tracked/cancelled; ContextResult.selectedCodex.
      Checks: analyze clean, flutter 132/132, sdk 105/105, core 221/221, Python 27+26,
      sync hashes unchanged, build web OK. ARCHITECTURE rev 17. Accepted residual:
      live-delivered completions keep notificationPending (at-least-once cross-session;
      reviewer to assess).

- [x] **step5-refix-review** (accepted 2026-12-04): R5-01…04/C5-01 re-verified fixed.
      Verdict: step 6 allowed ONLY after a bounded phase-0 patch. N5R-01 (high, OPEN):
      execute pipelines paused in beforeCall/afterCall can invoke handlers/create timers
      after drain expiry/dispose (fence missing). N5R-02 (low, recommended): live-delivered
      completions keep notificationPending → cross-session duplicate; prefer atomic
      post-append markArchived. N5R-03 (low, ACCEPTED limitation): claim set grows
      O(notifications) per session — documented, no naive LRU. N5R-04 (low): router-drain
      catch swallows non-timeout errors. → **step6-phase0** (N5R-01/02/04), then nodes.

- [x] **step6-phase0** (accepted 2026-12-04, independently re-verified): N5R-01 late-work
      fence (`_fenced` set on drain expiry BEFORE interruption + in dispose; guards at
      every await boundary; pending confirmations resolved correlated; only interruption
      store ops bypass), N5R-02 live parentless append-then-archive (no cross-session
      duplicates; failure leaves pending), N5R-04 drain catch aggregates non-timeout
      errors. N5R-03 accepted limitation (documented). Checks: analyze clean,
      flutter 133/133, sdk 105/105, core 227/227, Python 27+26, sync hashes unchanged,
      build web OK. ARCHITECTURE rev 18. Test adjustments to live-archive semantics
      reported and accepted.

- [x] **step6a-nodeexec** (accepted 2026-12-04, independently re-verified): timeout/retry/
      fallback/required + `session.error` (fatal per NodeExecution.required) in the router
      pump; closes step2-F3. Checks: analyze clean, core 245/245 (was 227; +18), flutter
      133/133, sdk 105/105, Python 27+26, sync hashes unchanged. Decisions accepted
      (abandoned-on-timeout not recallable — documented; fallback one-hop by packet type
      with loop guard; failure-gate order; handler accounting under retries). F-RESTART:
      §13 «node restart by policy» has no Node/factory seam yet → tracked gap (factory step).
      **⚠ HEAD 8512c4d «6c done» is BROKEN (bare PLACEHOLDER, undeclared methods) — the
      user must commit the current working tree (3 router files) to replace it.**

- [x] **step6b-screen_chat** (accepted 2026-12-04, independently re-verified): screen_chat node
      (src stamping, owned confirmation responses, text.input+attachments), ChatBackend +
      ChatPresentationModel (SEP-01) + thin ChatPage + ChatPreparedDemoPage (shell home).
      Checks: analyze clean, flutter 159/159 (+26), core 245/245, sdk 105/105, Python 27+26,
      sync hashes unchanged, build web OK. **F1 fixed:** `.gitignore` `local_*` → `local_*.md`
      (the `local_*` pattern also matched the then-current chat node file, now
      lib/nodes/node_screen_chat.dart); AGENTS_.md correction proposal created.
      SDK has no node output/factory seam → injected emitter workaround (F2 → 6c phase 0).
      Platform file picker deferred (F3 → step 8).

- [x] **step6c-phase0-node-seam** (accepted 2026-12-04, independently re-verified): SDK
      `NodeHost`/`HostedNode` additive seam + RouterImpl `_RouterNodeHost` binding (src
      stamped, receive-path reused, fail-closed on non-SDK Packet); NodeScreenChat migrated
      off the injected emitter. Checks: analyze clean, flutter 162/162, sdk 107/107,
      core 248/248, Python 53, sync hashes unchanged. ARCHITECTURE rev 20. F1 (chat_demo
      compile fix) accepted as mandatory consequence; F3 (fail-closed restamp) accepted.

- [x] **step6c-qwen_live_sound_llm** (accepted 2026-12-04, independently re-verified): protocol-agnostic
      QwenRealtimeAdapter + Live dialect (qwen-audio-3.1-live /api-ws/v1/live), qwen_live_sound_llm
      HostedNode (session.update codex+tools, async tools round-trip, local cancel,
      transcript/text/response mapping, PCM 16k↔24k framing), native Bearer WSS + Web
      same-origin proxy client (first-message auth), config seams (region default
      Singapore), canonical notification merge. Checks: analyze clean, flutter 184/184,
      sdk 107/107, core 248/248, Python 53, sync hashes unchanged, build web OK.
      ARCHITECTURE rev 21; SPEC_.md Qwen amendment → partially implemented. Findings
      F1–F10 accepted (documented Stage-1 limitations/heuristics). Follow-ups tracked.

- [x] **docs-readme-9** (accepted 2026-12-04): README статус — shell home = prepared чат-demo;
      screen_chat + chat UI и qwen_live_sound_llm (Live, qwenConfig seam, Web proxy client) в landed;
      not-implemented = sound_device / settings UI / theming-l10n / demo plugin. Обновлён и
      устаревший статус 6b (F1 — оправдано).

- [x] **step6c-review** (accepted 2026-12-04): verdict **fix round before follow-ups/step 7**.
      Positives confirmed: Live wire shapes match official docs; transcript deltas are
      INCREMENTAL (F10 closed); Bearer/no-key-in-URL/first-message-auth verified; canonical
      merge + src restamping correct. Confirmed: R6C-01 (high) `_activeResponse` never
      reset → multi-turn broken (no response.started on 2nd turn), R6C-02 (high) post-cancel
      function calls still emit → side effects after barge-in (§6.4), R6C-03 (high) Web
      proxy accepts `http` → key over plaintext WS (violates TLS binding), R6C-04 WS
      terminal cleanup, R6C-05 DashScope key missing from MCP redaction, R6C-06 single
      `_inputFrames` shared across streams, R6C-07 provider event_id discarded (no §5
      dedup), T6C-01 test gaps, H6C-01 alt model unverified. → **step6c-fixes**.

- [x] **step6c-fixes** (accepted 2026-12-04, independently re-verified): R6C-01…07 + T6C-01
      + H6C-01 fixed with regressions (app 184→205). Mechanisms: response-state reset after
      terminal events (multi-turn fixed); post-cancel suppression of ALL model events +
      provider response_id preservation (cancelled-response calls rejected); HTTPS-only
      Web proxy (loopback http dev exception + warning); idempotent WS termination +
      bounded close handshake; DashScope key in central redaction; per-stream input
      framers; provider event_id propagation + inbound dedup; real ToolRuntime round-trip
      test; verified-model restriction. Checks: analyze clean, flutter 205/205,
      sdk 107/107, core 248/248, Python 53, sync hashes unchanged, build web OK.
      ARCHITECTURE rev 22 (WSS claim restored); SPEC_.md frontend-model line updated.
      Test adjustment (cancel test lifts via input transcript) accepted.

- [x] **step6c-refix-review** (accepted 2026-12-04): verdict — final bounded patch, then
      coordinator verification (no further broad review). R6C-01/03/04/05/06/07, T6C-01,
      H6C-01 fixed. R6C-02 NOT fixed: immediate post-cancel audio/text ids not recorded
      into the cancelled set, and wrapper-level `event['response_id']` ignored → late
      cancelled-response function call still executes after suppression lifts. Low
      residuals: N6C-01 (64-FIFO eviction of cancelled ids), N6C-02 (non-injective colon
      event-id namespace), N6C-03 (lazy redaction — future, accept), N6C-04 (bounded
      seen-cache eviction — accepted boundary). → **step6c-finalfix**.

- [x] **step6c-finalfix** (accepted 2026-12-04, independently re-verified; no further broad
      review per reviewer): R6C-02 closed (single `_blocksModelEvent` gate, all model events;
      every supplied response_id retained while suppressed, rejected after lift; wrapper→
      inner→item resolution), N6C-01 session-lifetime cancelled ids, N6C-02 injective
      event-id encoding. Checks: analyze clean, flutter 208/208, sdk 107/107, core 248/248,
      Python 53, sync hashes unchanged, build web OK. ARCHITECTURE rev 23.
      **STEP 6 FULLY CLOSED** (screen_chat + qwen_live_sound_llm Live; live A-01/A-13 pending key).

- [x] **step7a-audio-converters** (accepted 2026-12-04, independently re-verified): lib/audio/
      pcm_converter.dart — PcmFormat/AudioConverter/AudioConverterFactory + windowed-sinc
      (Blackman 8-zero-crossing) mono resampler (s16le/f32le), streaming convert/flush;
      qwen_live_sound_llm accepts non-16 kHz mono input and resamples to 16 kHz (F3 CLOSED); output
      stays 24 kHz. Checks: analyze clean, flutter 218/218, sdk 107/107, core 248/248,
      Python 53, sync hashes unchanged, build web OK. ARCHITECTURE rev 24. F7A-01…06
      accepted (documented).

- [x] **step7b-1-sound-device** (accepted 2026-12-04, independently re-verified): sound_device
      node (full-duplex capture/VAD, barge-in cancel + epoch-cleared playback buffer +
      playback.progress, audio_variant honest, stale drops) + PlatformAudioBackend/Vad
      seams + fake-backend tests. Checks: analyze clean, flutter 229/229, sdk 107/107,
      core 248/248, Python 53, sync hashes unchanged, build web OK. ARCHITECTURE rev 25.
      F7B1-01 (no event_in → stop-button cancel via composition seam; open decision),
      F7B1-02 (progress epoch ordering) recorded.

- [x] **step7b-2-platform-audio** (accepted 2026-12-04, independently re-verified): Web
      capture/playback backend (getUserMedia + ScriptProcessorNode capture framed at the
      AudioContext rate + resampled; AudioBufferSourceNode playback with currentTime-based
      ACTUAL progress; deviceUnavailable on permission denial/track end/device loss) + native
      stub (explicit unavailable) + conditional factory + lazy bootstrap service (no mic/
      AudioContext at startup). Honest processing: effective AEC never asserted;
      `effectiveInferred` marks inferred NS/AGC, signal never `raw` when processing requested.
      Checks: analyze clean, flutter 253/253, sdk 107/107, core 248/248, Python 53, sync
      hashes unchanged, build web OK. ARCHITECTURE rev 26. F7B2-01 (audio_variant honesty →
      step7-finalfix), F7B2-02 (permission-prompt start future; accepted), F7B2-03 (secure
      context → uitester), F7B2-04 (AudioWorklet), F7B2-05 (dispose) tracked.

## In progress

- [ ] **stage1-acceptance** (coordinator): §14 acceptance matrix (A-01…SAFE-01) — map each criterion
      to implemented+verified / event-level-only / live-pending (key/server). Then the Stage-1
      completion summary + remaining follow-ups.

## Debug workflow (SPEC_.md amendments 2026-12-05; client side done)

- [x] **step-debug-tooling** (accepted 2026-12-05, coordinator-verified): `tool/inject_debug_secrets.py`
      (injects `debug_secrets`, never prints values); `debug_secrets` config subtree (secret:true,
      stripped on export/import/repair in release, seeds `OverlaySecretsProvider` in debug only);
      `debug.server_base_url` (debug-only server origin override for MCP origin preset + qwen_live_sound_llm
      Web proxy; `QwenConfig.debugLocalServer` permits RFC1918/127.0.0.0-8 in debug). flutter 427,
      sdk 111, core 268, Python 61, web debug+release build OK. ARCHITECTURE rev 37. F2 (debug
      branch visible in release UI), F4 (helper `--name` strictness) → optional follow-ups.

## Queued (deferred follow-ups)

- [x] **step-voice-graph** (accepted 2026-12-05, coordinator-verified): committed
      `assets/voice_graph.json5` (sound_device ↔ qwen_live_sound_llm + screen_chat, 4 links); bootstrap builds
      the production RouterImpl from the graph (Qwen-config-gated, plugin seam intact) + exposes
      `AiuiRuntime.voiceGraph`; shell uses VoiceChatPage/RouterChatBackend (explicit mic start,
      demo fallback). + **step-voice-graph-fixes** (F1 capture-on-playback removed; F2 mic ARB
      labels). flutter 435, sdk 111, core 268, Python 61, build web OK. ARCHITECTURE rev 38.
      Remaining for live voice: browser-runtime test (localhost/HTTPS + local server + secrets).
- [x] **step-ui-fixes** (accepted 2026-12-05, uitester-verified on rebuilt dart2js bundle): UI-01
      blocker fixed (`yue` → `zh-Hant` framework chrome via `lib/l10n/aiui_localizations_delegates.dart`
      + `frameworkSafeLocale` English fail-safe), UI-02 (snackbar in new locale), UI-03 (floating +
      route-scoped snackbar), UI-04 (hidden `_CjkFallbackWarmup` primes web CJK font), UI-05 (nav
      ListTile wrapped in Material). flutter 442, sdk 111, core 268, Python 61, build web OK.
      ARCHITECTURE rev 39. Residual: UI-07 (stray trailing quote in aiset non-default value a11y
      labels — low, in `packages/aiset_flutter`; coder's regression asserts single quote, uitester
      sees doubled in web DOM → snapshot-quoting vs real DOM unresolved).
- [x] **step-proxy-contract** (accepted 2026-12-06, coordinator-verified): Web Qwen → aiui_services
      provider-proxy pipe `/ws/v1/proxy/dashscope/api-ws/v1/live?aiui_base=…&model=…` (no auth frame),
      creds in subprotocol `aiui.v1, aiui.auth.<b64url>, aiui.key.<b64url>`; new secret
      `AIUI_SERVER_API_TOKEN` + `debug.server_api_token_ref`. Native unchanged (Bearer). flutter 448.
      + **step-qwen-error-diagnostics** (accepted): missing token/key name the exact config field;
      proxy refusal envelope + close code/reason surfaced. flutter 453. ARCHITECTURE rev 40.
- [x] **step-record-panel** (accepted 2026-12-06, coordinator-verified): sound_device `captureLevel`
      (broadcast Stream<double> RMS) + `stopCapture()`; `RecordingPanel`/`LevelHistory` (state badge +
      rolling ~2 s amplitude graph + `chat-start-voice` mic toggle via RouterChatBackend.start/stop);
      5 ARB keys ×5 locales. flutter 468, sdk 111, core 268, Python 62. ARCHITECTURE rev 41.
      R3 (restart capture from suspended/unavailable) — pre-existing, deferred.
- [x] **step-voice-panel** (accepted 2026-12-06, coordinator-verified): NodeQwenLiveSoundLLM
      `connectionState`/`connectionChanges` + `disconnect()`/`reconnect()` (hang-up closes provider WS
      only); RouterChatBackend.hangUp/reconnect + `inputTranscripts` ("Heard:" line); sound_device
      `captureFrames` (PCM Float32) + self-written FFT (`lib/audio/fft.dart`) → 24-band spectrum + 5 s
      waveform (`live_audio_indicators.dart`). flutter 490, sdk 111, core 268, Python 62.
      ARCHITECTURE rev 42. No pub dependency added.
- [x] **step-model-events-debug** (+ step-usage-fix, accepted 2026-12-06): QwenRealtimeCallbacks
      `onServerEvent`/`onUsage` → NodeQwenLiveSoundLLM `serverEvents`/`usageChanges` (compact, audio-elided,
      redacted summaries); `debug.model_events_log` (bool, default false, live) gates a 200-entry event
      log in the panel; usage readout (QwenUsageTotals) = latest CUMULATIVE value per field (provider
      sends cumulative `seconds`), reset on reconnect. flutter 496, sdk 111, core 268, Python 62.
      ARCHITECTURE rev 43. F2: stale "accumulated usage" wording in router_chat_backend.dart:94 +
      recording_panel.dart:88 (comments only) — deferred.
- [x] **step-layout-and-log** (accepted 2026-12-06, coordinator-verified): `ui.layout.max_width_px`
      (default 600) + `ui.layout.width_percent` (default 100) → `AiuiContentWidth.effectiveWidth`
      (100=full width; else threshold then percent-share with pixel floor); model-event log
      drag-resizable + SelectionArea + copy-all (`voiceModelEventsCopyAll`); compact breakpoint stacks
      the recording panel vertically (320 px floor / 360 px clean). flutter 506, sdk 111, core 268,
      Python 62. ARCHITECTURE rev 44. content_max_width now unused by AiuiContentWidth (still in
      tokens/conversation) — note.
- [x] **step-log-filter-perf** (accepted 2026-12-06, coordinator-verified): audio-delta coalescing
      (500 ms, no-listener guard) fixes the log choking audio; include/exclude substring filter
      (quotes keep spaces, `-` exclude, `+`/bare include, case-insensitive); word-wrap + truncation
      toggles; tooltips on all panel controls (incl. filter syntax); flag moved to
      `diagnostics.model_events_log` (default false, release-capable, legacy `debug.*` migrated).
      flutter 514, sdk 111, core 268, Python 62. ARCHITECTURE rev 45. F1 (transcript deltas not
      coalesced) / F2 (filter tooltip vs text selection) — optional.
- [x] **step-resize-handle-position** + **step-resize-direction** (accepted 2026-12-06): log resize
      handle moved to the bottom edge (travels with it); drag down grows / up shrinks.
      flutter 514. F-RESIZE-1 resolved.
- [x] **step-width-drag-and-model-string** (accepted 2026-12-06, coordinator-verified): Qwen model =
      free-text (no enum; hint lists the 2 ids), `modelIsVerified` + non-fatal `qwen_model_unverified`
      warning, provider stays enabled; `AiuiContentWidth` right-edge drag resize (session-only,
      clamped, active only in the percent branch). flutter 518, sdk 111, core 268, Python 62.
      ARCHITECTURE rev 46. SPEC_.md: model free-text amendment. F3 (resize-handle tooltip/semantics
      label) — deferred follow-up.
- [x] **step-settings-screen-audit** (accepted 2026-12-06, coordinator-verified): classified our vs
      aiset. OUR fixes: 840 px shared form column + Flexible label (label↔value gap), storage/revision
      wrap, compact-collapsed appearance panel, Reset theme clears nested overrides (was pinning
      defaults), `showAbsent = true` (theme palette roles visible), dropdowns disabled while applying.
      AISET (in local_aiset_bug_report1.md): AISET-1 toolbar/search scroll away, AISET-2 fixed 260 px
      name column, AISET-3 absent-key view; AISET-4 "batch not summed" CLEARED (batch sums correctly).
      flutter 523, sdk 111, core 268, Python 62. ARCHITECTURE rev 47.
- [x] **step-settings-collapse-and-sticky** + **step-conversation-width-and-ui-layout** (accepted
      2026-12-07, coordinator-verified): settings header "Collapse all"/"Expand all" buttons
      (→ controller.collapseAll/expandAll); AiuiConversationWidth uncapped at width_percent=100,
      capped at 800 below 100; Appearance panel exposes width share/threshold (ui.layout was
      descriptor-only in the stored skeleton); storage id/revision + error/palette text selectable
      (SelectionArea). aiset gaps → local_aiset_bug_report2.md (AISET-5 sticky chrome, AISET-6
      toolbar expand/collapse, AISET-7 non-selectable tree cells). flutter 531, sdk 111, core 268,
      Python 62. ARCHITECTURE rev 48.
- [x] **step-settings-apply-fix** (accepted 2026-12-07, coordinator-verified): ROOT CAUSE ours —
      aiset `set` requires parent containers; `_apply` now prepends `set <ancestor> {}` for absent
      ancestors in the same atomic batch (applies theme/density/language even on legacy docs without
      top-level `ui`). Discard clears the host refusal snackbar (dirty→clean). Appearance controls →
      responsive 4/2/1-column grid, compact 44 px dropdowns. flutter 537, sdk 111, core 268, Python 62.
      ARCHITECTURE rev 49. report2 unchanged (not aiset).
- [x] **step-qwen-realtime-config** + **step-qwen-realtime-adapter** (accepted 2026-12-07,
      coordinator-verified): QwenDialect {live, realtime}; PRIMARY model `qwen3.8-omni-flash-realtime`
      → `wss://{workspace}.{region}.maas.aliyuncs.com/api-ws/v1/realtime?model=…` (same workspace host
      as Live; path differs); preview
      (Live) unchanged. Dual-dialect wire adapter: realtime `session.update`(server_vad)+
      `input_audio_buffer.append`, `response.audio/audio_transcript.delta/.done`/`response.done`,
      `response.done.usage` tokens, `conversation.item.input_audio_transcription.*` → user transcript;
      workspace optional for realtime (required for Live). flutter 550, Python 62. ARCHITECTURE rev 50.
      SPEC_.md State → implemented. NOTE: live end-to-end against the Realtime endpoint still to confirm.
- [x] **step-model-presets** (accepted 2026-12-07, coordinator-verified): settings header "Quick model
      preset" (2 buttons: Omni-Realtime / Live preview) atomically set `providers.qwen.{model,region,
      voice=null}` via _apply (workspace untouched); active preset highlighted from effective model.
      flutter 555, Python 62. ARCHITECTURE rev 51.
- [x] **step-panel-view** (accepted 2026-12-07, coordinator-verified): panel workspace per
      spec_panel_view.md — standard (H=180, 1.5H–2H) + large (full-width resizable debug/chat) panels;
      drag-reorder, hide/show, `ui.panels` persistence; record (50–3000 Hz spectrum + left-scrolling
      waveform), tokens_turn/total, server; AiuiPanelRegistry plugin seam. flutter 576, sdk 111
      (SDK-FLAKE noted), core 268, Python 62. ARCHITECTURE rev 52. SPEC_.md §Panel workspace.
      Follow-ups: real aiui.services account client (balance/spend), full plugin panel lifecycle,
      browser runtime visual check.
- [x] **step-panel-gap-fix** + **step-panel-gap-schema** (accepted 2026-12-07): panels inset by `gap/2`;
      theme token `spacing.panel_gap` (default 8) in AiuiTokens/themes.json/spec_ui_theme.md + schema node.
      flutter 579. ARCHITECTURE rev 53. uitester: themes all apply; 18 design flaws (D1-D18) queued —
      D6 (appearance card clipped) high, D4/D5 (demo hook teal accent), D1/D3 chat/menu; aiset D11-D13 → report2.
- [x] **step-design-fixes** (accepted 2026-12-07, coordinator-verified): D6 (settings compact page-scroll),
      D4/D5 (demo ui.theme accent scoped to Demo preset), D1 (conversation capped 800 + centred), D3 (menu
      dedup), D2/D15/D16/D17 (bottom-anchor/status adjacency/panel hug/stop gating), D18 (Demo full palette),
      D8/D9/D10 (settings value column/rhythm/rules). aiset D7/D11/D12/D13 → report2 AISET-8..11. flutter 587.
      ARCHITECTURE rev 54. D14 → AISET-5 (covered).

## Queued (deferred follow-ups)

- [ ] **step8b-followups** (→ coder_local once dispatchable): F8B-01 (descriptor-invalid doc →
      expose violated rules), F8B-03 (list Web `origin` preset read-only in MCP screen), F8B-04
      (SDK `defaults` doc → root-shaped), F8B-06 (Android rotation/pending-result + MIME + cache
      cleanup), F8B-07 (missing regressions). Decision F8B-05: path-only import diff accepted.
- [ ] F-02 (namespaced ARB/route/asset collision detection at build/freeze — step3 F-02).
- [ ] Realtime dialect adapter (qwen_live_sound_llm), reference WS proxy, browser-runtime Web proxy test,
      uitester browser runtime (HTTPS). Node disposal/lifecycle hook (F-RESTART).

## Done (step 11)

- [x] **step11-aiui-live-sound-llm-node** (accepted 2026-12-05; coordinator-verified): `aiui_live_sound_llm` stub node
      (kind `aiui_live_sound_llm`, thin pipe audio_in/event_in → audio_out/event_out, no tools/context;
      UnavailableAiuisrvTransport → non-fatal `aiuisrv_unavailable`; AiuisrvTransport seam;
      tool/task events rejected `aiuisrv_unsupported_event`). Checks: analyze clean, flutter
      396/396, sdk 111/111, core 268/268, Python 53, sync fb8a6911…/8d6a75e4…, build web OK.
      ARCHITECTURE rev 35.
- [x] **step11-docs** (accepted 2026-12-05): docs/{system,build,plugins}.md per SPEC §17.4 (brief,
      cross-linked, honest Stage-1 status). Fixed stale .env.example comment + ARCHITECTURE §3
      Settings/Secrets bullets. Demo-plugin-is-part-of-delivery (SPEC_.md) + .gitignore re-include.

## Done (step 10)

- [x] **step10-demo-plugin** (accepted 2026-12-05; coordinator-verified): SPEC §12 demo plugin +
      F-2 + F-9. Plugin `plugins/demo/` (id `demo`, package `aiui_demo_plugin`) exercises
      context.build hook, SettingsContribution plugins.demo.settings, menu+screen codices editor,
      get_current_time tool, Demo theme preset + ui.theme, namespaced ARB (en/ru/zh-Hans/yue);
      DEMO-01…08 covered. New SDK seam `PluginSettingsAccess` (approved, ESC-SDK-01). F-2:
      disablePlugin filters all runtime registrations + startAll skip (settings kept editable).
      F-9: one Brave policy. Checks: analyze clean, flutter 391/391, sdk 111/111, core 268/268,
      Python 53, sync (pubspec fb8a6911…/plugins 8d6a75e4… — demo plugin now generated), gen --check
      ok, build web OK, dart analyze plugins/demo clean. ARCHITECTURE rev 34. DEC-01 (id=demo)
      accepted; F10-01 (screen AppBar title) + F10-02 (F-2 startup-only) → follow-ups; F-02
      (collision detection) still open.

## Done (step 9)

- [x] **step9b-budget** (accepted 2026-12-05; coordinator-verified): SPEC §7.10 runtime budget
      enforcement. `ToolBudgetLimiter` (core) + ToolRuntime integration (concurrency at admission,
      rate/session/volume at start, duration+result-volume at completion); errors
      rate_limited/session_budget_exceeded/concurrency_limit/duration_budget_exceeded/
      volume_budget_exceeded; never retried. Settings flow via AppConfigToolBudgetResolver
      (defaults + per_tool field merge). F1/F2: explicit `intl`+`flutter_localizations` deps +
      `flutter: generate: true` + `l10n.yaml` (committed generated output; `flutter gen-l10n`).
      Checks: analyze clean, flutter 376/376, sdk 109/109, core 268/268, Python 53, sync
      (pubspec 52183e01…/plugins a64520fa…), gen --check ok, build web OK. ARCHITECTURE rev 33.
      F9B-01 accepted (generate:true deviation reported); F9B-04 (default max_concurrent_calls=1)
      noted for release.

- [x] **step9-theme-l10n** (accepted 2026-12-04; coordinator-verified — tester returned empty,
      fallback full suite green): SPEC §16 theme/l10n + H3-03. Semantic tokens → Material 3 +
      aiset AisetTheme; resolution built-in → preset → stored ui → ThemeProvider (`ui.theme` last);
      live theme/locale change; adaptive compact/medium/expanded; ARB en/ru/zh/zh-Hans/yue +
      intl; independent UI/STT/LLM/TTS languages; H3-03 single `buildUiContent` adapter. SDK:
      additive `ThemeProvider` contract. Checks: analyze clean, flutter 373/373, sdk 109/109,
      core 248/248, Python 53, sync identical (c7e43937…/a64520fa…), build web OK. ARCHITECTURE
      rev 32. F1/F2 (transitive intl/flutter_localizations; gen-l10n) → step9b.

## Done (step 8)

- [x] **step8b-settings-ui** (accepted 2026-12-04; tester-verified, 0 blockers): settings tree via
      `settings.page` slot (AisetEditorController), menu Save/Load (+diff/review/confirm/advisory
      policy), MCP approval UI (`approved` default false, import resets `approved:true`, Web origin
      preset approved), Android `aiui/file_picker` handler, attach gated on picker, F-1 repair path,
      F-3/F-4/F-5/F-7 closed. Checks (tester): analyze clean, flutter 360/360, sdk 109/109,
      core 248/248, Python 53, gen --check, sync identical (c7e43937…/a64520fa…), build web OK,
      build apk OK (extra) + 14/15 probes + real-browser session. ARCHITECTURE rev 31. Residuals →
      step8b-followups: F8B-01 (descriptor-invalid rule list), F8B-03 (origin preset invisible),
      F8B-04 (defaults root-shaped doc), F8B-06 (Android rotation/MIME/cache), F8B-07 (tests);
      F8B-05 (path-only diff) accepted; F8B-02 (docs) → rev 31 + docs-readme-11.

- [x] **step8a-fixes** (accepted 2026-12-04; verified by tester, independently spot-checked):
      R8A-01…09 + T8A-01 closed. Plugin settings contributions collected before AppConfig open +
      mounted via DescriptorFragment/MountLayer; ONE effective-candidate validator shared by
      open/probe/import; inert-extension preservation (ImportUnknownNodes.keep); plugin tool
      enable; picker maxBytes preflight; stored-doc migration + mandatory backup; reload-result +
      save-outcome reporting. Checks (tester): analyze clean, flutter 346/346, sdk 107/107,
      core 248/248, Python 53, sync identical (c7e43937…/a64520fa…), build web OK + 14 functional
      probes (all pass). ARCHITECTURE rev 30. Non-blocking findings → tracked: F-1 (invalid doc
      → unavailable runtime, no repair/issues) F-2 (plugins.<id>.enabled declared-not-enforced,
      decide before step 10), F-3/F-4 (dead/overwrite API), F-5 (import always restartRequired),
      F-6 (ARCHITECTURE — done rev 30), F-7 (SDK test), F-8 (2 weak repo tests — probe covers),
      F-9 (braveEnabled vs braveToolsIncluded seam), F-10 (plugin-before-builtin order — OK).

- [x] **docs-readme-10** (accepted 2026-12-04): README — env/`.env` secrets (AIUI_ENV_FILE, env
      wins; Web empty by policy), one `aiui.config` (native `<app-data>/settings.json5`,
      AIUI_CONFIG_FILE override; Web IndexedDB), settings foundation in landed list; removed stale
      "sound_device not implemented" + ".env not read" claims; not-implemented = settings UI
      (step8b), theming/l10n, demo plugin.

## Queued (after step 8 / interleavable)

- [ ] Realtime dialect adapter (qwen_live_sound_llm fallback) — SPEC_.md partial-implementation follow-up.
- [ ] Reference WS auth proxy (dev/acceptance tooling) + browser-runtime Web proxy test.
- [ ] uitester browser runtime (HTTPS secure context): capture/playback/progress/barge-in/suspend,
      H7B2-01 audible-vs-context-clock, IndexedDB stores, WebHttpClient SSE, Web `origin` preset.

- [x] **step8a-settings-foundation** (accepted 2026-12-04, independently re-verified): SPEC §10
      non-visual foundation. One `aiui.config` AppConfig (schema_version 1) with Stage-1 branches;
      typed schema + defaults + English descriptors + cross-field validation + version-gated
      migration; IndexedDB (Web) / native `settings.json5` (+backup/LKG) storage; app-private
      dirs (XDG/AppSupport/%APPDATA%/Android) for config+task+memory (systemTemp no longer a
      destination); credential_ref → env/.env secrets (never exported); headless export/import-
      review/commit controller (§10.3, replaceDocument); injectable Web/native file-picker seams
      (cancel-safe); tools→MCP/Qwen/budgets mapping; MCP servers unapproved-until-approval;
      Brave branches absent on Web. Checks: analyze clean, flutter 328/328, sdk 107/107,
      core 248/248, Python 53, sync identical (pubspec c7e43937… — new `web` dep; plugins
      a64520fa… unchanged), gen --check ok, build web OK. ARCHITECTURE rev 29. F1 (native
      MethodChannel handler → step8b), F2 (budget enforcement → step9), F3 (MCP approval UI →
      step8b), F4 (secure-storage adapter → later), F5 (Android path verify on device), F6
      (repair/import path → step8b) tracked.

## Done (step 7 fixes)

- [x] **step7b-finalfix** (accepted 2026-12-04, independently re-verified): N7B2-01…03 fixed
      (app 267→279). N7B2-01 = zero-sample final marker (never dropped by overflow, never
      counted as played) decouples stream-end from audio → timeline released for every end
      (incl. empty Qwen end); N7B2-02 = atomic reserve+schedule with rollback (no phantom
      backlog/progress); N7B2-03 = CaptureSupersededException surfaced after cleanup on both
      superseded paths, else original error. Checks: analyze clean, flutter 279/279, sdk 107/107,
      core 248/248, Python 53, sync hashes unchanged, build web OK. ARCHITECTURE rev 28.
      **STEP 7 FULLY CLOSED** (converters + sound_device node + Web backend/stub + all fixes).

- [x] **step7b-refix-review** (accepted 2026-12-04): verdict — final bounded patch (N7B2-01…03),
      no further broad review. R7B2-01 (partial, residual = N7B2-03), R7B2-02/03/04/05 fixed;
      R7B2-06 fixed with new edges. New source-proven defects: N7B2-01 (finalSeen only via
      droppable finalChunk → unbounded per-stream timeline; Qwen empty end → no finalChunk),
      N7B2-02 (play reserves timeline before scheduling; throw → phantom backlog/false progress),
      N7B2-03 (superseded cleanup rethrows original error instead of CaptureSupersededException).
      Refactor seam (WebAudioBackend/WebAudioDriver) assessed clean; factory delegation correct.
      → step7b-finalfix.

- [x] **step7b-fixes** (accepted 2026-12-04, independently re-verified): R7B2-01…06 + T7B2-01
      fixed with regressions (app 254→267). Web backend split into pure `WebAudioBackend` +
      injectable `WebAudioDriver` (js_interop file = thin driver). Mechanisms: capture
      generation fence (`CaptureSupersededException`, supersede overlapping starts, recheck
      after every await); fail-closed post-acquisition setup; active+unavailable →
      deviceUnavailable; terminal playback-context teardown (timer/sources/timeline);
      `requestSatisfied => !effectiveInferred && …`; joint `scheduledUnplayedSamples` + pending
      admission vs `maxPlaybackBufferMs` (drop-oldest + audio.gap). Checks: analyze clean,
      flutter 267/267, sdk 107/107, core 248/248, Python 53, sync hashes unchanged, build web
      OK. ARCHITECTURE rev 27 (driver split, fence, fail-closed, bounded playback, ACTUAL→
      context-clock). Scope note accepted: one-line `platform_audio_backend_factory_web.dart`
      delegation due to the class move (interface touchpoint, not behavior).

- [x] **step7b-2-review** (accepted 2026-12-04): verdict — fix round before uitester/step 8.
      Positives: silent processor routing (no mic→speakers), no ordinary boundary double-count,
      stop cleanup, factories, lazy bootstrap, native stub all sound. Confirmed defects:
      R7B2-01 high (capture start/stop/dispose race), R7B2-02 (unguarded post-acquisition
      setup), R7B2-03 (active+unavailable → ready), R7B2-04 (terminal playback-context leak),
      R7B2-05 (requestSatisfied ignores effectiveInferred → inferred presented as verified),
      R7B2-06 (unbounded accepted playback vs §13), T7B2-01 gaps, H7B2-01 (context-clock vs
      audible → uitester). F7B2-01 diagnosis + F7B2-02 starting-state confirmed. → step7b-fixes.

- [x] **step7-finalfix** (accepted 2026-12-04, independently re-verified): F7B2-01 — `_audioVariant`
      now derives from `AudioProcessingInfo.raw`; `effectiveInferred` → non-raw variant `inferred`
      (honest, §4.2), genuinely unprocessed still `raw`. `audio_variant` flows via `extraFields`
      (no schema enum). Checks: analyze clean, flutter 254/254, sdk 107/107, core 248/248,
      Python 53, sync hashes unchanged, build web OK.

## Tracked gaps (accepted deferrals, with deadlines)

- [ ] `plugins.<id>.enabled` enforcement (step8a-fixes F-2): declared in the descriptor but never
      consulted — a "disabled" plugin still registers/starts and its tools reach the model.
      SPEC §10.4/§11.2 require runtime enable/disable. Decide + wire before the demo plugin
      (step 10): honour the flag in start()/tool registration.
- [ ] Brave seam consistency (step8a-fixes F-9, info): descriptor `includeBraveTools` (compile-time)
      vs runtime `braveToolsEnabled` are independent — injecting false on native leaves Brave
      branches; true on Web registers tools without settings. Reconcile at step 10/embedding.
- [ ] `_audioVariant` honesty (step7b-2 F7B2-01): sound_device labels the variant `raw` via
      `effective.isRaw` even when processing is inferred (`effectiveInferred`) — switch to
      `processing.raw`/an `inferred` variant. → **FIXED** in step7-finalfix (2026-12-04):
      `_audioVariant` = `inferred` when `effectiveInferred`, else `processing.raw` → `raw`,
      else `aec`/`ns`/`agc` joined; `audio_variant` lives in `extraFields` (not a schema enum).
- [x] AudioWorklet capture (step7b-2 F7B2-04): replaced `ScriptProcessorNode` with an
      `AudioWorkletNode` (inline Blob module) in the Web driver (T63, 2026-12-13);
      `ScriptProcessorNode` remains only as a fallback. Same for main-thread resampling.
- [ ] WebAudioBackend.dispose() (step7b-2 F7B2-05): exposed but not in the interface; the
      composition root should call it when it owns the backend (wiring step).
- [ ] Browser runtime audio verification (step7b-2 F7B2-03): getUserMedia needs a secure
      context; `http://flutterdev:8080` shows `deviceUnavailable` — uitester must use
      HTTPS/localhost mapping for capture/playback/barge-in/suspension checks.
- [ ] Full tool rate/volume budgets (SPEC 7.10): schema + validation landed in step8a
      (`tools.budgets` + per-tool); RUNTIME enforcement is step9. Brave tool settings are
      omitted on Web (step8a CLOSED the platform-policy side); real secrets/.env, enable
      state and app-private storage dirs landed in step8a. `policies.confirm_side_effects`
      enforcement + MCP approval UI → step8b.
- [ ] Namespaced ARB/route/asset collision detection at build/freeze time (step3 F-02;
      SPEC 11.2) — with the demo plugin (step 10), before any real plugin ships.
- [ ] Opaque UI contract typing revisit (step3 F-03; H3-03) — presentation step 9: ONE
      checked Widget adapter + builder-error handling, not scattered casts.
- [ ] Contract completeness (step3-review H3-02): SettingsBranch schema/defaults/descriptors/
      validation/migrations — CLOSED in step8a. ProviderFactoryFn typing (provider steps) —
      before claiming full SPEC support / demo plugin. (CodexSpec §8 fields DONE at step 5.)
- [ ] sound_device control-port decision (step7b-1 F7B1-01): SPEC §9.1 gives sound_device no
      `event_in`, so router-issued `cancel` (stop button / device loss) cannot reach it via
      the graph; Stage 1 uses the composition seam (stopPlayback()/handleCancel()). Decide:
      add an `event_in` control port (SPEC amendment) or keep the seam — before UI wiring.
- [ ] Node output/emitter + factory seam (step6b F2): Node.onPacket has no emission channel
      and NodeFactoryFn receives only an id — add a NodeHost/emitter (or return-output) seam
      at 6c so router-backed nodes send on their outputs without an injected emitter; verify
      default screen_chat-kind confirmation trust end-to-end.
- [ ] Platform file picker (step6b F3): injectable `ChatFilePicker` + config picker seams
      landed in step8a (Web download/open, native MethodChannel). Attach-button enablement +
      native platform handler → step8b.
- [ ] `audio.gap` events for dropped audio (step2 F5; §5 MVP=no, but §6.1 requires dropped
      audio to be reported by event AND diagnostics) — node-level emission done (step 7b-1);
      router/diagnostics counter side still open.
- [ ] Priority delivery for control events under multi-session saturation (step2 F4) —
      revisit when multi-session traffic becomes real; §6.3.7 network priority channel is
      an aiuisrv-protocol requirement (Stage 3).
- [ ] Optional router hardening tests (step2-refix-review coverage residuals, info):
      multiple concurrent draining handlers; exceptional close/reopen; close/cancel purging
      a not-yet-run or mid-quantum pump; dedup of router-queue-rejected events. Low priority.
- [ ] Optional SDK hardening tests (step3-refix-review residuals, info): service/slot
      core-priority ordering cases; fully nested lifecycle-failure combinations. Low priority.
- [ ] Step-6 integration assertion (step4a-refix-review assumption): real node wrappers
      (qwen_live_sound_llm/screen_chat) MUST stamp src themselves and ignore model-supplied envelope
      sources; model wrapper must not emit arbitrary confirmation events; verify default
      screen_chat-kind trust end-to-end when real nodes land.
- [ ] Native task-store directory: CLOSED in step8a — app-private dir resolver
      (`lib/storage/app_data_directory.dart`) now feeds config/task/memory; systemTemp no
      longer a destination; `AIUI_TASK_STORE_DIR`/`AIUI_MEMORY_STORE_DIR` remain overrides.
      Android app-private path (F5) needs on-device verification.
- [ ] Multi-writer/multi-tab store support (step4b-review H4B-01): Stage 1 documents and
      enforces single-writer ownership; revision-checked merging or cross-instance locking
      later (roadmap candidate).
- [ ] App-exit flush: main.dart dispose is unawaited; process exit can cut flush short —
      app-lifecycle observer hook (composition root now exists; step 6 wiring).
- [ ] Optional context hardening test (step5 assumption): session close during an in-flight
      initial build (consumed notifications archived before append). Low priority.
- [ ] IndexedDB task/memory stores browser runtime verification (compile-only so far) —
      uitester / Playwright pass when UI lands (step 6+). Same for WebHttpClient SSE/header
      parsing and the Web `origin` preset end-to-end.

## Next (SPEC §15 order)
- [ ] Steps 6–11 per SPEC §15: [6b ✓][6c Live ✓][7 converters+node+Web backend ✓] →
      follow-ups: Realtime dialect adapter, reference WS auth proxy (tooling), browser-runtime
      Web proxy test → 8 aiset settings UI + save/load menu (+ platform file picker, real
      .env/secrets, app-private storage dirs) → 9 presentation/theme/l10n → 10 demo plugin →
      11 aiui_live_sound_llm stub + docs + acceptance. Node disposal/lifecycle hook rides with the
      node registry (F-RESTART).

## Planned: aiui + aiui services v1 (SPEC_.md amendments 2026-12-04; NOT started)
- [x] Channel: `aiui_services_request.md` (requests/contracts/OPEN questions) ↔ answers
      file in the server source dir; server repo `/workspace/aiui_services/` (separate dev).
- [ ] Server: host the Flutter Web app (separate git in server tree); bootstrap params
      (relay/MCP/proxy/balance) discoverable from the load origin.
- [ ] Client: first-run wizard (Web, no local config store) → multilingual text + «OK»
      default config through the load-origin server.
- [ ] Connected mode: server-executed graph (mic audio → server → audio back) + client
      tool relay (server-issued tool calls executed on the client); `execution.mode`
      extension beyond standalone.
- [ ] MCP token provisioning from the server during setup (search + other tools via MCP).
- [ ] Server proxy: DashScope LLM + Brave search/fetch (client passes target+token;
      contract draft in aiui_services_request.md §3.3); WS auth proxy for Qwen Audio Live
      (§3.4); key-disclosure obligation stated to the user.
- [ ] Balance screen (server-connected only): spending package (balance + per-tool/model
      breakdown, §3.5); mobile top-up via Google/Apple (billing policy §3.3.1 — source
      pending server team).

## Waiting on user

- [ ] `.env` with Qwen Audio Live (DashScope?) and Brave keys — user places them himself
      (template `.env.example` from skeleton-1). Needed for live acceptance A-01…A-13;
      until then development uses a model emulator.
- [ ] Qwen Audio Live exact model name/endpoint confirmation (SPEC §20.1) — research at
      implementation of `qwen_live_sound_llm` (step 6), with the user's access.

## Standing rules

- Commits are made **only by the user** (instruction 2026-12-02). Agents never commit/push.
- `ARCHITECTURE.md` (binding source-folder layout, SPEC §17.3–17.4) is maintained by the
  coordinator; current revision 11 (step 4b).