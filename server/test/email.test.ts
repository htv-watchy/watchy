import { test } from "node:test";
import assert from "node:assert/strict";
import { runAdmin } from "../src/admin.ts";
import { createPasswords } from "../src/passwords.ts";
import { openStore } from "../src/store.ts";
import { loadConfig } from "../src/config.ts";
import { DatabaseSync } from "node:sqlite";
import { mkdtempSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { SoftPasskey } from "./authenticator.ts";
import { ORIGIN, sessionCookie, setup } from "./helpers.ts";
import type { Mail } from "../src/mail.ts";
import { createResendMailer } from "../src/mail.ts";

function mailSetup(env: Record<string, string> = {}) {
  const sent: Mail[] = [];
  const mailer = { enabled: true, send: async (m: Mail) => void sent.push(m) };
  const s = setup(env, { mailer });
  const codeOf = (to: string) => {
    const m = [...sent].reverse().find((x) => x.to === to);
    return m ? /\b(\d{6})\b/.exec(m.text)![1]! : undefined;
  };
  return { ...s, sent, codeOf };
}

type S = ReturnType<typeof mailSetup>;

/** A cookie jar for one browser. */
function browser(s: S) {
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

const start = (b: ReturnType<typeof browser>, purpose: string, email: string) => b.send("POST", "/api/email/start", { purpose, email });

test("an invited email signs up with the mailed code, then adds a passkey", async () => {
  const s = mailSetup();
  s.store.allowEmail("new@example.com", "admin");
  const b = browser(s);
  const r1 = await start(b, "signup", " New@Example.com ");
  assert.equal(r1.status, 200);
  const { flow, expires_in } = await r1.json();
  assert.equal(expires_in, 600);
  assert.equal(s.sent.length, 1);
  assert.match(s.sent[0]!.subject, /Your Watchy code: \d{6}/);
  const code = s.codeOf("new@example.com")!;

  const r2 = await b.send("POST", "/api/email/verify", { flow, code, username: "Newbie" });
  assert.equal(r2.status, 200, await r2.clone().text());
  assert.deepEqual(await r2.json(), { ok: true, username: "newbie" });
  const user = s.store.userByName("newbie")!;
  assert.equal(user.email, "new@example.com");
  assert.ok(user.email_verified_at);
  assert.ok(b.jar.get("key_session"));

  const opts = await (await b.send("POST", "/api/passkey/register/options", {})).json();
  const res = await b.send("POST", "/api/passkey/register/verify", { credential: new SoftPasskey().register(opts), name: "Phone" });
  assert.equal(res.status, 200);
  assert.equal(s.store.passkeysOf(user.id).length, 1);
  // The code works once.
  assert.equal((await b.send("POST", "/api/email/verify", { flow, code, username: "other" })).status, 400);
  // Never in the log.
  assert.ok(!s.lines.join("\n").includes(code));
});

test("sign-up looks the same for an email that isn't invited, but nothing is sent", async () => {
  const s = mailSetup();
  const b = browser(s);
  const r = await start(b, "signup", "stranger@example.com");
  assert.equal(r.status, 200);
  const { flow } = await r.json();
  assert.equal(s.sent.length, 0);
  const v = await b.send("POST", "/api/email/verify", { flow, code: "123456", username: "stranger" });
  assert.equal(v.status, 400);
  assert.equal(s.store.userByName("stranger"), undefined);
});

test("one account per email: an email that already has an account can't sign up again", async () => {
  const s = mailSetup();
  const u = s.addUser("alice");
  s.store.setEmail(u.id, "a@example.com");
  s.store.allowEmail("a@example.com", "admin");
  const r = await start(browser(s), "signup", "a@example.com");
  assert.equal(r.status, 200);
  assert.equal(s.sent.length, 0);
});

test("a taken username doesn't use up the code", async () => {
  const s = mailSetup();
  s.addUser("taken");
  s.store.allowEmail("x@example.com", "admin");
  const b = browser(s);
  const { flow } = await (await start(b, "signup", "x@example.com")).json();
  const code = s.codeOf("x@example.com")!;
  const r = await b.send("POST", "/api/email/verify", { flow, code, username: "taken" });
  assert.equal(r.status, 409);
  assert.equal((await b.send("POST", "/api/email/verify", { flow, code, username: "fresh" })).status, 200);
});

test("removing an email from the allowlist while the code is out stops the sign-up", async () => {
  const s = mailSetup();
  s.store.allowEmail("x@example.com", "admin");
  const b = browser(s);
  const { flow } = await (await start(b, "signup", "x@example.com")).json();
  s.store.disallowEmail("x@example.com");
  const r = await b.send("POST", "/api/email/verify", { flow, code: s.codeOf("x@example.com"), username: "x" });
  assert.equal(r.status, 400);
  assert.equal(s.store.userByName("x"), undefined);
});

test("a code dies after 5 wrong tries and after 10 minutes", async () => {
  const s = mailSetup();
  s.store.allowEmail("x@example.com", "admin");
  const b = browser(s);
  const { flow } = await (await start(b, "signup", "x@example.com")).json();
  const code = s.codeOf("x@example.com")!;
  const wrong = code === "000000" ? "111111" : "000000";
  for (let i = 0; i < 4; i++) {
    const r = await b.send("POST", "/api/email/verify", { flow, code: wrong, username: "x" });
    assert.match((await r.json()).error, /isn't right/);
  }
  assert.match((await (await b.send("POST", "/api/email/verify", { flow, code: wrong, username: "x" })).json()).error, /expired or was tried/);
  assert.equal((await b.send("POST", "/api/email/verify", { flow, code, username: "x" })).status, 400);

  s.clock.advance(60 * 60 * 1000);
  const f2 = (await (await start(b, "signup", "x@example.com")).json()).flow;
  const c2 = s.codeOf("x@example.com")!;
  s.clock.advance(10 * 60 * 1000 + 1);
  assert.equal((await b.send("POST", "/api/email/verify", { flow: f2, code: c2, username: "x" })).status, 400);
});

test("code sends are rate limited per address, per IP and per day", async () => {
  const s = mailSetup();
  s.store.allowEmail("x@example.com", "admin");
  const b = browser(s);
  for (let i = 0; i < 3; i++) assert.equal((await start(b, "signup", "x@example.com")).status, 200);
  assert.equal((await start(b, "signup", "x@example.com")).status, 429);
  // Per IP: 5 in 15 minutes, whatever the address.
  assert.equal((await start(b, "signup", "y@example.com")).status, 200);
  assert.equal((await start(b, "signup", "z@example.com")).status, 200);
  assert.equal((await start(b, "signup", "w@example.com")).status, 429);

  // The daily cap: 50 emails across everyone.
  const t = mailSetup();
  for (let i = 0; i < 60; i++) t.store.allowEmail(`u${i}@example.com`, "admin");
  const tb = browser(t);
  let ok = 0, failed = 0;
  for (let i = 0; i < 60; i++) {
    t.setPeer(`198.51.100.${i}`);
    const r = await start(tb, "signup", `u${i}@example.com`);
    if (r.status === 200) ok++;
    else if (r.status === 502) failed++;
  }
  assert.equal(t.sent.length, 50);
  assert.equal(ok, 50);
  assert.equal(failed, 10);
});

test("wrong codes are rate limited per IP", async () => {
  const s = mailSetup();
  const b = browser(s);
  const flows: string[] = [];
  for (let i = 0; i < 3; i++) flows.push((await (await start(b, "recover", `n${i}@example.com`)).json()).flow);
  let n = 0;
  for (let i = 0; i < 12; i++) {
    const r = await b.send("POST", "/api/email/verify", { flow: flows[i % 3], code: "000001" });
    if (r.status === 429) break;
    n++;
  }
  assert.equal(n, 10);
});

test("an existing account adds and verifies an email from /account", async () => {
  const s = mailSetup();
  s.addUser("marcus", "correct horse");
  const b = browser(s);
  assert.equal((await b.send("POST", "/api/password", { username: "marcus", password: "correct horse" })).status, 200);
  const page = await (await b.send("GET", "/account")).text();
  assert.match(page, /id="email-prompt"/);
  assert.match(page, />Add email</);

  const { flow } = await (await start(b, "verify", "marcus@example.com")).json();
  assert.equal(s.sent.length, 1);
  const r = await b.send("POST", "/api/email/verify", { flow, code: s.codeOf("marcus@example.com") });
  assert.deepEqual(await r.json(), { ok: true, email: "marcus@example.com" });
  assert.equal(s.store.userByName("marcus")!.email, "marcus@example.com");
  const after = await (await b.send("GET", "/account")).text();
  assert.doesNotMatch(after, /id="email-prompt"/);
  assert.match(after, /marcus@example.com/);

  // No allowlist needed for this, but the email can't be on another account.
  s.addUser("bob", "correct horse");
  const bob = browser(s);
  await bob.send("POST", "/api/password", { username: "bob", password: "correct horse" });
  assert.equal((await start(bob, "verify", "marcus@example.com")).status, 409);
  // And it needs a session.
  assert.equal((await start(browser(s), "verify", "x@example.com")).status, 401);
});

test("someone else's code can't verify an email on my account", async () => {
  const s = mailSetup();
  s.addUser("a", "correct horse");
  s.addUser("b", "correct horse");
  const a = browser(s), bb = browser(s);
  await a.send("POST", "/api/password", { username: "a", password: "correct horse" });
  await bb.send("POST", "/api/password", { username: "b", password: "correct horse" });
  const { flow } = await (await start(a, "verify", "a@example.com")).json();
  assert.equal((await bb.send("POST", "/api/email/verify", { flow, code: s.codeOf("a@example.com") })).status, 400);
  assert.equal(s.store.userByName("b")!.email, null);
});

test("recovery: a code to the verified email signs in, and a new passkey can be added", async () => {
  const s = mailSetup();
  const u = s.addUser("alice");
  s.store.setEmail(u.id, "alice@example.com");
  const b = browser(s);
  const { flow } = await (await start(b, "recover", "ALICE@example.com")).json();
  assert.match(s.sent[0]!.text, /add a new passkey/);
  const r = await b.send("POST", "/api/email/verify", { flow, code: s.codeOf("alice@example.com") });
  assert.deepEqual(await r.json(), { ok: true, username: "alice" });
  const opts = await (await b.send("POST", "/api/passkey/register/options", {})).json();
  assert.equal((await b.send("POST", "/api/passkey/register/verify", { credential: new SoftPasskey().register(opts) })).status, 200);
  assert.ok(s.lines.some((l) => l.includes('"method":"email_recovery"')));

  // Unknown address: same answer, nothing sent.
  const r2 = await start(browser(s), "recover", "nobody@example.com");
  assert.equal(r2.status, 200);
  assert.equal(s.sent.length, 1);
});

test("email routes need our Origin, and answer 503 when mail isn't set up", async () => {
  const s = setup();
  const res = await s.req("POST", "/api/email/start", { body: { purpose: "recover", email: "a@example.com" } });
  assert.equal(res.status, 403);
  const off = await s.req("POST", "/api/email/start", { body: { purpose: "recover", email: "a@example.com" }, origin: ORIGIN });
  assert.equal(off.status, 503);
  assert.match((await off.json()).error, /isn't set up/);
});

test("the admin manages the allowlist; other accounts can't", async () => {
  const s = mailSetup();
  const admin = s.addUser("marcus", "correct horse");
  s.store.setAdmin(admin.id, true);
  s.addUser("bob", "correct horse");
  const a = browser(s), bob = browser(s);
  await a.send("POST", "/api/password", { username: "marcus", password: "correct horse" });
  await bob.send("POST", "/api/password", { username: "bob", password: "correct horse" });

  assert.equal((await bob.send("GET", "/api/admin/allowlist")).status, 403);
  assert.equal((await bob.send("POST", "/api/admin/allowlist", { email: "x@example.com" })).status, 403);
  assert.equal((await bob.send("GET", "/admin")).status, 403);
  assert.equal((await browser(s).send("GET", "/admin")).status, 302);

  const page = await (await a.send("GET", "/admin")).text();
  assert.match(page, /Who can sign up/);
  assert.match(await (await a.send("GET", "/account")).text(), /href="\/admin"/);
  assert.doesNotMatch(await (await bob.send("GET", "/account")).text(), /href="\/admin"/);

  const add = await a.send("POST", "/api/admin/allowlist", { email: "Friend@Example.com", invite: true });
  assert.equal(add.status, 201);
  assert.deepEqual(await add.json(), { email: "friend@example.com", added: true, invited: true });
  assert.equal(s.sent[0]!.to, "friend@example.com");
  assert.match(s.sent[0]!.text, /https:\/\/key\.zuxi\.me\/signup\?email=friend%40example\.com/);
  assert.equal((await a.send("POST", "/api/admin/allowlist", { email: "friend@example.com" })).status, 200);
  assert.equal((await a.send("POST", "/api/admin/allowlist", { email: "nope" })).status, 400);

  const list = await (await a.send("GET", "/api/admin/allowlist")).json();
  assert.deepEqual(list.map((x: { email: string; username: string | null }) => [x.email, x.username]), [["friend@example.com", null]]);

  // Cross-site requests are refused even with the admin cookie.
  const cookie = a.jar.get("key_session")!;
  const cross = await s.app.request("/api/admin/allowlist", {
    method: "POST", headers: { cookie: `key_session=${cookie}`, origin: "https://evil.example", "content-type": "application/json" },
    body: JSON.stringify({ email: "evil@example.com" }),
  });
  assert.equal(cross.status, 403);

  assert.equal((await a.send("DELETE", "/api/admin/allowlist/friend%40example.com")).status, 204);
  assert.equal((await a.send("DELETE", "/api/admin/allowlist/friend%40example.com")).status, 404);
  assert.equal(s.store.isAllowed("friend@example.com"), false);
});

test("pages: /signup, /recover and the links on /login", async () => {
  const s = mailSetup();
  const login = await (await s.req("GET", "/login")).text();
  assert.match(login, /href="\/signup"/);
  assert.match(login, /href="\/recover"/);
  const su = await s.req("GET", "/signup?email=a%40b.co&next=%2Flink");
  assert.equal(su.status, 200);
  const html = await su.text();
  assert.match(html, /data-page="signup"/);
  assert.match(html, /data-next="\/link"/);
  assert.match(html, /value="a@b.co"/);
  assert.match(html, /autocomplete="one-time-code"/);
  assert.match(html, /id="username"/);
  const rc = await (await s.req("GET", "/recover")).text();
  assert.match(rc, /data-page="recover"/);
  assert.doesNotMatch(rc, /id="username"/);
  // A signed-in browser skips sign-up.
  s.addUser("alice", "correct horse");
  const cookie = sessionCookie(await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse" }, origin: ORIGIN }))!;
  assert.equal((await s.req("GET", "/signup", { cookie })).status, 302);
});

test("admin CLI: make-admin, allow, disallow, allowlist", async () => {
  const store = openStore(":memory:");
  const config = loadConfig({ HTV_SECRET: "x", STATS_DB: ":memory:" });
  const out: string[] = [];
  const io = { out: (l: string) => void out.push(l), err: (l: string) => void out.push("ERR " + l), readPassword: async () => "", readFile: () => "" };
  const run = (...a: string[]) => runAdmin(a, store, config, createPasswords(4), io);
  store.addUser("marcus");
  assert.equal(await run("make-admin", "marcus"), 0);
  assert.equal(store.userByName("marcus")!.is_admin, 1);
  assert.equal(await run("allow", "Friend@Example.com"), 0);
  assert.equal(store.isAllowed("friend@example.com"), true);
  assert.equal(await run("allowlist"), 0);
  assert.match(out.at(-1)!, /friend@example.com\tnot signed up/);
  assert.equal(await run("disallow", "friend@example.com"), 0);
  assert.equal(await run("disallow", "friend@example.com"), 1);
  assert.equal(await run("allow", "not-an-email"), 1);
  await run("list");
  assert.match(out.at(-1)!, /no email.*\tadmin/);
});

test("an existing key.db from before this change gains the email columns and keeps its users", () => {
  const dir = mkdtempSync(join(tmpdir(), "key-"));
  const path = join(dir, "key.db");
  const old = new DatabaseSync(path);
  old.exec(`CREATE TABLE users (id TEXT PRIMARY KEY, username TEXT NOT NULL UNIQUE, password_hash TEXT NOT NULL DEFAULT '',
    webauthn_handle TEXT NOT NULL UNIQUE, created_at INTEGER NOT NULL, disabled_at INTEGER);
    INSERT INTO users VALUES ('usr_1', 'marcus', '', 'h', 1, NULL);`);
  old.close();
  const store = openStore(path);
  const u = store.userByName("marcus")!;
  assert.equal(u.email, null);
  assert.equal(u.is_admin, 0);
  store.setEmail(u.id, "m@example.com");
  const other = store.addUser("other");
  assert.throws(() => store.setEmail(other.id, "m@example.com"));
  store.close();
  openStore(path).close(); // opening again is a no-op
});

test("the Resend mailer posts to the API with the key and the from address", async () => {
  const calls: { url: string; init: RequestInit }[] = [];
  const fake = (async (url: string, init: RequestInit) => {
    calls.push({ url, init });
    return new Response("{}", { status: 200 });
  }) as unknown as typeof fetch;
  const m = createResendMailer("re_test", "Watchy <noreply@notifications.zuxi.me>", fake);
  assert.equal(m.enabled, true);
  await m.send({ to: "a@example.com", subject: "s", text: "t", html: "<p>t</p>" });
  assert.equal(calls[0]!.url, "https://api.resend.com/emails");
  assert.equal((calls[0]!.init.headers as Record<string, string>).authorization, "Bearer re_test");
  const body = JSON.parse(calls[0]!.init.body as string);
  assert.equal(body.from, "Watchy <noreply@notifications.zuxi.me>");
  assert.deepEqual(body.to, ["a@example.com"]);
  const bad = createResendMailer("re_test", "x", (async () => new Response("no", { status: 422 })) as unknown as typeof fetch);
  await assert.rejects(bad.send({ to: "a", subject: "", text: "", html: "" }), /422/);
  assert.equal(createResendMailer("", "x").enabled, false);
});
