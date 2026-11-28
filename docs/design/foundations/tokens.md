# Foundations: Ice color roles

Status: A2 done after review fixes · Source: Watchy Figma file `p5OUFkxEnG3T8aSXC7Gpf9`, collection `Color` (18 roles, modes Dark/Light), `Primitives` (25 vars), `Focus` (3 number vars, modes TV/Standard), read 2026-11-28 from `/home/claude/work/export/figma-variables.json`.
Measured: WCAG 2.x relative luminance and OKLCH (Ottosson matrices) by script; ratios to two decimals. Dark is the default and the only TV mode.

## 1 Roles

| Role | Purpose | Dark alias → Light alias |
| --- | --- | --- |
| `bg` | Page and screen background | gray/950 → gray/25 |
| `surface` | Cards, tiles, panels | gray/900 → gray/0 |
| `surface-hi` | Raised surface: selected tab, chip or menu item (with the accent bar), menus, feed chips | gray/850 → gray/100 |
| `stroke` | Decorative borders and dividers (not for inputs) | gray/800 → gray/200 |
| `stroke-strong` | Input and control borders, 3:1 on surface | gray/500 → gray/450 |
| `text` | Primary text and icons | gray/50 → gray/950 |
| `text-dim` | Secondary text: meta, period, clock | gray/300 → gray/700 |
| `text-faint` | Tertiary text: counts, section labels (Figma says "passes 4.5:1 on every surface"; true on bg, surface and surface-hi, not on accent-dim, see §3) | gray/400 → gray/600 |
| `accent` | Brand ice blue: primary action (web, app), links, selected bar. TV: focus fill for text controls and the primary button, with `on-accent` content | ice/400 → ice/600 |
| `accent-dim` | Quiet accent: current-time guide cell, secondary button, and the resting TV primary button | ice/900 → ice/100 |
| `on-accent` | Text and icons on accent fills | ice/975 → gray/0 |
| `live` | Live badge and live dot only. Use `error` for errors | red/400 → red/600 |
| `on-live` | Text on the live badge | gray/950 → gray/0 |
| `soon` | Starting-soon badge | amber/400 → amber/400 |
| `on-soon` | Text on the soon badge | gray/950 → gray/950 |
| `focus` | Focus ring, outside the element with a gap (width, gap and zoom in the Focus collection, §5). TV: game tiles. Web and app: every keyboard focus. Never against an accent fill | gray/50 → gray/950 |
| `error` | Error text, icons and field borders. Same red as `live` in Dark, deeper in Light so it passes on every surface. NEW (review finding 1) | red/400 → red/700 |
| `scrim` | Overlay on video and artwork under controls, badges and text (gray/950 at 60%). Same in both modes. NEW (review finding 3); see §3 for the Light-mode limit | gray/950 at 60% → gray/950 at 60% |

## Primitives (25 vars, mode Value, hidden in Figma)

| Primitive | Hex | OKLCH | Used by |
| --- | --- | --- | --- |
| gray/0 | #FFFFFF | oklch(1.00 0.000 –) | surface (L), on-live (L), on-accent (L) |
| gray/25 | #F4F7FA | oklch(0.97 0.005 247.9) | bg (L) |
| gray/50 | #EEF4FA | oklch(0.96 0.010 247.9) | text (D), focus (D) |
| gray/100 | #E8EDF3 | oklch(0.94 0.010 252.8) | surface-hi (L) |
| gray/200 | #D3DBE5 | oklch(0.89 0.016 253.9) | stroke (L) |
| gray/300 | #A3B1C2 | oklch(0.75 0.029 253.3) | text-dim (D) |
| gray/400 | #8391A3 | oklch(0.65 0.031 254.7) | text-faint (D) |
| gray/450 | #7A889B | oklch(0.62 0.033 256.1) | stroke-strong (L) |
| gray/500 | #6B7A8E | oklch(0.57 0.036 255.7) | stroke-strong (D) |
| gray/600 | #566376 | oklch(0.50 0.034 257.8) | text-faint (L) |
| gray/700 | #3F4C5E | oklch(0.41 0.035 256.6) | text-dim (L) |
| gray/800 | #2B3748 | oklch(0.33 0.034 257.1) | stroke (D) |
| gray/850 | #1B2533 | oklch(0.26 0.030 256.9) | surface-hi (D) |
| gray/900 | #121A24 | oklch(0.21 0.023 254.3) | surface (D) |
| gray/950 | #0A0F16 | oklch(0.17 0.017 256.9) | bg (D), text (L), on-live (D), on-soon, focus (L) |
| gray/950-a60 | #0A0F16 at alpha 0.60 (#0A0F1699) | oklch(0.17 0.017 256.9) at alpha 0.60 | scrim (D and L) |
| ice/100 | #D8E9FA | oklch(0.93 0.029 248.1) | accent-dim (L) |
| ice/400 | #5AB4FF | oklch(0.75 0.139 246.3) | accent (D) |
| ice/600 | #0B6BC4 | oklch(0.53 0.160 253.4) | accent (L) |
| ice/900 | #173A5E | oklch(0.34 0.075 251.5) | accent-dim (D) |
| ice/975 | #04111F | oklch(0.17 0.036 249.7) | on-accent (D) |
| red/400 | #FF4D5E | oklch(0.68 0.213 19.8) | live (D), error (D) |
| red/600 | #D42A3C | oklch(0.57 0.203 21.8) | live (L) |
| red/700 | #B81F2D | oklch(0.51 0.186 23.2) | error (L) |
| amber/400 | #FFB547 | oklch(0.82 0.149 73.3) | soon (D and L), on-soon fill |

## 2 Values

Dark (default, TV) and Light (web, app). Reason shows the change from today's app palette (`C`, `colors.xml`, `style.css`); web Oilers values are in §4. Values of `live`, `accent` and `accent-dim` are unchanged in this pass; only their descriptions changed (§1).

| Role | Dark hex | Dark OKLCH | Light hex | Light OKLCH | Reason |
| --- | --- | --- | --- | --- | --- |
| bg | #0A0F16 | oklch(0.17 0.017 256.9) | #F4F7FA | oklch(0.97 0.005 247.9) | Was #0B0E13 (same role, Ice-neutral tint) |
| surface | #121A24 | oklch(0.21 0.023 254.3) | #FFFFFF | oklch(1.00 0.000 89.9) | Was #151A22; Ice-neutral |
| surface-hi | #1B2533 | oklch(0.26 0.030 256.9) | #E8EDF3 | oklch(0.94 0.010 252.8) | Was #1E2530 |
| stroke | #2B3748 | oklch(0.33 0.034 257.1) | #D3DBE5 | oklch(0.89 0.016 253.9) | Was #2A3240; decorative only |
| stroke-strong | #6B7A8E | oklch(0.57 0.036 255.7) | #7A889B | oklch(0.62 0.033 256.1) | NEW: input borders need 3:1 |
| text | #EEF4FA | oklch(0.96 0.010 247.9) | #0A0F16 | oklch(0.17 0.017 256.9) | Was #F2F4F8 |
| text-dim | #A3B1C2 | oklch(0.75 0.029 253.3) | #3F4C5E | oklch(0.41 0.035 256.6) | Was #9AA4B2; lifted, 6.11 → 7.08 on surface-hi |
| text-faint | #8391A3 | oklch(0.65 0.031 254.7) | #566376 | oklch(0.50 0.034 257.8) | Was #5F6978, which fails 4.5 on surface and surface-hi in TV today (§3) |
| accent | #5AB4FF | oklch(0.75 0.139 246.3) | #0B6BC4 | oklch(0.53 0.160 253.4) | Was #4C8DFF (TV/app); web was orange #ff4c00 |
| accent-dim | #173A5E | oklch(0.34 0.075 251.5) | #D8E9FA | oklch(0.93 0.029 248.1) | Was #1F3A66 |
| on-accent | #04111F | oklch(0.17 0.036 249.7) | #FFFFFF | oklch(1.00 0.000 89.9) | NEW: TV button text today is #F2F4F8 on accent (2.91, fails) |
| live | #FF4D5E | oklch(0.68 0.213 19.8) | #D42A3C | oklch(0.57 0.203 21.8) | Was #E5484D; badge and dot only (errors moved to `error`) |
| on-live | #0A0F16 | oklch(0.17 0.017 256.9) | #FFFFFF | oklch(1.00 0.000 89.9) | Was #F2F4F8 on live (3.55, fails); dark text now passes |
| soon | #FFB547 | oklch(0.82 0.149 73.3) | #FFB547 | oklch(0.82 0.149 73.3) | Was #F0A93B; same in both modes |
| on-soon | #0A0F16 | oklch(0.17 0.017 256.9) | #0A0F16 | oklch(0.17 0.017 256.9) | Was #0B0E13 (no visible change) |
| focus | #EEF4FA | oklch(0.96 0.010 247.9) | #0A0F16 | oklch(0.17 0.017 256.9) | NEW: ring color; today's focus is a fill (§4) |
| error | #FF4D5E | oklch(0.68 0.213 19.8) | #B81F2D | oklch(0.51 0.186 23.2) | NEW (finding 1): split from `live` so an error never reads as LIVE. Light deepened to red/700: text passes on bg 5.97, surface 6.42, surface-hi 5.45 (red/600 gave 4.65 and 4.25) |
| scrim | #0A0F1699 (gray/950 at 60%) | oklch(0.17 0.017 256.9) at alpha 0.60 | #0A0F1699 | oklch(0.17 0.017 256.9) at alpha 0.60 | NEW (finding 3): video and artwork under controls. 60% is the lowest alpha at which Dark text passes over a white pixel (4.56) |

## 3 Contrast

Every pair a role is meant for, both modes. Ratio = WCAG 2.x, two decimals. Threshold: 4.5 text · 3.0 large text, icons, borders, focus rings. Rows marked "edge" are non-text boundaries of a control. Measured by script on the values in §2.

| Foreground on background | Dark | Light | Need | Result | Used for |
| --- | --- | --- | --- | --- | --- |
| text on bg | 17.35 | 17.87 | 4.5 | pass | body text |
| text on surface | 15.81 | 19.22 | 4.5 | pass | card text |
| text on surface-hi | 13.95 | 16.32 | 4.5 | pass | selected tab, hover label |
| text-dim on bg | 8.81 | 8.12 | 4.5 | pass | meta |
| text-dim on surface | 8.03 | 8.73 | 4.5 | pass | meta on card |
| text-dim on surface-hi | 7.08 | 7.41 | 4.5 | pass | meta on raised, hover |
| text-faint on bg | 5.99 | 5.67 | 4.5 | pass | counts |
| text-faint on surface | 5.46 | 6.10 | 4.5 | pass | section labels; disabled label |
| text-faint on surface-hi | 4.82 | 5.18 | 4.5 | pass | section labels on raised, hover |
| error on bg | 5.93 | 5.97 | 4.5 | pass | error text |
| error on surface | 5.40 | 6.42 | 4.5 | pass | error text, field border (also 3.0) |
| error on surface-hi | 4.76 | 5.45 | 4.5 | pass | error text on raised |
| live on bg | 5.93 | 4.65 | 3.0 | pass | live dot (icon) |
| live on surface | 5.40 | 5.00 | 3.0 | pass | live dot (icon) on card |
| on-accent on accent | 8.51 | 5.36 | 4.5 | pass | button label, focused TV control |
| on-live on live | 5.93 | 5.00 | 4.5 | pass | LIVE badge |
| on-soon on soon | 10.94 | 10.94 | 4.5 | pass | SOON badge |
| accent on bg | 8.61 | 4.99 | 4.5 | pass | links, icons |
| accent on surface | 7.85 | 5.36 | 4.5 | pass | links on card |
| text on accent-dim | 10.51 | 15.52 | 4.5 | pass | current-time cell, secondary button, TV primary at rest, web pressed |
| accent vs accent-dim | 5.22 | 4.33 | 3.0 | pass | focus change, rest to focus (TV primary, TV text control) |
| accent-dim vs bg (edge) | 1.65 | 1.15 | 3.0 | **FAIL edge** | TV primary rest fill edge; the label carries the name, not required under WCAG 1.4.11 (see Decisions) |
| accent-dim vs surface (edge) | 1.50 | 1.24 | 3.0 | **FAIL edge** | same, on a card |
| surface-hi vs surface (edge) | 1.13 | 1.18 | — | not a boundary | hover step; the label carries the state |
| focus on bg | 17.35 | 17.87 | 3.0 | pass | focus ring |
| focus on surface | 15.81 | 19.22 | 3.0 | pass | focus ring on card |
| focus on surface-hi | 13.95 | 16.32 | 3.0 | pass | focus ring on raised |
| stroke-strong on bg | 4.39 | 3.35 | 3.0 | pass | input border |
| stroke-strong on surface | 4.00 | 3.61 | 3.0 | pass | input border on card |
| focus on accent (fill) | 2.02 | 3.58 | 3.0 | **FAIL Dark** | not used: ring must sit on bg/surface |

Over video (`scrim` at alpha 0.60 composited on a pure pixel; worst cases are white and black):

| Foreground on scrim | On white pixel | On black pixel | Need | Result | Used for |
| --- | --- | --- | --- | --- | --- |
| text, Dark (#EEF4FA) | 4.56 | 18.01 | 4.5 | pass | text and controls over video, Dark only |
| text, Light (#0A0F16) | 3.81 | 1.04 | 4.5 | **FAIL** | not usable: Light `text` is dark |
| focus, Dark (#EEF4FA) | 4.56 | 18.01 | 3.0 | pass | ring over video, Dark only |
| focus, Light (#0A0F16) | 3.81 | 1.04 | 3.0 | **FAIL on black** | not usable over video |
| accent, Dark (#5AB4FF) | 2.26 | 8.94 | 3.0 | **FAIL on white** | not used over video |
| error, Dark (#FF4D5E) | 1.56 | 6.15 | 4.5 | **FAIL on white** | not used over video |
| text-dim, Dark (#A3B1C2) | 2.31 | 9.14 | 4.5 | **FAIL on white** | not used over video |

The scrim row for `text` passes only in Dark. Video UI therefore always runs in Dark mode (decided, see Decisions).

Avoid pairs (measured, not used in frames):
- `live` as text or text icon: Light 4.25 on surface-hi (fails 4.5), Dark 4.76 on surface-hi. Use `error` for any error text.
- `text-faint` on `accent-dim`: Dark 3.63 (fails 4.5); Light 4.93 passes.
- `accent` on `accent-dim`: Light 4.33 (fails 4.5 as text; passes 3.0 as an icon); Dark 5.22. Use text roles, not accent, on accent-dim content.
- `accent` bar or icon on `accent` fill (selected bar inside a focused control): 1.00 both modes. Use `on-accent`.
- `text-dim` or `text-faint` on `accent` fill: Dark 1.02 / 1.44, Light 1.63 / 1.14. R1: use `on-accent`.
- Focus ring on `accent` fill: Dark 2.02 fails 3.0; Light 3.58 passes but the gap must stay above 0. Never on an accent fill.
- `text` on `live` fill: Dark 2.93, Light 3.84 (fails 4.5). Use `on-live` (5.93 / 5.00).
- `text` on `soon` fill: Dark 1.59 (fails 4.5). Use `on-soon` (10.94).
- `soon` as text or icon: Light 1.63 on bg, 1.76 on surface (fails 4.5). `soon` is a fill only, in both modes.
- `stroke-strong` on `accent-dim`: Dark 2.66, Light 2.91 (fail 3.0). Not a valid input surface.

Current code (not foundations; for the PM): TV `.btn.focus` #F2F4F8 on #4C8DFF 2.91 (fails 4.5); TV `.badge.live` #F2F4F8 on #E5484D 3.55 (fails 4.5); TV `text_faint` #5F6978 on #151A22 3.14 and on #1E2530 2.77 (fails 4.5); TV focused feed #C9D2DE on #4C8DFF 2.10 (fails 4.5). The new roles fix these pairs by value; the TV focus treatment follows the recorded focus decision (§5).

## 4 Figma ↔ code mapping

Figma variable → code name. `NEW` = no name in that palette today. Tizen has no variables; its CSS literal is shown. The Focus collection holds numbers, not colors; it is listed at the end.

| Figma | Web CSS var | Android colors.xml | Tizen (style.css) | Flutter `C` |
| --- | --- | --- | --- | --- |
| bg | `var(--bg)` | `@color/bg` | literal `#0B0E13` (body) | `C.bg` |
| surface | `var(--surface)` | `@color/surface` | literal `#151A22` | `C.surface` |
| surface-hi | `var(--surface-hi)` | `@color/surface_hi` | literal `#1E2530` | `C.surfaceHi` |
| stroke | `var(--stroke)` | `@color/stroke` | literal `#2A3240` | `C.stroke` |
| stroke-strong | `var(--stroke-strong)` | NEW `@color/stroke_strong` | NEW literal | NEW `C.strokeStrong` |
| text | `var(--text)` | `@color/text` | literal `#F2F4F8` | `C.text` |
| text-dim | `var(--text-dim)` | `@color/text_dim` | literal `#9AA4B2` (`.dim`) | `C.dim` |
| text-faint | `var(--text-faint)` | `@color/text_faint` | literal `#5F6978` | `C.faint` |
| accent | `var(--accent)` | `@color/accent` | literal `#4C8DFF` | `C.accent` |
| accent-dim | `var(--accent-dim)` | `@color/accent_dim` | literal `#1F3A66` | `C.accentDim` |
| on-accent | `var(--on-accent)` | NEW `@color/on_accent` | NEW literal | NEW `C.onAccent` |
| live | `var(--live)` | `@color/live` | literal `#E5484D` | `C.live` |
| on-live | `var(--on-live)` | NEW `@color/on_live` | NEW literal (`.badge.live` uses `#F2F4F8` today) | NEW `C.onLive` (LiveBadge uses `C.text` today) |
| soon | `var(--soon)` | `@color/soon` | literal `#F0A93B` | `C.soon` |
| on-soon | `var(--on-soon)` | NEW `@color/on_soon` | NEW literal (`.badge.soon` uses `#0B0E13`) | NEW `C.onSoon` (LiveBadge uses `C.bg` today) |
| focus | `var(--focus)` | NEW `@color/focus` | NEW literal | NEW `C.focus` |
| error | `var(--error)` | NEW `@color/error` | NEW literal | NEW `C.error` |
| scrim | `var(--scrim)` | NEW `@color/scrim` (ARGB `#990A0F16`) | NEW literal (`rgba(10,15,22,.6)`) | NEW `C.scrim` |

Focus collection (numbers; modes TV / Standard; approved by the user 2026-11-28):

| Figma | TV | Standard | Web CSS var | Android dimen | Tizen / Flutter |
| --- | --- | --- | --- | --- | --- |
| focus-ring-width | 6 px | 2 px | `var(--focus-ring-width)` | `@dimen/focus_ring_width` | NEW literal / NEW `C.focusRingWidth` |
| focus-gap | 6 px | 2 px | `var(--focus-gap)` | `@dimen/focus_gap` | NEW literal / NEW `C.focusGap` |
| focus-scale | 1.04 | 1 | `var(--focus-scale)` | `@dimen/focus_scale` | NEW literal / NEW `C.focusScale` |

Web today (`globals.css`, Oilers palette, Dark is `:root`, Light is `[data-theme="light"]`). The Figma name is the target; the today-name is what code uses now.

| Figma | Web today | Dark today → Light today |
| --- | --- | --- |
| bg | `--shell` | #000000 → #ffffff |
| surface | `--panel` | #070a12 → #fff4ec |
| surface-hi | `--panel-2` | #0c1730 → #ffe6d6 |
| stroke | `--line` (translucent) | rgba(255,255,255,.08) → rgba(214,63,0,.18) |
| text | `--text` | #edf1fa → #041e42 |
| text-dim | `--muted` | #8a96b0 → #6a6f86 |
| text-faint | NEW | none (`--soft` is a different role) |
| accent | `--accent` | #ff4c00 → #ff4c00 (orange, Oilers) |
| accent-dim | NEW (`--panel-3` is a panel) | #14264d → #ffd3b8 (panel, not accent) |
| on-accent | `--accent-ink` | #1a0800 → #1a0800 |
| live | `--red` | #ff5d6c → #d42b3d |
| on-live | NEW | `.live-badge` is a black overlay, not a token |
| soon | `--amber` | #f5b84a → #b7791f |
| on-soon | NEW | none |
| focus | NEW (outline uses `--accent`, 2px) | outline colour is `--accent` |
| stroke-strong | NEW | none |
| error | NEW (error text uses `--red`) | `--red` (#ff5d6c → #d42b3d) |
| scrim | NEW | none |

Android and Tizen today: values as in the table above (`colors.xml`; `style.css` literals). Flutter today: `ui.dart` `C` has the same 11 values; `C.focusColor` is accent at 25% alpha.

Mismatches and drift:

- **Resolved (focus behaviour):** user decision 2026-11-28, see §5. Code follow-ups: TV keeps a fill on text controls (`.feed`, `.prog`, `.tab`, `.opt`, `.btn` move to `accent` + `on-accent`) and adds the outside ring + zoom on tiles; Flutter and web replace their focus styles with the outside `focus` ring.
- **Resolved (Figma description):** `accent`, `accent-dim`, `live`, `surface-hi`, `focus` descriptions were updated to the review fixes on 2026-11-28; `error` and `scrim` were added.
- **Resolved (scrim text):** Figma `scrim` description now says the player and anything over video always use Dark mode.
- **Resolved (text-faint wording):** Figma `text-faint` description now names bg, surface and surface-hi, and excludes accent-dim and accent.
- **CONFLICT-3 (stroke use):** the `stroke` description says "not for inputs". TV's `#user` and `#key` inputs use `#2A3240` (stroke). Code should move to `stroke-strong`.
- **Low (web stroke):** web `--line` is translucent; Figma `stroke` is opaque. Values differ in kind, not in role.
- **CODE DRIFT (expected):** every app value changes to Ice (§2). Web changes from the Oilers orange and navy palette to Ice, including Light. TV's `.prog.now` uses accent-dim as a border, while the Figma description says fill.

## 5 States

Measured ratios are WCAG 2.x. Dark is TV's only mode, so TV rows show Dark only. Web and app rows show both modes.

| State | Color | Dark | Light | Measured |
| --- | --- | --- | --- | --- |
| Focus, TV game tile | `focus` ring outside the tile with a gap, plus zoom `focus-scale` 1.04; artwork stays visible | #EEF4FA | n/a (TV is Dark only) | ring on bg 17.35, on surface 15.81 |
| Focus, TV text control (tab, chip, feed, guide cell) | `accent` fill + `on-accent` text; no ring | #5AB4FF + #04111F | n/a (TV is Dark only) | on-accent on accent 8.51; accent fill on bg 8.61, on surface 7.85, on surface-hi 6.92 (fill edge; needs 3.0, see §3) |
| Focus, web and app keyboard | `focus` ring outside the element with a gap, on everything | #EEF4FA | #0A0F16 | Dark ring on bg 17.35, surface 15.81, surface-hi 13.95; Light 17.87, 19.22, 16.32 |
| Focus rule | Ring is never drawn on an accent fill | — | — | Ring on accent Dark 2.02, Light 3.58 (fails 3.0 in Dark); this is why TV text controls use a fill and no ring |
| Selected tab, feed chip, menu (default, all apps) | `surface-hi` fill + `text` label + 4 px × 24 px `accent` bar under the label (radius 2) | #1B2533 + #EEF4FA + bar #5AB4FF | #E8EDF3 + #0A0F16 + bar #0B6BC4 | label on surface-hi 13.95 / 16.32; bar on surface-hi 6.92 / 4.56 (need 3.0); fill edge alone 1.13 / 1.18 vs surface, so the bar and label carry the state |
| Selected and focused, TV text control | `accent` fill + `on-accent` label + `on-accent` bar | #5AB4FF + #04111F | n/a (TV is Dark only) | label and bar on accent 8.51; accent fill vs selected-only surface-hi 6.92 |
| Selected accent chip (web and app only, optional) | `accent` fill + `on-accent` label; the fill is the cue, so no bar is required | #5AB4FF + #04111F | #0B6BC4 + #FFFFFF | label 8.51 / 5.36; fill vs surface-hi 6.92 / 4.56, vs surface 7.85 / 5.36. Allowed only where no accent fill shows focus (web and app focus is the ring). Never on TV |
| Content in an accent-filled control (R1) | every text, icon and bar is `on-accent`; `text-dim` and `text-faint` never sit on `accent` | #04111F on #5AB4FF | #FFFFFF on #0B6BC4 | on-accent 8.51 / 5.36 pass; text-dim on accent 1.02 / 1.63 and text-faint on accent 1.44 / 1.14 fail |
| Now / current guide cell | `accent-dim` fill + `text` | #173A5E + #EEF4FA | #D8E9FA + #0A0F16 | 10.51 / 15.52 |
| TV primary button, rest | `accent-dim` fill + `text` label; no ring (accepted design, specimen 6:3) | #173A5E + #EEF4FA | n/a (TV is Dark only) | text on accent-dim 10.51; fill edge vs bg 1.65 (FAIL edge, see §6 question 2) |
| TV primary button, focused | `accent` fill + `on-accent` label, same as a TV text control; no ring | #5AB4FF + #04111F | n/a (TV is Dark only) | on-accent 8.51; focus change from rest 5.22 (passes 3.0) |
| Hover, neutral control (web, app) | `surface` → `surface-hi` (the next surface step; no new role); label stays `text` | #121A24 → #1B2533, label #EEF4FA | #FFFFFF → #E8EDF3, label #0A0F16 | label on surface-hi 13.95 / 16.32; `text-dim` 7.08 / 7.41; `text-faint` 4.82 / 5.18; step edge 1.13 / 1.18 (not a boundary; the label carries the state) |
| Pressed, web and app primary | `accent-dim` fill + `text` label (quiet, not accent content) | #173A5E + #EEF4FA | #D8E9FA + #0A0F16 | text 10.51 / 15.52. Accent content on accent-dim is not used: Light 4.33 fails 4.5 as text |
| Pressed, TV primary and text control | the focus fill: `accent` + `on-accent` | #5AB4FF + #04111F | n/a (TV is Dark only) | on-accent 8.51 |
| Disabled | `text-faint` label on `surface`, no accent, and no color-only cue; set `aria-disabled="true"` (and the native `disabled` where the control allows it). Web's `opacity: .5` is dropped as the only cue | #8391A3 on #121A24 | #566376 on #FFFFFF | text-faint on surface 5.46 / 6.10 |

Open, no rule given (not defined in Figma; define only when a spec uses them): hover on an `accent` control (web primary); pressed on a neutral control.

### Focus sizes

Focus is a number set in the Focus collection (not a color). Approved by the user 2026-11-28.

| Mode | Ring width | Gap | Zoom | Used on |
| --- | --- | --- | --- | --- |
| TV | 6 px | 6 px | 1.04 (game tiles only) | watchy-tv |
| Standard | 2 px | 2 px | 1 (none) | watchy-web, watchy-app |

The gap is always above 0, which keeps the "never on an accent fill" rule. The ring color is `focus`, so the ring is White (Dark) or near-black (Light) on bg and surface, measured above.

Notes on the selected rows (DECIDED, user, 2026-11-28):
- The bar is the default selected cue on every app. The accent-fill chip is the only exception, and it is web and app only.
- Bar geometry (4 px tall, 24 px wide, radius 2, under the label) is layout. It is not a color token; ui-layout-engineer or canvas-designer sizes it. The bar binds to `accent`, or to `on-accent` when the control is focused.
- Exposure (V2, 4.1.2): `aria-selected` or `aria-current` on web and Tizen, `selected` on Android TV, a selected trait or Semantics flag in Flutter.

## 6 Brand

Figma brand components. The marks are logos and are exempt from the contrast thresholds; the values below are measured for information only.

- **Brand/Wordmark** (5:4): outlined Anxler, fill `text`. Minimum 24 px tall on phone and desktop, 40 px on TV.
- **Brand/App icon** (5:10): 256 master, Dark only. Tile = `bg`, ring stroke and "w" fill = `accent`. Minimum 48 px; below that, use the "w" alone. Measured: accent "w" on bg tile 8.61 (Dark).
- **Brand/App icon/Adaptive foreground** (11:50): 108 dp, "w" inside the 66 dp safe zone, no ring; background layer = `bg`.
- **Brand/TV banner** (11:52): 320 × 180 Android TV banner, Dark.
- **Accepted (review finding 8, user):** the app icon binds `bg` and `accent` but is pinned to Dark mode. A retune of those roles in Dark moves the launcher icon. This is accepted; Dark is the icon's fixed mode, so a Light change does not reach it.

## Decisions and questions

- **DECIDED (user, 2026-11-28): TV focus.** Game tiles get a white `focus` ring outside the element with a gap, plus a slight zoom; artwork stays visible. TV text controls (tabs, chips, feeds, guide cells) and the TV primary button show focus as an `accent` fill with `on-accent` text (Dark 8.51, Light 5.36). The TV primary rests on `accent-dim` with `text` (Dark 10.51). Web and app keyboard focus uses the outside ring on everything. The ring is never drawn against an accent fill.
- **DECIDED (user, 2026-11-28): focus sizes** in the Focus collection (TV 6 / 6 / 1.04; Standard 2 / 2 / 1).
- **Decided (PM, 2026-11-28): video UI is always Dark.** The player and anything drawn over video or artwork pins the Dark mode in every app, whatever the app theme; Light `text` and `focus` over the scrim fail (3.81 on white, 1.04 on black). Figma `scrim` description updated.
- **Resolved: TV primary rest edge.** The `accent-dim` fill edge (1.65 Dark vs bg) is not required to meet 3:1 under WCAG 1.4.11, because the `text` label (10.51) identifies the control; the focused state (accent fill, 5.22 vs accent-dim) is the state change that must be visible, and it passes.
- **QUESTION 3 (open, no rule in Figma):** hover on an `accent` control, and pressed on a neutral control. Add a rule only when a spec uses them.
- **Default (PM, 2026-11-28), user may override: mode rule for web and app.** Follow the system setting (`prefers-color-scheme` / platform brightness) with a manual Dark / Light / System switch in settings. TV is always Dark.
- Hover, pressed and disabled now have reuse-first rules in §5 (review finding 4). No new roles were added for them.
- Selected bar (review finding 12): left as decided; revisit with the phase C TV sizes.
