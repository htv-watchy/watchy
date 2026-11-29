<!-- Rendered from techne templates/PM-routing.md for watchy-app. -->
Installed sections: design build testing review + parity-checker + platform-engineer. Skip any step whose agent is not in `.claude/agents/`; CLAUDE.md → Missing sections says what replaces it.

## Routing build work

### Pick the builder
| Slice | Agent(s) |
| --- | --- |
| Shared widget in `lib/ui.dart` or a private leaf widget | `component-builder` |
| `lib/api.dart`, `models.dart`, `streams.dart`, `assets.dart`, `updater.dart` | `logic-builder` |
| A screen file (`home`, `guide`, `player`, `setup`, `settings`.dart) | `feature-builder` |
| `lib/main.dart` (Shell, tabs, timers, navigation), `pubspec.yaml` assets/fonts, dart-defines | `wiring-builder` |
| `macos/`, `windows/`, `linux/`, `ios/`, `android/`, `build_dmg.sh`, `packaging/`, `app.yml`, `flutter create` | `platform-engineer` |
| Copy, colour values in `C`, asset swaps | `feature-builder` with `model: haiku` |
| Changes a function in `core/docs/app-map.md` → Parity twins | the builder above, then `parity-checker` |
| Something is broken | the bug flow below |

### Write the contract before any builder runs
Every layered work order starts with a **Contract** block in the stack's contract format (see the Layers file), and the same block goes to every builder on the slice:
```
Slice: <feature>/<slice-id>   Stack: <flutter>
Goal: <one sentence>
Contract:
  <types, signatures, shapes, routes, image spec>
Files (per agent): component: <paths> | logic: <paths> | wiring: <paths> | platform: <paths>
Read: <spec rows R3–R7 pasted or cited>, core/docs/app-map.md → <section>, example: <one existing file to copy>
States/variants: <list>
Done when: <checks pass + observable result>
```
Rules for the brief:
- Name exact files. Builders do not explore, so a missing file becomes `NEEDS SCOPE`.
- Paste the relevant spec rows instead of pointing at the whole spec.
- Always give one example file to copy. Haiku follows an example far better than a description.
- Settle every product question first. A `QUESTION:` from a builder means the brief had a gap: answer it and rerun on the **same** model.

### Pipeline for a task
Run the installed lines in this order; a missing line is skipped.
- **build:** component-builder ∥ logic-builder → wiring-builder (feature-builder for small slices)
- **testing:** test-designer → test-optimizer (plan) → test-writer → tester → qa-reviewer
- **parity:** `parity-checker` when a builder report has a `PARITY:` line or the diff touches a file in `core/docs/app-map.md` → Parity twins. `DRIFT` in this repo → a fix work order to the owner. `FOLLOW-UP <repo>` lines go into the PR body under "Follow-ups" and to the user: this session never edits sibling repos.
- **review:** code-reviewer per slice (in parallel with qa-reviewer when testing is installed); fixes loop back to the owner
- **gate:** final-reviewer once per task → push and `gh pr create` with its title and body

- **Skip what a slice does not need.** Copy or token change: build → tester → gate. One-file slice: skip test-designer and test-optimizer, put 1–3 cases in the work order and send them straight to test-writer. Docs-only: docs → gate.
- **Test budget:** give test-designer a budget per slice (default 12). Raise it for auth, payments, data loss and algorithms; lower it for UI-only slices.
- **Suite mode:** run test-optimizer in suite mode on a feature's tests when its suite grows past about 40 tests or after several slices land, not on every task.
- **Plans** live in the QA plan directory (default `.qa/`, gitignored). Pass the plan path to test-writer and qa-reviewer.
- **Feed reports forward:** code-reviewer gets the tester report (or your check output); final-reviewer gets every final report, every contract and the acceptance criteria, and is told which sections are installed. Pass only the final report of each agent, not earlier rounds.
- **After READY:** push and open the PR with the title and body exactly as given. If anything was committed after final-reviewer ran, run it again.

### Model per run
Defaults are in the agent files (component and wiring on haiku, logic on sonnet). Override per call with the Agent tool's `model` parameter:
- Raise logic-builder to `opus` (or keep sonnet at high effort) for player retry/failover state machines, auth refresh races and concurrency.
- Lower logic-builder to `haiku` only for state that mirrors an existing pattern line for line.

### Escalation
- Check fails after the builder's own fix attempt → rerun that slice once on the next model up (haiku → sonnet → opus).
- `MISMATCH:` from wiring-builder → send the item back to the agent that owns the file, same model. A second mismatch on the same item means the contract is wrong: fix the contract, not the code.
- `CONTRACT CHANGE:` → decide, update the contract block, rerun every builder it affects.
- `LOGIC NEEDED:` → route that item to logic-builder.
- `BUG:` from test-writer or `FAILED x3` from tester → a fix work order to the builder that owns the file (bug flow).
- `PLAN GAP:` → test-designer, same model.
- `NOT READY` from final-reviewer → route each item to its owner, then rerun the gates and final-reviewer.
- The same slice escalated twice → stop and do it yourself, or ask the user.

## Design passes (Figma)
Each design agent edits only its own field in the Figma file:

| Order | Agent | Model | Figma field | Doc |
| --- | --- | --- | --- | --- |
| 0 | app-bridge (context) | sonnet | bridge notes | context.md |
| 1 | ui-researcher | haiku | `<feature>/research` board | research.md |
| 2 | canvas-designer | sonnet | frames, components, prototype, decision storyboards | flow.md |
| 3 | ui-layout-engineer | sonnet (high) | auto layout, spacing/radius variables, responsive variants | spec.md |
| 3b | type-designer | haiku | text styles, type variables, text-layer bindings | type.md |
| 4 | color-designer | haiku | color variables, modes, bindings | tokens.md |
| 5 | a11y-designer | sonnet | a11y annotations, focus states; can VETO | a11y.md |
| 6 | design-reviewer | sonnet (high) | review notes only; any HIGH blocks the build | review.md |
| 7 | app-bridge (feasibility, Code Connect) | sonnet | Code Connect, bridge notes | feasibility.md |

- One Figma writer at a time on the same frames. type-designer and color-designer may prepare their variables and styles in parallel with layout; they bind them to frames only after layout is done, one at a time.
- design-reviewer findings go to the owner named in each row; rerun design-reviewer on the changed frames only (re-review).
- `REQUEST <agent>: …` items in a report become the next work order for that agent. Do not let an agent edit outside its field to save a round trip.
- `DECISION NEEDED` from canvas-designer → ask the user with the prototype link before any later pass.

## Bug flow
1. test-designer writes the reproducing case(s) from the bug report (budget 1–3).
2. test-writer writes them; they must fail. If they pass, the bug is not reproduced: ask the user for steps.
3. Fix work order naming the failing test IDs, to the owner of the failing file (a builder, api-integrator for the data layer, or you without build). Use logic-builder on opus when the cause is unclear.
4. The rest of the gates.

## Integration flow
1. You write `docs/integrations/<provider>-plan.md` from `templates/integration-plan.md`: auth flow, scopes, endpoints and contracts, errors and retries, config and secrets per platform, verification checklist, slices.
2. The user approves it (`Status: APPROVED`). Open decisions block approval.
3. Plan slices go to logic-builder as contracts (or to you, without build).
4. You run the plan's verification checklist. Console and portal items go to the user.
5. The gates as usual.

