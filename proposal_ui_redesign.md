# UI/UX redesign: onboarding, setup-completion panel, balance, profile fields

Status: draft
Approval: user request 2026-12-16 ("Переделки интерфейса")

## Terminology (modes)

Three working modes, switched in "Set Mode" (settings), detected exactly like the
current-item highlight (`_detectWorkingMode(appConfig.nodes)` in
`settings_page.dart`):

| User label (Set Mode) | `_WorkingMode` |
| --- | --- |
| "All processing on the server" | `serverFull` (server) |
| "models on server" | `localModelServer` (mixed) |
| "offline work, local processing" | `offline` (local) |

## 1. Config descriptor: timezone, location, username

Add three fields to the `application` branch (default config + schema):

- `application.timezone` — IANA tz string (e.g. `Europe/Moscow`). When the
  default config is created (first run/onboarding) it is written from the device
  timezone (`DateTime.now().timeZoneName` on the host platform; Web has no tz DB,
  fallback `UTC` or the resolved browser offset via a JS call — decide at impl).
- `application.location` — free-form location string, default empty.
- `application.name` — display name shown in the main window title, default
  `Aiui`.

`name` is editable in Account settings (all modes), applied through the one
config pipeline.

## 2. Username in the title

The main window title (where `Aiui` is now) reads `application.name` (default
`Aiui`). A config change updates the title live.

## 3. Onboarding rework

Open questions marked `[Q]` at the end.

- **Start screen (Account Setup)**: replace the intro text with the longer
  Russian text (external services, electronic key + server account, offline mode
  for advanced users, load config file) plus the "if you didn't save the recovery
  key but registered before — choose new user and reuse the same e-mail" note.
  "загрузите его" is a tappable link that performs the same action as the
  existing "Load configuration file" button (the button becomes that link inside
  the text).
- **New Recovery Key window**: removed from the onboarding sequence. "new user"
  opens the **Register on the server** (e-mail) dialog directly.
- **Register on the server dialog**:
  - remove the close (X) button;
  - move the e-mail field below the "enter e-mail" text, then a full-width
    Register button;
  - below, the existing "if you already have an account … enter your key" link;
  - additionally, a "вы можете посмотреть Ваш текущий ключ" line where "посмотреть
    ключ" opens the New Recovery Key window (as it is now). This line is shown
    **only in onboarding mode** (registration never attempted this session) —
    needs a session-scoped flag.
- **Onboarding back navigation**: in onboarding mode, cancel/close/X returns to
  the previous step instead of leaving the flow.

## 4. Setup-completion panel + panel visibility

A new "finish setup" panel on the main screen, shown when the required setup is
incomplete and **replacing** all normal panels (including chat):

- No key → "create key" button → generates a key, shows a "key created" popup
  (Continue button + "view key" link).
- No server registration → "register on the server" button, or "check
  registration status" if registration was attempted this session. On press:
  request a token; if not registered → open e-mail registration, or show
  "e-mail sent, check your inbox" with a "set another e-mail" link.
- Registration exists but no key → "request new key" button.

Panel visibility: when a call is impossible (server mode or mixed mode with no
server configured / no token) show no panels except the "finish setup" panel.
Also: if anything required is missing, show only setup-completion panels.

## 5. Balance top-up panel

When the server is configured, the balance is known, the mode is server or
mixed, and the balance is below the threshold (settings `low_balance_threshold_micro`,
default $0.5): show a "top up balance" panel (low or zero balance message + a
top-up button). The button is a platform stub for now: message "сейчас
приложение в режиме отладки, свяжитесь с разработчиком".

## Open questions / assumptions (please confirm)
- [Q1] When "new user" now opens e-mail registration directly, the session needs
  a key before `register(email)`. Assumption: "new user" generates a recovery key
  silently (saved, installed) before showing the Register dialog, and the
  "посмотреть ключ" link lets the user reveal it. Confirm or specify otherwise.
- [Q2] "Onboarding mode" = a per-session flag "no registration attempt yet",
  cleared on the first register attempt. Confirm.
- [Q3] The setup-completion panel and the first-run start screen are separate:
  start screen is the initial modal; the panel is the main-screen fallback when
  setup is still incomplete. Confirm.
- [Q4] Timezone default source: use `DateTime.now().timeZoneName` where available
  (native), else `UTC`. Confirm.
