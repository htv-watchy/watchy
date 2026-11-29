import { test } from "node:test";
import assert from "node:assert/strict";
import { SoftPasskey } from "./authenticator.ts";
import { ORIGIN, sessionCookie, setup } from "./helpers.ts";

/** Cookie jar for one browser: keeps key_session and watchy_chal. */
function browser(s: ReturnType<typeof setup>) {
  const jar = new Map<string, string>();
  const send = async (method: string, path: string, body?: unknown) => {
    const headers: Record<string, string> = { origin: ORIGIN };
    if (body !== undefined) headers["content-type"] = "application/json";
    if (jar.size) headers.cookie = [...jar].map(([k, v]) => `${k}=${v}`).join("; ");
    const res = await s.app.request(path, { method, headers, body: body === undefined ? undefined : JSON.stringify(body) });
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

async function signedIn(s: ReturnType<typeof setup>, username = "alice", password: string | null = "correct horse") {
  if (!s.store.userByName(username)) s.addUser(username, password ?? undefined);
  const b = browser(s);
  if (password) assert.equal((await b.send("POST", "/api/password", { username, password })).status, 200);
  else {
    const user = s.store.userByName(username)!;
    const { token } = s.store.addDevice(user.id, { kind: "web", platform: "web", name: "Browser", version: "" }, true);
    b.jar.set("key_session", token);
  }
  return b;
}

async function addPasskey(b: ReturnType<typeof browser>, key = new SoftPasskey()) {
  const opts = await (await b.send("POST", "/api/passkey/register/options", {})).json();
  const res = await b.send("POST", "/api/passkey/register/verify", { credential: key.register(opts), name: "Test key" });
  assert.equal(res.status, 200, await res.clone().text());
  return { key, body: await res.json() };
}

test("register options follow the contract", async () => {
  const s = setup();
  const b = await signedIn(s);
  const res = await b.send("POST", "/api/passkey/register/options", {});
  assert.equal(res.status, 200);
  const o = await res.json();
  assert.deepEqual(o.rp, { id: "key.zuxi.me", name: "Watchy" });
  assert.equal(o.user.name, "alice");
  assert.equal(o.user.displayName, "alice");
  assert.notEqual(o.user.id, "alice");
  assert.equal(Buffer.from(o.user.id, "base64url").length, 16);
  assert.deepEqual(o.pubKeyCredParams.map((p: { alg: number }) => p.alg), [-7, -257]);
  assert.equal(o.authenticatorSelection.residentKey, "required");
  assert.equal(o.authenticatorSelection.userVerification, "preferred");
  assert.equal(o.attestation, "none");
  assert.equal(o.timeout, 60000);
  assert.deepEqual(o.excludeCredentials, []);
  assert.match(res.headers.get("set-cookie") ?? "", /watchy_chal=.*HttpOnly/i);
});

test("a passkey can be added, then used to sign in on a fresh browser", async () => {
  const s = setup();
  const b = await signedIn(s);
  const { key, body } = await addPasskey(b);
  assert.deepEqual(body, { id: key.id.toString("base64url"), name: "Test key" });
  const list = await (await b.send("GET", "/api/passkeys")).json();
  assert.equal(list.length, 1);
  assert.deepEqual(Object.keys(list[0]).sort(), ["created_at", "id", "last_used_at", "legacy", "name"]);

  const fresh = browser(s);
  const optsRes = await fresh.send("POST", "/api/passkey/options", {});
  const opts = await optsRes.json();
  assert.equal(opts.rpId, "key.zuxi.me");
  assert.deepEqual(opts.allowCredentials, []);
  assert.equal(opts.userVerification, "preferred");
  assert.equal(opts.timeout, 60000);
  const credential = key.authenticate(opts);
  const res = await fresh.send("POST", "/api/passkey/verify", { credential });
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: true, username: "alice", passkey_upgrade: false });
  assert.ok(sessionCookie(res));
  assert.ok(fresh.jar.has("key_session"));
  assert.equal((await fresh.send("GET", "/api/devices")).status, 200);
  assert.ok(s.store.passkeyById(key.id.toString("base64url"))!.last_used_at);

  // The challenge is single use: replaying the same response fails.
  const replay = await fresh.send("POST", "/api/passkey/verify", { credential });
  assert.equal(replay.status, 401);
});

test("an unknown passkey, a wrong origin and an old counter are refused", async () => {
  const s = setup();
  const b = await signedIn(s);
  const { key } = await addPasskey(b);

  const other = browser(s);
  let opts = await (await other.send("POST", "/api/passkey/options", {})).json();
  let res = await other.send("POST", "/api/passkey/verify", { credential: new SoftPasskey().authenticate(opts) });
  assert.equal(res.status, 401);
  assert.deepEqual(await res.json(), { error: "That passkey isn't registered." });

  opts = await (await other.send("POST", "/api/passkey/options", {})).json();
  res = await other.send("POST", "/api/passkey/verify", { credential: key.authenticate(opts, { origin: "https://evil.example" }) });
  assert.equal(res.status, 401);

  opts = await (await other.send("POST", "/api/passkey/options", {})).json();
  assert.equal((await other.send("POST", "/api/passkey/verify", { credential: key.authenticate(opts, { counter: 10 }) })).status, 200);
  opts = await (await other.send("POST", "/api/passkey/options", {})).json();
  res = await other.send("POST", "/api/passkey/verify", { credential: key.authenticate(opts, { counter: 10 }) });
  assert.equal(res.status, 401);
  assert.ok(s.lines.some((l) => JSON.parse(l).event === "auth.passkey_clone"));
});

test("passkey routes need our Origin, and management needs a session", async () => {
  const s = setup();
  assert.equal((await s.req("POST", "/api/passkey/options", { body: {} })).status, 403);
  assert.equal((await s.req("POST", "/api/passkey/verify", { body: {} })).status, 403);
  assert.equal((await s.req("POST", "/api/passkey/register/options", { body: {}, origin: ORIGIN })).status, 401);
  assert.equal((await s.req("GET", "/api/passkeys")).status, 401);
});

test("passkeys can be renamed and removed, but not the last one of an account without a password", async () => {
  const s = setup();
  const b = await signedIn(s, "pk", null);
  const { body } = await addPasskey(b);
  const patch = await b.send("PATCH", `/api/passkeys/${body.id}`, { name: "  iPhone  " });
  assert.deepEqual(await patch.json(), { id: body.id, name: "iPhone" });
  const del = await b.send("DELETE", `/api/passkeys/${body.id}`);
  assert.equal(del.status, 400);
  assert.deepEqual(await del.json(), { error: "Add a password or another passkey first." });
  const second = await addPasskey(b);
  assert.equal((await b.send("DELETE", `/api/passkeys/${body.id}`)).status, 204);
  assert.equal((await b.send("DELETE", `/api/passkeys/${second.body.id}`)).status, 400);
  // Someone else's passkey is a 404.
  const other = await signedIn(s, "bob");
  assert.equal((await other.send("DELETE", `/api/passkeys/${second.body.id}`)).status, 404);
});

test("password change checks the current password and the new length", async () => {
  const s = setup();
  const b = await signedIn(s);
  let res = await b.send("POST", "/api/password/change", { current: "wrong", new: "a new password" });
  assert.equal(res.status, 401);
  res = await b.send("POST", "/api/password/change", { current: "correct horse", new: "short" });
  assert.equal(res.status, 400);
  assert.deepEqual(await res.json(), { error: "Use at least 10 characters." });
  res = await b.send("POST", "/api/password/change", { current: "correct horse", new: "a new password" });
  assert.deepEqual(await res.json(), { ok: true });
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "alice", password: "a new password" } })).status, 200);
});

test("a passkey-only account can set a first password without a current one", async () => {
  const s = setup();
  const b = await signedIn(s, "pk", null);
  const res = await b.send("POST", "/api/password/change", { new: "first password" });
  assert.equal(res.status, 200);
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "pk", password: "first password" } })).status, 200);
});
