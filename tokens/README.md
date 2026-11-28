# Watchy tokens

The source of truth is the Watchy Figma file (key `p5OUFkxEnG3T8aSXC7Gpf9`, page Foundations). `watchy.tokens.json` is its export in W3C Design Tokens format. Regenerate it with token-exporter; do not edit it by hand.

Token names are shared by every app. Do not rename a token without the user.

- `primitive.*`: palette steps (gray, ice, red, amber). `gray.950-a60` is gray/950 at alpha 0.60.
- `color.dark.*` and `color.light.*`: roles, each aliasing a primitive. Dark is the default and the only TV mode.
- `focus.tv.*` and `focus.standard.*`: the Focus collection (ring width, gap, zoom). TV is 6 px, 6 px, 1.04. Standard is 2 px, 2 px, 1.
- `$extensions.watchy` carries the resolved hex and the code names per app: `web` and `android` from Figma, `flutter` (the `C` field in ui.dart) and `tizen` (the CSS custom property to adopt) written by the exporter.

## Mapping: today → new

Each cell reads `today` → `new`, with the Dark value in the new column (TV is Dark only). `—` means no code name exists. Tizen uses hex literals today, so the literal is shown; the new column is the `var(--token)` to adopt.

Web is a brand change (Oilers orange and navy to Ice). Web cells are marked "replaced by" and are not CODE DRIFT.

| Token | watchy-web (CSS var) | watchy-tv Android (colors.xml) | watchy-tv Tizen (style.css) | watchy-app (ui.dart C) |
| --- | --- | --- | --- | --- |
| bg | `--shell` #000000, replaced by `var(--bg)` | `bg` #0B0E13 → `bg` #0A0F16 | #0B0E13 → `var(--bg)` #0A0F16 | `C.bg` #0B0E13 → `C.bg` #0A0F16 |
| surface | `--panel` #070A12, replaced by `var(--surface)` | `surface` #151A22 → `surface` #121A24 | #151A22 → `var(--surface)` #121A24 | `C.surface` #151A22 → `C.surface` #121A24 |
| surface-hi | `--panel-2` (not in globals.css), replaced by `var(--surface-hi)` | `surface_hi` #1E2530 → `surface_hi` #1B2533 | #1E2530 → `var(--surface-hi)` #1B2533 | `C.surfaceHi` #1E2530 → `C.surfaceHi` #1B2533 |
| stroke | `--line` rgba(255,255,255,.08), replaced by `var(--stroke)` | `stroke` #2A3240 → `stroke` #2B3748 | #2A3240 → `var(--stroke)` #2B3748 | `C.stroke` #2A3240 → `C.stroke` #2B3748 |
| stroke-strong | — → `var(--stroke-strong)` #6B7A8E | — → `stroke_strong` #6B7A8E | — → `var(--stroke-strong)` #6B7A8E | — → `C.strokeStrong` #6B7A8E |
| text | `--text` #EDF1FA, replaced by `var(--text)` | `text` #F2F4F8 → `text` #EEF4FA | #F2F4F8 → `var(--text)` #EEF4FA | `C.text` #F2F4F8 → `C.text` #EEF4FA |
| text-dim | `--muted` #8A96B0, replaced by `var(--text-dim)` | `text_dim` #9AA4B2 → `text_dim` #A3B1C2 | #9AA4B2 → `var(--text-dim)` #A3B1C2 | `C.dim` #9AA4B2 → `C.dim` #A3B1C2 |
| text-faint | — → `var(--text-faint)` #8391A3 | `text_faint` #5F6978 → `text_faint` #8391A3 | #5F6978 → `var(--text-faint)` #8391A3 | `C.faint` #5F6978 → `C.faint` #8391A3 |
| accent | `--accent` #FF4C00 (Oilers orange), replaced by `var(--accent)` #5AB4FF | `accent` #4C8DFF → `accent` #5AB4FF | #4C8DFF → `var(--accent)` #5AB4FF | `C.accent` #4C8DFF → `C.accent` #5AB4FF |
| accent-dim | — → `var(--accent-dim)` #173A5E | `accent_dim` #1F3A66 → `accent_dim` #173A5E | #1F3A66 → `var(--accent-dim)` #173A5E | `C.accentDim` #1F3A66 → `C.accentDim` #173A5E |
| on-accent | `--accent-ink` #1A0800, replaced by `var(--on-accent)` #04111F | — → `on_accent` #04111F | — → `var(--on-accent)` #04111F | — → `C.onAccent` #04111F |
| live | `--red` #FF5D6C, replaced by `var(--live)` #FF4D5E | `live` #E5484D → `live` #FF4D5E | `.badge.live` #E5484D → `var(--live)` #FF4D5E | `C.live` #E5484D → `C.live` #FF4D5E |
| on-live | — → `var(--on-live)` #0A0F16 | — → `on_live` #0A0F16 | `.badge.live` text #F2F4F8 → `var(--on-live)` #0A0F16 | — → `C.onLive` #0A0F16 |
| soon | `--amber` #F5B84A, replaced by `var(--soon)` #FFB547 | `soon` #F0A93B → `soon` #FFB547 | `.badge.soon` #F0A93B → `var(--soon)` #FFB547 | `C.soon` #F0A93B → `C.soon` #FFB547 |
| on-soon | — → `var(--on-soon)` #0A0F16 | — → `on_soon` #0A0F16 | `.badge.soon` text #0B0E13 → `var(--on-soon)` #0A0F16 | — → `C.onSoon` #0A0F16 |
| focus | — → `var(--focus)` #EEF4FA | — → `focus` #EEF4FA | `.tile.focus` border and `.tab.focus` fill #F2F4F8 → `var(--focus)` #EEF4FA | — → `C.focus` #EEF4FA |
| error (new) | — → `var(--error)` #FF4D5E | — → `error` #FF4D5E | `#setup-err` text #E5484D (live red today) → `var(--error)` #FF4D5E | — → `C.error` #FF4D5E |
| scrim (new) | — → `var(--scrim)` #0A0F1699 | — → `scrim` #0A0F1699 | — → `var(--scrim)` #0A0F1699 | — → `C.scrim` #0A0F1699 |

Light values are in `watchy.tokens.json`. The code has no Light mode.

Notes:
- Tizen `on-live`, `on-soon` and `focus` are the literals in use today for the live badge text, the soon badge text and the focus fill. The Figma TV focus fill for text controls is `accent` (see the `accent` description), so Tizen's `.tab.focus` and `.opt.focus` fills need a decision in the app follow-up.
- Tizen `#user.focus` and `#key.focus` use a 4 px accent border. Figma defines no TV input focus, so this stays until the app decides.

## Focus collection

| Token | TV | Standard | Web (CSS var) | Android (dimen) | Tizen today → new | Flutter (C) |
| --- | --- | --- | --- | --- | --- | --- |
| focus-ring-width | 6 px | 2 px | `var(--focus-ring-width)` | `@dimen/focus_ring_width` | `.tile.focus` border 6px → `var(--focus-ring-width)` | — → `focusRingWidth` |
| focus-gap | 6 px | 2 px | `var(--focus-gap)` | `@dimen/focus_gap` | — (Tizen uses the border, no gap) → `var(--focus-gap)` | — → `focusGap` |
| focus-scale | 1.04 | 1 | `var(--focus-scale)` | `@dimen/focus_scale` | `.tile.focus` scale(1.04) → `var(--focus-scale)`; `.feed.focus` scale(1.06) is CODE DRIFT | — → `focusScale` |

Focus size values are approved by the user (2026-11-28). TV is the Dark-only mode for the TV apps. Standard applies to web and app.
