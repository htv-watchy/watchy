import { test } from "node:test";
import assert from "node:assert/strict";
import { ORIGIN, SECRET, appDevice, sessionCookie, setup } from "./helpers.ts";

test("password sign-in with a device returns the app success body", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const res = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device: appDevice } });
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.match(body.token, /^wdt_[A-Za-z0-9_-]{43}$/);
  assert.match(body.device_id, /^dev_/);
  assert.deepEqual({ ...body, token: "", device_id: "" }, {
    token: "", device_id: "", username: "alice", base: "https://tv.zuxi.me", secret: SECRET,
    feeds: {
      playlist: `https://tv.zuxi.me/${SECRET}/playlist.m3u`,
      guide: `https://tv.zuxi.me/${SECRET}/guide.xml`,
      channels: `https://tv.zuxi.me/${SECRET}/channels.json`,
    },
  });
  assert.equal(res.headers.get("set-cookie"), null);
  const ok = s.lines.map((l) => JSON.parse(l)).find((l) => l.event === "auth.ok");
  assert.deepEqual(ok, { event: "auth.ok", user: "alice", method: "password", kind: "app" });
  assert.ok(!s.lines.join("").includes(body.token));
});

test("the token is stored only as a hash", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const { token } = await (await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device: appDevice } })).json();
  const rows = s.store.db.prepare("SELECT * FROM devices").all();
  assert.ok(!JSON.stringify(rows).includes(token));
});

test("password sign-in without a device sets the key_session cookie, from our origin only", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const body = { username: "alice", password: "correct horse" };
  assert.equal((await s.req("POST", "/api/password", { body })).status, 403);
  assert.equal((await s.req("POST", "/api/password", { body, origin: "https://evil.example" })).status, 403);
  const res = await s.req("POST", "/api/password", { body, origin: ORIGIN, headers: { "user-agent": "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Safari/605.1.15" } });
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: true, username: "alice" });
  const cookie = res.headers.get("set-cookie") ?? "";
  assert.match(cookie, /key_session=wdt_/);
  assert.match(cookie, /HttpOnly/i);
  assert.match(cookie, /Secure/i);
  assert.match(cookie, /SameSite=Lax/i);
  assert.match(cookie, /Max-Age=2592000/);
  const devices = await (await s.req("GET", "/api/devices", { cookie: sessionCookie(res) })).json();
  assert.equal(devices.length, 1);
  assert.equal(devices[0].name, "Safari on Mac");
  assert.equal(devices[0].current, true);
});

test("a passkey-only account and a disabled account get the usual 401", async () => {
  const s = setup();
  s.addUser("pk");
  const bob = s.addUser("bob", "correct horse");
  s.store.db.prepare("UPDATE users SET disabled_at = 1 WHERE id = ?").run(bob.id);
  for (const username of ["pk", "bob"]) {
    const res = await s.req("POST", "/api/password", { body: { username, password: "correct horse", device: appDevice } });
    assert.equal(res.status, 401);
    assert.deepEqual(await res.json(), { error: "Invalid username or password." });
  }
});

test("a malformed device is a 400", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  for (const device of [{ kind: "fridge", platform: "macos" }, { kind: "app", platform: "beos" }, "mac", { kind: "app", platform: "macos", name: 5 }]) {
    const res = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device } });
    assert.equal(res.status, 400);
  }
});

test("password sign-in shares the 8-failure limit with the v1 shim", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  for (let i = 0; i < 4; i++) await s.req("POST", "/auth/key", { body: { username: "alice", password: "bad" } });
  for (let i = 0; i < 4; i++) await s.req("POST", "/api/password", { body: { username: "alice", password: "bad", device: appDevice } });
  const res = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device: appDevice } });
  assert.equal(res.status, 429);
});

test("X-Forwarded-For is ignored unless the peer is a trusted proxy", async () => {
  const s = setup({ TRUST_PROXY: "172.16.0.0/12" });
  s.addUser("alice", "correct horse");
  // From an untrusted peer, a spoofed header can't dodge the limit.
  for (let i = 0; i < 8; i++) {
    await s.req("POST", "/auth/key", { body: { username: "alice", password: "bad" }, headers: { "x-forwarded-for": `10.0.0.${i}` } });
  }
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "alice", password: "bad" } })).status, 429);
  // Behind the proxy, each client has its own limit.
  s.setPeer("172.18.0.5");
  const res = await s.req("POST", "/auth/key", { body: { username: "alice", password: "correct horse" }, headers: { "x-forwarded-for": "198.51.100.9" } });
  assert.equal(res.status, 200);
});
