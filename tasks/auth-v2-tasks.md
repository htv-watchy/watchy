# Auth v2: shared passkey sign-in

Phase B replaces the password-only `/auth/key` contract with one sign-in system for every Watchy app: passkeys (WebAuthn) first, username and password as the fallback, revocable device tokens instead of saved passwords, and a code + QR handoff for TVs.

Decisions from the user on 2026-11-28:
- The sign-in service moves from `tv.zuxi.me` to the website, **`https://watchy.zuxi.me`** (watchy-web in Docker on the same server). The stream host keeps serving `{base}/{secret}/…` unchanged.
- Sign-in layout for web and app is **Split**: passkey as the main button, username and password as the fallback.
- TV sign-in: the TV shows a QR code and a short code together. The QR opens the Watchy mobile app if installed (universal link / Android app link), otherwise `watchy.zuxi.me/link` with the code filled in; the site can also be opened on any device to type the code. Approval with a passkey or password.
- Kept as proposed: one account store in watchy-web; browser handoff (PKCE) for passkeys in the desktop/phone app; revocable device tokens instead of saved passwords; `{base, secret}` kept; legacy `/auth/key` kept as a shim during migration.

Linear: POO-19 (B1).

## B1 Auth contract v2 spec
Status: done · Depends: none
Accept: `docs/pi-auth-service.md` is the v2 contract: hosts and paths on `watchy.zuxi.me`, account store, every endpoint with request, responses and status codes, the web passkey ceremony, app handoff, TV device code, device tokens and revocation, legacy `/auth/key` shim and the new default `AUTH_URL`, migration order, security rules, UI requirements that match the Split layout, and one `FOLLOW-UP <repo>` line per app repo plus the stream-host step. `README.md` describes the doc correctly.

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| B1.1 | PM (direct, see note) | Rewrite `docs/pi-auth-service.md` as the v2 contract, update README and AGENTS lines | done |
| B1.2 | PM | Check acceptance against the diff, commit, PR, merge | done |

Note: the repo was attached mid-session, so `docs-writer` wasn't registered as a subagent; the PM wrote the doc directly, as in A1.1.

Follow-ups (one Linear issue each, in the app repo's project): watchy-web, watchy-app, watchy-tv android, watchy-tv tizen, plus the stream-host step for the user.

## B2 Move sign-in to the key backend on key.zuxi.me
Status: done · Depends: B1
Decisions from the user on 2026-11-28 (second round): auth moves to `https://key.zuxi.me`; a separate backend container built from `server/` in this repo holds accounts, passkeys, devices and stream info; web, app and TV are all clients of it, and watchy-web goes back to being only a frontend.
Accept: `docs/pi-auth-service.md` names key.zuxi.me for every auth route, page, RP ID and app link; has "Backend service" (stack, env, image, compose, reverse proxy) and "Website sign-in (watchy.zuxi.me as a client)"; Migration order, UI requirements and Follow-ups updated; no `/api/auth/` paths remain.

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| B2.1 | docs-writer | Revise the contract for key.zuxi.me and the backend, README line | done |
| B2.2 | PM | Check acceptance, commit, PR, merge after confirmation; revise POO-20 to POO-23, add the backend issue | done |

## B3 Build the key backend in `server/`
Status: done · Depends: B2
Accept: per the contract's Migration order steps 1 and 2; `cd server && node --test` passes; image builds for amd64 and arm64; this repo's CLAUDE.md and AGENTS.md describe the code and its checks.

Linear: POO-24. No builder agents exist in this repo, so the PM writes the server code directly.

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| B3.1 | PM (direct) | Step 1: store, admin CLI, `HTV_USERS` import, `/auth/key` shim, password, refresh, signout, token, device and devices routes, Dockerfile, `compose.yaml`, `key.yml`; CLAUDE.md and AGENTS.md | done |
| B3.2 | PM (direct) | Step 2: passkeys, the Split pages `/login`, `/link`, `/authorize`, `/setup`, `/account`, the `/.well-known/` files | done |

## B4 Native passkeys in the phone app
Status: done · Depends: B3
Linear: POO-37.
Decision from the user on 2026-11-28: the phone app signs in with Face ID and fingerprint through the OS passkey API, not only the browser handoff.
Accept: `/api/passkey/native/options`, `/verify`, `/register/options`, `/register/verify` per the contract's "Native passkeys in the phone app"; the Android `apk-key-hash` origin is accepted only for certificates in `ANDROID_CERT_SHA256`; user verification is required; web passkeys, password, handoff, TV codes and `/auth/key` unchanged; `cd server && node --test` and `npx tsc --noEmit -p .` pass; FOLLOW-UP for watchy-app updated.

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| B4.1 | PM (direct) | `src/routes/native.ts`, shared assertion and registration helpers in `passkeys.ts`, `test/native.test.ts` | done |
| B4.2 | PM (direct) | Contract section, decision 8, migration step, log method, FOLLOW-UP watchy-app; README layout line | done |
