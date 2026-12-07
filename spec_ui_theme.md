# UI theme format (spec_ui_theme)

Status: draft (approved by user instruction 2026-12-05; supersedes the theme-shape sketch in `local_UI_notes.md`).

## 1. Purpose and scope

A single, derivative theme format shared by every aiui frontend: the Flutter app and
the website (HTML/CSS), and in the future native mobile/desktop frontends. One theme
document describes the whole design, so themes can be ported between platforms and
kept visually identical, while platform-specific elements are preserved through tags
instead of being lost or duplicated.

Goals:

- **One source.** One theme document drives every platform. A change to the shared
  colors/spacing/typography reaches every platform.
- **Derivative.** A theme inherits from a parent and overrides or extends fields, so
  `day`/`night` (or any brand variant) reuse the same base.
- **Tagged, not duplicated.** Platform-specific values live under a platform tag;
  the shared (untagged) core is not repeated per platform.
- **Universal by default.** A field with no tag is common to all platforms. Tags are
  the exception, not the rule.

Non-goals: this format does not define i18n/localization, assets/logos, or page
structure — only the theme (colors, typography, shape, spacing, elevation/shadows,
motion, layout/density, breakpoints).

## 2. Tag convention

Every field group is either universal or platform-tagged.

- **No tag = universal.** The value is shared by all platforms.
- **`<tag>:` prefix = platform-scoped.** The value applies only to that platform.

Tags are an **open set**. Defined today:

| Tag | Meaning |
|---|---|
| `css` | The website (HTML/CSS) |
| `flutter` | The Flutter app (any target: Web, Android, iOS, desktop) |

Reserved for future frontends (do not use until defined): `android`, `ios`,
`desktop`, `web` (if the plain web frontend needs to differ from `css`), `native`.

### Machine representation

Universal field groups sit at the top level of the theme object. Platform-specific
groups sit under a top-level object named after the tag. In the document the marker
is expressed by placement, not by a string prefix:

```json5
{
  "id": "base",
  "parent": null,
  "mode": "dark",

  // universal — applies to every platform
  "colors": { "background": "#0f1115", /* … */ },
  "typography": { /* … */ },
  "spacing": { /* … */ },

  // platform-scoped
  "css": {
    "shadows": { "sm": "0 1px 2px rgba(0,0,0,0.30)" },
    "layout": { "container_max_width": 960 }
  },
  "flutter": {
    "elevation": { "l1": 1, "l2": 3 },
    "density": "standard"
  }
}
```

A platform block may either **add** a platform-only group (e.g. `css.shadows`,
`flutter.elevation`) or **override** a universal group (e.g. `flutter.colors.surface`
overriding `colors.surface`). Overrides are deep-merged; see §5.

> Notation note: in prose and code comments a field is labelled `tag: …` to state its
> scope; the absence of a label means universal. `local_UI_notes.md` uses the same
> convention with `// css:` / `// flutter:` comments and no marker for universal fields.

## 3. Theme document

A theme is a single JSON5 document.

| Field | Type | Required | Meaning |
|---|---|---|---|
| `id` | string | yes | Unique theme id (inheritance target). |
| `name` | string | yes | Human-visible name, or a localization key. |
| `parent` | string \| null | yes | Parent theme id, or `null` for a root theme. |
| `mode` | `"light"` \| `"dark"` | yes | Base brightness of the scheme. |
| `colors` | object | no | Universal colors (§5.1). |
| `typography` | object | no | Fonts and text roles (§5.2). |
| `shape` | object | no | Radii and border width (§5.3). |
| `spacing` | object | no | Spacing scale (§5.4). |
| `state_layers` | object | no | Interaction-state opacity (§5.5). |
| `motion` | object | no | Durations and easing (§5.6). |
| `<platform>` | object | no | Platform block, one per tag (§5.7). |

Unknown fields are preserved (the host must not drop or reject them), matching the
configuration policy: a newer tool may write fields an older tool ignores.

## 4. Inheritance

A theme `child` with `parent = "base"` resolves to the **effective** document:

1. Take the parent's effective document (recursively).
2. Deep-merge the child's fields on top: every object is merged key-by-key; scalar
   values and arrays are replaced by the child's value.
3. `id`, `name`, `mode`, `parent` come from the child; `mode` and the field groups
   fall back to the parent when absent.

Platform blocks inherit the same way: `child.css` deep-merges over `parent.css`,
`child.flutter` over `parent.flutter`, and so on.

The result is a single, flat effective theme per (theme, platform), with no live
parent links left. Cycles (`a → b → a`) are invalid and rejected at load.

## 5. Field groups

### 5.1 `colors` — universal

Canonical Material 3 roles (these are the names Flutter `ColorScheme` expects) plus
small semantic extensions. All colors are **universal** (one palette for every
platform).

```json5
"colors": {
  // background & surfaces
  "background": "#0f1115", "on_background": "#e8eaed",
  "surface": "#161a22", "on_surface": "#e8eaed",
  "surface_variant": "#1d232d", "on_surface_variant": "#9aa3ad",

  // primary (accent) + containers
  "primary": "#4f8cff", "on_primary": "#ffffff",
  "primary_container": "#1d2f4d", "on_primary_container": "#d8e4ff",

  "secondary": "#8b93a7", "on_secondary": "#1a1f29",
  "secondary_container": "#2a3039", "on_secondary_container": "#dde1ea",

  "tertiary": "#5f9ea0", "on_tertiary": "#0f1a1b",
  "tertiary_container": "#1e3031", "on_tertiary_container": "#cfe8ea",

  // status
  "error": "#f0616d", "on_error": "#ffffff",
  "error_container": "#3d1f24", "on_error_container": "#ffd8dc",
  "success": "#3ecf8e", "warning": "#f5a623",   // extensions (not in M3)

  // outlines & inverse
  "outline": "#2a3039", "outline_variant": "#3a424d",
  "inverse_surface": "#e8eaed", "on_inverse_surface": "#0f1115",
  "inverse_primary": "#6ba1ff",

  // misc
  "surface_tint": "#4f8cff", "scrim": "#000000", "shadow": "#000000",
  "disabled": "#5a616c",
  "focus_ring": "#4f8cff", "link": "#4f8cff"
}
```

- Value type: `#RRGGBB` or `#RRGGBBAA` string.
- The `*_container`, `inverse_*` and `on_*` roles **may be derived** when omitted
  (§7). Explicit values always win.
- `success`, `warning`, `disabled`, `focus_ring`, `link` are not Material roles; on
  Flutter they are exposed as an extension (`ThemeExtension`), on CSS as custom
  properties.

### 5.2 `typography` — universal

Font families plus an abstract role scale. Roles map to Flutter `TextTheme`
(display/headline/title/body/label × large/medium/small) and to HTML `h1..h6`/body
markup. Sizes/weights are platform-neutral numbers.

```json5
"typography": {
  "font_family": "\"Inter\", system-ui, sans-serif",
  "font_family_heading": "\"Inter\", system-ui, sans-serif",
  "font_family_mono": "ui-monospace, Menlo, monospace",
  "roles": {
    "display":  { "size": 57, "weight": 400, "line_height": 1.2, "letter_spacing": -0.25 },
    "headline": { "size": 36, "weight": 400, "line_height": 1.2, "letter_spacing": 0 },
    "title":    { "size": 22, "weight": 500, "line_height": 1.3, "letter_spacing": 0 },
    "body":     { "size": 16, "weight": 400, "line_height": 1.5, "letter_spacing": 0 },
    "label":    { "size": 14, "weight": 500, "line_height": 1.4, "letter_spacing": 0.1 }
  }
}
```

- `size` / `letter_spacing`: number, logical px (CSS adapter emits `px`).
- `line_height`: unitless multiplier.
- `weight`: integer 100–900.
- Font family is a CSS font stack; the Flutter adapter takes the first entry.

### 5.3 `shape` — universal

```json5
"shape": { "radius_sm": 6, "radius_md": 10, "radius_lg": 16, "radius_full": 9999, "border_width": 1 }
```

Radii/border are numbers (px). `radius_full` is the pill radius.

### 5.4 `spacing` — universal

```json5
"spacing": { "xs": 4, "sm": 8, "md": 16, "lg": 24, "xl": 32, "panel_gap": 8, "section_padding": 64 }
```

Numbers (px). `xs` is the base step; larger steps are the author's scale, not
necessarily exact multiples. `panel_gap` is the gap between panels of the main
workspace; it defaults to `sm` (8) when omitted. The workspace uses half of it as
the uniform outer margin, so the edge-to-panel distance agrees with the
panel-to-panel distance.

### 5.5 `state_layers` — universal

Interaction-state opacity applied on top of `surface`/`primary` (Material 3 model);
CSS can apply the same opacities via `rgba()`.

```json5
"state_layers": { "hover": 0.08, "pressed": 0.12, "focus": 0.12, "dragged": 0.16 }
```

Numbers in `0..1`.

### 5.6 `motion` — universal

```json5
"motion": {
  "durations": { "short": 120, "medium": 160, "long": 300 },   // ms
  "easing": {
    "standard": "cubic-bezier(0.2,0,0,1)",
    "decelerate": "cubic-bezier(0,0,0,1)",
    "emphasized": "cubic-bezier(0.2,0,0,1)"
  },
  "reduced_motion": true
}
```

Durations are milliseconds (numbers); easing is a CSS `cubic-bezier(...)` string that
the Flutter adapter maps to the matching `Curve`. `reduced_motion` is the default
"respect prefers-reduced-motion" flag.

### 5.7 Platform blocks — tagged

Any platform tag may appear as a top-level object. Each holds platform-only groups
and/or overrides of universal groups.

```json5
"css": {
  "shadows": { "sm": "0 1px 2px rgba(0,0,0,0.30)", "md": "0 4px 12px rgba(0,0,0,0.35)", "lg": "0 12px 32px rgba(0,0,0,0.40)" },
  "layout": { "container_max_width": 960 },
  "breakpoints": { "mobile_max": 768, "tablet_max": 1024 }
},
"flutter": {
  "elevation": { "l1": 1, "l2": 3, "l3": 6, "l4": 8, "l5": 12, "l6": 16, "l7": 24 },
  "density": "standard",
  "breakpoints": { "compact_max": 600, "medium_max": 840 }
}
```

Known platform-only fields:

| Field | Tag | Meaning |
|---|---|---|
| `shadows` | `css` | CSS `box-shadow` strings (sm/md/lg). |
| `layout.container_max_width` | `css` | Max content width (px) for site centering. |
| `breakpoints` | `css` / `flutter` | Responsive/adaptive breakpoints (see below). |
| `elevation` | `flutter` | Material elevation levels → `BoxShadow`. |
| `density` | `flutter` | `VisualDensity`: `compact` \| `standard` \| `comfortable`. |

Breakpoints differ by platform model:

- `css.breakpoints`: `mobile_max` / `tablet_max` (px) → mobile / tablet / desktop.
- `flutter.breakpoints`: `compact_max` / `medium_max` (logical px) → compact / medium / expanded.

A platform block may also override a universal group, e.g. a slightly different
`surface` for the app than the site:

```json5
"flutter": { "colors": { "surface": "#171b24" } }
```

## 6. Resolution: effective theme for a platform

To render theme `T` on platform `P`:

1. Resolve `T`'s parent chain into one effective document (§4).
2. Take the universal groups (`colors`, `typography`, `shape`, `spacing`,
   `state_layers`, `motion`).
3. If a `P` block exists, deep-merge it over the result: platform-only fields are
   added, same-named universal fields are overridden.
4. Apply derivation rules for omitted derived fields (§7).

The result is the final value set the platform adapter consumes. Universal fields
never appear twice — there is one `colors` object; `P.colors` only overrides the
keys it lists.

## 7. Derivation rules

To keep themes small, a few fields are derived when absent. Explicit values always
win.

- **Container colors** (`*_container`, `on_*_container`): derive from the role using
  a fixed tonal shift; if a platform supplies none, the adapter computes the standard
  Material tonal-palette value from `primary`/`secondary`/`tertiary`/`error`.
- **`on_*` of a base role** (`on_primary`, `on_surface`, …): derive as black/white
  by luminance contrast against the base role (WCAG-friendly) when absent.
- **`inverse_*`**: derive by inverting the luminance of the base role.
- **`focus_ring`, `link`, `disabled`**: default to `primary` (focus/link) and to
  `on_surface` at a fixed opacity (disabled).

Derivation is the host's concern, not part of the stored document; derived values are
never written back into the theme.

## 8. Platform mapping

| Universal field | Flutter | CSS |
|---|---|---|
| `colors.*` | `ColorScheme` role (or `ThemeExtension` for `success`/`warning`/`disabled`/`focus_ring`/`link`) | `--color-*` custom property |
| `typography.font_family*` | `TextTheme` font families | `--font-*` / `font-family` |
| `typography.roles.*` | `TextTheme` role (size→fontSize, weight→FontWeight, line_height, letter_spacing) | `--text-<role>-*` + `h1..h6`/`.text-<role>` |
| `shape.*` | `BorderRadius` / border width | `--radius-*`, `--border-width` |
| `spacing.*` | numeric `EdgeInsets` step | `--space-*` |
| `state_layers.*` | state-layer opacity in `ThemeData` | `rgba(primary, opacity)` on hover/press/focus |
| `motion.*` | `Duration` + `Curve` | `transition` `--dur-*` / `--ease-*` |
| `css.shadows.*` | — (unused) | `box-shadow` |
| `flutter.elevation.*` | `elevation` → `BoxShadow` | — (map level → shadow if wanted) |
| `flutter.density` | `VisualDensity` | — |
| `breakpoints` | `LayoutBuilder` thresholds | media queries |

Both adapters consume the same effective document; the `css`/`flutter` blocks are
simply ignored by the other adapter.

## 9. Extensibility

- **New tags**: a new frontend (e.g. `android`, `ios`, `desktop`) adds its own
  top-level block; the format and existing platforms are unchanged.
- **New universal groups**: added as top-level keys; older adapters ignore them.
- **New platform-only fields**: added inside the relevant tag block.

A tag name must be a bare lowercase identifier (`[a-z][a-z0-9_]*`).

## 10. Example

```json5
{
  "id": "base",
  "name": "internal default scheme",
  "parent": null,
  "mode": "dark",
  "colors": {
    "background": "#0f1115", "on_background": "#e8eaed",
    "surface": "#161a22", "on_surface": "#e8eaed",
    "surface_variant": "#1d232d", "on_surface_variant": "#9aa3ad",
    "primary": "#4f8cff", "on_primary": "#ffffff",
    "primary_container": "#1d2f4d", "on_primary_container": "#d8e4ff",
    "secondary": "#8b93a7", "on_secondary": "#1a1f29",
    "secondary_container": "#2a3039", "on_secondary_container": "#dde1ea",
    "tertiary": "#5f9ea0", "on_tertiary": "#0f1a1b",
    "tertiary_container": "#1e3031", "on_tertiary_container": "#cfe8ea",
    "error": "#f0616d", "on_error": "#ffffff",
    "error_container": "#3d1f24", "on_error_container": "#ffd8dc",
    "success": "#3ecf8e", "warning": "#f5a623",
    "outline": "#2a3039", "outline_variant": "#3a424d",
    "inverse_surface": "#e8eaed", "on_inverse_surface": "#0f1115", "inverse_primary": "#6ba1ff",
    "surface_tint": "#4f8cff", "scrim": "#000000", "shadow": "#000000",
    "disabled": "#5a616c", "focus_ring": "#4f8cff", "link": "#4f8cff"
  },
  "typography": {
    "font_family": "\"Inter\", system-ui, sans-serif",
    "font_family_heading": "\"Inter\", system-ui, sans-serif",
    "font_family_mono": "ui-monospace, Menlo, monospace",
    "roles": {
      "display":  { "size": 57, "weight": 400, "line_height": 1.2, "letter_spacing": -0.25 },
      "headline": { "size": 36, "weight": 400, "line_height": 1.2, "letter_spacing": 0 },
      "title":    { "size": 22, "weight": 500, "line_height": 1.3, "letter_spacing": 0 },
      "body":     { "size": 16, "weight": 400, "line_height": 1.5, "letter_spacing": 0 },
      "label":    { "size": 14, "weight": 500, "line_height": 1.4, "letter_spacing": 0.1 }
    }
  },
  "shape": { "radius_sm": 6, "radius_md": 10, "radius_lg": 16, "radius_full": 9999, "border_width": 1 },
  "spacing": { "xs": 4, "sm": 8, "md": 16, "lg": 24, "xl": 32, "section_padding": 64 },
  "state_layers": { "hover": 0.08, "pressed": 0.12, "focus": 0.12, "dragged": 0.16 },
  "motion": {
    "durations": { "short": 120, "medium": 160, "long": 300 },
    "easing": { "standard": "cubic-bezier(0.2,0,0,1)", "decelerate": "cubic-bezier(0,0,0,1)", "emphasized": "cubic-bezier(0.2,0,0,1)" },
    "reduced_motion": true
  },
  "css": {
    "shadows": { "sm": "0 1px 2px rgba(0,0,0,0.30)", "md": "0 4px 12px rgba(0,0,0,0.35)", "lg": "0 12px 32px rgba(0,0,0,0.40)" },
    "layout": { "container_max_width": 960 },
    "breakpoints": { "mobile_max": 768, "tablet_max": 1024 }
  },
  "flutter": {
    "elevation": { "l1": 1, "l2": 3, "l3": 6, "l4": 8, "l5": 12, "l6": 16, "l7": 24 },
    "density": "standard",
    "breakpoints": { "compact_max": 600, "medium_max": 840 }
  }
}
```

A `night` theme is derived from `base` and changes a few colors:

```json5
{
  "id": "night",
  "name": "night",
  "parent": "base",
  "mode": "dark",
  "colors": { "background": "#0b0d12", "surface": "#12161d", "surface_variant": "#181d26" }
}
```

---

Reference: `local_UI_notes.md` (Russian working notes; this document is the binding
English format spec). Where they differ, this document governs.
