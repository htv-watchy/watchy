# Remote control: control a TV from the phone

Phase C adds the shared contract and the key-backend side of phone-to-TV remote control: local Wi-Fi first (mDNS + direct WebSocket), with a relay on key.zuxi.me built in from the start. Contract: `docs/remote-control.md`.

Decisions from the user on 2026-11-28: Wi-Fi first, relay fallback from the start (AP isolation, away from home), same account only.

## C1 Remote control contract v1
Status: done · Depends: none · Linear: POO-59
Accept: `docs/remote-control.md` defines the remote key, LAN discovery, path choice, the direct handshake and framing, the relay protocol and limits, the app messages and the controller UI, with one follow-up per repo.

## C2 Remote key and relay in the key backend
Status: ready · Depends: C1 · Linear: POO-60
Accept: `GET /api/remote/key` with rotation on revoke/sign-out/remove; `/api/remote/ws` with join, presence, send, publish, limits, pings and revocation closes, exactly as in `docs/remote-control.md`; tests for routing, cross-account isolation, offline, revocation and rotation; `node --test` and `tsc` pass; `server/README.md` notes the WebSocket upgrade on the reverse proxy; `docs/pi-auth-service.md` "Backend service" lists any new runtime dependency. Deploy to the Pi only with the user's OK and a rollback tag.

| Subtask | Agent | What | Status |
| --- | --- | --- | --- |
| C2.1 | PM (server pipeline) | `server/src/remote.ts`, routes and store changes, `server/test/remote.test.ts` | todo |
| C2.2 | PM | Docs (`server/README.md`, `docs/pi-auth-service.md`), gate, PR, merge | todo |
