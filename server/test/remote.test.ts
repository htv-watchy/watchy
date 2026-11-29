// Remote key and relay (docs/remote-control.md → Remote key, Relay path).

import { test } from "node:test";
import assert from "node:assert/strict";
import type { AddressInfo } from "node:net";
import { serve } from "@hono/node-server";
import { WebSocket } from "ws";
import { createApp } from "../src/app.ts";
import { loadConfig } from "../src/config.ts";
import { createPasswords } from "../src/passwords.ts";
import { openStore } from "../src/store.ts";
import { SECRET, appDevice, setup, tvDevice } from "./helpers.ts";

const fastTiming = { pingMs: 40, deadMs: 150, joinMs: 150 };

/** A real HTTP server on a free port with the relay attached. */
async function relayServer(timing = fastTiming) {
  const config = loadConfig({ HTV_SECRET: SECRET, STATS_DB: ":memory:" });
  const store = openStore(":memory:");
  const lines: string[] = [];
  const log = (event: string, fields: Record<string, unknown> = {}) => void lines.push(JSON.stringify({ event, ...fields }));
  const app = createApp({ config, store, log, passwords: createPasswords(4), relayTiming: timing });
  const server = await new Promise<ReturnType<typeof serve>>((resolve) => {
    const s = serve({ fetch: app.fetch, port: 0, hostname: "127.0.0.1" }, () => resolve(s));
  });
  server.on("upgrade", app.relay.upgrade);
  const port = (server.address() as AddressInfo).port;
  const device = (username: string, info: typeof appDevice = appDevice) => {
    const user = store.userByName(username) ?? store.addUser(username);
    return store.addDevice(user.id, info as never);
  };
  const close = () => new Promise<void>((r) => {
    app.relay.close();
    server.close(() => r());
  });
  return { app, store, lines, port, device, close };
}

type Client = {
  ws: WebSocket;
  next: (type?: string) => Promise<Record<string, any>>;
  send: (v: unknown) => void;
  closed: Promise<{ code: number; reason: string }>;
  /** Frames received but not yet taken by next(). */
  queue: Record<string, any>[];
};

function connect(port: number, opts: { autoPong?: boolean } = {}): Promise<Client> {
  const ws = new WebSocket(`ws://127.0.0.1:${port}/api/remote/ws`, { autoPong: opts.autoPong ?? true });
  const queue: Record<string, any>[] = [];
  const waiters: (() => void)[] = [];
  ws.on("message", (d) => {
    queue.push(JSON.parse(d.toString()));
    waiters.splice(0).forEach((w) => w());
  });
  const closed = new Promise<{ code: number; reason: string }>((r) =>
    ws.on("close", (code, reason) => r({ code, reason: reason.toString() })),
  );
  const next = async (type?: string): Promise<Record<string, any>> => {
    for (;;) {
      const i = queue.findIndex((m) => !type || m.type === type);
      if (i >= 0) return queue.splice(i, 1)[0]!;
      await Promise.race([
        new Promise<void>((r) => waiters.push(r)),
        new Promise<void>((_, rej) => setTimeout(() => rej(new Error(`timed out waiting for ${type ?? "a frame"}`)), 2000)),
      ]);
    }
  };
  return new Promise((resolve, reject) => {
    ws.once("open", () => resolve({ ws, next, send: (v) => ws.send(typeof v === "string" ? v : JSON.stringify(v)), closed, queue }));
    ws.once("error", reject);
  });
}

async function joined(port: number, token: string, role: "receiver" | "controller", extra: Record<string, unknown> = {}) {
  const c = await connect(port);
  c.send({ type: "join", token, role, ...extra });
  const ready = await c.next("ready");
  return { ...c, id: ready.device_id as string };
}

const sleep = (ms: number) => new Promise((r) => setTimeout(r, ms));

// ---- GET /api/remote/key ---------------------------------------------------------------

test("remote key: created on first use, stable, shared by the account's devices", async () => {
  const { req, addUser, store } = setup();
  const u = addUser("alice");
  const a = store.addDevice(u.id, appDevice as never);
  const b = store.addDevice(u.id, tvDevice as never);
  const r1 = await req("GET", "/api/remote/key", { token: a.token });
  assert.equal(r1.status, 200);
  assert.equal(r1.headers.get("cache-control"), "no-store");
  const k1 = await r1.json();
  assert.match(k1.key, /^[A-Za-z0-9_-]{43}$/);
  assert.equal(Buffer.from(k1.key, "base64url").length, 32);
  assert.match(k1.key_id, /^rk_[A-Za-z0-9_-]{8}$/);
  assert.equal(k1.device_id, a.device.id);
  const k2 = await (await req("GET", "/api/remote/key", { token: b.token })).json();
  assert.equal(k2.key, k1.key);
  assert.equal(k2.key_id, k1.key_id);
  assert.equal(k2.device_id, b.device.id);
});

test("remote key: other accounts get their own key; bad tokens get 401; CORS is open", async () => {
  const { req, addUser, store } = setup();
  const a = store.addDevice(addUser("alice").id, appDevice as never);
  const b = store.addDevice(addUser("bob").id, appDevice as never);
  const ka = await (await req("GET", "/api/remote/key", { token: a.token })).json();
  const kb = await (await req("GET", "/api/remote/key", { token: b.token })).json();
  assert.notEqual(ka.key, kb.key);
  assert.equal((await req("GET", "/api/remote/key")).status, 401);
  assert.equal((await req("GET", "/api/remote/key", { token: "wdt_nope" })).status, 401);
  const pre = await req("OPTIONS", "/api/remote/key", {
    headers: { origin: "file://", "access-control-request-method": "GET", "access-control-request-headers": "authorization" },
  });
  assert.equal(pre.headers.get("access-control-allow-origin"), "*");
});

test("remote key: rotates when a device signs out or is revoked, and the revoked token gets 401", async () => {
  const { req, addUser, store } = setup();
  const u = addUser("alice");
  const a = store.addDevice(u.id, appDevice as never);
  const b = store.addDevice(u.id, tvDevice as never);
  const c = store.addDevice(u.id, tvDevice as never);
  const k1 = await (await req("GET", "/api/remote/key", { token: a.token })).json();

  assert.equal((await req("POST", "/api/signout", { token: b.token })).status, 204);
  assert.equal((await req("GET", "/api/remote/key", { token: b.token })).status, 401);
  const k2 = await (await req("GET", "/api/remote/key", { token: a.token })).json();
  assert.notEqual(k2.key, k1.key);
  assert.notEqual(k2.key_id, k1.key_id);

  assert.equal((await req("DELETE", `/api/devices/${c.device.id}`, { token: a.token })).status, 204);
  const k3 = await (await req("GET", "/api/remote/key", { token: a.token })).json();
  assert.notEqual(k3.key, k2.key);

  // Another account's key is untouched.
  const other = store.addDevice(addUser("bob").id, appDevice as never);
  const kb = await (await req("GET", "/api/remote/key", { token: other.token })).json();
  store.revokeDevice(a.device.id);
  assert.equal((await (await req("GET", "/api/remote/key", { token: other.token })).json()).key, kb.key);
});

test("remote key: removing a user drops their key", () => {
  const { addUser, store } = setup();
  const u = addUser("alice");
  store.remoteKey(u.id);
  store.removeUser(u.id);
  assert.equal(store.db.prepare("SELECT COUNT(*) AS n FROM remote_keys").get()!.n, 0);
});

test("relay: a plain GET without an upgrade gets 426", async () => {
  const { req } = setup();
  assert.equal((await req("GET", "/api/remote/ws")).status, 426);
});

// ---- Relay ------------------------------------------------------------------------------

test("relay: join, ready, presence and routing between a controller and a receiver", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);
  const phone = s.device("alice");

  const ctl = await joined(s.port, phone.token, "controller");
  assert.equal(ctl.id, phone.device.id);
  assert.deepEqual((await ctl.next("presence")).receivers, []);

  const rx = await joined(s.port, tv.token, "receiver", { name: "Den TV", lan: { addrs: ["192.168.1.20"], port: 47800 } });
  assert.deepEqual((await ctl.next("presence")).receivers, [{
    device_id: tv.device.id, name: "Den TV", kind: "tv", platform: "androidtv",
    lan: { addrs: ["192.168.1.20"], port: 47800 },
  }]);
  assert.equal(rx.queue.find((m) => m.type === "presence"), undefined, "receivers don't get presence");

  ctl.send({ type: "send", to: tv.device.id, msg: { type: "open", id: "a1", channel: "htv-abc" } });
  assert.deepEqual(await rx.next("msg"), { type: "msg", from: phone.device.id, msg: { type: "open", id: "a1", channel: "htv-abc" } });

  rx.send({ type: "send", to: phone.device.id, msg: { type: "ack", id: "a1", ok: true } });
  assert.deepEqual((await ctl.next("msg")).msg, { type: "ack", id: "a1", ok: true });

  rx.send({ type: "publish", msg: { type: "state", screen: "player" } });
  assert.deepEqual(await ctl.next("msg"), { type: "msg", from: tv.device.id, msg: { type: "state", screen: "player" } });

  rx.send({ type: "update", name: "Living room", lan: { addrs: ["10.0.0.5"], port: 47801 } });
  const p = await ctl.next("presence");
  assert.equal(p.receivers[0].name, "Living room");
  assert.deepEqual(p.receivers[0].lan, { addrs: ["10.0.0.5"], port: 47801 });

  rx.ws.close();
  assert.deepEqual((await ctl.next("presence")).receivers, []);
  ctl.send({ type: "send", to: tv.device.id, msg: { type: "play", id: "a2" } });
  assert.deepEqual(await ctl.next("error"), { type: "error", code: "offline", to: tv.device.id });

  // Logs carry device ids only: no tokens, no message bodies.
  const log = s.lines.join("\n");
  assert.doesNotMatch(log, /wdt_/);
  assert.doesNotMatch(log, /htv-abc|state/);
  assert.match(log, /remote\.join/);
});

test("relay: accounts are isolated (presence, send and publish)", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const aliceTv = s.device("alice", tvDevice as never);
  const bobPhone = s.device("bob");
  const alicePhone = s.device("alice");

  const bob = await joined(s.port, bobPhone.token, "controller");
  await bob.next("presence");
  const alice = await joined(s.port, alicePhone.token, "controller");
  await alice.next("presence");
  const rx = await joined(s.port, aliceTv.token, "receiver");
  assert.equal((await alice.next("presence")).receivers.length, 1);

  bob.send({ type: "send", to: aliceTv.device.id, msg: { type: "stop", id: "x" } });
  assert.deepEqual(await bob.next("error"), { type: "error", code: "offline", to: aliceTv.device.id });

  rx.send({ type: "publish", msg: { type: "state" } });
  await alice.next("msg");
  await sleep(50);
  assert.equal(bob.queue.length, 0, "bob saw nothing from alice's account");
  assert.equal(rx.queue.filter((m) => m.type === "msg").length, 0);
});

test("relay: join rules (bad token, join first, timeout, bad role, replaced)", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);

  const bad = await connect(s.port);
  bad.send({ type: "join", token: "wdt_nope", role: "receiver" });
  assert.deepEqual(await bad.closed, { code: 4401, reason: "bad_token" });

  const early = await connect(s.port);
  early.send({ type: "send", to: "x", msg: {} });
  assert.equal((await early.closed).code, 4400);

  const garbage = await connect(s.port);
  garbage.send("not json");
  assert.equal((await garbage.closed).code, 4400);

  const role = await connect(s.port);
  role.send({ type: "join", token: tv.token, role: "admin" });
  assert.equal((await role.closed).code, 4400);

  const silent = await connect(s.port);
  assert.deepEqual(await silent.closed, { code: 4400, reason: "join_timeout" });

  const first = await joined(s.port, tv.token, "receiver");
  const second = await joined(s.port, tv.token, "receiver");
  assert.deepEqual(await first.closed, { code: 4409, reason: "replaced" });
  assert.deepEqual(s.app.relay.connected(), [tv.device.id]);
  second.ws.close();
});

test("relay: a revoked token can't join", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);
  s.store.revokeDevice(tv.device.id);
  const c = await connect(s.port);
  c.send({ type: "join", token: tv.token, role: "receiver" });
  assert.equal((await c.closed).code, 4401);
});

test("relay: failed joins are rate limited per IP with 4429", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  for (let i = 0; i < 20; i++) {
    const c = await connect(s.port);
    c.send({ type: "join", token: "wdt_nope", role: "controller" });
    assert.equal((await c.closed).code, 4401);
  }
  const c = await connect(s.port);
  c.send({ type: "join", token: "wdt_nope", role: "controller" });
  assert.deepEqual(await c.closed, { code: 4429, reason: "rate_limited" });
});

test("relay: sign-out closes the socket with 4401 revoked and rotates the key", async (t) => {
  const s = await relayServer({ ...fastTiming, pingMs: 60_000 }); // no tick: the close comes from the revoke itself
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);
  const phone = s.device("alice");
  const before = s.store.remoteKey(tv.device.user_id);
  const ctl = await joined(s.port, phone.token, "controller");
  await ctl.next("presence");
  const rx = await joined(s.port, tv.token, "receiver");
  await ctl.next("presence");

  const res = await fetch(`http://127.0.0.1:${s.port}/api/signout`, { method: "POST", headers: { authorization: `Bearer ${tv.token}` } });
  assert.equal(res.status, 204);
  assert.deepEqual(await rx.closed, { code: 4401, reason: "revoked" });
  assert.deepEqual((await ctl.next("presence")).receivers, []);
  assert.notEqual(s.store.remoteKey(tv.device.user_id).key, before.key);
});

test("relay: revocation from another process (admin CLI) is caught on the next tick", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);
  const rx = await joined(s.port, tv.token, "receiver");
  // What the CLI does: write to the shared database without going through this process's listeners.
  s.store.db.prepare("UPDATE devices SET revoked_at = ? WHERE id = ?").run(Date.now(), tv.device.id);
  assert.deepEqual(await rx.closed, { code: 4401, reason: "revoked" });
});

test("relay: removing the user closes their sockets", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);
  const rx = await joined(s.port, tv.token, "receiver");
  s.store.removeUser(tv.device.user_id);
  assert.deepEqual(await rx.closed, { code: 4401, reason: "revoked" });
});

test("relay: pings, and a socket that stops answering is closed", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);
  const phone = s.device("alice");

  const live = await joined(s.port, phone.token, "controller");
  let pings = 0;
  live.ws.on("ping", () => pings++);

  const deaf = await connect(s.port, { autoPong: false });
  deaf.send({ type: "join", token: tv.token, role: "receiver" });
  await deaf.next("ready");
  const { code } = await deaf.closed;
  assert.equal(code, 1006, "terminated without a close frame");
  assert.ok(pings >= 2);
  assert.deepEqual(s.app.relay.connected(), [phone.device.id]);
  live.ws.close();
});

test("relay: limits (msg size and shape, frame size, frame rate, publish by receivers only)", async (t) => {
  const s = await relayServer();
  t.after(s.close);
  const tv = s.device("alice", tvDevice as never);
  const phone = s.device("alice");
  const rx = await joined(s.port, tv.token, "receiver");
  const ctl = await joined(s.port, phone.token, "controller");
  await ctl.next("presence");

  ctl.send({ type: "send", to: tv.device.id, msg: "play" });
  assert.equal((await ctl.next("error")).code, "bad_request");
  ctl.send({ type: "send", to: tv.device.id, msg: [1] });
  assert.equal((await ctl.next("error")).code, "bad_request");
  ctl.send({ type: "send", to: tv.device.id, msg: { pad: "x".repeat(17 * 1024) } });
  assert.equal((await ctl.next("error")).code, "bad_request");
  ctl.send({ type: "publish", msg: { type: "state" } });
  assert.equal((await ctl.next("error")).code, "not_receiver");
  ctl.send({ type: "nope" });
  assert.equal((await ctl.next("error")).code, "bad_request");
  await sleep(1000); // a fresh one-second window

  rx.send({ type: "publish", msg: { pad: "x".repeat(70 * 1024) } });
  assert.equal((await rx.closed).code, 1009);

  for (let i = 0; i < 25; i++) ctl.send({ type: "send", to: tv.device.id, msg: { i } });
  assert.deepEqual(await ctl.closed, { code: 4429, reason: "rate_limited" });
});

test("relay: at most 16 sockets per account", async (t) => {
  const s = await relayServer({ ...fastTiming, pingMs: 60_000 });
  t.after(s.close);
  const clients = [];
  for (let i = 0; i < 16; i++) clients.push(await joined(s.port, s.device("alice").token, "controller"));
  const c = await connect(s.port);
  c.send({ type: "join", token: s.device("alice").token, role: "controller" });
  assert.equal((await c.closed).code, 4429);
  // Another account is unaffected.
  const bob = await joined(s.port, s.device("bob").token, "controller");
  bob.ws.close();
  for (const x of clients) x.ws.close();
});
