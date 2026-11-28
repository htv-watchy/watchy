# Foundations: fonts and icons

Status: decided 2026-11-28 (Marcus) · Source: Watchy Figma file `p5OUFkxEnG3T8aSXC7Gpf9`, page **Theme** (node `65:68`): text styles `TV/…`, `Desktop/…`, `Phone/…` and the icon components `Icon/<name>` (Regular) and `Icon TV/<name>` (Bold).

Every Watchy surface (watchy-web, watchy-tv on Android TV and Tizen, watchy-app on desktop, phone and tablet, and the key.zuxi.me pages in `server/`) uses **two fonts** and **one icon set**. Roles, families and weights are the same everywhere; only the size changes per platform.

The existing screens in the Watchy Web, Watchy TV and Watchy App Figma files were not changed and may still show older fonts (DM Sans, IBM Plex, Barlow, Inter) or icons (Material Symbols, hand-drawn glyphs). **Builds follow this document, not the old screens**: keep the screens' layout, spacing and colour, and swap in these fonts and icons.

## 1 Fonts

| Font | Weights | Use |
|---|---|---|
| **Barlow Condensed** | SemiBold 600 | Titles and game matchups: Display, Title 1–3, Matchup, Matchup S. Team names and "TOR vs MTL" on cards, tiles, rows and the player. |
| **PT Sans** | Regular 400, Bold 700 | Everything else: body, labels, buttons, nav, tabs, chips, overlines, badges and codes. |

- Both are on Google Fonts (OFL). Bundle them in each app; don't rely on system fonts.
  - Web: `next/font/google` (`Barlow_Condensed` weight 600, `PT_Sans` weights 400/700).
  - Flutter: bundle the TTFs as assets (or `google_fonts` with runtime fetching off).
  - Android TV: `res/font/` TTFs. Tizen: `@font-face` with local files.
  - key.zuxi.me (`server/`): self-hosted `@font-face`, no third-party font CDN.
- Retired: DM Sans, IBM Plex Sans, IBM Plex Mono, Barlow (non-condensed), PT Mono, Inter, Material Symbols Rounded.
- Line height: Auto (about 1.2) for every role except Body roles, which are 140%.
- Letter spacing: 0, except Overline 10%, Badge 8% and Code 10%, which are also all caps.

## 2 Type roles and sizes (px)

Desktop covers web at 1440 and tablet. Phone covers web mobile at 390. TV is 1920×1080 viewed from 3 m (Android TV dp = px at 1080p).

| Role | Font | TV | Desktop | Phone | Use |
|---|---|---|---|---|---|
| Display | Barlow Condensed SemiBold | 64 | 44 | 36 | Hero headline: featured game, splash and sign-in hero |
| Title 1 | Barlow Condensed SemiBold | 56 | 32 | 28 | Page title |
| Title 2 | Barlow Condensed SemiBold | 48 | 28 | 24 | Dialog and sheet title, sign-in heading |
| Title 3 | Barlow Condensed SemiBold | 40 | 22 | 20 | Section heading (Live now, Up next), empty-state title |
| Matchup | Barlow Condensed SemiBold | 34 | 20 | 18 | Game matchup and team names on cards, tiles and rails |
| Matchup S | Barlow Condensed SemiBold | 30 | 16 | 16 | Game matchup in dense rows: guide, schedule, lists |
| Body L | PT Sans Regular, 140% | 34 | 16 | 16 | Field text, lead paragraph |
| Body | PT Sans Regular, 140% | 28 | 14 | 14 | Default paragraph and secondary line |
| Body S | PT Sans Regular, 140% | 24 | 13 | 13 | Meta lines: time, venue, broadcast count |
| Caption | PT Sans Regular, 140% | 22 | 12 | 12 | Smallest readable text: guide times, hints |
| Label L | PT Sans Bold | 34 | 16 | 16 | Settings row title, large button |
| Label | PT Sans Bold | 32 | 15 | 15 | Buttons, nav items, tabs |
| Label S | PT Sans Bold | 28 | 14 | 14 | Chips, segments, compact buttons |
| Label XS | PT Sans Bold | 24 | 12 | 12 | Provider initials, tiny controls |
| Overline | PT Sans Bold, caps, 10% | 24 | 12 | 12 | Group and section labels (ACCOUNT, 3 STREAMS) |
| Badge | PT Sans Bold, caps, 8% | 22 | 11 | 11 | LIVE and SOON badges |
| Code | PT Sans Bold, caps, 10% | 112 | 28 | 28 | Sign-in and device codes (WXYZ-2345) |

Figma text style names are `<Platform>/<Role>`, for example `TV/Title 1`, `Desktop/Matchup`, `Phone/Badge`. In code, name the type tokens after the role (`display`, `title1` … `badge`, `code`) and pick the size set per platform.

## 3 Icons: Phosphor

- **Set:** [Phosphor Icons](https://phosphoricons.com), package `@phosphor-icons/core` 2.1.1 (SVGs in `assets/<weight>/`). No other icon set and no icon fonts.
- **Weight:** **Regular** on web, desktop app, phone, tablet and key.zuxi.me. **Bold** on TV (Android TV and Tizen) for 10-foot legibility. No Fill, Duotone, Light or Thin: selected and focused states change colour only.
- **Colour:** an icon takes the colour role of the text it sits with (`text`, `text-dim`, `on-accent`, `accent`, `error`). See [tokens.md](tokens.md).
- **Code:**
  - Web: `@phosphor-icons/react` (`weight="regular"`).
  - Flutter: `phosphor_flutter` (`PhosphorIconsRegular.*`).
  - Android TV: Phosphor Bold SVGs converted to vector drawables (`ic_ph_<name>.xml`).
  - Tizen: inline Phosphor Bold SVGs (ES5, no icon font).
  - key.zuxi.me: inline Phosphor Regular SVGs.
- **Figma:** components `Icon/<name>` (Regular, base 24) and `Icon TV/<name>` (Bold, base 28) on the Theme page. Resize instances to the sizes below; the glyph scales.

### Sizes (icon box, px)

| Use | Desktop · web · tablet | Phone · web mobile | TV |
|---|---|---|---|
| Inline, next to body or label text | 16 | 16 | 28 |
| Controls: buttons, icon buttons, chips, menus | 20 | 20 | 28 |
| Navigation: nav rail, sidebar, tab bar | 24 | 24 | 28 |
| Primary action and play overlay | 32 | 32 | 32 |
| Status: empty, success and error states | 40 | 44 | 64 |

### Which icon to use

One icon per concept on every surface. A concept that isn't listed: pick the closest Phosphor icon and add a row here and on the Figma Theme page.

| Concept | Phosphor | Replaces |
|---|---|---|
| Home | `house` | TV house glyph; app Material `live_tv` |
| Guide (TV-style grid) | `table` | TV grid glyph; app Material `view_timeline` |
| Settings | `gear-six` | TV sliders glyph on the Settings button; app Material `settings` |
| Stream / player options | `sliders-horizontal` | app Material `tune` |
| Sign out | `sign-out` | TV glyph; app Material `logout` |
| Watch / play | `play` | web `Icon/Play`; TV Play icon; app `play_arrow` |
| Play overlay on a tile | `play-circle` | app Material `play_circle` |
| Pause | `pause` | app Material `pause` |
| Back 10 s / forward 10 s | `clock-counter-clockwise` / `clock-clockwise` | app Material `replay_10` / `forward_10` |
| Back | `arrow-left` | app Material `arrow_back` |
| Close | `x` | app Material `close` |
| Broadcast list | `list-bullets` | app Material `list` |
| Cast | `screencast` | app Material `cast` |
| Picture in picture | `picture-in-picture` | app Material `picture_in_picture_alt` |
| Passkey | `key` | key.zuxi.me `Key/Icon/Key`; web `Icon/Key`; app Material `passkey` |
| TV / device | `television-simple` | key.zuxi.me `Key/Icon/TV`; app Material `tv` |
| Done | `check` | key.zuxi.me `Key/Icon/Check` |
| Success state | `check-circle` | app Material `check_circle` |
| Error | `warning-circle` | key.zuxi.me `Key/Icon/Error`; TV Error icon; app Material `error` |
| Warning | `warning` | app Material `warning` |
| Open in browser | `arrow-square-out` | app Material `open_in_browser` |
| Update available | `download-simple` | app Material `system_update_alt` |
| Retry / refresh | `arrow-clockwise` | app Material `refresh` |
| Disclosure / more | `caret-right` | web `icon/chevron` |
| Expand / dropdown | `caret-down` | new, for selects and pickers |

## 4 What the files used before (audit, 2026-11-28)

| File | Fonts found | Icons found |
|---|---|---|
| Watchy (key.zuxi.me page) | Barlow Bold, PT Sans, PT Mono | Custom `Key/Icon/*` (key, check, TV, error) |
| Watchy Web | Barlow Bold/SemiBold, PT Sans | Custom `Icon/Play`, `Icon/Key`, chevron frames |
| Watchy TV | DM Sans, IBM Plex Sans, Inter (annotations) | Hand-drawn stroke glyphs (home, grid, sliders, sign out, play, error) |
| Watchy App | DM Sans, IBM Plex Sans | Material Symbols Rounded (icon font) |

## Follow-ups

- FOLLOW-UP watchy-web: switch to Barlow Condensed + PT Sans with these roles, and to `@phosphor-icons/react` Regular.
- FOLLOW-UP watchy-tv: Android TV and Tizen to Barlow Condensed + PT Sans at the TV sizes, and Phosphor Bold.
- FOLLOW-UP watchy-app: replace DM Sans/IBM Plex and Material Symbols with Barlow Condensed + PT Sans and `phosphor_flutter` Regular.
- FOLLOW-UP watchy (`server/`): key.zuxi.me pages to Barlow Condensed + PT Sans (drop PT Mono for codes) and inline Phosphor Regular.
- Optional: publish the Watchy file as a team library so the app files can use the `Icon/…` components and text styles directly.
