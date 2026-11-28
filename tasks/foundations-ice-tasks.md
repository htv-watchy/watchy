# Foundations: Ice palette and brand

Phase A sets the shared Watchy color foundations and brand marks for the full redesign. Direction chosen by the user on 2026-11-28: **Ice** palette, Dark and Light modes (TV uses Dark only), Anxler wordmark kept as is, app icon = outlined "w" (from the Volt exploration) in Ice colors.

Decisions also recorded: TV focus = ring on tiles, accent fill on text controls; selected = surface-hi + accent bar; video UI always Dark; error role separate from live.

Linear: POO-1 (A1 = POO-2, A2 = POO-3, A3 = POO-4).

Exploration board: https://claude.ai/artifact/58cK5dA1CCUp57mS6qiBRQ

## A1 Color variables and brand marks in Figma
Status: done · Depends: none
Accept: `Primitives` (23 vars, mode Value, hidden) and `Color` (16 roles, modes Dark/Light, aliased, scoped, WEB/ANDROID code syntax) exist in the Watchy file; `Brand/Wordmark` (5:4) and `Brand/App icon` (5:10) components; specimen frame `Watchy foundations` (6:2) on page `Foundations`.

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| A1.1 | PM (direct, see note) | Create collections, variables, brand components and specimen | done |

Note: the repo's design agents call Figma through `mcp__plugin_figma_figma__*`, which this cloud session does not have (it has `mcp__Figma__*`), so the Figma writes were made by the main agent with the figma-use rules.

## A2 Color docs and token export
Status: done · Depends: A1
Accept: `docs/design/foundations/tokens.md` lists every role with Dark/Light hex, alias, measured contrast and code mapping; `tokens/watchy.tokens.json` parses and holds every Figma variable; `tokens/README.md` has the per-app mapping table; CODE DRIFT listed.

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| A2.1 | color-designer | tokens.md from the Figma variable dump (+ b, c, d: focus decision, selected bar, review fixes) | done |
| A2.2 | token-exporter | tokens/watchy.tokens.json + tokens/README.md (+ b, c re-exports) | done |
| A2.3 | PM (direct) | brand/ SVG exports from Figma | done |

## A3 Accessibility and review
Status: done (a11y PASS WITH REQUIRED CHANGES, code-side only; review APPROVED) · Depends: A2

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| A3.1 | a11y-designer | contrast and focus-ring audit, a11y.md (VETO V1/V2 lifted after the selected-bar decision) | done |
| A3.2 | design-reviewer | cross-discipline review, review.md (2 HIGH fixed, approved on re-review) | done |

## Later phases (not started)
- B: type foundations (DM Sans titles + IBM Plex Sans text today), sizes for TV at 3 m vs desktop vs phone.
- C: done early: focus sizes approved and added as the Figma `Focus` collection (TV / Standard).
