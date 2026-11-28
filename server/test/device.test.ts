import { test } from "node:test";
import assert from "node:assert/strict";
import { ORIGIN, SECRET, appDevice, sessionCookie, setup, tvDevice } from "./helpers.ts";

async function start(s: ReturnType<typeof setup>) {
  const res = await s.req("POST", "/api/device/start", { body: { device: tvDevice } });
  assert.equal(res.status, 200);
  return res.json();
}

async function phone(s: ReturnType<typeof setup>) {
  if (!s.store.userByName("alice")) s.addUser("alice", "correct horse");
  const res = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device: { ...appDevice, platform: "ios" } } });
  return (await res.json()).token as string;
}

test("device/start returns the codes in the contract's shape", async () => {
  const s = setup();
  const body = await start(s);
  assert.match(body.device_code, /^[A-Za-z0-9_-]{43}$/);
  assert.match(body.user_code, /^[BCDFGHJKLMNPQRSTVWXZ2-9]{4}-[BCDFGHJKLMNPQRSTVWXZ2-9]{4}$/);
  assert.equal(body.verification_uri, "https://key.zuxi.me/link");
  assert.equal(body.verification_uri_complete, `https://key.zuxi.me/link?code=${body.user_code.replace("-", "")}`);
  assert.equal(body.expires_in, 600);
  assert.equal(body.interval, 5);
});

test("the TV signs in after the phone approves", async () => {
  const s = setup();
  const token = await phone(s);
  const { device_code, user_code } = await start(s);

  assert.deepEqual(await (await s.req("POST", "/api/device/poll", { body: { device_code } })).json(), { status: "pending" });

  const typed = user_code.toLowerCase().replace("-", " ");
  const look = await s.req("GET", `/api/device/lookup?user_code=${encodeURIComponent(typed)}`, { token });
  assert.equal(look.status, 200);
  assert.deepEqual(await look.json(), { name: "Living room TV", platform: "androidtv", expires_in: 600 });

  const ok = await s.req("POST", "/api/device/approve", { token, body: { user_code, approve: true } });
  assert.deepEqual(await ok.json(), { ok: true });

  s.clock.advance(5000);
  const res = await s.req("POST", "/api/device/poll", { body: { device_code } });
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.equal(body.username, "alice");
  assert.equal(body.secret, SECRET);
  assert.notEqual(body.token, token);
  const tv = s.store.deviceById(body.device_id)!;
  assert.equal(tv.kind, "tv");
  assert.equal(tv.name, "Living room TV");
  assert.equal(tv.version, "2.1.0");
  // Single use.
  s.clock.advance(5000);
  assert.equal((await s.req("POST", "/api/device/poll", { body: { device_code } })).status, 410);
  const ev = s.lines.map((l) => JSON.parse(l)).find((l) => l.event === "auth.ok" && l.method === "device_code");
  assert.deepEqual(ev, { event: "auth.ok", user: "alice", method: "device_code", kind: "tv" });
  assert.ok(!s.lines.join("").includes(device_code));
});

test("a browser session can approve, with our Origin", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const login = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse" }, origin: ORIGIN });
  const cookie = sessionCookie(login)!;
  const { user_code } = await start(s);
  assert.equal((await s.req("GET", `/api/device/lookup?user_code=${user_code}`, { cookie })).status, 200);
  assert.equal((await s.req("POST", "/api/device/approve", { cookie, body: { user_code, approve: true } })).status, 403);
  assert.equal((await s.req("POST", "/api/device/approve", { cookie, origin: ORIGIN, body: { user_code, approve: true } })).status, 200);
});

test("denying ends the TV's sign-in with 410 denied", async () => {
  const s = setup();
  const token = await phone(s);
  const { device_code, user_code } = await start(s);
  await s.req("POST", "/api/device/approve", { token, body: { user_code, approve: false } });
  const res = await s.req("POST", "/api/device/poll", { body: { device_code } });
  assert.equal(res.status, 410);
  assert.deepEqual(await res.json(), { error: "denied" });
});

test("lookup and approve need a signed-in caller", async () => {
  const s = setup();
  const { user_code } = await start(s);
  assert.equal((await s.req("GET", `/api/device/lookup?user_code=${user_code}`)).status, 401);
  assert.equal((await s.req("POST", "/api/device/approve", { body: { user_code, approve: true } })).status, 401);
});

test("unknown and expired codes are 404 and 410, and failures are rate limited", async () => {
  const s = setup();
  const token = await phone(s);
  const { user_code, device_code } = await start(s);
  const bad = await s.req("GET", "/api/device/lookup?user_code=BBBBBBBB", { token });
  assert.equal(bad.status, 404);
  assert.deepEqual(await bad.json(), { error: "That code isn't valid. Check the code on your TV." });
  s.clock.advance(601 * 1000);
  assert.equal((await s.req("GET", `/api/device/lookup?user_code=${user_code}`, { token })).status, 410);
  assert.equal((await s.req("POST", "/api/device/approve", { token, body: { user_code, approve: true } })).status, 410);
  const poll = await s.req("POST", "/api/device/poll", { body: { device_code } });
  assert.equal(poll.status, 410);
  assert.deepEqual(await poll.json(), { error: "expired" });
  for (let i = 0; i < 5; i++) await s.req("GET", "/api/device/lookup?user_code=BBBBBBBB", { token });
  assert.equal((await s.req("GET", "/api/device/lookup?user_code=BBBBBBBB", { token })).status, 429);
});

test("polling faster than the interval gets slow_down", async () => {
  const s = setup();
  const { device_code } = await start(s);
  assert.equal((await s.req("POST", "/api/device/poll", { body: { device_code } })).status, 202);
  const res = await s.req("POST", "/api/device/poll", { body: { device_code } });
  assert.equal(res.status, 429);
  assert.deepEqual(await res.json(), { error: "slow_down" });
  s.clock.advance(5000);
  assert.equal((await s.req("POST", "/api/device/poll", { body: { device_code } })).status, 202);
});

test("device/start allows 10 per IP per 15 minutes", async () => {
  const s = setup();
  for (let i = 0; i < 10; i++) await start(s);
  assert.equal((await s.req("POST", "/api/device/start", { body: { device: tvDevice } })).status, 429);
});
