# AGENTS.md: watchy (shared) facts for every agent

## Design
- Figma file: [Watchy](https://www.figma.com/design/p5OUFkxEnG3T8aSXC7Gpf9/Watchy)
- Figma file key: `p5OUFkxEnG3T8aSXC7Gpf9`; working page: `Foundations`, node `0:1` (specimen frame `6:2`)
- Scope: foundations only (color variables, text styles, focus tokens); no screens
- Token export: `tokens/watchy.tokens.json` (W3C Design Tokens), mapping table `tokens/README.md`
- Design docs: `docs/design/foundations/` (tokens.md, type.md, a11y.md, review.md)
- App palettes the tokens map to: web `../watchy-web/src/app/globals.css` · TV `../watchy-tv/android/app/src/main/res/values/colors.xml`, `../watchy-tv/tizen/css/style.css` · app `core/lib/ui.dart` (`WatchyColors`)
- Figma fields: type → type-designer · color → color-designer · a11y notes → a11y-designer · review notes → design-reviewer · export → token-exporter (read-only)

## Docs
- `APPS.md`: end-user guide; plain words, every step says what to press.
- `docs/pi-auth-service.md`: the shared sign-in contract (v2, on `key.zuxi.me`); a change here is a breaking change for every app, so it needs the user and follow-ups in all app repos.

## Server (`server/`, the key backend at key.zuxi.me)
- Stack: TypeScript run directly by Node 24 (type stripping, no build step), Hono on `@hono/node-server`, SQLite via `node:sqlite`, `bcryptjs`. No other runtime dependencies.
- Code: `src/server.ts` (entry), `src/app.ts` (middleware + routes), `src/routes/api.ts`, `src/routes/passkeys.ts`, `src/routes/pages.ts`, `src/http.ts` (auth, cookie, errors), `src/store.ts` (schema + queries), `src/admin.ts` (CLI). Full table: `server/README.md`.
- Pages: server-rendered HTML in `src/pages/render.ts`, one stylesheet `src/pages/key.css`, one script `src/pages/key.js` (plain browser JS, DOM text only, no innerHTML). Colors and focus come from `src/pages/generated.ts`; after a token or brand change run `cd server && node scripts/build-assets.ts` (a test catches a stale file). The page designs live on the `key.zuxi.me` page of the Watchy Figma file (node `26:17`); fonts are self-hosted from `src/pages/fonts/` (SIL OFL 1.1).
- WebAuthn: RP ID `key.zuxi.me`, origin `https://key.zuxi.me`; never change them (every passkey would stop working).
- TypeScript rules: only erasable syntax (no enums, no parameter properties, no namespaces), `import type` for types, `.ts` extensions in imports.
- Data: one SQLite file `KEY_DB` (default `/data/key.db`) on a volume. Tokens and codes are stored as SHA-256 only.
- Image: `ghcr.io/htv-watchy/watchy-key` (amd64, arm64) from `.github/workflows/key.yml` on pushes to `main` touching `server/`. Compose sample: `server/compose.yaml`.
- Logs: JSON lines of events only. Never the secret, passwords, tokens, device or handoff codes, setup links, challenges or request bodies.

## Commands
- Validate tokens: `python3 -c "import json; json.load(open('tokens/watchy.tokens.json'))"`
- Server check: `cd server && npm ci && node --test`; types: `cd server && npx tsc --noEmit -p .`
- Run the server locally: `cd server && HTV_SECRET=dev KEY_DB=/tmp/key.db PUBLIC_ORIGIN=http://localhost:8790 node src/server.ts`
- Admin CLI: `docker exec -it key node src/admin.ts <command>` (locally: `KEY_DB=/tmp/key.db node src/admin.ts …`)

## Hard rules
- Never edit the app repos from here; list `FOLLOW-UP <repo>` items for the user.
- Never rename a token without the user: every app maps from the names.

## Git
- Commits: pm   (the main agent commits, pushes, opens the PR and merges it itself once checks pass; subagents never commit)
- Format: Conventional Commits `<type>(<scope>): <summary>`; subagent trailer `Co-Authored-By: Claude <agent-name> <noreply@anthropic.com>`
- Branches: `<type>/<task-id>-<slug>`, created by the main agent only
- Scopes: `tokens`, `design`, `docs`, `apps-guide`, `auth`, `server`, `core` (plus the watchy-app scopes inside core: `app`, `player`, `guide`, `home`, `updater`, `mobile`, `ci`, `deps`)

## Behavior rules format
| ID | Rule | Edge cases | Status |
| --- | --- | --- | --- |

## core/ (the Flutter package `watchy_core`)
Rules for work in `core/`: `core/CLAUDE.md` (large mode). Map: `core/docs/app-map.md`. Stack rules: `.claude/LAYERS.md`.
- Consumers: htv-watchy/watchy-app (desktop shell, root package `watchy_desktop`) and htv-watchy/watchy-mobile (phones), git dependency on this repo's `main`, `path: core`, pinned by their `pubspec.lock`.
- Design: Figma [Watchy App](https://www.figma.com/design/cKEbDDUneo5Bfn8WY3g7x2/Watchy-App) (key `cKEbDDUneo5Bfn8WY3g7x2`). Palette and theme: `WatchyColors`, `watchyTheme()`, `titleFont`/`bodyFont` and `WatchyType` (`context.type.<role>`) in `core/lib/ui.dart`; icons `Ph.<concept>` in `core/lib/icons.dart`.
- Updates: GitHub releases/latest of `htv-watchy/watchy-app` (desktop) and `htv-watchy/watchy-mobile` (phones, `UPDATE_REPO` in its `defines.json`).
- Commands (from `core/`; `~/fvm/versions/stable/bin/flutter` if `flutter` is not on PATH): analyze `flutter analyze --no-fatal-infos` · format `dart format <files>` · test `flutter test` (narrow: `flutter test test/<file>_test.dart --reporter expanded`) · goldens `flutter test --run-skipped --update-goldens test/screens_test.dart`. Run or build an app from its own repo with a `pubspec_overrides.yaml` pointing `watchy_core` at this checkout. No codegen.
- Conventions: flat `core/lib/`; `StatefulWidget` + `setState`; `Api` passed by constructor; `Navigator.push` only for the player; keyboard focus via `Pressable`; type roles via `context.type` (no inline font sizes); Dart 3 records/patterns; relative imports in `lib/`, `package:watchy_core/` in tests.
- Hard rules: never build a stream key into the app or log the secret (`channelKey()`, `<url>`); updater release asset names stay stable; fonts and art go through `assetPrefix` (`lib/bundle.dart`), never a bare `'assets/...'` path or font family; mobile-unsafe code (`dart:io` Process, `exit`, hover-only UI) is gated by platform; runner, manifest, entitlement, installer and release changes are FOLLOW-UPs for watchy-app or watchy-mobile; no new dependencies without the user.
- Shorebird: a change to `core/assets/**`, the `flutter:` section of `core/pubspec.yaml` or a plugin version ships as a full phone release, not a patch (CI labels it `needs-phone-release`).
- Git in core/: agents commit their own files (`Commit: yes`), never push; only the main agent pushes and opens PRs.
