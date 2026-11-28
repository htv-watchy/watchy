import { test } from "node:test";
import assert from "node:assert/strict";
import { ORIGIN, SECRET, appDevice, sessionCookie, setup } from "./helpers.ts";

const DAY = 24 * 60 * 60 * 1000;

async function signIn(s: ReturnType<typeof setup>, device = appDevice) {
  const res = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device } });
  return (await res.json()) as { token: string; device_id: string };
}

test("refresh works, then stops after sign out", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const { token } = await signIn(s);
  const ok = await s.req("POST", "/api/refresh", { token });
  assert.equal(ok.status, 200);
  const body = await ok.json();
  assert.deepEqual(body, {
    base: "https://tv.zuxi.me", secret: SECRET, username: "alice",
    feeds: {
      playlist: `https://tv.zuxi.me/${SECRET}/playlist.m3u`,
      guide: `https://tv.zuxi.me/${SECRET}/guide.xml`,
      channels: `https://tv.zuxi.me/${SECRET}/channels.json`,
    },
  });
  const out = await s.req("POST", "/api/signout", { token });
  assert.equal(out.status, 204);
  assert.equal(out.headers.get("access-control-allow-origin"), "*");
  const after = await s.req("POST", "/api/refresh", { token });
  assert.equal(after.status, 401);
  assert.ok((await after.json()).error);
  assert.ok(s.lines.some((l) => JSON.parse(l).event === "device.revoked"));
});

test("refresh without a token, or with a bad one, is a 401", async () => {
  const s = setup();
  assert.equal((await s.req("POST", "/api/refresh")).status, 401);
  assert.equal((await s.req("POST", "/api/refresh", { token: "wdt_nope" })).status, 401);
  assert.equal((await s.req("POST", "/api/refresh", { token: "abc" })).status, 401);
});

test("refresh with a device updates its name and version", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const { token, device_id } = await signIn(s);
  const res = await s.req("POST", "/api/refresh", { token, body: { device: { ...appDevice, name: "Renamed Mac", version: "1.5.0" } } });
  assert.equal(res.status, 200);
  const d = s.store.deviceById(device_id)!;
  assert.equal(d.name, "Renamed Mac");
  assert.equal(d.version, "1.5.0");
  assert.equal((await s.req("POST", "/api/refresh", { token, body: "{oops" })).status, 400);
});

test("tokens expire after 90 days without use, and each use renews them", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const { token } = await signIn(s);
  s.clock.advance(80 * DAY);
  assert.equal((await s.req("POST", "/api/refresh", { token })).status, 200);
  s.clock.advance(80 * DAY);
  assert.equal((await s.req("POST", "/api/refresh", { token })).status, 200);
  s.clock.advance(91 * DAY);
  assert.equal((await s.req("POST", "/api/refresh", { token })).status, 401);
});

test("removing a user signs out every device", async () => {
  const s = setup();
  const alice = s.addUser("alice", "correct horse");
  const a = await signIn(s);
  const b = await signIn(s, { ...appDevice, kind: "tv", platform: "tizen" });
  s.store.removeUser(alice.id);
  assert.equal((await s.req("POST", "/api/refresh", { token: a.token })).status, 401);
  assert.equal((await s.req("POST", "/api/refresh", { token: b.token })).status, 401);
});

test("devices can be listed and signed out one by one", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  s.addUser("bob", "correct horse");
  const mac = await signIn(s);
  const tv = await signIn(s, { kind: "tv", name: "Living room TV", platform: "androidtv", version: "2" });
  const bob = await (await s.req("POST", "/api/password", { body: { username: "bob", password: "correct horse", device: appDevice } })).json();

  const list = await (await s.req("GET", "/api/devices", { token: mac.token })).json();
  assert.equal(list.length, 2);
  const tvRow = list.find((d: { id: string }) => d.id === tv.device_id);
  assert.deepEqual(Object.keys(tvRow).sort(), ["created_at", "current", "id", "kind", "last_seen_at", "name", "platform"]);
  assert.equal(tvRow.current, false);
  assert.equal(list.find((d: { id: string }) => d.id === mac.device_id).current, true);

  // Bob's device isn't Alice's to sign out.
  assert.equal((await s.req("DELETE", `/api/devices/${bob.device_id}`, { token: mac.token })).status, 404);
  assert.equal((await s.req("DELETE", `/api/devices/${tv.device_id}`, { token: mac.token })).status, 204);
  assert.equal((await s.req("POST", "/api/refresh", { token: tv.token })).status, 401);
  assert.equal((await (await s.req("GET", "/api/devices", { token: mac.token })).json()).length, 1);
});

test("cookie requests that change things need our Origin", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const login = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse" }, origin: ORIGIN });
  const cookie = sessionCookie(login)!;
  const { device_id } = await signIn(s);
  assert.equal((await s.req("DELETE", `/api/devices/${device_id}`, { cookie })).status, 403);
  assert.equal((await s.req("DELETE", `/api/devices/${device_id}`, { cookie, origin: "https://evil.example" })).status, 403);
  assert.equal((await s.req("DELETE", `/api/devices/${device_id}`, { cookie, origin: ORIGIN })).status, 204);
  // GET needs no Origin.
  assert.equal((await s.req("GET", "/api/devices", { cookie })).status, 200);
  // Signing out with the cookie clears it.
  const out = await s.req("POST", "/api/signout", { cookie, origin: ORIGIN });
  assert.equal(out.status, 204);
  assert.match(out.headers.get("set-cookie") ?? "", /key_session=;/);
  assert.equal((await s.req("GET", "/api/devices", { cookie })).status, 401);
});

test("an app token is not accepted as the session cookie", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const { token } = await signIn(s);
  assert.equal((await s.req("GET", "/api/devices", { cookie: token })).status, 401);
});

test("the session cookie expires after 30 days without use", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const login = await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse" }, origin: ORIGIN });
  const cookie = sessionCookie(login)!;
  s.clock.advance(29 * DAY);
  const res = await s.req("GET", "/api/devices", { cookie });
  assert.equal(res.status, 200);
  assert.match(res.headers.get("set-cookie") ?? "", /key_session=wdt_/); // renewed
  s.clock.advance(31 * DAY);
  assert.equal((await s.req("GET", "/api/devices", { cookie })).status, 401);
});
