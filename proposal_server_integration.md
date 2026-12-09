# aiui ↔ aiui_services server integration: stats + key auth + account windows

Status: in_progress
Approval: user decisions 2026-12-07 (auth wire contract → `spec_aiui_user_auth.md` target;
stats/balance display started in parallel; code placement → aiui own tree only)

## Scope and requirements

Integrate the aiui client with the aiui_services server:

1. **Server status / balance display (token auth)** — `GET /info` (unauth), `GET /api/v1/account`,
   `GET /api/v1/account/ledger` (`Authorization: Bearer <api_key>`), per
   `aiui_services/docs/aiui_client_api.md` §1/§2/§4. This replaces the `ServerPanel`
   placeholder (`ServerAccountSnapshot` seam) with real server-owned data.
2. **Key-based user authentication** per `aiui_services/spec_aiui_user_auth.md` (the current,
   refined target; the running server's `myapp-auth-v2` wire format and `SPEC_.md`'s post-quantum
   amendment are the outdated auth wording being reworked server-side). Client-side:
   base58check identifier, 12-word BIP-39 recovery key, ECDSA P-384 (default) / ML-DSA-65 key
   derivation, challenge → sign → proof, registration by e-mail, API-key issuance.
3. **Account windows** (client UX per `spec_aiui_user_auth.md` §14): "no seed" start screen,
   server registration (e-mail) window, and config buttons (register / show 12 words / enter
   12 words).

### Constraints / decisions

- **Code placement:** aiset-flutter is a shared, universal library (used outside aiui and cloned
  read-only at `packages/aiset_flutter/`). ALL aiui-specific crypto/auth/stats code lives in the
  aiui tree (`lib/`), never in `packages/aiset_flutter/`. New packages (if any) go under
  `packages/` as aiui-owned packages.
- **Crypto stack (to verify with a spike):** `pointycastle` (RIPEMD160, ECDSA P-384, SHA-2, HMAC,
  PBKDF2, base58) + `pqcrypto` (pure-Dart ML-DSA-65) + a BIP-39 wordlist (vendored asset or
  `bip39`). `pqcrypto` ML-DSA-65 viability on Web+native is a risk to validate first.
- **Secrets:** the recovery key (12 words) is the user's only secret; it must NOT be written into
  the exportable aiui.config in clear text. Storage location to be decided in the auth task
  (local aiset storage, separate from `AppConfig`).
- **Rebuild web at checkpoints** (`flutter build web --debug`); one writer per file set; user
  commits.

## Open questions (resolve before the crypto/auth tasks)

- **~~Exact key derivation~~ — RESOLVED (2026-12-07).** Pinned in `spec_auth_key_derivation.md`
  (HMAC-SHA512(key=seed, data=tag) expansion; P-384 `int(I[0:48]) mod n`, ML-DSA-65 `ξ=I[0:32]`
  → FIPS 204 `KeyGen_internal`), with a P-384 reference vector. Server team to mirror into
  `spec_aiui_user_auth.md` §5.
- **Signed-message separator**: proceeding with `|` (`aiui-auth|<alg>|<identifier>|<nonce>|<timestamp>`,
  per `docs/aiui_client_api.md` §3.3); flag to the server team for confirmation.
- **~~API-key storage / session~~ — RESOLVED (T3):** the API token is memory-only and re-obtained by
  re-signing with the recovery key (`refresh()`); never persisted or exported. The recovery key (12 words)
  is stored as its own document (`aiui.recovery-key`), separate from the exportable AppConfig.

## Implementation plan

- [x] **T1 — server status/balance client + panel** (done 2026-12-07): `lib/server/` client over the
  existing `HttpClientPort` (`GET /info`, `GET /api/v1/account`, `GET /api/v1/account/ledger`);
  `ServerAccountSnapshot` extended; `voice_chat_page` → `ServerPanel` wired with explicit
  no-key/no-origin/loading/error states; 17 new l10n keys ×5 locales; 25 new tests. flutter 612/612,
  analyze clean, web debug build OK. Deferred gap F1: Web-debug token plumbing (resolved secrets are
  local to `bootstrapAiui`, not on `AiuiRuntime`) — folded into T5, where the auth-obtained API key is
  wired into the stats controller anyway.
- [x] **T2 — auth crypto primitives** (done 2026-12-07): `lib/auth/` implements base58/base58check
  identifier, BIP-39 12-word mnemonic, PBKDF2 seed, HMAC-tag expansion, ECDSA P-384 (low-S, SHA-384,
  RFC 6979) and ML-DSA-65 (deterministic FIPS 204 `KeyGen_internal`). Reference P-384 vector
  reproduced exactly (identifier `1BMeexgXPw8LnbaFAeutQKi9kuNq1BFdm9`). ML-DSA deterministic keygen
  risk RESOLVED: `pqcrypto 0.4.5` `MlDsa.generateKeyPairSeeded` == FIPS 204, pk byte-identical to
  OpenSSL 3.5.5 hexseed, OpenSSL verifies the deterministic 3309-byte signature. Deps added:
  `pointycastle ^4.0.0`, `pqcrypto ^0.4.5`. 51 tests green; analyze clean. Note: `flutter build web`
  tree-shakes `lib/auth` until T3/T5 import it (use a dart2js entrypoint for JS checks meanwhile).
- [x] **T3 — auth client** (done 2026-12-07): `lib/auth/auth_client.dart` (challenge→sign→proof,
  typed outcomes/errors, P-384→ML-DSA-65 handshake fallback with re-challenge), `account_session.dart`
  (`ChangeNotifier`: login/register/refresh/restoreFromStore/signOut; API token memory-only),
  `recovery_key_store.dart` (+io/web/stub; own document `aiui.recovery-key`, separate from AppConfig).
  35 new tests (fake auth server verifies real P-384/ML-DSA signatures); full suite 698/698; analyze
  clean; web debug build OK; dart2js smoke-compiles `lib/auth` (closes T2 F2).
- [x] **T4 — account windows** (done 2026-12-07): `lib/presentation/account/` — `StartScreen` (modal,
  closable, §14: New user / Enter recovery key / Load config / disabled "recover-from-server" stub),
  `NewUserFlow`, `RecoveryKeyEntry` (word-by-word validation), `RegistrationDialog` (outcome/error
  mapping), `AccountSettingsSection` (register / show key / enter key + state label), plus shared
  helpers. 76 l10n keys ×5 locales; 26 widget tests. Full suite 724/724; analyze clean; web build OK.
  No shell wiring yet (T5). Deferred: server-side account-recovery-with-deletion flow.
- [x] **T5 — integration** (done 2026-12-07): `AiuiRuntime` now exposes `secrets`, `serverOrigin`,
  `httpClient`, `recoveryKeyStore`, `accountSession`, `serverStats`. Bootstrap resolves ONE origin
  (`debug.server_base_url` → `server.endpoint` (default `https://aiui.services`) → Web load origin) and constructs the store (always) and
  the session/stats (when an origin resolves); restores the recovery key fire-and-forget. Shell shows the
  `StartScreen` once when no key exists (New user / Enter key / Load config wired), places
  `AccountSettingsSection` above the settings tree (+ `accountSettingsSignIn` action), listens to
  `AccountSession` → `ServerStatsController.setApiToken(session.apiToken ?? debug secret)` (T1 F1 fixed,
  token-epoch guards stale in-flight results), and passes `serverStats` to `VoiceChatPage`. 736/736 tests;
  analyze clean; web build includes `lib/auth` + `lib/presentation/account` (T2 tree-shake closed).
  Known limitation: native with no server origin gets no account session/start screen (Web/debug-server
  builds show it).

Remaining (not code): live server interop (server rework to `/auth/proof` pending). Account-UI fixes
(T5c: F1–F11) and docs (`ARCHITECTURE.md` rev 55, `README.md`, `TEST.md`) are done; a live-browser aria
re-check of F1–F4 is still blocked by the pre-existing O2 blank-screen quirk (widget-semantics tests
cover them instead).

## Acceptance and verification

- `GET /info` + `GET /api/v1/account` + `GET /api/v1/account/ledger` render real server data in
  the `server` panel; error/unauth states are explicit.
- Identifier matches the server's base58check derivation (known vector).
- Full auth flow — challenge → sign → register (e-mail) → confirm → API key — is wired per
  `spec_aiui_user_auth.md`, with either algorithm, and unit-tested against mocks.
- Windows open/close correctly; 12-word entry validates word-by-word; no secret reaches config
  export, logs, or shared memory.
- `flutter analyze` + relevant `dart test` green; `flutter build web --debug` at checkpoints.

## Completed follow-ups (beyond the original T1–T5 plan)

The original T1–T5 plan was completed and then extended through T6–T21 (details in
`memory/history.md`): T6 auth challenge wire (`pubkey`), T7 `ElementGroup`, T8 `server.endpoint`
setting, T9 account-windows redesign + language switcher, T10 non-voice panel workspace,
T11/T12 delete-all-settings (+ `MemoryStore.clear`), T13 aiset theme integration
(`AisetTheme.fromColorScheme`), T14 docs, T15 server-panel account-state machine, T16 three
settings modes, T17 server-settings + error address, T18 help buttons + registration polish,
T19 "All settings" panel, T20/T21 cleanup + docs.
