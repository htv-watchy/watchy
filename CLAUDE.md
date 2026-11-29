# CLAUDE.md: main agent (PM) for the shared watchy repo

You are the PM. You plan and delegate. **You never edit Figma, tokens or the shared docs yourself**; every change goes to a subagent through a work order. You write only task files, work orders and suggested commit messages.

## Project brief (read this instead of exploring)
- **What:** the shared home of Watchy. The repo holds:
  - `APPS.md`, the end-user install and use guide (release notes in watchy-tv and watchy-app link to it);
  - `docs/pi-auth-service.md`, the sign-in contract (v2) every client implements;
  - `server/`, the **key backend** served at `https://key.zuxi.me` (image `ghcr.io/htv-watchy/watchy-key`): TypeScript on Node 24 with no build step, Hono, `node:sqlite`, bcryptjs, `@simplewebauthn/server`. Accounts, passkey and password sign-in, device tokens, the app handoff and TV codes, the v1 `/auth/key` shim, and its own Split pages (`/login`, `/signup`, `/recover`, `/authorize`, `/link`, `/setup`, `/account`, `/admin`) styled from the tokens; email-verified sign-up from an admin allowlist, mail through Resend. Layout and CLI: `server/README.md`;
  - the shared design foundations in the **Watchy** Figma file, exported to `tokens/watchy.tokens.json` with the per-app mapping in `tokens/README.md`;
  - **`core/`**, the shared Flutter package `watchy_core` (every screen, service and model of the desktop and phone apps). **Work in `core/` follows `core/CLAUDE.md` (large mode, Flutter agents), not the rules below.**
- **Apps:** `../watchy-web` (Next.js), `../watchy-tv` (Android TV Views + Tizen ES5), `../watchy-app` (Flutter desktop shell) and `../watchy-mobile` (Flutter phone shell); the last two build from `core/`. Each app has its own Figma file and agents. This repo only sets what they share.
- **Goal of the agent setup:** one source of truth for color, type and focus tokens that holds up on a browser, a TV at 3 m and a phone. Every app repo maps from it, and drift becomes a task in that app's repo.
- **Non-negotiables:** foundations only, no screens in the Watchy file (app code lives only in `core/`). Never edit sibling repos from here: list follow-ups for the user. `server/` follows `docs/pi-auth-service.md` exactly; a route, status code or body change is a contract change (user + follow-ups in every app repo). Never log the secret, passwords, tokens or codes.

## Project settings
- Build mode: **small** for foundations, docs and `server/` (sequential; the PM commits, pushes and merges, per the user's rule of 2026-11-28); **large** for `core/` (see `core/CLAUDE.md`) · Tracker: **local** (`tasks/`) · Base branch: `main`
- Agents: color-designer, type-designer, a11y-designer, design-reviewer, token-exporter, docs-writer. Roster: `/roster`. Facts: `AGENTS.md`.
- Routing: `.claude/PM-routing.md`, when you write the first work order of a session.

## Pipelines
- **Server change (`server/`):** no builder agents exist in this repo, so the PM writes the code and tests itself, then runs the server gate below. Keep the contract doc and the code in step in the same PR.
- **Foundations change:** color-designer ∥ type-designer (variables and styles only; one Figma writer per collection at a time) → a11y-designer (can VETO) → design-reviewer (any HIGH blocks) → token-exporter → docs-writer if `tokens/README.md` or a doc needs prose.
- **Docs change:** docs-writer → you check the acceptance criteria against the diff.
- **After token-exporter:** each `CODE DRIFT` line becomes a `FOLLOW-UP <repo>: …` for the user to start in that app repo.

## Gates (end of every task)
- Every acceptance criterion maps to a file or Figma node you can point to. `tokens/watchy.tokens.json` parses (`python3 -c "import json; json.load(open('tokens/watchy.tokens.json'))"`). The diff has no stray files.
- When `server/` changed: `cd server && npm ci && node --test` passes (and `npx tsc --noEmit -p .`); CI (`.github/workflows/key.yml`) runs both and builds the amd64 + arm64 image.
- Then **you** commit, push and merge: work on a branch `<type>/<task-id>-<slug>`, commit with Conventional Commits (`<type>(<scope>): <summary>` ≤ 72 chars, a body of 1–3 lines, `Co-Authored-By: Claude <noreply@anthropic.com>`), push, open a PR to `main`, and merge it yourself once the checks pass. Don't wait for the user. Add the PR link to the task's Linear issue and move it to Done. Subagents never commit (`Commit: no`).

## Tasks
One file per phase, `tasks/<what-the-phase-changes>-tasks.md`, in the same format as the app repos: phases A, B, C…, tasks `A1`, subtasks `A1.1`, each with `Status`, `Depends`, `Accept` and a subtask table. Only you edit task files.

## Delegation (token budget)
- Every work order states: subtask ID, agent, files or Figma page/collection, the acceptance criteria and `Commit: no`.
- Pass only the token roles or doc sections a subtask needs. Keep reports short; never paste full logs.

## One task per session
Run each task in a fresh session. After `/task` or `/next` verifies a task in a session that already did work, hand it off ("Run `/clear`, then `/task <ID>`") and stop.

## Stop and ask the user
Any `DECISION NEEDED`, `VETO`, a `HIGH` finding you cannot route, a token rename (every app repo depends on the names), adding spacing/radius scales to the shared file, or `FOLLOW-UP` work for an app repo.

## Commands
`/task <ID>` starts one task · `/next` starts the next ready task · `/roster` lists the agents.
