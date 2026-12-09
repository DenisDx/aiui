# aiui panel view — specification

Extends `SPEC.md` §16.1/§16.4 (adaptive layout) for the main workspace: a
uniform, reorderable, hideable set of "panels" that sit between the debug area
and the conversation. English only (design/implementation language).

## 1. Purpose

Give the main screen a consistent visual system of equal-size panels for live
status and controls (recording, spectrum, waveform, tokens, server), where:

- panels look and feel identical (one height, one width model);
- panels are responsive — stack vertically on phones, flow horizontally when wide;
- the user can reorder panels by drag-and-drop and hide/show them;
- order and hidden state persist in `AppConfig` (aiset);
- new panels can be added by the app and by plugins.

## 2. Regions of the main workspace (top → bottom)

1. **Large panel — `debug`** (top) — model-event log + usage; visible only in a debug
   build and when `diagnostics.model_events_log` is on. Height-resizable, hideable via
   `×`, reopenable from the header.
2. **Panel region** — the grid of STANDARD panels (recording, tokens, server, the
   conditional setup prompts, and plugin panels) + any future large panels. This is
   the section being specified.
3. **Large panel — `chat`** (bottom) — the conversation, filling the remaining space;
   height-resizable, hideable/reopenable like the others.

## 3. Panel model

Two panel kinds share the same lifecycle (reorder, hide, reopen from header,
persist), differing only in sizing:

### 3.1 Standard panel (small)

- **Height** `H`: one fixed standard height for all standard panels (design token,
  e.g. 180 logical px). Every standard panel is exactly `H` tall.
- **Width**: adaptive. Base aspect ratio **3:2** (width ≈ 1.5 × H). Panels stretch
  horizontally to fill a row, up to a maximum of **2:1** (width ≈ 2 × H); beyond that
  they wrap to the next row. So a standard panel's width ranges from `1.5H` to `2H`.
- **Grid**: a left-to-right, top-to-bottom flex/wrap flow. A very wide screen holds
  many panels per row; a narrow screen shows one per row (single column).
- Content that does not fit scrolls inside the panel (or is elided).

### 3.2 Large panel

- **Width**: full row width (spans the whole grid).
- **Height**: NOT standardized — a large panel has its own height, resizable by the
  user (drag its bottom/top edge; min height and a max that fits the viewport).
- Large panels otherwise follow the same rules: they can be hidden (`×`) and reopened
  from the header, their order/hidden state persists, and they participate in the same
  region.
- Stage-1 large panels: **`chat`** (the conversation) and **`debug`** (the model-event
  log / usage region). Both are height-resizable.

### 3.3 Menu

- The application menu stays as today: hidden on narrow screens, shown on the right as
  the secondary panel on wide (expanded) screens.
- A future OPTIONAL **standard panel that duplicates the menu** (same navigation items
  in a small panel) may be added so the menu is also reachable inside the panel grid on
  narrow screens. It is a standard panel, not a separate layout.

## 4. Responsive behaviour

- `>= 720 px` available width → horizontal flow (multiple standard panels per row);
  large panels span the full width.
- `< 720 px` (compact/phone) → single column; standard panels stack vertically (each
  still `H` tall, full width), large panels full width.
- Breakpoints reuse `ui.layout.*` (medium/expanded thresholds) as the source of truth.

## 5. Standard panels (Stage 1)

| id | title | content |
| --- | --- | --- |
| `record` | Recording | mic toggle (on/off), model connect/hang-up (as today), plus the improved spectrum and the scrolling waveform (see below) |
| `tokens_total` | Total tokens | cumulative token usage for the account/session (from `response.done.usage`) |
| `tokens_turn` | Turn tokens | token usage of the current conversation turn |
| `server` | aiui.services | server connection state, server balance, spending history (only when a server is used) |
| `server_config` | Server setup | conditional prompt: "Server not configured." with a hint and a Setup button (opens Settings); registered only while `server.endpoint` is empty |

Panels are ordered by default: `record`, `tokens_turn`, `tokens_total`, `server`,
then the `server_config` prompt panel.

The `server_config` prompt panel is a standard panel but appears **conditionally**: it
registers only while `server.endpoint` is empty, so it appears and disappears with the
app state instead of being hidden by the user. While they are absent, the §7
unknown-id rules keep any stored `ui.panels` entries harmless. The `server`
panel keeps the model (Qwen) connection badge on the voice page only
(`ServerPanel.showConnection`); the no-voice workspace registers it without
the badge.

### 5.1 Recording panel improvements

- **Mic + connection controls** — the existing start/stop mic and connect/hang-up
  affordances, kept compact and uniform with other panels.
- **Spectrum** — a short FFT bar view over a REDUCED band **50–3000 Hz** (not the full
  Nyquist range), log-magnitude, small and clean. Do not render the full 24 kHz band;
  the low-frequency band must be legible for normal speech.
- **Waveform ("sound history")** — a streaming amplitude trace that scrolls LEFT
  (newest on the right, history flowing left), like a recorder, holding ~3–10 s.

## 6. Interaction

- **Drag-and-drop**: a panel can be dragged to reorder (grid reorder affordance; a
  drag handle in each panel header). Dropping persists the new order.
- **Hide**: an `×` button in the panel header hides the panel.
- **Show**: hidden panels appear as icons/chips in a header row above the grid; clicking
  an icon reopens the panel at its previous position.
- All states (order, hidden) persist (see §7).

## 7. Persistence (aiset)

Order and visibility live in `AppConfig` under `ui.panels`, e.g.:

```
ui: {
  panels: {
    order: ["record", "tokens_turn", "tokens_total", "server"],   // stable ids
    hidden: ["server"],                                            // hidden ids
  },
},
```

- `order` lists the panel ids in display order (unknown/new ids are appended; removed
  ids are dropped).
- `hidden` lists currently-hidden ids.
- These are ordinary `AppConfig` values: they apply live and are saved through the same
  aiset pipeline as other settings (a plugin or future version can extend the list).
- Panel visibility is per panel: a panel whose data is unavailable may still be
  shown empty, or auto-hidden by policy. The Stage-1 answer for the unconfigured
  server is the conditional `server_config` prompt (§5) — the `server` panel
  itself stays registered.

## 8. Plugin panels

- Panels are registered like other extension points. A plugin contributes a panel with:
  an id, a localized title, an icon, and a widget builder; plus its persisted id goes
  into `ui.panels.order`.
- Built-in panels use the same registration seam and may register conditionally (the
  §5 prompt panels do), so the host rebuilds the descriptor list when a condition
  changes.
- The panel host is responsible for grid, drag/drop, hide/show, and persistence; a
  plugin only supplies content. Plugin panel ids are namespaced (e.g. `plugin.demo.balance`).
- A plugin panel must honor the standard `H` height and the 1.5H–2H width model.

## 9. Acceptance criteria

- All standard panels are exactly `H` tall; width falls in `[1.5H, 2H]`, wrapping in a
  responsive flex grid (single column `< 720 px`).
- Large panels (`chat`, `debug`) span the full width, have their own height, and are
  height-resizable (drag the edge), hideable and reopenable like standard panels.
- Mic connect/hang-up works; spectrum shows a 50–3000 Hz band; waveform scrolls left.
- Tokens (total/turn) and server panels render live data when available.
- Drag-and-drop reorders; `×` hides; header icons reopen; order/hidden persist across
  restarts via `ui.panels`.
- The conditional `server_config` prompt panel appears only while `server.endpoint` is empty; Setup
  opens Settings. The `server` panel shows create-key / register / account data by account state, and
  the Qwen connection badge shows on the voice page only.
- A plugin can add a panel that participates in the same grid and persistence.
- The menu stays as today (hidden on narrow, right secondary panel on wide); a standard
  menu-duplicating panel is possible but optional.
- Compact width (320 px best-effort / 360 px clean) has no overflow; single column.

## 10. Non-goals

- Changing the graph router, the Qwen adapter, or the settings editor (aiset).
- Per-standard-panel arbitrary user sizing (standard width/height stay governed by the
  standard model; large panels may vary only in height).
