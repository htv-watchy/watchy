// Moving accounts from key.zuxi.me to watchy.zuxi.me: both hosts, both RP IDs, the page
// redirects and the JSON the website's pages use. docs/pi-auth-service.md → Moving to watchy.zuxi.me.

import { test } from "node:test";
import assert from "node:assert/strict";
import bcrypt from "bcryptjs";
import { createApp } from "../src/app.ts";
import { loadConfig } from "../src/config.ts";
import { createPasswords } from "../src/passwords.ts";
import { openStore } from "../src/store.ts";
import { SoftPasskey } from "./authenticator.ts";
import { SECRET, appDevice } from "./helpers.ts";

const NEW = "https://watchy.zuxi.me";
const OLD = "https://key.zuxi.me";
const MOVED = { PUBLIC_ORIGIN: NEW, RP_ID: "watchy.zuxi.me", LEGACY_ORIGIN: OLD };

/** One store, served first with the old config (before the move) and then with the new one. */
function world() {
  const store = openStore(":memory:");
  const passwords = createPasswords(4);
  const make = (env: Record<string, string>) =>
    createApp({ config: loadConfig({ HTV_SECRET: SECRET, STATS_DB: ":memory:", ...env }), store, passwords, peer: () => "203.0.113.7" });
  return { store, before: make({}), after: make(MOVED), addUser: (u: string, pw: string) => store.addUser(u, bcrypt.hashSync(pw, 4)) };
}

type App = ReturnType<typeof createApp>;

/** A browser on one origin, with a cookie jar. */
function browser(app: App, origin: string) {
  const jar = new Map<string, string>();
  const send = async (method: string, path: string, body?: unknown) => {
    const headers: Record<string, string> = { origin };
    if (body !== undefined) headers["content-type"] = "application/json";
    if (jar.size) headers.cookie = [...jar].map(([k, v]) => `${k}=${v}`).join("; ");
    const res = await app.request(origin + path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
    for (const line of res.headers.getSetCookie()) {
      const [pair] = line.split(";");
      const [k, v] = pair!.split("=");
      if (!v || /Max-Age=0/i.test(line)) jar.delete(k!);
      else jar.set(k!, v);
    }
    return res;
  };
  return { send, jar };
}

async function signIn(b: ReturnType<typeof browser>) {
  assert.equal((await b.send("POST", "/api/password", { username: "marcus", password: "correct horse" })).status, 200);
}

async function register(b: ReturnType<typeof browser>, key: SoftPasskey) {
  const opts = await (await b.send("POST", "/api/passkey/register/options", {})).json();
  assert.equal(opts.rp.id, key.rpId);
  const res = await b.send("POST", "/api/passkey/register/verify", { credential: key.register(opts), name: "Key" });
  assert.equal(res.status, 200, await res.clone().text());
}

async function passkeySignIn(b: ReturnType<typeof browser>, key: SoftPasskey, legacy: boolean) {
  const opts = await (await b.send("POST", "/api/passkey/options", legacy ? { legacy: true } : {})).json();
  assert.equal(opts.rpId, key.rpId);
  return b.send("POST", "/api/passkey/verify", { credential: key.authenticate(opts) });
}

test("an old key.zuxi.me passkey signs in on watchy.zuxi.me, then the person adds a new one", async () => {
  const w = world();
  w.addUser("marcus", "correct horse");

  // Before the move: a passkey made on key.zuxi.me.
  const old = new SoftPasskey("key.zuxi.me", OLD);
  const b0 = browser(w.before, OLD);
  await signIn(b0);
  await register(b0, old);

  // After: on watchy.zuxi.me, the old passkey through Related Origin Requests (origin watchy.zuxi.me, RP ID key.zuxi.me).
  old.origin = NEW;
  const b1 = browser(w.after, NEW);
  const res = await passkeySignIn(b1, old, true);
  assert.equal(res.status, 200, await res.clone().text());
  assert.equal((await res.json()).passkey_upgrade, true);
  assert.equal((await (await b1.send("GET", "/api/me")).json()).passkey_upgrade, true);
  const list = await (await b1.send("GET", "/api/passkeys")).json();
  assert.deepEqual(list.map((p: { legacy: boolean }) => p.legacy), [true]);

  // The one-tap re-add makes a passkey for watchy.zuxi.me.
  const fresh = new SoftPasskey("watchy.zuxi.me", NEW);
  await register(b1, fresh);
  assert.equal((await (await b1.send("GET", "/api/me")).json()).passkey_upgrade, false);
  const after = await (await b1.send("GET", "/api/passkeys")).json();
  assert.deepEqual(after.map((p: { legacy: boolean }) => p.legacy), [true, false]);

  // The new one signs in with the default options on a fresh browser.
  const b2 = browser(w.after, NEW);
  const res2 = await passkeySignIn(b2, fresh, false);
  assert.equal(res2.status, 200);
  assert.equal((await res2.json()).passkey_upgrade, false);
});

test("before the move nothing changes: one host, passkeys aren't legacy", async () => {
  const w = world();
  w.addUser("marcus", "correct horse");
  const b = browser(w.before, OLD);
  await signIn(b);
  await register(b, new SoftPasskey("key.zuxi.me", OLD));
  const list = await (await b.send("GET", "/api/passkeys")).json();
  assert.equal(list[0].legacy, false);
  assert.equal((await (await b.send("GET", "/api/me")).json()).passkey_upgrade, false);
  assert.equal((await w.before.request(OLD + "/login")).status, 200);
  assert.equal((await w.before.request(OLD + "/.well-known/webauthn")).status, 404);
});

test("key.zuxi.me pages answer 301 to watchy.zuxi.me with the same path and query", async () => {
  const { after } = world();
  for (const path of ["/", "/login?next=%2Faccount", "/authorize?redirect_uri=watchy%3A%2F%2Fauth%2Fcallback&state=x", "/link?code=WXYZ2345", "/link/tv?code=WXYZ2345", "/account", "/admin", "/signup", "/recover", "/setup?t=abc"]) {
    const res = await after.request(OLD + path);
    assert.equal(res.status, 301, path);
    assert.equal(res.headers.get("location"), NEW + path);
  }
  // Not pages: served on key.zuxi.me as before.
  assert.equal((await after.request(OLD + "/api/health")).status, 200);
  assert.equal((await after.request(OLD + "/auth/health")).status, 200);
  assert.equal((await after.request(OLD + "/assets/key.css")).status, 200);
  // The new host serves its pages (the backend's own, a fallback behind the website).
  assert.equal((await after.request(NEW + "/login")).status, 200);
});

test("the old API keeps working on key.zuxi.me for installed apps", async () => {
  const w = world();
  w.addUser("marcus", "correct horse");
  const res = await w.after.request(OLD + "/api/password", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ username: "marcus", password: "correct horse", device: appDevice }),
  });
  assert.equal(res.status, 200);
  const { token } = await res.json();
  // The same device token works on both hosts: one store.
  for (const origin of [OLD, NEW]) {
    const r = await w.after.request(origin + "/api/refresh", { method: "POST", headers: { authorization: `Bearer ${token}` } });
    assert.equal(r.status, 200, origin);
  }
  const v1 = await w.after.request(OLD + "/auth/key", {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ username: "marcus", password: "correct horse" }),
  });
  assert.equal(v1.status, 200);
});

test("/.well-known/webauthn lists watchy.zuxi.me; app link files are on both hosts", async () => {
  const store = openStore(":memory:");
  const app = createApp({
    config: loadConfig({ HTV_SECRET: SECRET, STATS_DB: ":memory:", ...MOVED, APPLE_APP_IDS: "Q6VDNMF2TC.tech.fenna.watchy", ANDROID_PACKAGE: "tech.fenna.watchy", ANDROID_CERT_SHA256: "AB".repeat(32).match(/../g)!.join(":") }),
    store, passwords: createPasswords(4),
  });
  for (const origin of [OLD, NEW]) {
    const ror = await app.request(origin + "/.well-known/webauthn");
    assert.equal(ror.status, 200);
    assert.match(ror.headers.get("content-type") ?? "", /application\/json/);
    assert.deepEqual((await ror.json()).origins, [NEW, OLD]);
    const aasa = await (await app.request(origin + "/.well-known/apple-app-site-association")).json();
    assert.deepEqual(aasa.webcredentials.apps, ["Q6VDNMF2TC.tech.fenna.watchy"]);
    const links = await (await app.request(origin + "/.well-known/assetlinks.json")).json();
    assert.equal(links[0].target.package_name, "tech.fenna.watchy");
  }
});

test("native passkey options: watchy.zuxi.me by default, key.zuxi.me on request and on the old host", async () => {
  const { after } = world();
  const rp = async (origin: string, body?: unknown) =>
    (await (await after.request(origin + "/api/passkey/native/options", {
      method: "POST", headers: { "content-type": "application/json" }, body: body === undefined ? undefined : JSON.stringify(body),
    })).json()).rpId;
  assert.equal(await rp(NEW), "watchy.zuxi.me");
  assert.equal(await rp(NEW, {}), "watchy.zuxi.me");
  assert.equal(await rp(NEW, { legacy: true }), "key.zuxi.me");
  assert.equal(await rp(OLD), "key.zuxi.me");
});

test("an old native passkey signs in through the app's fallback and reports passkey_upgrade", async () => {
  const w = world();
  const user = w.addUser("marcus", "correct horse");
  // Made by an old app build on key.zuxi.me.
  const old = new SoftPasskey("key.zuxi.me", OLD);
  const b0 = browser(w.before, OLD);
  await signIn(b0);
  await register(b0, old);
  assert.ok(user);

  const opts = await (await w.after.request(NEW + "/api/passkey/native/options", {
    method: "POST", headers: { "content-type": "application/json" }, body: JSON.stringify({ legacy: true }),
  })).json();
  const res = await w.after.request(NEW + "/api/passkey/native/verify", {
    method: "POST", headers: { "content-type": "application/json" },
    body: JSON.stringify({ challenge_id: opts.challenge_id, credential: old.authenticate(opts), device: { ...appDevice, platform: "ios", name: "iPhone" } }),
  });
  assert.equal(res.status, 200, await res.clone().text());
  const body = await res.json();
  assert.equal(body.passkey_upgrade, true);

  // The re-add from the app: watchy.zuxi.me.
  const reg = await (await w.after.request(NEW + "/api/passkey/native/register/options", {
    method: "POST", headers: { authorization: `Bearer ${body.token}` },
  })).json();
  assert.equal(reg.rp.id, "watchy.zuxi.me");
});

test("cookie routes on watchy.zuxi.me want Origin watchy.zuxi.me", async () => {
  const w = world();
  w.addUser("marcus", "correct horse");
  const b = browser(w.after, NEW);
  await signIn(b);
  const cookie = `key_session=${b.jar.get("key_session")}`;
  const res = await w.after.request(NEW + "/api/passkey/register/options", { method: "POST", headers: { cookie, origin: OLD } });
  assert.equal(res.status, 403);
});

test("the website's pages: /api/me, /api/authorize and /api/setup", async () => {
  const w = world();
  w.addUser("marcus", "correct horse");
  const b = browser(w.after, NEW);
  assert.equal((await b.send("GET", "/api/me")).status, 401);

  const q = new URLSearchParams({
    redirect_uri: "watchy://auth/callback", state: "st", code_challenge: "A".repeat(43), code_challenge_method: "S256",
    platform: "macos", device_name: "Marcus's MacBook",
  });
  const look = await (await b.send("GET", "/api/authorize?" + q)).json();
  assert.equal(look.signed_in, false);
  assert.equal(look.device_name, "Marcus's MacBook");
  assert.equal(look.client_label, "macOS · Watchy app");

  const bad = await b.send("GET", "/api/authorize?" + new URLSearchParams({ ...Object.fromEntries(q), code_challenge_method: "plain" }));
  assert.equal(bad.status, 400);
  assert.equal((await bad.json()).redirect, "watchy://auth/callback?error=invalid_request&state=st");

  assert.equal((await b.send("POST", "/api/authorize", { ...Object.fromEntries(q), action: "continue" })).status, 401);
  await signIn(b);
  const me = await (await b.send("GET", "/api/me")).json();
  assert.deepEqual(me, { username: "marcus", email: null, has_password: true, is_admin: false, passkey_upgrade: false, display_name: null, avatar: { kind: "letter" } });

  const cancel = await (await b.send("POST", "/api/authorize", { ...Object.fromEntries(q), action: "cancel" })).json();
  assert.equal(cancel.redirect, "watchy://auth/callback?error=access_denied&state=st");
  const ok = await (await b.send("POST", "/api/authorize", { ...Object.fromEntries(q), action: "continue" })).json();
  assert.match(ok.redirect, /^watchy:\/\/auth\/callback\?code=[^&]+&state=st$/);

  // Setup link: looking doesn't use it; posting does, once.
  const user = w.store.userByName("marcus")!;
  const t = w.store.addSetupToken(user.id);
  const fresh = browser(w.after, NEW);
  assert.deepEqual(await (await fresh.send("GET", "/api/setup?t=" + encodeURIComponent(t))).json(), { username: "marcus" });
  assert.equal((await fresh.send("POST", "/api/setup", { t })).status, 200);
  assert.ok(fresh.jar.get("key_session"));
  assert.equal((await fresh.send("POST", "/api/setup", { t })).status, 400);
});
