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

## In progress

- [ ] **step6a-nodeexec** (coder, RE-DISPATCHED 2026-12-04 after local-LLM recovery):
      required/timeout/retry/fallback + session.error (SPEC §6.1/§13, closes step2-F3).
      Previous attempt failed on infrastructure timeout (no code changes); server healthy
      again (stream probe 200, first byte 0.27 s). Then 6b local_chat + UI, 6c qwenaudio.
      Coder model: local-llm/local-model (user instruction) — tasks kept smaller/explicit.

## Tracked gaps (accepted deferrals, with deadlines)

- [ ] Full tool rate/volume budgets beyond concurrency/timeouts/result-size (SPEC 7.10) —
      with the settings/limits layer (step 8). Step 8 must ALSO omit Brave tool settings
      on Web (platform policy, SPEC_.md) and wire real secrets/.env, enable state,
      policies.confirm_side_effects, app-private storage dirs.
- [ ] Namespaced ARB/route/asset collision detection at build/freeze time (step3 F-02;
      SPEC 11.2) — with the demo plugin (step 10), before any real plugin ships.
- [ ] Opaque UI contract typing revisit (step3 F-03; H3-03) — presentation step 9: ONE
      checked Widget adapter + builder-error handling, not scattered casts.
- [ ] Contract completeness (step3-review H3-02): SettingsBranch schema/defaults/descriptors/
      validation/migrations (step 8), ProviderFactoryFn typing (provider steps) — before
      claiming full SPEC support / demo plugin. (CodexSpec §8 fields DONE at step 5.)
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
- [ ] Native task-store directory: default falls back to systemTemp without HOME/XDG vars;
      production must set AIUI_TASK_STORE_DIR or inject a store — proper app-private dir
      wiring at step 8 (platform storage). Same for memory: AIUI_MEMORY_STORE_DIR.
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
- [ ] Step 4c: MCP client (Streamable HTTP, tools/list, allow-lists, namespacing, import
      safety SAFE-01; MCP-01…04) + **Web default same-origin MCP preset** providing
      web-search/web-fetch (SPEC_.md amendment 2026-12-03); validator subset extension for
      MCP schemas. Review after 4c (external integration trigger).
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
  coordinator; current revision 11 (step 4b).