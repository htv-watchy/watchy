import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash, randomBytes } from "node:crypto";
import { appDevice, setup } from "./helpers.ts";

const pkce = () => {
  const verifier = randomBytes(32).toString("base64url");
  return { verifier, challenge: createHash("sha256").update(verifier).digest("base64url") };
};

function handoff(s: ReturnType<typeof setup>, redirect = "watchy://auth/callback", platform = "macos") {
  const user = s.store.userByName("alice") ?? s.addUser("alice", "correct horse");
  const { verifier, challenge } = pkce();
  const code = s.store.addHandoffCode({ user_id: user.id, code_challenge: challenge, redirect_uri: redirect, device_name: "Marcus's MacBook", platform });
  return { code, verifier, redirect };
}

const exchange = (s: ReturnType<typeof setup>, h: { code: string; verifier: string; redirect: string }, extra: Record<string, unknown> = {}) =>
  s.req("POST", "/api/token", { body: { grant_type: "authorization_code", code: h.code, code_verifier: h.verifier, redirect_uri: h.redirect, ...extra } });

test("a handoff code exchanges once for the app success body", async () => {
  const s = setup();
  const h = handoff(s);
  const res = await exchange(s, h, { device: appDevice });
  assert.equal(res.status, 200);
  const body = await res.json();
  assert.match(body.token, /^wdt_/);
  assert.equal(body.username, "alice");
  assert.equal(s.store.deviceById(body.device_id)!.name, "Test Mac");
  const again = await exchange(s, h, { device: appDevice });
  assert.equal(again.status, 400);
  assert.deepEqual(await again.json(), { error: "invalid_grant" });
});

test("without a device the name and platform come from /authorize", async () => {
  const s = setup();
  const h = handoff(s, "https://watchy.zuxi.me/auth/callback", "web");
  const body = await (await exchange(s, h)).json();
  const d = s.store.deviceById(body.device_id)!;
  assert.equal(d.kind, "web");
  assert.equal(d.platform, "web");
  assert.equal(d.name, "Marcus's MacBook");
});

test("a wrong verifier, a different redirect_uri or an expired code is invalid_grant, and the code is spent", async () => {
  const s = setup();
  let h = handoff(s);
  assert.equal((await exchange(s, { ...h, verifier: pkce().verifier })).status, 400);
  assert.equal((await exchange(s, h)).status, 400); // spent by the failed try
  h = handoff(s);
  assert.equal((await exchange(s, { ...h, redirect: "watchy://auth/other" })).status, 400);
  h = handoff(s);
  s.clock.advance(61 * 1000);
  const res = await exchange(s, h);
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { error: "invalid_grant" });
});

test("token rejects other grant types and missing fields", async () => {
  const s = setup();
  assert.deepEqual(await (await s.req("POST", "/api/token", { body: { grant_type: "password" } })).json(), { error: "unsupported_grant_type" });
  assert.deepEqual(await (await s.req("POST", "/api/token", { body: { grant_type: "authorization_code" } })).json(), { error: "invalid_request" });
  assert.equal((await s.req("POST", "/api/token", { body: "nope" })).status, 400);
});

test("token failures are rate limited", async () => {
  const s = setup();
  for (let i = 0; i < 8; i++) await exchange(s, { code: "x".repeat(43), verifier: "v".repeat(43), redirect: "watchy://auth/callback" });
  const h = handoff(s);
  assert.equal((await exchange(s, h)).status, 429);
});
