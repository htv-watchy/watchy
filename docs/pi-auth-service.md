# Watchy sign-in contract (v2): passkeys and password

This is the one sign-in system every Watchy app uses: web, the Flutter app (desktop now,
phone next), Android TV and Samsung Tizen. It replaces the v1 contract, where each app
sent a username and password to `https://tv.zuxi.me/auth/key` and got the stream key back.

What changes from v1, and why:
- **Sign-in moves to its own backend**, `https://key.zuxi.me` (a container built from
  `server/` in this repo, on the same server as the stream host). The stream host `https://tv.zuxi.me` keeps serving
  playlists, guides and streams exactly as before.
- **Passkeys (WebAuthn) are the main way to sign in**, with username and password as the
  fallback.
- **Apps no longer save the password.** v1 apps kept the plain password so they could sign
  in again on every launch. v2 apps keep a revocable **device token** instead.
- **TVs sign in with a QR code and a short code**, approved on a phone or computer.
- **Every signed-in device can be listed and signed out** from `https://key.zuxi.me/account`.
- **The website becomes a client like the apps.**
- Signing in still hands back `{base, secret}`, so stream URLs don't change.

## Decisions

Made by Marcus on 2026-11-28:
1. The sign-in service (the v1 `/auth/key` and every new route) lives on
   `https://key.zuxi.me`, a separate backend, not on `watchy.zuxi.me` or `tv.zuxi.me`.
2. The sign-in layout on web and app is **Split**: "Sign in with a passkey" is the main
   button, and the username and password form is the fallback.
3. TV sign-in: the TV shows a QR code and a short code together. Scanning the QR code opens
   the Watchy mobile app if it is installed, or otherwise `key.zuxi.me/link` with the code
   already filled in. The website can also be opened directly on any device to type the code.
   Approval happens there with a passkey or password, and the TV then signs in.
4. Accepted as proposed: one account store, in the key backend; a browser handoff for passkeys in
   the desktop and phone app; device tokens instead of saved passwords; `{base, secret}`
   kept as it is; v1 `/auth/key` kept as a shim while apps update.
5. The backend is its own container, built from `server/` in the watchy repo (Dockerfile and
   compose). It holds the account store, password and passkey sign-in, devices and
   revocation, and hands out the stream info.
6. Every Watchy client (web, desktop and mobile app, TV apps) is a client of that backend.
   watchy-web is only a frontend and no longer stores users or checks passwords.
7. Backend shape (proposed by the PM, confirmed by Marcus on the decision card): TypeScript on Node 24 (type
   stripping, no build step), Hono, SQLite through the built-in `node:sqlite`, dependencies
   `hono`, `@hono/node-server`, `@simplewebauthn/server` and `bcryptjs`. The backend serves
   the sign-in pages itself as plain HTML and one script, styled from
   `tokens/watchy.tokens.json`.
8. Native passkeys in the phone app (Face ID, Touch ID, fingerprint), chosen by Marcus on
   2026-11-28: the iOS and Android app call the OS passkey API directly for the same
   `key.zuxi.me` passkeys. The browser handoff stays for desktop and as the phone fallback.
9. Email-verified accounts, chosen by Marcus on 2026-11-28 (see Email, sign-up and recovery):
   people sign up themselves on `key.zuxi.me/signup` with an email verified by a 6-digit code,
   then make a passkey. One account per email. Only emails on an allowlist can sign up, and the
   admin account manages that list on `key.zuxi.me/admin`. Marcus's existing account is the
   admin. Existing accounts are asked to add and verify an email. A code to the verified email
   lets a person back in to add a new passkey. Mail goes out through Resend's free tier from
   `noreply@notifications.zuxi.me` (about 20 emails a month).

---

## Hosts and ownership

| Host | Owner | Serves |
|---|---|---|
| `https://key.zuxi.me` | Watchy key backend (`server/` in this repo, image `ghcr.io/htv-watchy/watchy-key`) | Accounts, passkeys, devices, every `/api/*` route, the v1 `/auth/key`, the pages `/login`, `/signup`, `/recover`, `/link`, `/authorize`, `/setup`, `/account`, `/admin`, and the two `/.well-known/` files |
| `https://watchy.zuxi.me` | watchy-web (frontend only) | The web app. Signs in through key.zuxi.me like every other client |
| `https://tv.zuxi.me` | stream host (Pi / Docker, not in a repo) | `/<SECRET>/playlist.m3u`, `guide.xml`, `channels.json`, `ch_xxx/index.m3u8` and the `fmp4/` variants, unchanged. During migration it forwards `/auth/*` to the key backend |

- **WebAuthn relying party:** `rp.id = "key.zuxi.me"`, `rp.name = "Watchy"`, expected
  origin `https://key.zuxi.me`. Changing the RP ID later makes every passkey stop working,
  so it is fixed by this contract.
- **`base`** returned to clients comes from the backend's env `HTV_BASE_URL`
  (`https://tv.zuxi.me`). **`secret`** comes from its env `HTV_SECRET`, the same shared path
  segment as in v1.
- **Rotating the secret:** change `HTV_SECRET` in the one compose `.env` shared by the stream
  server and the key service, then restart both. Every app picks up the new secret at its
  next refresh, as in v1. watchy-web no longer holds the secret.

## Backend service

- **Code:** `server/` in the watchy repo: `server/src/` (TypeScript, run directly by Node 24),
  `server/test/` (`node --test`), `server/Dockerfile` (node:24-bookworm-slim, non-root,
  `/data` volume, HEALTHCHECK on `/api/health`) and `server/compose.yaml`.
- **Stack:** Hono on `@hono/node-server`, SQLite through `node:sqlite`,
  `@simplewebauthn/server` (and `@simplewebauthn/browser`, bundled as a static file for the
  pages), `bcryptjs`, and `ws` for the remote control relay (`/api/remote/ws`,
  `docs/remote-control.md`). No other runtime dependencies.
- **Env:** `HTV_SECRET`, `HTV_BASE_URL` (default `https://tv.zuxi.me`), `PUBLIC_ORIGIN`
  (default `https://key.zuxi.me`), `RP_ID` (default `key.zuxi.me`), `KEY_DB` (default
  `/data/key.db`), `PORT` (default `8790`), `TRUST_PROXY` (CIDR of the reverse proxy; only
  then is `X-Forwarded-For` used), `ALLOWED_RETURN_ORIGINS` (default
  `https://watchy.zuxi.me`, the web clients allowed in the handoff), `APPLE_APP_IDS`,
  `ANDROID_PACKAGE`, `ANDROID_CERT_SHA256`, `HTV_USERS` (optional, imported once),
  `RESEND_API_KEY` (Resend API key; empty turns email off, and the email routes answer
  **503**) and `MAIL_FROM` (default `Watchy <noreply@notifications.zuxi.me>`).
  Game previews ([game-previews.md](game-previews.md)): `ANTHROPIC_API_KEY` (empty turns them
  off), `PREVIEWS_MONTHLY_BUDGET_USD` (default `10`) and `PREVIEWS_DAILY_LIMIT` (default `150`).
  During the move to watchy.zuxi.me: `LEGACY_ORIGIN` (the old origin, `https://key.zuxi.me`;
  empty, the default, turns the move off) and `LEGACY_RP_ID` (default: its host). See
  [Moving to watchy.zuxi.me](#moving-to-watchyzuxime).
- **Pages:** server-rendered HTML with one script and one stylesheet built from
  `tokens/watchy.tokens.json`, in the Split layout. No frontend framework.
- **Image:** the GitHub Actions workflow `.github/workflows/key.yml` builds
  `ghcr.io/htv-watchy/watchy-key` for linux/amd64 and linux/arm64 on every push to `main`
  that touches `server/`, and tags it `latest` and `sha-…`.
- **Compose:** service `key`, the image above, `restart: unless-stopped`, volume
  `key-data:/data`, env from the shared `.env`, no published port. The reverse proxy reaches
  it at `http://key:8790` on the Docker network. A sample is in `server/compose.yaml`, to
  merge into the existing stack.
- **Reverse proxy:** `key.zuxi.me` goes to `http://key:8790` (all paths), passing WebSocket
  upgrades on `/api/remote/ws` (see `server/README.md` → Deploy). During migration,
  `tv.zuxi.me/auth/*` goes to `http://key:8790/auth/*` (reverse proxy, not a redirect).

## Moving to watchy.zuxi.me

Accounts move from `key.zuxi.me` to `watchy.zuxi.me` (Linear POO-66). The account pages become
watchy-web pages; this backend keeps the accounts, passkeys, devices and the relay and answers
on both hosts. The request's `Host` header says which host is serving, so the reverse proxy
must pass it through (Caddy does by default).

- **Config after the move:** `PUBLIC_ORIGIN=https://watchy.zuxi.me`, `RP_ID=watchy.zuxi.me`,
  `LEGACY_ORIGIN=https://key.zuxi.me`. With `LEGACY_ORIGIN` empty, nothing below applies.
- **Reverse proxy on watchy.zuxi.me** sends these to `http://key:8790`, and everything else to
  the website: `/auth/key`, `/auth/health`, `/api/health`, `/api/me`, `/api/me/*`, `/api/authorize`,
  `/api/setup`, `/api/password*`, `/api/passkey*`, `/api/token`, `/api/refresh`,
  `/api/signout`, `/api/device*`, `/api/email/*`, `/api/admin/*`, `/api/previews`, `/api/stats/*`, `/api/remote/*` (WebSocket
  upgrades on `/api/remote/ws`) and `/.well-known/{apple-app-site-association,assetlinks.json,webauthn}`.
  `key.zuxi.me` keeps going to `http://key:8790` for all paths until it is retired.
- **Two RP IDs.** New passkeys are made for the RP ID of the host serving the ceremony
  (`RP_ID` on watchy.zuxi.me, `LEGACY_RP_ID` on key.zuxi.me). Each passkey stores its RP ID
  (`passkeys.rp_id`; rows from before the move are null and count as `LEGACY_RP_ID`), and it
  is updated on each sign-in. Assertions and registrations verify against both RP IDs and
  both origins (plus the Android `apk-key-hash` origins for native responses).
- **Old passkeys on the website.** `POST /api/passkey/options` takes an optional body
  `{"legacy": true}`: on watchy.zuxi.me the options then carry `rpId` `key.zuxi.me`, which
  browsers allow from watchy.zuxi.me through Related Origin Requests:
  `GET /.well-known/webauthn` → `{"origins": ["https://watchy.zuxi.me", "https://key.zuxi.me"]}`
  (served on both hosts; 404 when the move is off). Chrome and Edge 128+ and Safari 18+.
  The website tries watchy.zuxi.me passkeys first and offers the old ones second.
- **Old passkeys in the phone app.** `POST /api/passkey/native/options` takes the same
  optional `{"legacy": true}`. On key.zuxi.me (old app builds) it always answers `rpId`
  `key.zuxi.me`. New builds list both hosts under Associated Domains (`webcredentials`,
  `applinks`) and in the Android intent filters; both hosts serve the AASA and assetlinks
  files. The app signs in with watchy.zuxi.me and falls back to `legacy` when the OS finds no
  passkey.
- **One-tap re-add.** `passkey_upgrade: true` means the person has old passkeys and no new one
  yet. It is in the `POST /api/passkey/verify` body, the native verify body and `GET /api/me`.
  The site and the app then offer to add a passkey for watchy.zuxi.me. `GET /api/passkeys`
  items carry `legacy: true` for old passkeys.
- **Redirects.** On key.zuxi.me, a GET or HEAD of a page path (`/`, `/login`, `/signup`,
  `/recover`, `/authorize`, `/link` and `/link/…`, `/setup`, `/account`, `/admin`) answers
  **301** to the same path and query on `PUBLIC_ORIGIN`. Everything else (the API, `/auth/*`,
  the relay, `/assets/*`, the well-known files) is served on key.zuxi.me as before; one
  store, so a device token works on both hosts.
- **Cookie routes** accept only the `Origin` of the host serving the request.
- **JSON for the website's pages** (same origin only, no CORS):
  - `GET /api/me` (session cookie) → `{"username","email","has_password","is_admin","passkey_upgrade","display_name","avatar"}`, or 401
    (`display_name` and `avatar` as in [Profile, avatar and preferences](#profile-avatar-and-preferences)).
  - `GET /api/authorize?<the /authorize query>` → `{"device_name","client_label","platform","signed_in","username"}`,
    or 400 `{"error","redirect"?}` where `redirect` is the client's `error=invalid_request` URL.
  - `POST /api/authorize` (cookie, same `Origin`) with the query fields and `"action"`
    (`"continue"` or `"cancel"`) → `{"redirect"}`: the client's callback with `code` and `state`,
    or `error=access_denied`. 401 when signed out; 400 (with `redirect` when possible) when invalid.
  - `GET /api/setup?t=` → `{"username"}` without using the link up, or 400.
  - `POST /api/setup` `{"t"}` (same `Origin`) → `{"ok":true,"username"}` and the session cookie, or 400.
- **The backend's own pages** still render on watchy.zuxi.me as a fallback, but the reverse
  proxy sends page paths to the website.
- **Retiring key.zuxi.me** (POO-72, after Marcus confirms the passkey move): unset
  `LEGACY_ORIGIN`, drop key.zuxi.me from the apps, then remove the proxy entry and DNS.

## Profile, avatar and preferences

Every route here takes a device token (`Authorization: Bearer`) or the `key_session` cookie;
with the cookie, a change must come from the serving host's `Origin` (403 otherwise). 401 when
signed out. All of it is optional for clients: an app that ignores it keeps working.

- **Display name:** optional, never required at sign-up. Whitespace is folded and trimmed,
  control characters dropped, at most 40 characters; empty or `null` clears it. Clients show it
  in place of the username when it is set, and the username otherwise.
- **Avatar** (`avatar` in the bodies below) is one of:
  - `{"kind":"letter"}` (the default): the first letter of the display name, or of the username
    when there is none, upper-cased, on a tone the client picks from the username;
  - `{"kind":"icon","icon":"<name>"}`: a Phosphor icon (Regular weight; Bold on TV) from this
    list: `hockey`, `trophy`, `star`, `lightning`, `fire`, `snowflake`, `rocket`, `crown`,
    `ghost`, `cat`, `dog`, `bird`, `smiley`, `popcorn`, `game-controller`, `heart`;
  - `{"kind":"image","url":"/api/me/avatar?v=<16 hex>"}`: an uploaded image. The URL is a path
    on the backend's host and changes whenever the image does.
- `GET /api/me/profile` → `{"display_name","avatar"}`.
- `PATCH /api/me/profile` with `{"display_name"?: string|null, "avatar"?: {"kind":"letter"}|{"kind":"icon","icon"}}`
  → `{"display_name","avatar"}`. Choosing a letter or an icon deletes any uploaded image.
  400 for a name over 40 characters or an icon not on the list.
- `PUT /api/me/avatar` with the image bytes as the body → `{"display_name","avatar"}`. PNG, JPEG
  or WebP, read from the file's own header (the `Content-Type` sent is ignored), at most
  **512×512 pixels** and **512 KB**. Clients resize and re-encode larger pictures before
  uploading (the website draws them to a 512 px canvas, which also drops EXIF data).
  413 over 512 KB, 415 when it isn't one of the three types, 400 when it is over 512 px.
- `DELETE /api/me/avatar` → `{"display_name","avatar"}` with the letter avatar.
- `GET /api/me/avatar` → the image (`Content-Type` of the stored file; `Cache-Control: private,
  max-age=31536000, immutable` when `v` matches), 404 when there is none.
- `GET /api/me/prefs` → every preference, defaults filled in:
  `{"autoplay":true,"start_muted":false,"auto_switch":true,"preferred_feed":"any","time_format":"12h","start_view":"home","favourite_teams":[]}`.
  `preferred_feed` is `any`, `home` or `away`; `time_format` `12h` or `24h`; `start_view`
  `home`, `schedule` or `guide`; `favourite_teams` up to 12 team codes such as `"TOR"`.
- `PATCH /api/me/prefs` with any of those keys → all preferences. `null` resets a key to its
  default. An unknown key or a bad value is a 400 naming it. Only values that differ from the
  defaults are stored, so a changed default reaches everyone who never set it.
- `POST /api/devices/revoke-others` → `{"revoked": n}`: signs out every other device and browser
  of the account; the caller stays signed in.

## Account store and admin CLI

One store, in the key backend. It replaces the `HTV_USERS` env var in watchy-web and the v1
user list on the stream host.

- A **SQLite** file on a Docker volume: env `KEY_DB`, default `/data/key.db`. Never in
  the image.
- **users:** `id`, `username` (lower-cased, unique), `password_hash` (bcrypt; empty means a
  passkey-only account), `created_at`, `disabled_at`, `email` (lower-cased, unique when set,
  only ever set after a code check), `email_verified_at`, `is_admin`. The email columns are
  added in place to an existing `key.db` on start.
- **allowed_emails:** `email`, `added_at`, `added_by`. The emails that may sign up.
- **email_codes:** a SHA-256 of the flow id, `purpose` (`signup` | `verify` | `recover`),
  `email`, `user_id`, a SHA-256 of flow id and code, `attempts`, `expires_at` (10 minutes).
- **passkeys:** `credential_id`, `user_id`, `public_key`, `sign_count`, `transports`, `name`
  (for example "iPhone"), `created_at`, `last_used_at`. Passkeys are discoverable
  credentials. The WebAuthn `user.id` is a random 16-byte handle, never the username.
- **devices:** `id`, `user_id`, `kind` (`web` | `app` | `tv`), `name`, `platform`,
  `token_hash` (SHA-256 of the device token), `created_at`, `last_seen_at`, `revoked_at`.
- **Short-lived rows** (a table or memory): WebAuthn challenges (5 minutes, single use), app
  handoff codes (60 seconds, single use), TV device codes (10 minutes).
- On first start the backend imports `HTV_USERS` if it is set. The stream host's v1 users are imported
  with `import-htv-users`. If their hash format isn't bcrypt, those users get a setup link
  instead.

Admin CLI, run with `docker exec key node src/admin.ts <command>`. The admin account also
manages the sign-up allowlist on `key.zuxi.me/admin`. On start, when no account is the admin
and there is exactly one account, that account becomes the admin; otherwise use `make-admin`.

| Command | Does |
|---|---|
| `add <user> [--password]` | Adds a user. Without `--password` it prints a one-time setup link `https://key.zuxi.me/setup?t=…`, valid 24 hours, where the person adds a passkey, a password or both |
| `remove <user>` | Removes the user and revokes all their devices and passkeys |
| `passwd <user>` | Sets or changes a password |
| `setup-link <user>` | Prints a new one-time setup link (24 hours) for an existing user, for example an imported user without a bcrypt hash |
| `list` | Lists users |
| `devices <user>` | Lists a user's devices |
| `revoke <device-id>` | Signs out one device |
| `make-admin <user>` | Makes the user the admin |
| `allow <email>` / `disallow <email>` | Adds an email to, or takes it off, the sign-up allowlist. An account already made with it stays |
| `allowlist` | Lists the allowlist and who signed up with each email |
| `import-htv-users [--file <path>]` | Imports users from `HTV_USERS` and, with `--file`, the v1 user list (`user:hash` pairs, one per line or comma-separated). Existing users are left alone |

## Conventions

- Requests and responses are JSON. Every response has `Cache-Control: no-store`.
- An error body is always `{"error": "<message>"}`. The message can be shown to the person.
- Status codes kept from v1:
  - **400** malformed body;
  - **401** bad credentials, or a bad, expired or revoked token. Apps sign out on 401;
  - **429** rate limited.
- New status codes:
  - **202** still waiting (TV polling);
  - **410** a code expired or the person denied it.
- **CORS:** the routes that use a bearer token or no credentials at all (`key`, `password`,
  `token`, `device/start`, `device/poll`, `refresh`, `signout`, `health`) send
  `Access-Control-Allow-Origin: *` and answer `OPTIONS` preflights, so Tizen and other
  web-based clients work. Routes that use the session cookie are same-origin only, and reject
  a `POST` whose `Origin` isn't `https://key.zuxi.me` (CSRF protection).

**Device object.** Apps describe themselves when they sign in:

```json
"device": {"kind": "app", "name": "Marcus's MacBook", "platform": "macos", "version": "1.4.0"}
```

- `kind`: `web` | `app` | `tv` (`web` is used by watchy-web)
- `platform`: `web` | `macos` | `windows` | `linux` | `ios` | `android` | `androidtv` | `tizen`

**App success body.** Returned by password sign-in with a device, `/api/token` and
`/api/device/poll`:

```json
{
  "token": "wdt_<43 base64url chars>",
  "device_id": "dev_…",
  "username": "alice",
  "base": "https://tv.zuxi.me",
  "secret": "<SECRET>",
  "feeds": {
    "playlist": "https://tv.zuxi.me/<SECRET>/playlist.m3u",
    "guide": "https://tv.zuxi.me/<SECRET>/guide.xml",
    "channels": "https://tv.zuxi.me/<SECRET>/channels.json"
  }
}
```

Every stream-info response (the app success body and `refresh`) carries `feeds`, so clients
don't build these URLs. Stream URLs stay `{base}/{secret}/ch_xxx/index.m3u8` (and the
`/fmp4/` variant), built by the client as before.

## Legacy v1 shim

Kept so app builds from before v2 keep working. Remove it once no build uses it (see
Migration order).

```http
POST https://key.zuxi.me/auth/key
Content-Type: application/json

{"username": "alice", "password": "…"}
```

- **200** `{"base": "https://tv.zuxi.me", "secret": "<SECRET>"}`
- **401** `{"error": "Invalid username or password."}`, the same for an unknown user and a
  wrong password
- **429** `{"error": "Too many attempts. Try again later."}`
- **400** malformed body

```http
GET https://key.zuxi.me/auth/health
GET https://key.zuxi.me/api/health
```

- **200** `{"ok": true}`

- `https://tv.zuxi.me/auth/*` is **reverse-proxied** to the key backend (same paths: `/auth/key`,
  `/auth/health`). Not a redirect: clients may not send
  the `POST` again after a redirect to another host.
- Every call is logged as `auth.legacy`, so we can see when it stops being used.
- **New default `AUTH_URL`** for builds that still make the v1 call:
  `https://key.zuxi.me/auth/key`.

## Password sign-in

Used by the `/login` page form on key.zuxi.me and by the password fallback in every app.

```http
POST https://key.zuxi.me/api/password
Content-Type: application/json

{"username": "alice", "password": "…", "device": { … }}
```

- **200** with `device` (apps): the app success body.
- **200** without `device` (`/login` page form): `{"ok": true, "username": "alice"}` and the
  backend session cookie `key_session` is set.
- **401** `{"error": "Invalid username or password."}`, the same for an unknown user, a wrong
  password and a passkey-only account.
- **429** `{"error": "Too many attempts. Try again later."}`
- **400** malformed body.

## Passkey sign-in (key.zuxi.me pages)

Runs in the browser on `https://key.zuxi.me` only. The app and TV flows below reuse it.
Recommended library: `@simplewebauthn/server`, with `@simplewebauthn/browser` on the page.

```http
POST https://key.zuxi.me/api/passkey/options
Content-Type: application/json

{}
```

- **200** `PublicKeyCredentialRequestOptionsJSON`:
  ```json
  {"challenge": "…", "rpId": "key.zuxi.me", "timeout": 60000,
   "userVerification": "preferred", "allowCredentials": []}
  ```
  `allowCredentials` is empty because passkeys are discoverable: no username is needed, and
  the browser can offer passkeys in autofill (conditional UI). The challenge is tied to the
  browser with a short httpOnly cookie `watchy_chal` (5 minutes, single use).

```http
POST https://key.zuxi.me/api/passkey/verify
Content-Type: application/json

{"credential": <AuthenticationResponseJSON>}
```

- **200** `{"ok": true, "username": "alice"}` and the session cookie is set.
- **401** `{"error": "That passkey isn't registered."}`
- **429** rate limited.

The server checks the challenge, the origin, the RP ID hash and the user-present or
user-verified flag. When the stored `sign_count` isn't zero, the new one must be higher;
otherwise it answers 401 and logs `auth.passkey_clone`.

## Passkey and password management

All of these need a key.zuxi.me session (cookie).

```http
POST https://key.zuxi.me/api/passkey/register/options
Content-Type: application/json

{}
```

- **200** `PublicKeyCredentialCreationOptionsJSON`:
  - `rp`: `{"id": "key.zuxi.me", "name": "Watchy"}`
  - `user`: `{"id": <handle>, "name": <username>, "displayName": <username>}`
  - `challenge`
  - `pubKeyCredParams`: ES256 (`-7`) and RS256 (`-257`)
  - `authenticatorSelection`: `{"residentKey": "required", "userVerification": "preferred"}`
  - `excludeCredentials`: the user's existing passkeys
  - `attestation`: `"none"`, `timeout`: `60000`

```http
POST https://key.zuxi.me/api/passkey/register/verify
Content-Type: application/json

{"credential": <RegistrationResponseJSON>, "name": "iPhone"}
```

- **200** `{"id": "…", "name": "iPhone"}`

```http
GET    https://key.zuxi.me/api/passkeys
PATCH  https://key.zuxi.me/api/passkeys/{id}   {"name": "…"}
DELETE https://key.zuxi.me/api/passkeys/{id}
```

- `GET` **200** `[{"id", "name", "created_at", "last_used_at"}]`
- `DELETE` on the last passkey of an account with no password: **400**
  `{"error": "Add a password or another passkey first."}`

```http
POST https://key.zuxi.me/api/password/change
Content-Type: application/json

{"current": "…", "new": "…"}
```

- `current` is required when the account already has a password. `new` is at least 10
  characters.
- **200** `{"ok": true}` on success. **401** `{"error": "Current password is wrong."}`. **400**
  `{"error": "Use at least 10 characters."}`.

## Email, sign-up and recovery

Codes are 6 digits, mailed, single use, valid 10 minutes and 5 tries. The page keeps an
opaque `flow` id from `start` and sends it back with the code; the code alone is useless.
Every route here is same-origin only (`Origin: https://key.zuxi.me`). When `RESEND_API_KEY`
isn't set, `start` answers **503** `{"error": "Email isn't set up on this Watchy server yet."}`.

```http
POST https://key.zuxi.me/api/email/start
Content-Type: application/json

{"purpose": "signup" | "verify" | "recover", "email": "you@example.com"}
```

- **200** `{"flow": "…", "expires_in": 600}`.
- `signup`: no session. A code is sent only when the email is on the allowlist and no account
  has it. `recover`: no session. A code is sent only when an account has that verified email.
  Otherwise nothing is sent and the answer is the same, so neither page reveals who is invited
  or who has an account.
- `verify` (add or change the email on an account): needs a session. **409** when another
  account has the email, **400** when it's already this account's email.
- **429** after 5 sends per IP per 15 minutes, or 3 per address per hour. The server sends at
  most 50 emails a day in all (Resend's free tier allows 100); past that, and when Resend
  fails, **502** `{"error": "The email couldn't be sent. Try again in a few minutes."}`.

```http
POST https://key.zuxi.me/api/email/verify
Content-Type: application/json

{"flow": "…", "code": "123456", "username": "alice"}
```

- `username` only for `signup`: lower-case letters, digits, `.`, `_`, `-` or `@`, up to 64.
  It's checked before the code, so a taken one (**409**) doesn't use up a try.
- `signup` **200** `{"ok": true, "username": "alice"}`: the account is made with the verified
  email and this browser is signed in (`key_session`). The allowlist is checked again here.
  The page then offers "Create a passkey" through `/api/passkey/register/*`.
- `verify` **200** `{"ok": true, "email": "…"}`. The flow must belong to the signed-in account.
- `recover` **200** `{"ok": true, "username": "…"}`: this browser is signed in, and the page
  offers "Add a passkey on this device". Logged as `auth.ok` `{method: "email_recovery"}`.
- **400** `{"error": "That code isn't right. …"}` for a wrong code; after 5 wrong codes, or
  after 10 minutes, `{"error": "That code has expired or was tried too many times. Send a new one."}`.
  **429** after 10 wrong codes per IP per 15 minutes.

**Admin allowlist** (session of the admin account; others get **403**):

```http
GET    https://key.zuxi.me/api/admin/allowlist
POST   https://key.zuxi.me/api/admin/allowlist          {"email": "…", "invite": true}
DELETE https://key.zuxi.me/api/admin/allowlist/{email}
```

- `GET` **200** `[{"email", "added_at", "username"}]` (`username` is the account made with it,
  or null).
- `POST` **201** (added) or **200** (already there) `{"email", "added", "invited"}`. With
  `invite: true` and no account on that email yet, it mails a link to
  `https://key.zuxi.me/signup?email=…`. If the invite can't be sent the email is still added,
  and the body carries `error`.
- `DELETE` **204**, or **404** when the email isn't on the list. An account already made with it
  stays.

**Pages:** `/signup` (email, code and username, then passkey; `?email=` fills the field and
`?next=` is where to go after), `/recover` (email, code, then passkey), `/admin` (add with an
optional invite, list, remove), and an Email section on `/account`. `/account` shows "Add your
email to your account. It's how you get back in if you lose your passkey." until the account
has one. `/login` links to "Create an account" and "Lost your passkey?", carrying `next`, so
the app handoff and `/link` work through sign-up and recovery too.

## Sessions on key.zuxi.me and devices

- The session cookie `key_session` (httpOnly, Secure, SameSite=Lax, 30 days, renewed on use)
  lives on key.zuxi.me and is used only by the backend's own pages (`/login`, `/link`,
  `/authorize`, `/setup`, `/account`). Each request checks it against the devices table. No
  cache is needed: it is the same process.

```http
POST https://key.zuxi.me/api/signout
```

- With the cookie or `Authorization: Bearer <token>`: revokes the current device. **204**.

```http
GET    https://key.zuxi.me/api/devices
DELETE https://key.zuxi.me/api/devices/{id}
```

- `GET` **200** `[{"id", "kind", "name", "platform", "created_at", "last_seen_at", "current"}]`
- `DELETE` revokes one device. **204**.

## App sign-in: browser handoff with PKCE

For the desktop and phone app. The passkey button opens key.zuxi.me in the system browser,
the person signs in there, and the browser hands a one-time code back to the app. This
follows OAuth's authorization code flow with PKCE (RFC 7636) for native apps (RFC 8252). It
works on macOS, Windows, Linux, iOS and Android without signed-app passkey entitlements.

1. The app makes a `code_verifier` (43 to 128 characters),
   `code_challenge = BASE64URL(SHA256(code_verifier))`, and a random `state`.
2. The app opens the system browser (ASWebAuthenticationSession on iOS and macOS, Custom Tabs
   on Android, the default browser on Windows and Linux) at:
   ```
   https://key.zuxi.me/authorize?redirect_uri=<uri>&code_challenge=<c>&code_challenge_method=S256&state=<s>&device_name=<n>&platform=<p>
   ```
3. The page shows the Split sign-in. If the browser already has a session, it asks
   "Sign in to Watchy on <device name>?" with Continue and Cancel. It never continues on its
   own.
4. On Continue the browser goes to `<redirect_uri>?code=<code>&state=<state>`. The code is
   single use, lasts 60 seconds, and is tied to the `code_challenge` and the `redirect_uri`.
   On Cancel it goes to `<redirect_uri>?error=access_denied&state=<state>`.
5. The app checks `state`, then exchanges the code:

```http
POST https://key.zuxi.me/api/token
Content-Type: application/json

{"grant_type": "authorization_code", "code": "…", "code_verifier": "…",
 "redirect_uri": "watchy://auth/callback", "device": { … }}
```

- **200** the app success body.
- **400** `{"error": "invalid_grant"}` for a bad, used or expired code, or a wrong verifier.

Allowed `redirect_uri` values (exact match):
- `<origin>/auth/callback` for each origin in `ALLOWED_RETURN_ORIGINS`: web clients, see
  Website sign-in below.
- `watchy://auth/callback`: a custom scheme the app registers on macOS, Windows, iOS and
  Android.
- `http://127.0.0.1:<any port>/callback`: loopback, for Linux and as a desktop fallback.

The app keeps its own username and password form as the fallback (password sign-in with
`device`), so the Split layout works inside the app: the passkey button is the handoff and
the form is the password.

On iOS and Android the passkey button uses native passkeys instead (next section). The
handoff stays as their fallback, for example when the OS has no passkey for key.zuxi.me yet or
the person cancels the system sheet.

## Native passkeys in the phone app (Face ID, fingerprint)

The iOS and Android app sign in with a passkey through the OS (ASAuthorization on iOS,
Credential Manager on Android), with no browser. The person sees the system passkey sheet and
confirms with Face ID, Touch ID or a fingerprint. These are the same discoverable passkeys as
on the key.zuxi.me pages (RP ID `key.zuxi.me`), so a passkey made in the browser works in the
app and the other way round, as long as the OS syncs it (iCloud Keychain, Google Password
Manager).

The OS only lets the app use `key.zuxi.me` passkeys when the app is tied to the domain:
- **iOS:** the Associated Domains entitlement `webcredentials:key.zuxi.me`, and the app ID in
  `webcredentials.apps` of `/.well-known/apple-app-site-association` (env `APPLE_APP_IDS`).
- **Android:** the package and release signing certificate in `/.well-known/assetlinks.json`
  with `delegate_permission/common.get_login_creds` (env `ANDROID_PACKAGE`,
  `ANDROID_CERT_SHA256`).

No cookie is involved. The challenge travels as an opaque `challenge_id` (5 minutes, single
use). These routes need no CORS headers: only native apps call them.

**Sign in:**

```http
POST https://key.zuxi.me/api/passkey/native/options
Content-Type: application/json

{}
```

- **200** `{"challenge_id": "<opaque>", ...PublicKeyCredentialRequestOptionsJSON}`, with
  `rpId: "key.zuxi.me"`, `allowCredentials: []` and `userVerification: "required"`, so the OS
  always asks for Face ID, Touch ID, a fingerprint or the device passcode.
- **429** rate limited (shares the 60 challenges per IP per 15 minutes of `passkey/options`).

The app passes these options to the OS (on Android, as the `requestJson` of a
`GetPublicKeyCredentialOption`), then sends the result:

```http
POST https://key.zuxi.me/api/passkey/native/verify
Content-Type: application/json

{"challenge_id": "…", "credential": <AuthenticationResponseJSON>,
 "device": {"kind": "app", "name": "Marcus's iPhone", "platform": "ios", "version": "2.0.0"}}
```

- **200** the app success body.
- **400** malformed body, or `device` missing or not `kind: "app"`.
- **401** `{"error": "That passkey isn't registered."}`, or `{"error": "That took too long. Try again."}`
  for a used or expired `challenge_id`.
- **429** rate limited (counts toward the passkey verify limit).

The server checks what it checks for the web sign-in (challenge, RP ID hash, the clone
counter), and also that user verification happened. The allowed `clientDataJSON` origins are:
- `https://key.zuxi.me`: iOS sets the associated domain's origin;
- `android:apk-key-hash:<base64url SHA-256 of the signing cert>` for each fingerprint in
  `ANDROID_CERT_SHA256`: what Android's Credential Manager sets for a native app.

**Add a passkey from the app** (for example "Use Face ID next time?" after a password sign-in),
with the device token:

```http
POST https://key.zuxi.me/api/passkey/native/register/options
Authorization: Bearer wdt_…
Content-Type: application/json

{}
```

- **200** `{"challenge_id": "…", ...PublicKeyCredentialCreationOptionsJSON}`, the same options as
  `passkey/register/options` except `authenticatorSelection.userVerification: "required"`.
- **401** a bad, expired or revoked token.

```http
POST https://key.zuxi.me/api/passkey/native/register/verify
Authorization: Bearer wdt_…
Content-Type: application/json

{"challenge_id": "…", "credential": <RegistrationResponseJSON>, "name": "Face ID on iPhone"}
```

- **200** `{"id": "…", "name": "…"}`. Without `name` it is "Passkey on <device name>".
- **400** `{"error": "That took too long. Try again."}` (a used or expired challenge, or one
  made for another user), `{"error": "That passkey couldn't be added. Try again."}` or
  `{"error": "That passkey is already added."}`.
- **401** a bad, expired or revoked token.

Renaming and removing passkeys stays on `key.zuxi.me/account` (the app's "Manage account" link).

## Website sign-in (watchy.zuxi.me as a client)

The website uses the same handoff as the apps. It has no password form.

1. The Sign in button on watchy.zuxi.me sends the browser to
   `https://key.zuxi.me/authorize?redirect_uri=https://watchy.zuxi.me/auth/callback&code_challenge=…&code_challenge_method=S256&state=…&device_name=<browser + OS>&platform=web`.
   The server side of watchy-web makes the verifier and keeps it with `state` in a short
   httpOnly cookie.
2. After the Split sign-in on key.zuxi.me, the browser returns to
   `https://watchy.zuxi.me/auth/callback?code=…&state=…`.
3. watchy-web's server calls `POST https://key.zuxi.me/api/token` (device kind `web`), keeps
   the device token in its own httpOnly cookie `watchy_session` (encrypted with its
   `SESSION_SECRET`), and never shows it to page scripts.
4. For each request that needs stream info, watchy-web's server calls `POST /api/refresh` with
   that token. It may cache the answer for up to 60 seconds per token. On 401 it clears the
   cookie and sends the person to Sign in. So revoking a web device or removing a user ends
   that web session within a minute.
5. Sign out on the website calls `POST /api/signout` with the token, then clears the cookie.

- Allowed `redirect_uri` for web clients: exactly `<origin>/auth/callback` for each origin in
  `ALLOWED_RETURN_ORIGINS`.
- watchy-web drops `HTV_USERS`, `HTV_SECRET` and its `/api/login` route. It keeps
  `SESSION_SECRET` (cookie encryption) and `HTV_INTERNAL_URL` (server-side fetch of the
  playlist, guide and channels on the Docker network: it swaps the `base` in `feeds` for
  `HTV_INTERNAL_URL`).
- The Figma "Watchy Web" sign-in screens (Split layout) are built as the key.zuxi.me pages.
  watchy.zuxi.me shows only a Sign in button screen.

## TV sign-in: QR code and short code

The TV shows a QR code and a short code together. Scanning the QR code opens the Watchy
mobile app if it's installed, or otherwise `key.zuxi.me/link` with the code filled in.
The website can also be opened on any device to type the code. Approval happens there with a
passkey or password, and then the TV signs in. The flow follows OAuth's device authorization
grant (RFC 8628).

```
TV                          phone app or browser                key.zuxi.me
|-- POST device/start ----------------------------------------------->|
|<------------------------------- device_code, user_code, QR link ----|
|  shows QR + WXYZ-2345                                                |
|                           scans QR (opens app, or /link)              |
|                           signs in: passkey or password ------------->|
|                           GET device/lookup ------------------------->|
|                           "Approve sign-in on Living room TV?"        |
|                           POST device/approve ----------------------->|
|-- POST device/poll (every 5 s) ------------------------------------->|
|<------------------------------------------------ 200 token, base, secret
```

1. The TV starts a sign-in:

```http
POST https://key.zuxi.me/api/device/start
Content-Type: application/json

{"device": {"kind": "tv", "name": "Living room TV", "platform": "androidtv", "version": "2.1.0"}}
```

- **200**
  ```json
  {"device_code": "<opaque>", "user_code": "WXYZ-2345",
   "verification_uri": "https://key.zuxi.me/link",
   "verification_uri_complete": "https://key.zuxi.me/link?code=WXYZ2345",
   "expires_in": 600, "interval": 5}
  ```
- **429** rate limited.

   `user_code` is 8 characters from `BCDFGHJKLMNPQRSTVWXZ23456789` (no vowels, no 0, O, 1 or
   I), shown as `XXXX-XXXX`. Case and the dash are ignored when it's typed.

2. The TV screen shows the QR code (it encodes `verification_uri_complete`), the short code in
   large type, and "Or go to key.zuxi.me/link and enter the code". When the code expires,
   the TV gets a new one by itself. A secondary button, "Use password instead", opens an
   on-screen keyboard form that uses password sign-in with `device`.
3. Approval, in one of two places:
   - **Mobile app installed:** the QR link opens the app (iOS universal link, Android verified
     app link). The app signs the person in first if needed (Split screen: passkey handoff or
     password), then shows the approve screen.
   - **No app, or any browser:** `/link` on key.zuxi.me, with the code filled in from the QR
     or typed. The person signs in (Split layout) if they aren't already.
4. The approve screen has the same wording in the app and on the web: "Approve sign-in on
   <device name> (<platform>)?", the warning "Only approve if this code is on your TV right
   now.", and the buttons Approve and Deny. It uses the key.zuxi.me session cookie in the browser and
   `Authorization: Bearer <device token>` in the app:

```http
GET https://key.zuxi.me/api/device/lookup?user_code=WXYZ2345
```

- **200** `{"name": "Living room TV", "platform": "androidtv", "expires_in": 512}`
- **404** `{"error": "That code isn't valid. Check the code on your TV."}`
- **410** `{"error": "That code has expired. Your TV shows a new code; enter that one."}`
- Failed lookups count toward the rate limit.

```http
POST https://key.zuxi.me/api/device/approve
Content-Type: application/json

{"user_code": "WXYZ2345", "approve": true}
```

- **200** `{"ok": true}`. `"approve": false` denies it.
- **404**, **410** as for lookup.

5. The TV polls every `interval` seconds:

```http
POST https://key.zuxi.me/api/device/poll
Content-Type: application/json

{"device_code": "<opaque>"}
```

- **202** `{"status": "pending"}`: keep polling.
- **429** `{"error": "slow_down"}`: add 5 seconds to the interval.
- **410** `{"error": "expired"}` or `{"error": "denied"}`: start over with a new code.
- **200** the app success body. The TV gets its own device token. The approving device's token
  is never shared.

Limits: `device/start` 10 per IP per 15 minutes. `lookup` and `approve` share the limit of 8
failures per IP per 15 minutes.

## Opening /link in the mobile app

So that scanning the TV's QR code opens the Watchy mobile app when it's installed.

The key backend serves both files without sign-in, with `Content-Type: application/json`:

`/.well-known/apple-app-site-association`

```json
{
  "applinks": {
    "details": [
      {
        "appIDs": ["<TEAMID>.<bundle id>"],
        "components": [
          {"/": "/link", "comment": "TV sign-in approval"},
          {"/": "/link/*"}
        ]
      }
    ]
  },
  "webcredentials": {"apps": ["<TEAMID>.<bundle id>"]}
}
```

`/.well-known/assetlinks.json`

```json
[
  {
    "relation": [
      "delegate_permission/common.handle_all_urls",
      "delegate_permission/common.get_login_creds"
    ],
    "target": {
      "namespace": "android_app",
      "package_name": "<package>",
      "sha256_cert_fingerprints": ["<release cert SHA-256>"]
    }
  }
]
```

- Only `/link` is claimed, so `/authorize` and every other page keep opening in the browser.
  `webcredentials` and `get_login_creds` let the phone app use the `key.zuxi.me` passkeys
  natively (Native passkeys in the phone app).
- The values come from the backend's env: `APPLE_APP_IDS`, `ANDROID_PACKAGE`,
  `ANDROID_CERT_SHA256` (comma-separated lists). When they're empty, the file isn't served.
- **iOS app:** the Associated Domains entitlement with `applinks:key.zuxi.me` (and
  `webcredentials:key.zuxi.me`). It handles the incoming URL and reads `code`.
- **Android app:** an intent filter with `android:autoVerify="true"`, scheme `https`, host
  `key.zuxi.me`, path prefix `/link`. The release signing certificate's fingerprint must
  match `assetlinks.json`.
- If the app can't handle the link (an old version, or the person cancels signing in), it
  opens the same URL in the browser, so the web `/link` flow still works.
- Desktop apps don't claim the link.

## Device tokens

- A token is `wdt_` followed by 32 random bytes in base64url. The server shows it once and
  stores only its SHA-256. It expires after 90 days without use (each use renews it). There is
  no fixed lifetime.
- Apps keep the token in the OS secure store (Keychain, Android Keystore, Windows Credential
  Manager, libsecret; on Tizen, `localStorage`, the only option). They never store the
  password.

```http
POST https://key.zuxi.me/api/refresh
Authorization: Bearer wdt_…
Content-Type: application/json

{"device": { … }}
```

- The body is optional; send `device` to update the name or version.
- **200**
  ```json
  {"base": "https://tv.zuxi.me", "secret": "<SECRET>", "username": "alice",
   "feeds": {"playlist": "https://tv.zuxi.me/<SECRET>/playlist.m3u",
             "guide": "https://tv.zuxi.me/<SECRET>/guide.xml",
             "channels": "https://tv.zuxi.me/<SECRET>/channels.json"}}
  ```
- **401**: sign out. The token was revoked or expired, or the user was removed.
- A network error or a 5xx: keep using the saved `base` and `secret`, as in v1.

Apps call `refresh` on every launch and when the stream host answers 401, 403 or 404:
exactly where v1 apps sent the password again.

```http
POST https://key.zuxi.me/api/signout
Authorization: Bearer wdt_…
```

- **204**. The app then clears the token, `base` and `secret`.

## App defaults and upgrade path

- New build setting **`AUTH_ORIGIN`**, default `https://key.zuxi.me`. Every route is
  `AUTH_ORIGIN` plus the path above.
- **`AUTH_URL`** (v1 call only) defaults to `https://key.zuxi.me/auth/key`.
- Apps use `base` from the response and stop working it out from `AUTH_URL`. The old
  `split('/auth/')` fallback would now give `https://key.zuxi.me`, which is the auth host,
  not the stream host, so apps must use `base` from the response. Apps prefer `feeds` when
  it is present.
- **Upgrading in place:** an app that finds a v1 saved password calls password sign-in once
  with `device`, saves the token, and deletes the password. No sign-in screen is shown.

## Migration order

1. **Key backend** in `server/`: the store, admin CLI, `HTV_USERS` import, `/auth/key`, and the
   password, `refresh`, `signout`, `token` and `device/*` routes, plus the image and compose
   file. **Stream host:** run the `key` service, route key.zuxi.me to it, forward
   `tv.zuxi.me/auth/*` to it, import the v1 users, and retire the v1 auth service.
2. **Key backend:** passkeys, the Split pages `/login`, `/link`, `/authorize`, `/setup` and
   `/account`, and the `/.well-known/` files.
3. **watchy-web** becomes a client (handoff, token cookie, refresh, sign out) and removes
   `HTV_USERS`, `HTV_SECRET` and `/api/login`.
4. **Key backend:** native passkey routes for the phone app (`/api/passkey/native/*`).
5. **Apps:** watchy-app, then watchy-tv (Android, then Tizen) move to v2 with the in-place
   upgrade.
6. When `auth.legacy` log lines stop, remove `/auth/key` and the `tv.zuxi.me/auth` forward.

## Security rules

- Passwords use bcrypt (cost 10 or more), compared in constant time. Unknown users are checked
  against a dummy hash, so timing doesn't reveal which usernames exist.
- Rate limit: 8 failures per IP per 15 minutes on password sign-in, passkey verify (web and
  native), `token`,
  `device/lookup` and `device/approve`. Trust `X-Forwarded-For` only when the server's own
  reverse proxy sets it.
- Never log the secret, passwords, tokens, device codes, handoff codes, challenges or request
  bodies, emailed codes or invite links. Log events: `auth.ok` `{user, method: password | passkey |
  native_passkey | handoff | device_code | email_signup | email_recovery, kind}`, `mail.sent` `{kind}`, `mail.fail`, `auth.fail` `{reason}`, `auth.legacy`, `auth.passkey_clone`, `device.revoked`.
- Challenges, handoff codes and device codes are single use and expire. PKCE accepts `S256`
  only. `redirect_uri` must match the allowlist exactly. The app checks `state`.
- Removing a user revokes all their devices and passkeys.
- Email codes and flow ids are stored as SHA-256 and compared in constant time. Recovery by
  email is as strong as the person's mailbox: anyone who can read it can add a passkey.
- Known limit: the stream secret is still shared by every user and visible to signed-in
  clients (v1 already gave it to browsers inside stream URLs). Per-device stream keys are
  future work and need a change on the stream host.

## UI requirements (Split layout)

For the sign-in designs in the Watchy Web, Watchy App and Watchy TV Figma files.

- **key.zuxi.me `/login`** (used by the website, the app handoff and `/link`): main button "Sign in with a passkey", a divider "or", then the username and
  password form with the button "Sign in". The username input has
  `autocomplete="username webauthn"` so the browser can offer passkeys in autofill. Errors
  show in a `role="alert"` line, with the same messages as the API.
- **watchy.zuxi.me:** a signed-out screen with the Watchy wordmark and one Sign in button.
- **After a password sign-in on key.zuxi.me,** offer once: "Add a passkey for faster sign-in", with
  Add and Not now.
- **App:** the same Split screen. The passkey button starts the browser handoff, and the screen
  shows "Finish signing in in your browser" with Cancel while it waits.
- **Mobile app:** an approve screen opened by the `/link` universal link or app link: device
  name, platform, the warning, Approve and Deny.
- **TV:** the main panel "Sign in with your phone" shows the QR code and the short code side by
  side, with "Or go to key.zuxi.me/link and enter the code". The secondary button is
  "Use password instead". The code panel isn't focusable. Focus starts on "Use password
  instead" only when it's the only control.
- **`/account` on key.zuxi.me:** Email (add or change, with a code), Passkeys (add, rename,
  remove), Password (set or change), Devices (list, Sign out). The website links to it from its settings. Apps and TVs have
  Settings > Sign out; phone and desktop apps also have a "Manage account" link that opens
  key.zuxi.me/account.

## Follow-ups

- FOLLOW-UP watchy (this repo): build the key backend in `server/` per this contract, the
  `key.yml` image workflow and `server/compose.yaml`. Update this repo's CLAUDE.md and
  AGENTS.md now that it holds code.
- FOLLOW-UP watchy-web: become a client. The Sign in button goes to key.zuxi.me/authorize with
  PKCE, `/auth/callback` exchanges the code, the token lives in the encrypted
  `watchy_session` cookie, `/api/refresh` gives stream info (60 s cache), sign out calls
  `/api/signout`, and settings link to key.zuxi.me/account. Remove `HTV_USERS`, `HTV_SECRET`,
  `/api/login` and bcrypt. `proxy.ts` PUBLIC gets `/auth/callback`.
- FOLLOW-UP watchy-app: `AUTH_ORIGIN=https://key.zuxi.me`; the `/link` approve screen opened by
  universal links (Associated Domains `applinks:key.zuxi.me`, `webcredentials:key.zuxi.me`)
  and Android verified app links (an `autoVerify` intent filter for
  `https://key.zuxi.me/link`), with the lookup and approve calls and the browser fallback;
  the token in `flutter_secure_storage`; the browser handoff with the `watchy://` scheme
  (macOS, Windows, iOS, Android) and loopback on Linux; the Split sign-in screen; the password
  fallback with `device`; refresh on launch; sign out revokes; the in-place upgrade from a
  saved password; use `feeds`; stop working out `base` from `AUTH_URL`; a "Manage account"
  link. Native passkeys on iOS and Android (Native passkeys in the phone app): the passkey
  button calls `/api/passkey/native/options`, the OS passkey sheet (ASAuthorization on iOS,
  Credential Manager on Android) and `/api/passkey/native/verify`, falling back to the browser
  handoff; offer "Use Face ID / fingerprint next time?" after a password sign-in through
  `/api/passkey/native/register/*`; ship the bundle ID and team ID (for `APPLE_APP_IDS`) and the
  release signing certificate SHA-256 (for `ANDROID_CERT_SHA256`) to the stream host's `.env`.
- FOLLOW-UP watchy-tv (android): the QR and short code screen, polling, the password fallback,
  the token in EncryptedSharedPreferences / Keystore, refresh, sign out, the in-place upgrade,
  origin key.zuxi.me, use `feeds`.
- FOLLOW-UP watchy-tv (tizen): the same in ES5 (the QR code drawn with a small ES5 QR
  library), the token in `localStorage`, the in-place upgrade, origin key.zuxi.me, use
  `feeds`.
- Stream host (Marcus, no repo): add the `key` service from `server/compose.yaml` to the stack
  with the shared `.env` (`HTV_SECRET`, `HTV_BASE_URL`); DNS for key.zuxi.me; reverse proxy
  `key.zuxi.me` to `http://key:8790`; reverse proxy `tv.zuxi.me/auth/*` to
  `http://key:8790/auth/*` until old builds are gone; run `import-htv-users` and import the
  v1 users; retire the v1 auth service. watchy-web no longer needs `HTV_SECRET` or
  `HTV_USERS` once its follow-up ships.

- Stream host (Marcus, no repo): put `RESEND_API_KEY` in the env file the `key` service loads
  (Marcus keeps it in `watchy.env` in the htv directory on the Pi). Resend domain:
  `notifications.zuxi.me`, verified. After the deploy, check that `list` shows his account as
  `admin`, then add allowed emails on `/admin`.
- Optional, no client change needed: the app and TV sign-in screens could link to
  `key.zuxi.me/signup` for new people. Today they reach it from `/login`.

## Done when

```bash
# v1 shim still works
curl -s -X POST https://key.zuxi.me/auth/key -H 'Content-Type: application/json' \
  -d '{"username":"<test user>","password":"<their password>"}'
# -> {"base":"https://tv.zuxi.me","secret":"…"}
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://key.zuxi.me/auth/key \
  -H 'Content-Type: application/json' -d '{"username":"x","password":"y"}'
# -> 401

# password sign-in with a device returns a token
curl -s -X POST https://key.zuxi.me/api/password -H 'Content-Type: application/json' \
  -d '{"username":"<test user>","password":"<their password>","device":{"kind":"app","name":"curl","platform":"linux","version":"0"}}'
# -> {"token":"wdt_…","device_id":"dev_…","username":"…","base":"https://tv.zuxi.me","secret":"…"}

# refresh works, then stops after sign out
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://key.zuxi.me/api/refresh -H 'Authorization: Bearer <token>'
# -> 200
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://key.zuxi.me/api/signout -H 'Authorization: Bearer <token>'
# -> 204
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://key.zuxi.me/api/refresh -H 'Authorization: Bearer <token>'
# -> 401

# TV sign-in starts
curl -s -X POST https://key.zuxi.me/api/device/start -H 'Content-Type: application/json' \
  -d '{"device":{"kind":"tv","name":"curl","platform":"androidtv","version":"0"}}'
# -> {"device_code":"…","user_code":"XXXX-XXXX",…}

# the stream host forwards the legacy health check
curl -s https://tv.zuxi.me/auth/health  # -> {"ok":true} (forwarded)

# app link file is served
curl -s https://key.zuxi.me/.well-known/apple-app-site-association
# -> JSON with applinks.details[0].components
```
