# Watchy remote control contract (v1): control a TV from the phone

This is the contract every Watchy app implements to let one signed-in device (the
**controller**, usually the phone app) control what another (the **receiver**, a TV app)
is playing. It sits next to the sign-in contract `docs/pi-auth-service.md` and reuses its
accounts and device tokens.

## Decisions

Made by Marcus on 2026-11-28:
1. Local Wi-Fi first: the phone talks to the TV directly on the home network.
2. A server relay on `https://key.zuxi.me` is built from the start, not added later. It
   covers networks where devices can't reach each other (AP or client isolation, guest
   Wi-Fi, mesh setups that drop multicast) and a phone that isn't at home.
3. Only devices signed in to the same Watchy account can control each other.

Proposed in this contract (change them here first, then in every app):
4. **Receivers:** Android TV (direct and relay), Samsung Tizen (relay only: a Tizen web app
   can't listen on a socket or advertise over mDNS), and later the desktop app (direct and
   relay; relay only on Linux). **Controllers:** the phone app first; the desktop app can
   use the same code.
5. The receiver app must be open. Waking a TV or launching the app remotely is out of scope
   for v1.
6. Every message goes over a WebSocket, with the **same app messages** on both paths. Only
   the framing differs (the relay wraps them, the direct path signs them).
7. No stream key, secret or device token is ever sent to another device. The controller
   sends a channel id; the receiver builds the stream URL from its own sign-in.

---

## Roles and ids

- **Device id:** the `id` of the device row in the key backend (`devices` table). A device
  learns its own id from `GET /api/remote/key`.
- **Channel id:** the htv channel id (`htv-<hash>`), the same id every app already reads
  from `playlist.m3u` (`tvg-id`). A receiver that doesn't have the channel in its list
  answers `unknown_channel`.
- **Kinds:** a device signs in as `web`, `app` or `tv`. Any kind can be a controller. A
  device becomes a receiver by saying so when it joins the relay (`role: "receiver"`) and by
  advertising on the LAN.

## Remote key (backend)

Each account has one **remote key**: 32 random bytes that only that account's signed-in
devices can fetch. Devices use it to prove to each other, on the LAN, that they belong to
the same account, without the backend being in the path.

```
GET https://key.zuxi.me/api/remote/key
Authorization: Bearer wdt_…
```

- **200** `{"key": "<base64url, 32 bytes>", "key_id": "rk_<8 base64url chars>", "device_id": "<id>"}`
- **401** bad, expired or revoked token (the app signs out, as for every route).
- CORS `*`, like the other bearer routes. `Cache-Control: no-store`.
- The key is created on first request. It is **rotated** (new key and `key_id`) whenever a
  device of the account is revoked or signs out, and when a user is removed, so a signed-out
  device can no longer pass the LAN handshake.
- Devices keep the key in secure storage (Keychain / Keystore / `flutter_secure_storage`;
  Tizen: memory only, it's relay only), fetch it at launch, every 6 hours, and when a
  handshake fails with `key_mismatch`. Never log it.

## Discovery

### On the LAN (mDNS / DNS-SD)
A receiver that can listen on the LAN registers a service while the app is open:

- **Type:** `_watchy._tcp`, **instance name:** the device name (for example "Living room TV").
- **Port:** 47800, or any free port if that is taken (the port is in the record).
- **TXT:** `v=1`, `id=<device id>`, `acct=<tag>`, `kind=tv|app`, where
  `tag = first 8 bytes of HMAC-SHA256(remote key, "watchy-acct") as hex`. The tag lets a
  controller skip receivers of other accounts without connecting. It changes when the key
  rotates.

Controllers browse for `_watchy._tcp` and keep entries whose `acct` matches their own tag.
iOS needs `NSLocalNetworkUsageDescription` and `NSBonjourServices = [_watchy._tcp]` in
`Info.plist`.

### Through the relay
Every connected receiver is listed in the relay's `presence` message (below), with the LAN
address it last reported. This covers networks that drop multicast but still allow
unicast: the controller can try the direct address even when mDNS found nothing.

## Choosing the path

For the receiver the person picks, the controller:
1. Tries **direct** when it has a LAN address (from mDNS or from `presence.lan`): opens
   `ws://<addr>:<port>/remote` with a **1.5 s** connect-and-handshake timeout, trying each
   address once.
2. Falls back to the **relay** when direct fails or there is no LAN address.
3. While on the relay, tries direct again when the phone's network changes and at most
   every 60 s while the remote screen is open. It switches without dropping commands.

The UI always shows which path is in use: **"On Wi-Fi"** (direct) or **"Via internet"**
(relay), and "Can't reach <TV>" when neither works, with the reason when it's known
(receiver offline, signed out, network blocked).

---

## Direct path (LAN)

`ws://<host>:<port>/remote`, plain WebSocket (no TLS on the LAN). Messages carry no
secrets, and every frame after the handshake is signed with a per-connection key.

### Handshake
1. Receiver → `{"type":"hello","v":1,"device_id":R,"key_id":K,"nonce":Nr}`
2. Controller → `{"type":"auth","device_id":C,"key_id":K,"nonce":Nc,"mac":M1}`
   where `M1 = HMAC(key, "watchy-remote-v1|controller|" + Nr + "|" + Nc + "|" + R)`.
3. Receiver checks `key_id` and `M1`, then → `{"type":"auth_ok","mac":M2}`
   where `M2 = HMAC(key, "watchy-remote-v1|receiver|" + Nr + "|" + Nc + "|" + C)`.
   The controller checks `M2`, so it knows the receiver is on the same account too.

- Nonces are 16 random bytes, base64url. HMAC is HMAC-SHA256, output base64url.
- **Encoding (pinned):** all base64url is sent **without padding**; readers accept it with
  or without. HMAC inputs are the UTF-8 bytes of the strings shown. The HMAC key is always
  **raw bytes**: the remote key is the 32 bytes decoded from `key`, and the session key `S`
  below is the **raw 32-byte HMAC output**, never its base64url text.
- **Session key:** `S = HMAC(key, "watchy-remote-v1|session|" + Nr + "|" + Nc)`.
- Each side has 5 s to finish the handshake, or the other closes.
- Failure closes the socket with code **4401** and reason `key_mismatch` (unknown
  `key_id`: refetch the key once, then retry) or `bad_mac`. A receiver accepts at most 5
  failed handshakes a minute per address.

### Frames after the handshake
Each text frame is `<mac>.<json>`, where `json` is the message as sent and
`mac = base64url(HMAC(S, json))`. The JSON carries `"seq"`, a counter starting at 1 per
direction; a frame with a bad MAC or a `seq` that doesn't increase closes the socket (4401
`bad_mac` / `replay`).

- Ping every 20 s (WebSocket ping). No pong for 45 s closes the connection. Answer pings
  at once: some controllers (dart:io) close when a pong doesn't arrive within 20 s.
- A receiver accepts up to 4 direct controllers at once.

## Relay path

```
wss://key.zuxi.me/api/remote/ws
```

The reverse proxy must pass WebSocket upgrades for this path.

### Joining
The first frame authenticates, because browser WebSockets (Tizen) can't set headers:

- → `{"type":"join","token":"wdt_…","role":"receiver"|"controller","name":"Living room TV","lan":{"addrs":["192.168.1.20"],"port":47800}}`
  (`name` and `lan` are optional; `lan` only for receivers that listen.)
- ← `{"type":"ready","device_id":"…"}`, or close **4401** (`bad_token`, the app signs out
  as for a 401) or **4429** (rate limited). No `join` within 10 s closes with 4400.
- One socket per device; a second `join` from the same device closes the older socket
  (4409 `replaced`).
- Receivers resend `join` details by sending `{"type":"update","name","lan"}` when their
  LAN address changes.

### Presence
Controllers get `{"type":"presence","receivers":[{"device_id","name","kind","platform","lan"?}]}`
right after `ready` and whenever a receiver of the same account joins, leaves or updates.
Only receivers of the controller's own account are listed.

### Sending
- → `{"type":"send","to":"<device id>","msg":{…}}`: the relay delivers
  `{"type":"msg","from":"<sender id>","msg":{…}}` to that device if it is connected and on
  the same account. Otherwise ← `{"type":"error","code":"offline","to":"<id>"}`.
- → `{"type":"publish","msg":{…}}` (receivers only): delivered as `msg` to every connected
  controller of the account. Receivers use it for `state`.
- The relay doesn't read `msg`; it only checks that it's an object under 16 KB.
- A frame it can't use (not JSON, unknown `type`, a `msg` that isn't an object or is too
  large, `update` from a controller) gets ← `{"type":"error","code":"bad_request"}`; a
  `publish` from a controller gets `{"type":"error","code":"not_receiver"}`. The socket stays
  open. A device of another account is reported `offline`, like one that isn't connected.

### Limits and lifetime
- Frames over 64 KB close the socket (1009). More than 20 frames a second per socket
  closes it with 4429.
- The relay pings every 25 s, and closes a socket that hasn't answered for 60 s.
- When a device is revoked (sign-out, account page, admin CLI), its socket is closed with
  4401 `revoked` and the account's remote key rotates.
- At most 16 sockets per account; the 17th `join` closes with 4429 `too_many_sockets`.
- More than 20 failed joins (`bad_token`) from one IP in 15 minutes closes later joins from
  it with 4429 `rate_limited`.
- Logs: join, leave and errors with device ids only. Never tokens, keys or message bodies.

---

## App messages (both paths)

The `msg` objects. Every command from a controller has an `id` (a short random string);
the receiver answers each with an `ack`. Unknown `type`s are acked with
`unsupported`, so older receivers don't break newer controllers.

### Controller → receiver
| Message | Does |
|---|---|
| `{"type":"get_state","id"}` | Asks for a `state` right away |
| `{"type":"open","id","channel":"htv-…"}` | Opens the player on that channel (broadcast). Replaces what's playing |
| `{"type":"play","id"}` / `{"type":"pause","id"}` | Resumes or pauses the player |
| `{"type":"stop","id"}` | Closes the player and goes back to Home |
| `{"type":"volume","id","level":0-100}` | Sets the volume |
| `{"type":"volume_step","id","delta":-10…10}` | Changes the volume by a step |
| `{"type":"mute","id","on":true\|false}` | Mutes or unmutes |

### Receiver → controller
`{"type":"ack","id","ok":true}` or `{"type":"ack","id","ok":false,"error":"<code>"}`, with
codes `unknown_channel`, `not_playing`, `signed_out`, `unsupported`, `busy`, `failed`.

`state`, sent after every change, after each `get_state`, and every 15 s while playing:

```json
{"type":"state","screen":"home|guide|player|signin","playing":true,"buffering":false,
 "channel":"htv-…","title":"TOR vs MTL","feed":"Home · SN","volume":40,"muted":false,
 "can_volume":true,"at":1764370000000}
```

- `channel`, `title` and `feed` are present only on the player screen. `title` and `feed`
  are what the receiver shows, so the controller doesn't need the same guide loaded.
- `volume` and `muted` are `null` when the receiver can't read them; `can_volume: false`
  means volume commands are acked `unsupported` (for example a TV whose volume is only on
  its own remote).
- `at` is the receiver's clock in ms; controllers show "updated N s ago" when it's stale.
- On the direct path the receiver sends `state` to that controller; on the relay it uses
  `publish`.

### Receiver behaviour
- Android TV: volume through `AudioManager` (`STREAM_MUSIC`), `can_volume` false when the
  device reports fixed volume. Tizen: `tizen.tvaudiocontrol` (privilege
  `http://tizen.org/privilege/tv.audio`).
- An `open` while the receiver is signed out acks `signed_out`.
- The TV shows a short toast the first time a controller connects in a session ("Connected
  to Marcus's iPhone"), so a person in the room knows the TV is being controlled.

## Controller UI (phone app)
- **"Watch on…"** in the game sheet and the player: lists this account's receivers
  (relay presence plus mDNS), each with "On Wi-Fi" / "Via internet" / "Offline". Picking one
  sends `open` with the chosen broadcast and opens the remote screen.
- **Remote screen / now playing:** title, feed, playing or paused, play/pause, stop, volume
  slider and mute (hidden when `can_volume` is false), the path badge, and a "Change
  broadcast" list for the same game. A mini bar on Home while a TV is playing.
- Icons (Phosphor): `television-simple` for TVs, `screencast` for "Watch on…", `play`,
  `pause`, `x` for stop, `speaker-high` / `speaker-x` for volume and mute.

---

## Follow-ups (one Linear issue each)
- **watchy (server):** `GET /api/remote/key` with rotation on revoke, the relay at
  `/api/remote/ws` (join, presence, send, publish, limits), tests, and the reverse-proxy
  WebSocket note in `server/README.md`. Deploying to the Pi needs Marcus's OK.
- **watchy-tv android:** receiver: relay client, LAN WebSocket server and NSD
  advertisement, handshake, command handling in the player and Home, `state` reporting,
  volume, the "connected" toast.
- **watchy-tv tizen:** receiver over the relay only: join, commands, `state`, volume.
- **watchy-app:** controller: remote key, mDNS browse, relay client, path choice and
  fallback, then the "Watch on…" picker, remote screen and mini bar.
- **watchy-app (later):** desktop as a receiver.
