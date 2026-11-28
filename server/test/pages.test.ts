import { test } from "node:test";
import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { createHash, randomBytes } from "node:crypto";
import { OUT, build } from "../scripts/build-assets.ts";
import { safeNext } from "../src/routes/pages.ts";
import { ORIGIN, sessionCookie, setup } from "./helpers.ts";

async function session(s: ReturnType<typeof setup>, username = "alice") {
  if (!s.store.userByName(username)) s.addUser(username, "correct horse");
  const res = await s.req("POST", "/api/password", { body: { username, password: "correct horse" }, origin: ORIGIN });
  return sessionCookie(res)!;
}

const pkce = () => {
  const verifier = randomBytes(32).toString("base64url");
  return { verifier, challenge: createHash("sha256").update(verifier).digest("base64url") };
};

const authorizeQuery = (o: Record<string, string> = {}) =>
  new URLSearchParams({
    redirect_uri: "watchy://auth/callback", code_challenge: pkce().challenge, code_challenge_method: "S256",
    state: "st4te", device_name: "Marcus's MacBook", platform: "macos", ...o,
  }).toString();

test("/login is the Split sign-in", async () => {
  const s = setup();
  const res = await s.req("GET", "/login?next=%2Flink");
  assert.equal(res.status, 200);
  const html = await res.text();
  assert.match(html, /Sign in with a passkey/);
  assert.match(html, /class="divider"[^>]*>or</);
  assert.match(html, /autocomplete="username webauthn"/);
  assert.match(html, /role="alert"/);
  assert.match(html, />Sign in<\/button>/);
  assert.match(html, /Add a passkey for faster sign-in/);
  assert.match(html, /data-next="\/link"/);
  assert.ok(html.indexOf("Sign in with a passkey") < html.indexOf('id="password-form"'));
  const csp = res.headers.get("content-security-policy") ?? "";
  assert.match(csp, /script-src 'self'/);
  assert.match(csp, /frame-ancestors 'none'/);
  assert.equal(res.headers.get("cache-control"), "no-store");
});

test("/login sends a signed-in browser on, and only to our own paths", async () => {
  const s = setup();
  const cookie = await session(s);
  const res = await s.req("GET", "/login?next=%2Flink%3Fcode%3DABCD", { cookie });
  assert.equal(res.status, 302);
  assert.equal(res.headers.get("location"), "/link?code=ABCD");
  assert.equal(safeNext("//evil.example"), "/account");
  assert.equal(safeNext("https://evil.example"), "/account");
  assert.equal(safeNext("/\\evil.example"), "/account");
  assert.equal(safeNext("/account"), "/account");
});

test("/authorize refuses a redirect_uri off the allowlist without redirecting", async () => {
  const s = setup();
  for (const uri of ["https://evil.example/auth/callback", "watchy://auth/other", "http://localhost:8000/callback", "http://127.0.0.1:99999/callback", "https://watchy.zuxi.me/auth/callback/x"]) {
    const res = await s.req("GET", `/authorize?${authorizeQuery({ redirect_uri: uri })}`);
    assert.equal(res.status, 400, uri);
    assert.equal(res.headers.get("location"), null);
    assert.match(await res.text(), /This sign-in link doesn&#39;t work/);
  }
});

test("/authorize sends bad PKCE parameters back as invalid_request", async () => {
  const s = setup();
  const bad: Record<string, string>[] = [{ code_challenge_method: "plain" }, { code_challenge: "short" }, { platform: "beos" }];
  for (const o of bad) {
    const res = await s.req("GET", `/authorize?${authorizeQuery(o)}`);
    assert.equal(res.status, 302);
    assert.equal(res.headers.get("location"), "watchy://auth/callback?error=invalid_request&state=st4te");
  }
});

test("/authorize shows the Split sign-in when signed out, then asks before continuing", async () => {
  const s = setup();
  const q = authorizeQuery({ device_name: "<script>alert(1)</script>" });
  const out = await (await s.req("GET", `/authorize?${q}`)).text();
  assert.match(out, /Sign in with a passkey/);
  assert.match(out, /data-next="\/authorize\?redirect_uri=/);

  const cookie = await session(s);
  const res = await s.req("GET", `/authorize?${q}`, { cookie });
  const html = await res.text();
  assert.match(html, /Sign in to Watchy on &lt;script&gt;alert\(1\)&lt;\/script&gt;\?/);
  assert.ok(!html.includes("<script>alert"));
  assert.match(html, /value="continue"/);
  assert.match(html, /value="cancel"/);
  assert.match(html, /Signed in as alice/);
  assert.match(html, /macOS · Watchy app/);
  assert.match(res.headers.get("content-security-policy") ?? "", /form-action 'self' watchy:/);
  // "no-referrer" would make browsers post Continue with "Origin: null", which POST /authorize refuses.
  assert.equal(res.headers.get("referrer-policy"), "same-origin");
});

test("Continue hands a code back that the app exchanges with its verifier", async () => {
  const s = setup();
  const cookie = await session(s);
  const { verifier, challenge } = pkce();
  const form = new URLSearchParams(authorizeQuery({ code_challenge: challenge, redirect_uri: "http://127.0.0.1:53682/callback", platform: "linux", device_name: "Laptop" }));
  form.set("action", "continue");
  const post = (headers: Record<string, string>) =>
    s.app.request("/authorize", { method: "POST", body: form.toString(), headers: { "content-type": "application/x-www-form-urlencoded", cookie: `key_session=${cookie}`, ...headers } });

  assert.equal((await post({})).status, 403);
  const res = await post({ origin: ORIGIN });
  assert.equal(res.status, 303);
  const loc = new URL(res.headers.get("location")!);
  assert.equal(loc.origin + loc.pathname, "http://127.0.0.1:53682/callback");
  assert.equal(loc.searchParams.get("state"), "st4te");
  const code = loc.searchParams.get("code")!;
  const token = await s.req("POST", "/api/token", {
    body: { grant_type: "authorization_code", code, code_verifier: verifier, redirect_uri: "http://127.0.0.1:53682/callback" },
  });
  assert.equal(token.status, 200);
  const body = await token.json();
  assert.equal(body.username, "alice");
  const d = s.store.deviceById(body.device_id)!;
  assert.deepEqual([d.kind, d.platform, d.name], ["app", "linux", "Laptop"]);
});

test("Cancel returns access_denied, and the website is an allowed client", async () => {
  const s = setup();
  const cookie = await session(s);
  const form = new URLSearchParams(authorizeQuery({ redirect_uri: "https://watchy.zuxi.me/auth/callback", platform: "web" }));
  form.set("action", "cancel");
  const res = await s.app.request("/authorize", {
    method: "POST", body: form.toString(),
    headers: { "content-type": "application/x-www-form-urlencoded", cookie: `key_session=${cookie}`, origin: ORIGIN },
  });
  assert.equal(res.status, 303);
  assert.equal(res.headers.get("location"), "https://watchy.zuxi.me/auth/callback?error=access_denied&state=st4te");
});

test("/link signs in first, then shows the code form", async () => {
  const s = setup();
  const res = await s.req("GET", "/link?code=wxyz-2345");
  assert.equal(res.status, 302);
  assert.equal(res.headers.get("location"), "/login?next=%2Flink%3Fcode%3DWXYZ2345");
  const cookie = await session(s);
  const page = await (await s.req("GET", "/link?code=WXYZ2345", { cookie })).text();
  assert.match(page, /value="WXYZ-2345"/);
  assert.match(page, /Only approve if this code is on your TV right now\./);
  assert.match(page, />Approve</);
  assert.match(page, />Deny</);
});

test("/setup only looks on GET; the form or the page's script uses the link once", async () => {
  const s = setup();
  const user = s.addUser("newbie");
  const t = s.store.addSetupToken(user.id);
  const page = await s.req("GET", `/setup?t=${t}`);
  assert.equal(page.status, 200);
  const html = await page.text();
  assert.match(html, /Account: newbie/);
  assert.match(html, /Set up your Watchy account/);
  assert.ok(html.indexOf("Create passkey") < html.indexOf("Use a password instead"));
  assert.ok(s.store.setupTokenUser(t));
  const post = (accept?: string) => s.app.request("/setup", {
    method: "POST", body: `t=${t}`,
    headers: { "content-type": "application/x-www-form-urlencoded", origin: ORIGIN, ...(accept ? { accept } : {}) },
  });
  // Without the script: the form posts and the browser goes on to /account.
  const res = await post();
  assert.equal(res.status, 303);
  assert.equal(res.headers.get("location"), "/account");
  const cookie = sessionCookie(res)!;
  const account = await (await s.req("GET", "/account", { cookie })).text();
  assert.match(account, />Set a password</);
  assert.match(account, /No password yet/);
  assert.equal((await post()).status, 400);
  const again = await post("application/json");
  assert.equal(again.status, 400);
  assert.match((await again.json()).error, /expired/);
  // A used link: expired, unless this browser is the one it signed in.
  const used = await s.req("GET", `/setup?t=${t}`);
  assert.equal(used.status, 400);
  assert.match(await used.text(), /This setup link has expired/);
  const mine = await s.req("GET", `/setup?t=${t}`, { cookie });
  assert.equal(mine.status, 302);
  assert.equal(mine.headers.get("location"), "/account");
});

test("/setup with the page's script gets JSON and a session for the next step", async () => {
  const s = setup();
  const user = s.addUser("newbie");
  const t = s.store.addSetupToken(user.id);
  const res = await s.app.request("/setup", {
    method: "POST", body: `t=${t}&action=password`,
    headers: { "content-type": "application/x-www-form-urlencoded", origin: ORIGIN, accept: "application/json" },
  });
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { ok: true });
  const cookie = sessionCookie(res)!;
  const set = await s.req("POST", "/api/password/change", { body: { new: "long enough pw" }, cookie, origin: ORIGIN });
  assert.equal(set.status, 200);
  const cross = await s.app.request("/setup", {
    method: "POST", body: `t=${s.store.addSetupToken(user.id)}`,
    headers: { "content-type": "application/x-www-form-urlencoded", origin: "https://evil.example", accept: "application/json" },
  });
  assert.equal(cross.status, 403);
});

test("fonts are self-hosted, cacheable and allowed by the page CSP", async () => {
  const s = setup();
  const font = await s.req("GET", "/assets/fonts/pt-sans-latin-400-normal.woff2");
  assert.equal(font.status, 200);
  assert.equal(font.headers.get("content-type"), "font/woff2");
  assert.match(font.headers.get("cache-control") ?? "", /max-age=/);
  assert.equal((await s.req("GET", "/assets/fonts/OFL.txt")).status, 404);
  assert.equal((await s.req("GET", "/assets/fonts/other.woff2")).status, 404);
  const login = await s.req("GET", "/login");
  assert.match(login.headers.get("content-security-policy") ?? "", /font-src 'self'/);
  const css = await (await s.req("GET", "/assets/key.css")).text();
  assert.match(css, /\.theme-dark \{/);
  assert.match(css, /@font-face \{ font-family: "Barlow"/);
});

test("/account needs a session", async () => {
  const s = setup();
  const res = await s.req("GET", "/account");
  assert.equal(res.status, 302);
  assert.equal(res.headers.get("location"), "/login?next=%2Faccount");
  const cookie = await session(s);
  const html = await (await s.req("GET", "/account", { cookie })).text();
  for (const h of ["Passkeys", "Password", "Devices"]) assert.match(html, new RegExp(`<h2[^>]*>${h}</h2>`));
  assert.match(html, />Change password</);
});

test("the app link files are served from env, and only then", async () => {
  let s = setup();
  assert.equal((await s.req("GET", "/.well-known/apple-app-site-association")).status, 404);
  assert.equal((await s.req("GET", "/.well-known/assetlinks.json")).status, 404);
  s = setup({ APPLE_APP_IDS: "ABCDE12345.me.zuxi.watchy", ANDROID_PACKAGE: "me.zuxi.watchy", ANDROID_CERT_SHA256: "AA:BB,CC:DD" });
  const aasa = await s.req("GET", "/.well-known/apple-app-site-association");
  assert.match(aasa.headers.get("content-type") ?? "", /application\/json/);
  assert.deepEqual(await aasa.json(), {
    applinks: { details: [{ appIDs: ["ABCDE12345.me.zuxi.watchy"], components: [{ "/": "/link", comment: "TV sign-in approval" }, { "/": "/link/*" }] }] },
    webcredentials: { apps: ["ABCDE12345.me.zuxi.watchy"] },
  });
  assert.deepEqual(await (await s.req("GET", "/.well-known/assetlinks.json")).json(), [{
    relation: ["delegate_permission/common.handle_all_urls", "delegate_permission/common.get_login_creds"],
    target: { namespace: "android_app", package_name: "me.zuxi.watchy", sha256_cert_fingerprints: ["AA:BB", "CC:DD"] },
  }]);
});

test("assets are served, and the token CSS is up to date with tokens/watchy.tokens.json", async () => {
  const s = setup();
  const css = await s.req("GET", "/assets/key.css");
  assert.match(css.headers.get("content-type") ?? "", /text\/css/);
  const text = await css.text();
  assert.match(text, /--accent: #5AB4FF;/);
  assert.match(text, /--focus-ring-width: 2px;/);
  assert.match(await (await s.req("GET", "/assets/key.js")).text(), /SimpleWebAuthnBrowser/);
  assert.match(await (await s.req("GET", "/assets/simplewebauthn.js")).text(), /startAuthentication/);
  assert.equal((await s.req("GET", "/assets/icon.svg")).headers.get("content-type"), "image/svg+xml");
  assert.equal(readFileSync(OUT, "utf8"), build(), "run: node scripts/build-assets.ts");
});
