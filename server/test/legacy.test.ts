import { test } from "node:test";
import assert from "node:assert/strict";
import { SECRET, setup } from "./helpers.ts";

test("v1 /auth/key returns base and secret for a good password", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const res = await s.req("POST", "/auth/key", { body: { username: "Alice ", password: "correct horse" } });
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { base: "https://tv.zuxi.me", secret: SECRET });
  assert.equal(res.headers.get("cache-control"), "no-store");
  assert.equal(res.headers.get("access-control-allow-origin"), "*");
});

test("v1 /auth/key gives the same 401 for an unknown user and a wrong password", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  for (const body of [{ username: "alice", password: "nope" }, { username: "bob", password: "nope" }]) {
    const res = await s.req("POST", "/auth/key", { body });
    assert.equal(res.status, 401);
    assert.deepEqual(await res.json(), { error: "Invalid username or password." });
  }
});

test("v1 /auth/key answers 400 to a malformed body", async () => {
  const s = setup();
  for (const body of ["not json", "[]", { username: 1, password: "x" }, { username: "a" }]) {
    const res = await s.req("POST", "/auth/key", { body });
    assert.equal(res.status, 400);
    assert.ok((await res.json()).error);
  }
});

test("v1 /auth/key rate limits after 8 failures per IP", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  for (let i = 0; i < 8; i++) assert.equal((await s.req("POST", "/auth/key", { body: { username: "alice", password: "bad" } })).status, 401);
  const res = await s.req("POST", "/auth/key", { body: { username: "alice", password: "correct horse" } });
  assert.equal(res.status, 429);
  assert.deepEqual(await res.json(), { error: "Too many attempts. Try again later." });
  // Another IP is not affected, and the window ends after 15 minutes.
  s.setPeer("198.51.100.1");
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "alice", password: "correct horse" } })).status, 200);
  s.setPeer("203.0.113.7");
  s.clock.advance(15 * 60 * 1000 + 1);
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "alice", password: "correct horse" } })).status, 200);
});

test("every call is logged as auth.legacy, without the password or the secret", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  await s.req("POST", "/auth/key", { body: { username: "alice", password: "correct horse" } });
  await s.req("POST", "/auth/key", { body: { username: "alice", password: "wrong one" } });
  const legacy = s.lines.filter((l) => JSON.parse(l).event === "auth.legacy");
  assert.equal(legacy.length, 2);
  const all = s.lines.join("\n");
  assert.ok(!all.includes("correct horse") && !all.includes("wrong one") && !all.includes(SECRET));
});

test("health checks answer on /auth/health and /api/health", async () => {
  const s = setup();
  for (const path of ["/auth/health", "/api/health"]) {
    const res = await s.req("GET", path);
    assert.equal(res.status, 200);
    assert.deepEqual(await res.json(), { ok: true });
  }
});

test("open routes answer CORS preflights", async () => {
  const s = setup();
  const res = await s.req("OPTIONS", "/api/refresh", {
    headers: { origin: "http://tizen.local", "access-control-request-method": "POST", "access-control-request-headers": "authorization,content-type" },
  });
  assert.equal(res.status, 204);
  assert.equal(res.headers.get("access-control-allow-origin"), "*");
  assert.match(res.headers.get("access-control-allow-headers") ?? "", /authorization/i);
});

test("cookie routes don't send open CORS headers", async () => {
  const s = setup();
  const res = await s.req("GET", "/api/devices", { origin: "https://evil.example" });
  assert.equal(res.headers.get("access-control-allow-origin"), null);
});

test("unknown paths give a JSON 404 with no-store", async () => {
  const s = setup();
  const res = await s.req("GET", "/nope");
  assert.equal(res.status, 404);
  assert.deepEqual(await res.json(), { error: "Not found." });
  assert.equal(res.headers.get("cache-control"), "no-store");
});
