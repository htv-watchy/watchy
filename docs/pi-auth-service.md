# Watchy sign-in contract (v2): passkeys and password

This is the one sign-in system every Watchy app uses: web, the Flutter app (desktop now,
phone next), Android TV and Samsung Tizen. It replaces the v1 contract, where each app
sent a username and password to `https://tv.zuxi.me/auth/key` and got the stream key back.

What changes from v1, and why:
- **Sign-in moves to the website**, `https://watchy.zuxi.me` (watchy-web, in Docker on the
  same server as the stream host). The stream host `https://tv.zuxi.me` keeps serving
  playlists, guides and streams exactly as before.
- **Passkeys (WebAuthn) are the main way to sign in**, with username and password as the
  fallback.
- **Apps no longer save the password.** v1 apps kept the plain password so they could sign
  in again on every launch. v2 apps keep a revocable **device token** instead.
- **TVs sign in with a QR code and a short code**, approved on a phone or computer.
- **Every signed-in device can be listed and signed out** from the website.
- Signing in still hands back `{base, secret}`, so stream URLs don't change.

## Decisions

Made by Marcus on 2026-11-28:
1. The sign-in service (the v1 `/auth/key` and every new route) lives on
   `https://watchy.zuxi.me`, not on `tv.zuxi.me`.
2. The sign-in layout on web and app is **Split**: "Sign in with a passkey" is the main
   button, and the username and password form is the fallback.
3. TV sign-in: the TV shows a QR code and a short code together. Scanning the QR code opens
   the Watchy mobile app if it is installed, or otherwise `watchy.zuxi.me/link` with the code
   already filled in. The website can also be opened directly on any device to type the code.
   Approval happens there with a passkey or password, and the TV then signs in.
4. Accepted as proposed: one account store in watchy-web; a browser handoff for passkeys in
   the desktop and phone app; device tokens instead of saved passwords; `{base, secret}`
   kept as it is; v1 `/auth/key` kept as a shim while apps update.

---

## Hosts and ownership

| Host | Owner | Serves |
|---|---|---|
| `https://watchy.zuxi.me` | watchy-web (Next.js, Docker) | Accounts, passkeys, devices, every `/api/auth/*` route, the pages `/login`, `/link`, `/auth/app`, `/setup`, `/settings/security`, and the two `/.well-known/` app link files |
| `https://tv.zuxi.me` | stream host (Pi / Docker, not in a repo) | `/<SECRET>/playlist.m3u`, `guide.xml`, `channels.json`, `ch_xxx/index.m3u8` and the `fmp4/` variants, unchanged. During migration it reverse-proxies `/auth/*` to watchy-web |

- **WebAuthn relying party:** `rp.id = "watchy.zuxi.me"`, `rp.name = "Watchy"`, expected
  origin `https://watchy.zuxi.me`. Changing the RP ID later makes every passkey stop working,
  so it is fixed by this contract.
- **`base`** returned to apps is watchy-web's `HTV_BASE_URL` (`https://tv.zuxi.me`).
  **`secret`** is watchy-web's `HTV_SECRET`, the same shared path segment as in v1.
- **Rotating the secret:** change it in the stream host config and in watchy-web's env (keep
  both in the same compose `.env`), then restart both. Every app picks up the new secret at
  its next refresh, as in v1.

## Account store and admin CLI

One store, in watchy-web. It replaces the `HTV_USERS` env var in watchy-web and the separate
user list of the v1 service on the stream host.

- A **SQLite** file on a Docker volume: env `WATCHY_DB`, default `/data/watchy.db`. Never in
  the image.
- **users:** `id`, `username` (lower-cased, unique), `password_hash` (bcrypt; empty means a
  passkey-only account), `created_at`, `disabled_at`.
- **passkeys:** `credential_id`, `user_id`, `public_key`, `sign_count`, `transports`, `name`
  (for example "iPhone"), `created_at`, `last_used_at`. Passkeys are discoverable
  credentials. The WebAuthn `user.id` is a random 16-byte handle, never the username.
- **devices:** `id`, `user_id`, `kind` (`web` | `app` | `tv`), `name`, `platform`,
  `token_hash` (SHA-256 of the device token), `created_at`, `last_seen_at`, `revoked_at`.
- **Short-lived rows** (a table or memory): WebAuthn challenges (5 minutes, single use), app
  handoff codes (60 seconds, single use), TV device codes (10 minutes).
- On first start watchy-web imports `HTV_USERS`. The stream host's v1 users are imported
  with `import-htv-users`. If their hash format isn't bcrypt, those users get a setup link
  instead.

Admin CLI, run with `docker exec watchy node scripts/admin.mjs <command>`. There is no web
admin UI.

| Command | Does |
|---|---|
| `add <user> [--password]` | Adds a user. Without `--password` it prints a one-time setup link `https://watchy.zuxi.me/setup?t=…`, valid 24 hours, where the person adds a passkey, a password or both |
| `remove <user>` | Removes the user and revokes all their devices and passkeys |
| `passwd <user>` | Sets or changes a password |
| `list` | Lists users |
| `devices <user>` | Lists a user's devices |
| `revoke <device-id>` | Signs out one device |
| `import-htv-users` | Imports users from `HTV_USERS` and the v1 user list |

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
  a `POST` whose `Origin` isn't `https://watchy.zuxi.me` (CSRF protection).

**Device object.** Apps describe themselves when they sign in:

```json
"device": {"kind": "app", "name": "Marcus's MacBook", "platform": "macos", "version": "1.4.0"}
```

- `kind`: `app` | `tv`
- `platform`: `macos` | `windows` | `linux` | `ios` | `android` | `androidtv` | `tizen`

**App success body.** Returned by password sign-in with a device, `/api/auth/token` and
`/api/auth/device/poll`:

```json
{
  "token": "wdt_<43 base64url chars>",
  "device_id": "dev_…",
  "username": "alice",
  "base": "https://tv.zuxi.me",
  "secret": "<SECRET>"
}
```

## Legacy v1 shim

Kept so app builds from before v2 keep working. Remove it once no build uses it (see
Migration order).

```http
POST https://watchy.zuxi.me/api/auth/key
Content-Type: application/json

{"username": "alice", "password": "…"}
```

- **200** `{"base": "https://tv.zuxi.me", "secret": "<SECRET>"}`
- **401** `{"error": "Invalid username or password."}`, the same for an unknown user and a
  wrong password
- **429** `{"error": "Too many attempts. Try again later."}`
- **400** malformed body

```http
GET https://watchy.zuxi.me/api/auth/health
```

- **200** `{"ok": true}`

- `https://tv.zuxi.me/auth/*` is **reverse-proxied** to watchy-web (`/auth/key` →
  `/api/auth/key`, `/auth/health` → `/api/auth/health`). Not a redirect: clients may not send
  the `POST` again after a redirect to another host.
- Every call is logged as `auth.legacy`, so we can see when it stops being used.
- **New default `AUTH_URL`** for builds that still make the v1 call:
  `https://watchy.zuxi.me/api/auth/key`.

## Password sign-in

Used by the web form and by the password fallback in every app.

```http
POST https://watchy.zuxi.me/api/auth/password
Content-Type: application/json

{"username": "alice", "password": "…", "device": { … }}
```

- **200** with `device` (apps): the app success body.
- **200** without `device` (web form): `{"ok": true, "username": "alice"}` and the session
  cookie is set.
- **401** `{"error": "Invalid username or password."}`, the same for an unknown user, a wrong
  password and a passkey-only account.
- **429** `{"error": "Too many attempts. Try again later."}`
- **400** malformed body.

The web's current `POST /api/login` becomes this route. Keep `/api/login` as an alias until
the web form is switched.

## Web passkey sign-in

Runs in the browser on `https://watchy.zuxi.me` only. The app and TV flows below reuse it.
Recommended library: `@simplewebauthn/server`, with `@simplewebauthn/browser` on the page.

```http
POST https://watchy.zuxi.me/api/auth/passkey/options
Content-Type: application/json

{}
```

- **200** `PublicKeyCredentialRequestOptionsJSON`:
  ```json
  {"challenge": "…", "rpId": "watchy.zuxi.me", "timeout": 60000,
   "userVerification": "preferred", "allowCredentials": []}
  ```
  `allowCredentials` is empty because passkeys are discoverable: no username is needed, and
  the browser can offer passkeys in autofill (conditional UI). The challenge is tied to the
  browser with a short httpOnly cookie `watchy_chal` (5 minutes, single use).

```http
POST https://watchy.zuxi.me/api/auth/passkey/verify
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

All of these need a web session (cookie).

```http
POST https://watchy.zuxi.me/api/auth/passkey/register/options
Content-Type: application/json

{}
```

- **200** `PublicKeyCredentialCreationOptionsJSON`:
  - `rp`: `{"id": "watchy.zuxi.me", "name": "Watchy"}`
  - `user`: `{"id": <handle>, "name": <username>, "displayName": <username>}`
  - `challenge`
  - `pubKeyCredParams`: ES256 (`-7`) and RS256 (`-257`)
  - `authenticatorSelection`: `{"residentKey": "required", "userVerification": "preferred"}`
  - `excludeCredentials`: the user's existing passkeys
  - `attestation`: `"none"`, `timeout`: `60000`

```http
POST https://watchy.zuxi.me/api/auth/passkey/register/verify
Content-Type: application/json

{"credential": <RegistrationResponseJSON>, "name": "iPhone"}
```

- **200** `{"id": "…", "name": "iPhone"}`

```http
GET    https://watchy.zuxi.me/api/auth/passkeys
PATCH  https://watchy.zuxi.me/api/auth/passkeys/{id}   {"name": "…"}
DELETE https://watchy.zuxi.me/api/auth/passkeys/{id}
```

- `GET` **200** `[{"id", "name", "created_at", "last_used_at"}]`
- `DELETE` on the last passkey of an account with no password: **400**
  `{"error": "Add a password or another passkey first."}`

```http
POST https://watchy.zuxi.me/api/auth/password/change
Content-Type: application/json

{"current": "…", "new": "…"}
```

- `current` is required when the account already has a password. `new` is at least 10
  characters.

## Web sessions and devices

- The session cookie `watchy_session` (httpOnly, Secure, SameSite=Lax, 30 days, renewed on
  use) holds the web device's token. Each request checks it against the devices table. An
  in-process cache of up to 60 seconds is allowed, so revoking a web device or removing a user
  ends that session within a minute.

```http
POST https://watchy.zuxi.me/api/auth/signout
```

- With the cookie or `Authorization: Bearer <token>`: revokes the current device. **204**.

```http
GET    https://watchy.zuxi.me/api/auth/devices
DELETE https://watchy.zuxi.me/api/auth/devices/{id}
```

- `GET` **200** `[{"id", "kind", "name", "platform", "created_at", "last_seen_at", "current"}]`
- `DELETE` revokes one device. **204**.

## App sign-in: browser handoff with PKCE

For the desktop and phone app. The passkey button opens the website in the system browser,
the person signs in there, and the browser hands a one-time code back to the app. This
follows OAuth's authorization code flow with PKCE (RFC 7636) for native apps (RFC 8252). It
works on macOS, Windows, Linux, iOS and Android without signed-app passkey entitlements.

1. The app makes a `code_verifier` (43 to 128 characters),
   `code_challenge = BASE64URL(SHA256(code_verifier))`, and a random `state`.
2. The app opens the system browser (ASWebAuthenticationSession on iOS and macOS, Custom Tabs
   on Android, the default browser on Windows and Linux) at:
   ```
   https://watchy.zuxi.me/auth/app?redirect_uri=<uri>&code_challenge=<c>&code_challenge_method=S256&state=<s>&device_name=<n>&platform=<p>
   ```
3. The page shows the Split sign-in. If the browser already has a session, it asks
   "Sign in to Watchy on <device name>?" with Continue and Cancel. It never continues on its
   own.
4. On Continue the browser goes to `<redirect_uri>?code=<code>&state=<state>`. The code is
   single use, lasts 60 seconds, and is tied to the `code_challenge` and the `redirect_uri`.
   On Cancel it goes to `<redirect_uri>?error=access_denied&state=<state>`.
5. The app checks `state`, then exchanges the code:

```http
POST https://watchy.zuxi.me/api/auth/token
Content-Type: application/json

{"grant_type": "authorization_code", "code": "…", "code_verifier": "…",
 "redirect_uri": "watchy://auth/callback", "device": { … }}
```

- **200** the app success body.
- **400** `{"error": "invalid_grant"}` for a bad, used or expired code, or a wrong verifier.

Allowed `redirect_uri` values (exact match):
- `watchy://auth/callback`: a custom scheme the app registers on macOS, Windows, iOS and
  Android.
- `http://127.0.0.1:<any port>/callback`: loopback, for Linux and as a desktop fallback.

The app keeps its own username and password form as the fallback (password sign-in with
`device`), so the Split layout works inside the app: the passkey button is the handoff and
the form is the password.

Later, not in v2: native OS passkeys inside the app. They need the `webcredentials` entry in
the app link files below, `/.well-known/assetlinks.json`, and signed builds. The fixed RP ID
keeps that possible.

## TV sign-in: QR code and short code

The TV shows a QR code and a short code together. Scanning the QR code opens the Watchy
mobile app if it's installed, or otherwise `watchy.zuxi.me/link` with the code filled in.
The website can also be opened on any device to type the code. Approval happens there with a
passkey or password, and then the TV signs in. The flow follows OAuth's device authorization
grant (RFC 8628).

```
TV                          phone app or browser                watchy.zuxi.me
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
POST https://watchy.zuxi.me/api/auth/device/start
Content-Type: application/json

{"device": {"kind": "tv", "name": "Living room TV", "platform": "androidtv", "version": "2.1.0"}}
```

- **200**
  ```json
  {"device_code": "<opaque>", "user_code": "WXYZ-2345",
   "verification_uri": "https://watchy.zuxi.me/link",
   "verification_uri_complete": "https://watchy.zuxi.me/link?code=WXYZ2345",
   "expires_in": 600, "interval": 5}
  ```
- **429** rate limited.

   `user_code` is 8 characters from `BCDFGHJKLMNPQRSTVWXZ23456789` (no vowels, no 0, O, 1 or
   I), shown as `XXXX-XXXX`. Case and the dash are ignored when it's typed.

2. The TV screen shows the QR code (it encodes `verification_uri_complete`), the short code in
   large type, and "Or go to watchy.zuxi.me/link and enter the code". When the code expires,
   the TV gets a new one by itself. A secondary button, "Use password instead", opens an
   on-screen keyboard form that uses password sign-in with `device`.
3. Approval, in one of two places:
   - **Mobile app installed:** the QR link opens the app (iOS universal link, Android verified
     app link). The app signs the person in first if needed (Split screen: passkey handoff or
     password), then shows the approve screen.
   - **No app, or any browser:** `/link` on watchy.zuxi.me, with the code filled in from the QR
     or typed. The person signs in (Split layout) if they aren't already.
4. The approve screen has the same wording in the app and on the web: "Approve sign-in on
   <device name> (<platform>)?", the warning "Only approve if this code is on your TV right
   now.", and the buttons Approve and Deny. It uses the session cookie on the web and
   `Authorization: Bearer <device token>` in the app:

```http
GET https://watchy.zuxi.me/api/auth/device/lookup?user_code=WXYZ2345
```

- **200** `{"name": "Living room TV", "platform": "androidtv", "expires_in": 512}`
- **404** `{"error": "That code isn't valid. Check the code on your TV."}`
- **410** expired.
- Failed lookups count toward the rate limit.

```http
POST https://watchy.zuxi.me/api/auth/device/approve
Content-Type: application/json

{"user_code": "WXYZ2345", "approve": true}
```

- **200** `{"ok": true}`. `"approve": false` denies it.
- **404**, **410** as for lookup.

5. The TV polls every `interval` seconds:

```http
POST https://watchy.zuxi.me/api/auth/device/poll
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

watchy-web serves both files without sign-in, with `Content-Type: application/json`:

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

- Only `/link` is claimed, so `/auth/app` and every other page keep opening in the browser.
  `webcredentials` and `get_login_creds` are there so native passkeys in the app stay
  possible later.
- The values come from watchy-web's env: `APPLE_APP_IDS`, `ANDROID_PACKAGE`,
  `ANDROID_CERT_SHA256` (comma-separated lists). When they're empty, the file isn't served.
- **iOS app:** the Associated Domains entitlement with `applinks:watchy.zuxi.me` (and
  `webcredentials:watchy.zuxi.me`). It handles the incoming URL and reads `code`.
- **Android app:** an intent filter with `android:autoVerify="true"`, scheme `https`, host
  `watchy.zuxi.me`, path prefix `/link`. The release signing certificate's fingerprint must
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
POST https://watchy.zuxi.me/api/auth/refresh
Authorization: Bearer wdt_…
Content-Type: application/json

{"device": { … }}
```

- The body is optional; send `device` to update the name or version.
- **200** `{"base": "https://tv.zuxi.me", "secret": "<SECRET>", "username": "alice"}`
- **401**: sign out. The token was revoked or expired, or the user was removed.
- A network error or a 5xx: keep using the saved `base` and `secret`, as in v1.

Apps call `refresh` on every launch and when the stream host answers 401, 403 or 404:
exactly where v1 apps sent the password again.

```http
POST https://watchy.zuxi.me/api/auth/signout
Authorization: Bearer wdt_…
```

- **204**. The app then clears the token, `base` and `secret`.

## App defaults and upgrade path

- New build setting **`AUTH_ORIGIN`**, default `https://watchy.zuxi.me`. Every route is
  `AUTH_ORIGIN` plus the path above.
- **`AUTH_URL`** (v1 call only) defaults to `https://watchy.zuxi.me/api/auth/key`.
- Apps use `base` from the response and stop working it out from `AUTH_URL`. The old
  `split('/auth/')` fallback would give `https://watchy.zuxi.me/api`, which is wrong.
- **Upgrading in place:** an app that finds a v1 saved password calls password sign-in once
  with `device`, saves the token, and deletes the password. No sign-in screen is shown.

## Migration order

1. **watchy-web:** account store, admin CLI, `HTV_USERS` import, the `/api/auth/key` shim,
   and the password, `refresh`, `signout`, `token` and `device/*` routes.
   **Stream host:** reverse-proxy `tv.zuxi.me/auth/*` to watchy-web, import the v1 users,
   and retire the v1 auth service.
2. **watchy-web:** the passkey ceremony, the Split `/login` page, `/link`, `/auth/app`,
   `/setup`, Settings > Security (passkeys, password, devices) and the `/.well-known/` files.
3. **Apps:** watchy-app, then watchy-tv (Android, then Tizen) move to v2 with the in-place
   upgrade.
4. When `auth.legacy` log lines stop, remove `/api/auth/key` and the `tv.zuxi.me/auth` proxy
   route.

## Security rules

- Passwords use bcrypt (cost 10 or more), compared in constant time. Unknown users are checked
  against a dummy hash, so timing doesn't reveal which usernames exist.
- Rate limit: 8 failures per IP per 15 minutes on password sign-in, passkey verify, `token`,
  `device/lookup` and `device/approve`. Trust `X-Forwarded-For` only when the server's own
  reverse proxy sets it.
- Never log the secret, passwords, tokens, device codes, handoff codes, challenges or request
  bodies. Log events: `auth.ok` `{user, method: password | passkey | handoff | device_code,
  kind}`, `auth.fail` `{reason}`, `auth.legacy`, `auth.passkey_clone`, `device.revoked`.
- Challenges, handoff codes and device codes are single use and expire. PKCE accepts `S256`
  only. `redirect_uri` must match the allowlist exactly. The app checks `state`.
- Removing a user revokes all their devices and passkeys.
- Known limit: the stream secret is still shared by every user and visible to signed-in
  clients (v1 already gave it to browsers inside stream URLs). Per-device stream keys are
  future work and need a change on the stream host.

## UI requirements (Split layout)

For the sign-in designs in the Watchy Web, Watchy App and Watchy TV Figma files.

- **Web `/login`:** main button "Sign in with a passkey", a divider "or", then the username and
  password form with the button "Sign in". The username input has
  `autocomplete="username webauthn"` so the browser can offer passkeys in autofill. Errors
  show in a `role="alert"` line, with the same messages as the API.
- **After a password sign-in on the web,** offer once: "Add a passkey for faster sign-in", with
  Add and Not now.
- **App:** the same Split screen. The passkey button starts the browser handoff, and the screen
  shows "Finish signing in in your browser" with Cancel while it waits.
- **Mobile app:** an approve screen opened by the `/link` universal link or app link: device
  name, platform, the warning, Approve and Deny.
- **TV:** the main panel "Sign in with your phone" shows the QR code and the short code side by
  side, with "Or go to watchy.zuxi.me/link and enter the code". The secondary button is
  "Use password instead". The code panel isn't focusable. Focus starts on "Use password
  instead" only when it's the only control.
- **Settings > Security on the web:** Passkeys (add, rename, remove), Password (set or change),
  Devices (list, Sign out). Apps and TVs have Settings > Sign out only.

## Follow-ups

- FOLLOW-UP watchy-web: account store (SQLite on a volume, `WATCHY_DB`), admin CLI,
  `HTV_USERS` import, every `/api/auth/*` route above, revocable sessions in `proxy.ts`, the
  pages `/login` (Split), `/link`, `/auth/app`, `/setup` and Settings > Security; env
  `WEBAUTHN_RP_ID=watchy.zuxi.me` and `WEBAUTHN_ORIGIN=https://watchy.zuxi.me`; a Docker volume
  in the compose example; serve `/.well-known/apple-app-site-association` and
  `/.well-known/assetlinks.json` from `APPLE_APP_IDS`, `ANDROID_PACKAGE` and
  `ANDROID_CERT_SHA256` (public, outside the auth gate).
- FOLLOW-UP watchy-app: `AUTH_ORIGIN`; the `/link` approve screen opened by universal links
  (Associated Domains `applinks:watchy.zuxi.me`) and Android verified app links (an
  `autoVerify` intent filter for `https://watchy.zuxi.me/link`), with the lookup and approve
  calls and the browser fallback; the token in `flutter_secure_storage`; the browser handoff
  with the `watchy://` scheme (macOS, Windows, iOS, Android) and loopback on Linux; the Split
  sign-in screen; the password fallback with `device`; refresh on launch; sign out revokes;
  the in-place upgrade from a saved password; stop working out `base` from `AUTH_URL`.
- FOLLOW-UP watchy-tv (android): the QR and short code screen, polling, the password fallback,
  the token in EncryptedSharedPreferences / Keystore, refresh, sign out, the in-place upgrade.
- FOLLOW-UP watchy-tv (tizen): the same in ES5 (the QR code drawn with a small ES5 QR
  library), the token in `localStorage`, the in-place upgrade.
- Stream host (Marcus, no repo): reverse-proxy `tv.zuxi.me/auth/*` to watchy-web, export the
  v1 users, keep `HTV_SECRET` in one compose `.env` shared by the stream server and
  watchy-web, then retire the v1 auth service.

## Done when

```bash
# v1 shim still works
curl -s -X POST https://watchy.zuxi.me/api/auth/key -H 'Content-Type: application/json' \
  -d '{"username":"<test user>","password":"<their password>"}'
# -> {"base":"https://tv.zuxi.me","secret":"…"}
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://watchy.zuxi.me/api/auth/key \
  -H 'Content-Type: application/json' -d '{"username":"x","password":"y"}'
# -> 401

# password sign-in with a device returns a token
curl -s -X POST https://watchy.zuxi.me/api/auth/password -H 'Content-Type: application/json' \
  -d '{"username":"<test user>","password":"<their password>","device":{"kind":"app","name":"curl","platform":"linux","version":"0"}}'
# -> {"token":"wdt_…","device_id":"dev_…","username":"…","base":"https://tv.zuxi.me","secret":"…"}

# refresh works, then stops after sign out
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://watchy.zuxi.me/api/auth/refresh -H 'Authorization: Bearer <token>'
# -> 200
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://watchy.zuxi.me/api/auth/signout -H 'Authorization: Bearer <token>'
# -> 204
curl -s -o /dev/null -w '%{http_code}\n' -X POST https://watchy.zuxi.me/api/auth/refresh -H 'Authorization: Bearer <token>'
# -> 401

# TV sign-in starts
curl -s -X POST https://watchy.zuxi.me/api/auth/device/start -H 'Content-Type: application/json' \
  -d '{"device":{"kind":"tv","name":"curl","platform":"androidtv","version":"0"}}'
# -> {"device_code":"…","user_code":"XXXX-XXXX",…}

# app link file is served
curl -s https://watchy.zuxi.me/.well-known/apple-app-site-association
# -> JSON with applinks.details[0].components
```
