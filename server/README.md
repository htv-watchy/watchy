# Watchy key backend

The sign-in service at `https://key.zuxi.me`. Every Watchy client (web, desktop and phone
app, Android TV, Tizen) signs in here and gets the stream info `{base, secret, feeds}`.
The contract is [`../docs/pi-auth-service.md`](../docs/pi-auth-service.md); this code follows it.

- TypeScript run directly by Node 24 (type stripping, no build step).
- [Hono](https://hono.dev) on `@hono/node-server`, SQLite through `node:sqlite`, `bcryptjs`.
- One SQLite file, `KEY_DB` (default `/data/key.db`), on a Docker volume.

## Layout

| Path | What |
|---|---|
| `src/server.ts` | Entry point: config, store, one-time `HTV_USERS` import, HTTP server |
| `src/app.ts` | `createApp()`: middleware (no-store, CORS, body limit, client IP) and routes |
| `src/routes/api.ts` | `/auth/key` shim, `/api/password`, `refresh`, `signout`, `token`, `device/*`, `devices` |
| `src/http.ts` | Error shape, JSON bodies, bearer/cookie auth, the `key_session` cookie, stream info |
| `src/store.ts` | Schema and every query: users, passkeys, devices, setup links, handoff codes, TV codes, challenges |
| `src/admin.ts` | Admin CLI |
| `src/htvusers.ts` | `user:hash` list import (`HTV_USERS` and the v1 list) |
| `src/passwords.ts`, `ratelimit.ts`, `net.ts`, `crypto.ts`, `devices.ts`, `log.ts`, `config.ts` | Helpers |
| `test/` | `node --test` suites; they run the app in memory with a fake clock |

## Run and test

```bash
cd server
npm ci
node --test                 # the check
npx tsc --noEmit -p .       # types (CI runs it too)
HTV_SECRET=dev KEY_DB=/tmp/key.db PUBLIC_ORIGIN=http://localhost:8790 node src/server.ts
KEY_DB=/tmp/key.db node src/admin.ts add alice --password
```

Env (all in the contract): `HTV_SECRET` (required), `HTV_BASE_URL`, `PUBLIC_ORIGIN`, `RP_ID`,
`KEY_DB`, `PORT`, `TRUST_PROXY`, `ALLOWED_RETURN_ORIGINS`, `APPLE_APP_IDS`, `ANDROID_PACKAGE`,
`ANDROID_CERT_SHA256`, `HTV_USERS`.

## Admin CLI

```bash
docker exec -it key node src/admin.ts <command>
```

| Command | Does |
|---|---|
| `add <user> [--password]` | Adds a user. Without `--password` it prints a one-time setup link (24 hours) |
| `remove <user>` | Removes the user and their devices and passkeys |
| `passwd <user>` | Sets or changes a password (asks twice, no echo; or one line on stdin) |
| `setup-link <user>` | Prints a new setup link for an existing user |
| `list` | Lists users |
| `devices <user>` | Lists a user's devices, signed out ones included |
| `revoke <device-id>` | Signs out one device |
| `import-htv-users [--file <path>]` | Imports `HTV_USERS` and, with `--file`, the v1 user list (`user:hash`, one per line or comma-separated). Users whose hash isn't bcrypt get a setup link |

## Deploy

The image `ghcr.io/htv-watchy/watchy-key` (amd64, arm64) is built by
`.github/workflows/key.yml` on every push to `main` that touches `server/`. Merge the `key`
service from [`compose.yaml`](compose.yaml) into the stream host's stack and route
`key.zuxi.me` to `http://key:8790`.

## Rules

- Never log the secret, passwords, tokens, device codes, handoff codes, setup links,
  challenges or request bodies. Log events only (`auth.ok`, `auth.fail`, `auth.legacy`,
  `auth.passkey_clone`, `device.revoked`).
- Tokens and codes are stored as SHA-256, never in plain text.
- Every response is `Cache-Control: no-store`; every error is `{"error": "…"}`.
- Use `import type` for types and `.ts` in import paths: Node strips types without a compiler.
