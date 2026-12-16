# Testing

How to run the aiui test suites and where the tests live. Run results are
recorded in the applicable proposal/implementation records and history, not
here.

## Prerequisites

- **Flutter 3.50+** (Dart ≥ 3.14) and **Python 3** (stdlib only).
- `packages/aiset_flutter` cloned (read-only dependency) and
  `python3 tool/aiui.py sync` run (generates `pubspec.yaml` +
  `lib/generated/plugins.g.dart`). The built-in plugins `plugins/demo` and
  `plugins/skills` are tracked in the repository and required by the root suite.

## Commands

```sh
flutter test                                # app suite (test/)
(cd packages/aiui_sdk && dart test)          # SDK contracts (packets, registry)
(cd packages/aiui_core && dart test)         # router, tools, graph, context
python3 test/aiui_test.py                    # tool/aiui.py assembly
python3 test/gen_schema_test.py              # schema → Dart generator
python3 test/inject_debug_secrets_test.py    # debug-secret injection helper
flutter test plugins/skills/test              # skills plugin suite
flutter analyze
```

Checkpoint practice for UI-bearing changes: `flutter build web --debug` to
confirm the new code is present in the Web build (not tree-shaken away), and
`flutter gen-l10n` after ARB edits (`lib/l10n/generated/` is committed).

## App suite layout (`test/`)

- Root files, grouped by area: app shell and panel/presentation wiring (incl. the
  no-voice workspace: `panel_workspace_test.dart`, `non_voice_panels_test.dart`),
  router/voice-graph, nodes (`screen_chat`, `qwen_live_sound_llm`,
  `sound_device`, `aiui_live_sound_llm`, `aiui_graph`), settings (schema, runtime, storage,
  tools mapping, env; the
  progressive-disclosure modes incl. the full-mode risk warning:
  `settings_modes_test.dart`; the Set mode / AI providers / MCP servers
  panels: `settings_mode_panel_test.dart`, `settings_providers_panel_test.dart`,
  `settings_mcp_panel_test.dart`) and the
  end-to-end settings wipe (`delete_all_flow_test.dart`), tools/MCP, audio,
  theme/l10n (incl. `aiset_theme_extension_test.dart`: the aiset editor theme
  rides the aiui `ThemeData` in both brightnesses), bootstrap. Server-area root
  files: `server_client_test.dart` (account client),
  `server_stats_controller_test.dart` and `server_panel_test.dart` (panel
  states), `server_settings_section_test.dart` (Settings Server section and the
  panel's "Open server settings" action).
- `test/auth/` — key authentication: base58, BIP-39 mnemonic, key derivation
  (the pinned reference vector of `spec_auth_key_derivation.md`), ECDSA P-384,
  ML-DSA-65, identifier, `auth_client` handshake (outcome/error mapping,
  P-384→ML-DSA-65 fallback with re-challenge), `account_session`,
  `recovery_key_store` (io/web backends). `auth_fakes.dart` provides a fake
  auth server that verifies **real** P-384/ML-DSA signatures.
- `test/account/` — account windows: start screen gating, new-user flow,
  recovery-key entry (word-by-word validation), registration dialog, account
  settings section, delete-all danger zone (`delete_all_section_test.dart`),
  and the help buttons + registration recovery-key link
  (`account_help_and_links_test.dart`).
- `test/server/` — `fake_server_http.dart`, the shared fake HTTP transport
  for the aiui_services account-client tests.
- `test/account_shell_wiring_test.dart` — shell integration: the start screen
  appears only when no recovery key exists, and an active session's API token
  is forwarded to `ServerStatsController.setApiToken`.
- `test/server_stats_controller_token_test.dart` — the bearer-token seam: a
  token change rebuilds the client and reloads; older in-flight results are
  dropped by the token-epoch guard.
- `test/web/` — compile-only Web probe for the aiset embedding.
- Python tests: `aiui_test.py` (plugin assembly), `gen_schema_test.py`
  (generator, `--check` behavior), `inject_debug_secrets_test.py` (helper).

Contract and pure-runtime tests live in `packages/aiui_sdk/test/` and
`packages/aiui_core/test/`, not in this directory. The read-only aiset clone
ships its own suite under `packages/aiset_flutter/packages/aiset_flutter/test/`
(e.g. `theme_from_color_scheme_test.dart` pins the `AisetTheme.fromColorScheme`
bridge that aiui's theme registration consumes); it is not run by the commands
above.

## Not covered by automated tests

- Live interop with a real aiui_services server (account, auth, ledger): the
  server is being reworked; the client is tested against fakes only.
- Browser-runtime behaviour of the account windows (a uitester pass is
  tracked separately).
