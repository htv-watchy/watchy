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
