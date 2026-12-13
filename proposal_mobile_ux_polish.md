# Mobile web polish — account dialogs, defaults, header status

Status: approved
Approval: owner "тестирую на мобильном web…" (2026-12-13)

## Items

1. **Dialog headers responsive.** The account dialogs' header `Row` (title +
   language switcher + help + close) squeezes the title on narrow screens. On
   narrow screens the title takes the full row and the buttons wrap to the next
   line. Apply to all such dialogs via a shared widget.

2. **Email registration parent close.** The window proposing e-mail registration
   (`NewUserFlow`) must close when its child (`EmailSentDialog`) is closed after
   a successful registration (not cancelled via X).

3. **"I've confirmed registration" button.** In the "Awaiting e-mail
   confirmation" panel (`AccountState.pending`), add a button that refreshes the
   account status (`AccountSession.refresh()`).

4. **Default graph = server_full.** A fresh install runs "All processing on the
   server" (`serverThinClientGraphNodes`), not the direct Qwen graph. Change the
   schema default `nodes` and `assets/voice_graph.json5`.

5. **Conversation panel 50% height on phone.** The bottom large (chat) panel
   default is 50% of the available height on narrow screens (single-column grid).

6. **Low-balance banner in the header.** When the server is the graph
   (`isServerGraphMode`) and balance < threshold (config, default "50 cents"),
   show a compact yellow "Low balance" tag in the header; red "Empty" when zero.

7. **Header handset button + duration.** Always show a handset "call" button in
   the header (green call / red hang-up / gray when not connectable), with the
   session duration in small digits under it; also add the duration to the
   Recording panel.

## Implementation plan

- [x] Shared responsive dialog header; apply to account dialogs.
- [x] `NewUserFlow` closes after `EmailSentDialog` on successful registration.
- [x] Pending panel: "I've confirmed registration" button → `session.refresh()`.
- [x] Default graph → `serverThinClientGraphNodes` (schema + asset).
- [x] Chat panel 50% height on narrow.
- [x] Low-balance threshold: server `/info` value + client config override + header banner.
- [x] Header handset button + session duration (header + recording panel).
- [x] l10n ×5 + `flutter gen-l10n`; tests.

## Acceptance and verification

- `flutter analyze` clean; `flutter test` green; `flutter build web --debug` OK.
