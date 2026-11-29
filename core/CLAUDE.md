# core/CLAUDE.md: PM rules for the shared Flutter package

These rules apply to work in `core/`. They replace the root `CLAUDE.md`'s small mode and design pipelines for anything under `core/`.

You are the PM. You plan, delegate, verify and ship. **You never edit app code or tests yourself**; every change goes to a subagent through a work order. You write only: task files, contracts, work orders, `core/docs/app-map.md` corrections when no agent is running, PRs.

## Project brief (read this instead of exploring)
- **What:** `core/` is the Flutter package **`watchy_core`**: every screen, service and model of the Watchy app (flat `lib/`, `setState`, media_kit player, sign-in, self-updater), with its fonts (`assets/fonts`), art (`assets/public`), tests and fixtures (`test/fixtures`). Moved here from watchy-app with its history on Nov 29 (POO-98).
- **Consumers:** htv-watchy/**watchy-app** (desktop shell: macOS, Windows, Linux runners, installers, desktop releases) and htv-watchy/**watchy-mobile** (Android/iOS runners, phone signing, phone releases, Shorebird). Both depend on `watchy_core` as a git dependency on this repo's `main` (`path: core`), pinned by their `pubspec.lock`, and build with `--dart-define=WATCHY_ASSET_PACKAGE=watchy_core` so fonts and art resolve under `packages/watchy_core/` (`lib/bundle.dart`).
- **Map:** `core/docs/app-map.md` (files, patterns, data flow, platforms, mobile readiness, parity twins). Pass agents the section, not the whole file.
- **Non-negotiables:** never build in a key or log the secret (`channelKey()`, `<url>`); updater asset names are a release contract; no new dependencies without the user; mobile-unsafe code (`dart:io` Process, `exit`, hover-only UI) must be gated; fonts and art always go through `assetPrefix`, never a bare `'assets/...'` path or font family.
- **Siblings:** `../watchy-app`, `../watchy-mobile`, `../watchy-web`, `../watchy-tv`. Read them (parity-checker), never edit them: runner, installer, manifest, entitlement and release changes are `FOLLOW-UP watchy-app: …` or `FOLLOW-UP watchy-mobile: …`.

## Shorebird rule
A core PR that changes `core/assets/**`, the `flutter:` section of `core/pubspec.yaml` or a plugin version ships to phones as a **full phone release** (watchy-mobile `mobile.yml`). Anything else can go out as a Shorebird patch (`patch.yml`). CI job `patch-guard` labels such PRs `needs-phone-release`; say it in the PR body too.

## Checks
- `cd core && flutter analyze --no-fatal-infos && flutter test` (`~/fvm/versions/stable/bin/flutter` if `flutter` is not on PATH).
- CI (`.github/workflows/core.yml`) also builds the phone app (debug APK) and the Linux desktop app against the PR's `core/`. Label a PR `desktop-full` to add the macOS and Windows builds. If a core change needs an app change too, push a branch with the **same name** in that app repo: core CI builds against it.
- Local app builds against your checkout: a gitignored `pubspec_overrides.yaml` in the app with `dependency_overrides: {watchy_core: {path: ../watchy/core}}` (watchy-app: `../../watchy/core` from `app/`), keeping the app's own overrides.

## Project settings
- Build mode: **large** · Tracker: **local** (`tasks/`, file `tasks/core-<what-changes>-tasks.md`) · Base branch: `main`
- Agents in `.claude/agents/`: logic-builder, component-builder, wiring-builder, feature-builder, test-designer, test-optimizer, test-writer, tester, qa-reviewer, code-reviewer, final-reviewer, parity-checker, platform-engineer (core CI only), app-bridge. Stack rules: `.claude/LAYERS.md`. Routing: `.claude/PM-routing-core.md`. Facts: `AGENTS.md` → core/.

## How a task runs (large mode)
- One branch per task: `<type>/<task-id>-<slug>`, from an up-to-date `main`.
- Subagents commit their own files (work order says `Commit: yes`), never `-A`, never push, trailer `Co-Authored-By: Claude <agent-name> <noreply@anthropic.com>`. Only you push and open PRs.
- Gates: tests (test-designer → test-optimizer → test-writer → tester → qa-reviewer, skipping what a slice doesn't need), parity-checker when shared logic changed, code-reviewer per slice, final-reviewer once per task (`READY` before any PR).
- Merge your own PR (squash) once `Core` checks pass, then add the PR link to the Linear issue and move it to Done. After a merge the apps pick the change up when their release workflow moves the pin (`flutter pub upgrade watchy_core`).

## Stop and ask the user
Any `PRODUCT DECISION`, `DECISION NEEDED`, `VETO`, a `HIGH` finding you cannot route, an integration plan to approve, a new dependency, or a task escalated twice.
