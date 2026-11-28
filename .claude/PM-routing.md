Agents: color-designer, type-designer, a11y-designer, design-reviewer, token-exporter, docs-writer. Small mode: every work order says `Commit: no`; the PM commits, pushes and merges.

## Who owns what
| Work | Agent | Writes |
| --- | --- | --- |
| Color variables, modes, semantic roles | `color-designer` | Watchy Figma color collections, `docs/design/foundations/tokens.md` |
| Type scale, text styles, font families | `type-designer` | Watchy Figma text styles and type variables, `docs/design/foundations/type.md` |
| Contrast, minimum sizes, focus-ring tokens | `a11y-designer` | annotations in Figma, `docs/design/foundations/a11y.md` |
| Cross-discipline review of the foundations | `design-reviewer` | review notes, `docs/design/foundations/review.md` |
| Figma → `tokens/watchy.tokens.json` + mapping table | `token-exporter` | `tokens/` only |
| `APPS.md`, `docs/pi-auth-service.md`, `README.md`, prose in `tokens/README.md` | `docs-writer` | those files |

Spacing and radius scales are set in each app's layout pass today. Ask the user before adding shared ones here.

## Work order
```
Subtask: <A1.2>   Agent: <name>   Commit: no
Goal: <one sentence>
Scope: <Figma page/collection or files>
Read: <the doc sections or token roles needed>
Done when: <observable result>
```

## Escalation
- A check fails after the agent's own fix attempt → rerun once on the next model up (haiku → sonnet → opus).
- `REQUEST <agent>: …` in a report → the next work order for that agent. Never let an agent edit outside its field.
- `VETO` from a11y-designer, or `HIGH` from design-reviewer → back to the owner, then rerun the reviewer on the changed items only.
- `CODE DRIFT` from token-exporter → `FOLLOW-UP <repo>` for the user. Never edit the app repos from here.
- The same subtask escalated twice → ask the user.
