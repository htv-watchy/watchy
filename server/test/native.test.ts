import { test } from "node:test";
import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { SoftPasskey } from "./authenticator.ts";
import { ORIGIN, SECRET, setup } from "./helpers.ts";
import { androidOrigin } from "../src/routes/native.ts";

const phone = { kind: "app", name: "Marcus's iPhone", platform: "ios", version: "2.0.0" };
const android = { kind: "app", name: "Pixel", platform: "android", version: "2.0.0" };
// A made-up release signing certificate fingerprint, in the assetlinks.json form.
const CERT = Array.from({ length: 32 }, (_, i) => (i * 7 + 3).toString(16).padStart(2, "0").toUpperCase()).join(":");
const ANDROID_ORIGIN = `android:apk-key-hash:${Buffer.from(CERT.replace(/:/g, ""), "hex").toString("base64url")}`;

/** A user with a device token from password sign-in, as the app has after its password fallback. */
async function appUser(s: ReturnType<typeof setup>, username = "alice", password = "correct horse") {
  s.addUser(username, password);
  const res = await s.req("POST", "/api/password", { body: { username, password, device: phone } });
  assert.equal(res.status, 200);
  return (await res.json()).token as string;
}

/** Adds a passkey through the native register routes, with the given origin. */
async function nativeRegister(s: ReturnType<typeof setup>, token: string, key: SoftPasskey, origin = ORIGIN) {
  const opts = await (await s.req("POST", "/api/passkey/native/register/options", { token, body: {} })).json();
  const res = await s.req("POST", "/api/passkey/native/register/verify", {
    token, body: { challenge_id: opts.challenge_id, credential: key.register(opts, origin), name: "Face ID" },
  });
  return res;
}

async function nativeSignIn(s: ReturnType<typeof setup>, key: SoftPasskey, o: { origin?: string; device?: unknown } = {}) {
  const opts = await (await s.req("POST", "/api/passkey/native/options", { body: {} })).json();
  return s.req("POST", "/api/passkey/native/verify", {
    body: { challenge_id: opts.challenge_id, credential: key.authenticate(opts, { origin: o.origin }), device: o.device ?? phone },
  });
}

test("androidOrigin turns the assetlinks fingerprint into the apk-key-hash origin", () => {
  assert.equal(androidOrigin(CERT), ANDROID_ORIGIN);
  const raw = createHash("sha256").update("cert").digest();
  const hex = [...raw].map((b) => b.toString(16).padStart(2, "0")).join(":");
  assert.equal(androidOrigin(hex), `android:apk-key-hash:${raw.toString("base64url")}`);
  assert.equal(androidOrigin("not-a-fingerprint"), undefined);
});

test("native options need no cookie, require user verification and return a challenge_id", async () => {
  const s = setup();
  const res = await s.req("POST", "/api/passkey/native/options", { body: {} });
  assert.equal(res.status, 200);
  const o = await res.json();
  assert.equal(typeof o.challenge_id, "string");
  assert.equal(o.rpId, "key.zuxi.me");
  assert.equal(o.userVerification, "required");
  assert.deepEqual(o.allowCredentials, []);
  assert.equal(res.headers.get("set-cookie"), null);
});

test("the app adds a passkey with its device token, then signs in with it (iOS origin)", async () => {
  const s = setup();
  const token = await appUser(s);
  const key = new SoftPasskey();
  const reg = await nativeRegister(s, token, key);
  assert.equal(reg.status, 200, await reg.clone().text());
  assert.deepEqual(await reg.json(), { id: key.id.toString("base64url"), name: "Face ID" });

  const res = await nativeSignIn(s, key);
  assert.equal(res.status, 200, await res.clone().text());
  const body = await res.json();
  assert.match(body.token, /^wdt_[A-Za-z0-9_-]{43}$/);
  assert.equal(body.username, "alice");
  assert.equal(body.secret, SECRET);
  assert.equal(body.feeds.playlist, `https://tv.zuxi.me/${SECRET}/playlist.m3u`);
  assert.equal((await s.req("POST", "/api/refresh", { token: body.token })).status, 200);
  const devices = s.store.listDevices(s.store.userByName("alice")!.id);
  assert.ok(devices.some((d) => d.id === body.device_id && d.platform === "ios" && d.kind === "app"));
  assert.ok(s.lines.some((l) => l.includes('"auth.ok"') && l.includes('"native_passkey"')));
});

test("a passkey made on key.zuxi.me in the browser works in the native app too", async () => {
  const s = setup();
  s.addUser("alice", "correct horse");
  const user = s.store.userByName("alice")!;
  const key = new SoftPasskey();
  // Register through the web routes, the way /account does.
  const { token: session } = s.store.addDevice(user.id, { kind: "web", platform: "web", name: "Browser", version: "" }, true);
  const jar = { cookie: `key_session=${session}`, origin: ORIGIN, "content-type": "application/json" };
  const optsRes = await s.app.request("/api/passkey/register/options", { method: "POST", headers: jar, body: "{}" });
  const chal = /watchy_chal=([^;]+)/.exec(optsRes.headers.get("set-cookie") ?? "")![1];
  const opts = await optsRes.json();
  const reg = await s.app.request("/api/passkey/register/verify", {
    method: "POST", headers: { ...jar, cookie: `${jar.cookie}; watchy_chal=${chal}` }, body: JSON.stringify({ credential: key.register(opts) }),
  });
  assert.equal(reg.status, 200);
  assert.equal((await nativeSignIn(s, key)).status, 200);
});

test("Android's apk-key-hash origin is accepted only when its certificate is configured", async () => {
  const off = setup();
  const t1 = await appUser(off);
  const k1 = new SoftPasskey();
  assert.equal((await nativeRegister(off, t1, k1, ANDROID_ORIGIN)).status, 400);
  assert.equal((await nativeRegister(off, t1, k1)).status, 200);
  assert.equal((await nativeSignIn(off, k1, { origin: ANDROID_ORIGIN, device: android })).status, 401);

  const on = setup({ ANDROID_PACKAGE: "me.zuxi.watchy", ANDROID_CERT_SHA256: CERT });
  const t2 = await appUser(on);
  const k2 = new SoftPasskey();
  assert.equal((await nativeRegister(on, t2, k2, ANDROID_ORIGIN)).status, 200);
  const res = await nativeSignIn(on, k2, { origin: ANDROID_ORIGIN, device: android });
  assert.equal(res.status, 200, await res.clone().text());
});

test("native sign-in rejects other origins, replays and unknown passkeys", async () => {
  const s = setup();
  const token = await appUser(s);
  const key = new SoftPasskey();
  assert.equal((await nativeRegister(s, token, key)).status, 200);

  assert.equal((await nativeSignIn(s, key, { origin: "https://evil.example" })).status, 401);

  const opts = await (await s.req("POST", "/api/passkey/native/options", { body: {} })).json();
  const body = { challenge_id: opts.challenge_id, credential: key.authenticate(opts), device: phone };
  assert.equal((await s.req("POST", "/api/passkey/native/verify", { body })).status, 200);
  const again = await s.req("POST", "/api/passkey/native/verify", { body: { ...body, credential: key.authenticate(opts) } });
  assert.equal(again.status, 401);
  assert.deepEqual(await again.json(), { error: "That took too long. Try again." });

  const stranger = await nativeSignIn(s, new SoftPasskey());
  assert.equal(stranger.status, 401);
  assert.deepEqual(await stranger.json(), { error: "That passkey isn't registered." });
});

test("a cloned passkey (counter not going up) is refused and logged", async () => {
  const s = setup();
  const token = await appUser(s);
  const key = new SoftPasskey();
  await nativeRegister(s, token, key);
  assert.equal((await nativeSignIn(s, key)).status, 200);
  const opts = await (await s.req("POST", "/api/passkey/native/options", { body: {} })).json();
  const res = await s.req("POST", "/api/passkey/native/verify", {
    body: { challenge_id: opts.challenge_id, credential: key.authenticate(opts, { counter: key.counter }), device: phone },
  });
  assert.equal(res.status, 401);
  assert.ok(s.lines.some((l) => l.includes("auth.passkey_clone")));
});

test("native verify needs an app device and a challenge_id", async () => {
  const s = setup();
  const key = new SoftPasskey();
  const opts = await (await s.req("POST", "/api/passkey/native/options", { body: {} })).json();
  const credential = key.authenticate(opts);
  const cases = [
    { challenge_id: opts.challenge_id, credential },
    { challenge_id: opts.challenge_id, credential, device: { kind: "tv", name: "TV", platform: "androidtv" } },
    { credential, device: phone },
    { challenge_id: opts.challenge_id, device: phone },
  ];
  for (const body of cases) assert.equal((await s.req("POST", "/api/passkey/native/verify", { body })).status, 400);
});

test("a sign-in challenge can't be used to register, and register needs the device token", async () => {
  const s = setup();
  const token = await appUser(s);
  const key = new SoftPasskey();
  assert.equal((await s.req("POST", "/api/passkey/native/register/options", { body: {} })).status, 401);
  assert.equal((await s.req("POST", "/api/passkey/native/register/options", { token: "wdt_nope", body: {} })).status, 401);

  const signIn = await (await s.req("POST", "/api/passkey/native/options", { body: {} })).json();
  const regOpts = await (await s.req("POST", "/api/passkey/native/register/options", { token, body: {} })).json();
  const res = await s.req("POST", "/api/passkey/native/register/verify", {
    token, body: { challenge_id: signIn.challenge_id, credential: key.register(regOpts) },
  });
  assert.equal(res.status, 400);

  // The challenge belongs to the user who asked for it.
  const other = await appUser(s, "bob", "battery staple");
  const res2 = await s.req("POST", "/api/passkey/native/register/verify", {
    token: other, body: { challenge_id: regOpts.challenge_id, credential: key.register(regOpts) },
  });
  assert.equal(res2.status, 400);
});

test("native register options exclude passkeys the user already has", async () => {
  const s = setup();
  const token = await appUser(s);
  const key = new SoftPasskey();
  await nativeRegister(s, token, key);
  const o = await (await s.req("POST", "/api/passkey/native/register/options", { token, body: {} })).json();
  assert.equal(o.authenticatorSelection.userVerification, "required");
  assert.equal(o.authenticatorSelection.residentKey, "required");
  assert.deepEqual(o.excludeCredentials.map((c: { id: string }) => c.id), [key.id.toString("base64url")]);
  assert.equal((await nativeRegister(s, token, key)).status, 400);
});

test("native verify failures count toward the passkey rate limit", async () => {
  const s = setup();
  for (let i = 0; i < 8; i++) assert.equal((await nativeSignIn(s, new SoftPasskey())).status, 401);
  assert.equal((await nativeSignIn(s, new SoftPasskey())).status, 429);
});
