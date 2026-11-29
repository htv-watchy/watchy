// The key.zuxi.me pages (/login, /authorize, /link, /setup, /account), their assets and the
// two /.well-known/ app link files. See docs/pi-auth-service.md → App sign-in, TV sign-in,
// Opening /link in the mobile app, UI requirements.

import type { Hono } from "hono";
import { profileJson } from "./profile.ts";
import { readFileSync } from "node:fs";
import { normalizeUserCode } from "../crypto.ts";
import { browserName } from "../devices.ts";
import { PLATFORMS, type Platform } from "../store.ts";
import { MSG, err, readJson, sameOrigin, sessionOf, setSession, type C, type Ctx, type Env } from "../http.ts";
import { needsPasskeyUpgrade, webOrigins } from "../sites.ts";
import { ICON_SVG, TOKENS_CSS } from "../pages/generated.ts";
import {
  OS_LABELS, PLATFORM_LABELS, accountPage, adminPage, authorizePage, emailFlowPage, errorPage, linkPage, loginPage, setupPage,
} from "../pages/render.ts";

const file = (rel: string) => readFileSync(new URL(rel, import.meta.url), "utf8");

// Self-hosted fonts (SIL OFL 1.1, see src/pages/fonts/OFL.txt), read once at start.
const FONTS = new Map<string, Buffer>(
  ["barlow-latin-700-normal", "pt-sans-latin-400-normal", "pt-sans-latin-700-normal", "pt-mono-latin-400-normal"]
    .map((n) => [`${n}.woff2`, readFileSync(new URL(`../pages/fonts/${n}.woff2`, import.meta.url))] as const),
);

const ASSETS = {
  css: TOKENS_CSS + "\n" + file("../pages/key.css"),
  js: file("../pages/key.js"),
  webauthn: file("../../node_modules/@simplewebauthn/browser/dist/bundle/index.umd.min.js"),
};

/** Only a same-site path is a valid place to go after signing in. */
export function safeNext(v: string | undefined): string {
  if (!v || v.length > 2048 || !v.startsWith("/") || v.startsWith("//") || v.startsWith("/\\")) return "/account";
  return v;
}

const LOOPBACK = /^http:\/\/127\.0\.0\.1:(\d{1,5})\/callback$/;

/** Exact-match allowlist from the contract: web clients, the app's custom scheme, loopback. */
export function isAllowedRedirect(uri: string, ctx: Ctx): boolean {
  if (uri === "watchy://auth/callback") return true;
  const loop = LOOPBACK.exec(uri);
  if (loop) {
    const port = Number(loop[1]);
    return port >= 1 && port <= 65535 && String(port) === loop[1];
  }
  return ctx.config.allowedReturnOrigins.some((o) => uri === `${o}/auth/callback`);
}

type AuthorizeParams =
  | { ok: true; redirectUri: string; state: string; challenge: string; deviceName: string; clientLabel: string; platform: Platform; fields: Record<string, string> }
  | { ok: false; redirectUri?: string; state?: string };

function parseAuthorize(get: (k: string) => string | undefined, ctx: Ctx): AuthorizeParams {
  const redirectUri = get("redirect_uri") ?? "";
  if (!isAllowedRedirect(redirectUri, ctx)) return { ok: false };
  const state = get("state") ?? "";
  const challenge = get("code_challenge") ?? "";
  const method = get("code_challenge_method") ?? "";
  const platform = (get("platform") ?? "") as Platform;
  const rawName = (get("device_name") ?? "").replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim().slice(0, 80);
  if (!state || state.length > 512 || method !== "S256" || !/^[A-Za-z0-9_-]{43}$/.test(challenge) || !PLATFORMS.includes(platform)) {
    return { ok: false, redirectUri, state };
  }
  const deviceName = rawName || (platform === "web" ? "the website" : `your ${PLATFORM_LABELS[platform]}`);
  // The client card's platform line: "Web browser · watchy.zuxi.me" or "macOS · Watchy app".
  const clientLabel = platform === "web" && /^https?:/.test(redirectUri)
    ? `${OS_LABELS.web} · ${new URL(redirectUri).host}`
    : `${OS_LABELS[platform]} · Watchy app`;
  return {
    ok: true, redirectUri, state, challenge, deviceName, clientLabel, platform,
    fields: { redirect_uri: redirectUri, code_challenge: challenge, code_challenge_method: "S256", state, device_name: rawName, platform },
  };
}

const withParams = (uri: string, params: Record<string, string>) => `${uri}?${new URLSearchParams(params)}`;

export function registerPages(app: Hono<Env>, ctx: Ctx) {
  const { store, config, log } = ctx;

  const csp = (formAction = "'self'") =>
    `default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; font-src 'self'; connect-src 'self'; ` +
    `form-action ${formAction}; frame-ancestors 'none'; base-uri 'none'`;

  const html = (c: C, body: string, status: 200 | 400 | 403 = 200, formAction?: string) => {
    c.header("Content-Security-Policy", csp(formAction));
    return c.html(body, status);
  };

  const invalidRequest = (c: C) => html(c, errorPage(
    "This sign-in link doesn't work",
    "The app or website sent a sign-in request that Watchy can't accept.",
    "Go back to the Watchy app or website and start signing in again.",
  ), 400);

  // ---- Assets -------------------------------------------------------------------------
  app.get("/assets/key.css", (c) => c.body(ASSETS.css, 200, { "Content-Type": "text/css; charset=utf-8" }));
  app.get("/assets/key.js", (c) => c.body(ASSETS.js, 200, { "Content-Type": "text/javascript; charset=utf-8" }));
  app.get("/assets/simplewebauthn.js", (c) => c.body(ASSETS.webauthn, 200, { "Content-Type": "text/javascript; charset=utf-8" }));
  app.get("/assets/icon.svg", (c) => c.body(ICON_SVG, 200, { "Content-Type": "image/svg+xml" }));
  app.get("/assets/fonts/:name", (c) => {
    const font = FONTS.get(c.req.param("name"));
    if (!font) return c.notFound();
    return c.body(new Uint8Array(font), 200, { "Content-Type": "font/woff2", "Cache-Control": "public, max-age=604800" });
  });
  app.get("/favicon.ico", (c) => c.redirect("/assets/icon.svg", 301));

  app.get("/", (c) => c.redirect("/account", 302));

  // ---- /login ---------------------------------------------------------------------------
  app.get("/login", (c) => {
    const next = safeNext(c.req.query("next"));
    if (sessionOf(c, ctx)) return c.redirect(next, 302);
    return html(c, loginPage(next));
  });

  // ---- /authorize: app and website handoff (PKCE) ---------------------------------------
  app.get("/authorize", (c) => {
    const p = parseAuthorize((k) => c.req.query(k), ctx);
    if (!p.ok) {
      if (!p.redirectUri) return invalidRequest(c);
      return c.redirect(withParams(p.redirectUri, { error: "invalid_request", ...(p.state ? { state: p.state } : {}) }), 302);
    }
    const auth = sessionOf(c, ctx);
    if (!auth) return html(c, loginPage(c.req.path + "?" + new URL(c.req.url).searchParams));
    // Never continues on its own: the person presses Continue or Cancel.
    const origin = /^https?:/.test(p.redirectUri) ? new URL(p.redirectUri).origin : p.redirectUri.split(":")[0] + ":";
    return html(c, authorizePage({ deviceName: p.deviceName, clientLabel: p.clientLabel, username: auth.user.username, fields: p.fields }), 200, `'self' ${origin}`);
  });

  app.post("/authorize", async (c) => {
    if (!sameOrigin(c, ctx)) return html(c, errorPage("This request isn't allowed", "Go back to the app and start signing in again."), 403);
    const form = await c.req.parseBody();
    const get = (k: string) => (typeof form[k] === "string" ? (form[k] as string) : undefined);
    const p = parseAuthorize(get, ctx);
    if (!p.ok) {
      if (!p.redirectUri) return invalidRequest(c);
      return c.redirect(withParams(p.redirectUri, { error: "invalid_request", ...(p.state ? { state: p.state } : {}) }), 303);
    }
    const auth = sessionOf(c, ctx);
    if (!auth) return c.redirect("/authorize?" + new URLSearchParams(p.fields), 303);
    if (get("action") !== "continue") return c.redirect(withParams(p.redirectUri, { error: "access_denied", state: p.state }), 303);
    const code = store.addHandoffCode({
      user_id: auth.user.id, code_challenge: p.challenge, redirect_uri: p.redirectUri,
      device_name: p.fields.device_name ?? "", platform: p.platform,
    });
    log("handoff.approved", { user: auth.user.username, platform: p.platform });
    return c.redirect(withParams(p.redirectUri, { code, state: p.state }), 303);
  });

  // ---- /link: approve a TV ---------------------------------------------------------------
  app.get("/link", (c) => {
    const code = normalizeUserCode(c.req.query("code") ?? "").slice(0, 8);
    const auth = sessionOf(c, ctx);
    if (!auth) return c.redirect("/login?next=" + encodeURIComponent(code ? `/link?code=${code}` : "/link"), 302);
    return html(c, linkPage({ code: code.length === 8 ? `${code.slice(0, 4)}-${code.slice(4)}` : code, username: auth.user.username }));
  });

  // ---- /setup: one-time link from the admin CLI -------------------------------------------
  app.get("/setup", (c) => {
    // Looking only: link previews must not use the link up. Continue (POST) uses it.
    const t = c.req.query("t") ?? "";
    const user = t ? store.setupTokenUser(t) : undefined;
    // A used link opened again in the browser that used it: that browser is signed in.
    if (!user && sessionOf(c, ctx)) return c.redirect("/account", 302);
    return html(c, setupPage(user ? { username: user.username, token: t } : null), user ? 200 : 400);
  });

  // Uses the link and signs this browser in. The page's script calls it with fetch (Accept:
  // application/json) and then adds the passkey or password on the same page; without the
  // script the form posts here and the browser goes on to /account.
  app.post("/setup", async (c) => {
    const wantsJson = (c.req.header("accept") ?? "").includes("application/json");
    const expired = "This setup link has expired. Ask the person who runs your Watchy server for a new one.";
    if (!sameOrigin(c, ctx)) {
      return wantsJson ? err(c, 403, MSG.forbidden) : html(c, errorPage("This request isn't allowed", "Open your setup link again."), 403);
    }
    const form = await c.req.parseBody();
    const t = typeof form.t === "string" ? form.t : "";
    const user = t ? store.takeSetupToken(t) : undefined;
    if (!user || user.disabled_at) return wantsJson ? err(c, 400, expired) : html(c, setupPage(null), 400);
    const { token } = store.addDevice(user.id, { kind: "web", platform: "web", name: browserName(c.req.header("user-agent")), version: "" }, true);
    setSession(c, token);
    log("auth.ok", { user: user.username, method: "setup_link", kind: "session" });
    return wantsJson ? c.json({ ok: true }) : c.redirect("/account", 303);
  });

  // ---- /account ---------------------------------------------------------------------------
  app.get("/account", (c) => {
    const auth = sessionOf(c, ctx);
    if (!auth) return c.redirect("/login?next=%2Faccount", 302);
    const u = auth.user;
    return html(c, accountPage({ username: u.username, hasPassword: !!u.password_hash, email: u.email, isAdmin: !!u.is_admin }));
  });

  // ---- /signup and /recover: email-verified sign-up and recovery ------------------------
  app.get("/signup", (c) => {
    const next = safeNext(c.req.query("next"));
    if (sessionOf(c, ctx)) return c.redirect(next, 302);
    const email = (c.req.query("email") ?? "").slice(0, 254);
    return html(c, emailFlowPage({ purpose: "signup", next, email }));
  });

  app.get("/recover", (c) => {
    const next = safeNext(c.req.query("next"));
    return html(c, emailFlowPage({ purpose: "recover", next }));
  });

  // ---- /admin: the sign-up allowlist ------------------------------------------------------
  app.get("/admin", (c) => {
    const auth = sessionOf(c, ctx);
    if (!auth) return c.redirect("/login?next=%2Fadmin", 302);
    if (!auth.user.is_admin) return html(c, errorPage("This page is for the admin", "Only the admin account can manage who signs up."), 403);
    return html(c, adminPage({ username: auth.user.username }));
  });

  // ---- JSON for the website's account pages (watchy-web) ------------------------------------
  // Same origin only (no CORS). The pages render what these return and post to the same routes
  // the backend's own pages use, so both sets of pages share one set of rules.

  /** Who is signed in on this browser. */
  app.get("/api/me", (c) => {
    const auth = sessionOf(c, ctx);
    if (!auth) return err(c, 401, MSG.signedOut);
    const u = auth.user;
    return c.json({
      username: u.username, email: u.email, has_password: !!u.password_hash, is_admin: !!u.is_admin,
      passkey_upgrade: needsPasskeyUpgrade(ctx, u.id), ...profileJson(ctx.store, u),
    });
  });

  /** Checks an /authorize request. 400 with `redirect` (the client's error URL) when it is invalid. */
  app.get("/api/authorize", (c) => {
    const p = parseAuthorize((k) => c.req.query(k), ctx);
    if (!p.ok) {
      const redirect = p.redirectUri ? withParams(p.redirectUri, { error: "invalid_request", ...(p.state ? { state: p.state } : {}) }) : undefined;
      return c.json({ error: "The app or website sent a sign-in request that Watchy can't accept.", ...(redirect ? { redirect } : {}) }, 400);
    }
    const auth = sessionOf(c, ctx);
    return c.json({
      device_name: p.deviceName, client_label: p.clientLabel, platform: p.platform,
      signed_in: !!auth, username: auth?.user.username ?? null,
    });
  });

  /** Continue or Cancel on /authorize: {...the query fields, "action": "continue" | "cancel"} → {redirect}. */
  app.post("/api/authorize", async (c) => {
    if (!sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const body = await readJson(c);
    if (!body) return err(c, 400, MSG.malformed);
    const get = (k: string) => (typeof body[k] === "string" ? (body[k] as string) : undefined);
    const p = parseAuthorize(get, ctx);
    if (!p.ok) {
      const redirect = p.redirectUri ? withParams(p.redirectUri, { error: "invalid_request", ...(p.state ? { state: p.state } : {}) }) : undefined;
      return c.json({ error: MSG.malformed, ...(redirect ? { redirect } : {}) }, 400);
    }
    const auth = sessionOf(c, ctx);
    if (!auth) return err(c, 401, MSG.signedOut);
    if (get("action") !== "continue") return c.json({ redirect: withParams(p.redirectUri, { error: "access_denied", state: p.state }) });
    const code = store.addHandoffCode({
      user_id: auth.user.id, code_challenge: p.challenge, redirect_uri: p.redirectUri,
      device_name: p.fields.device_name ?? "", platform: p.platform,
    });
    log("handoff.approved", { user: auth.user.username, platform: p.platform });
    return c.json({ redirect: withParams(p.redirectUri, { code, state: p.state }) });
  });

  /** Looks at a setup link without using it up (link previews). */
  app.get("/api/setup", (c) => {
    const t = c.req.query("t") ?? "";
    const user = t ? store.setupTokenUser(t) : undefined;
    if (!user) return err(c, 400, "This setup link has expired. Ask the person who runs your Watchy server for a new one.");
    return c.json({ username: user.username });
  });

  /** Uses a setup link {t} and signs this browser in. */
  app.post("/api/setup", async (c) => {
    if (!sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const body = await readJson(c);
    const t = typeof body?.t === "string" ? body.t : "";
    const user = t ? store.takeSetupToken(t) : undefined;
    if (!user || user.disabled_at) return err(c, 400, "This setup link has expired. Ask the person who runs your Watchy server for a new one.");
    const { token } = store.addDevice(user.id, { kind: "web", platform: "web", name: browserName(c.req.header("user-agent")), version: "" }, true);
    setSession(c, token);
    log("auth.ok", { user: user.username, method: "setup_link", kind: "session" });
    return c.json({ ok: true, username: user.username });
  });

  // ---- Related Origin Requests --------------------------------------------------------------
  // Served on both hosts while accounts move: on key.zuxi.me it lets watchy.zuxi.me pages use the
  // passkeys made for key.zuxi.me (Chrome and Edge 128+, Safari 18+).
  app.get("/.well-known/webauthn", (c) => {
    if (!config.legacyOrigin) return c.json({ error: "Not found." }, 404);
    return c.json({ origins: webOrigins(ctx) });
  });

  // ---- App link files ---------------------------------------------------------------------
  app.get("/.well-known/apple-app-site-association", (c) => {
    if (!config.appleAppIds.length) return c.json({ error: "Not found." }, 404);
    return c.json({
      applinks: {
        details: [{
          appIDs: config.appleAppIds,
          components: [{ "/": "/link", comment: "TV sign-in approval" }, { "/": "/link/*" }],
        }],
      },
      webcredentials: { apps: config.appleAppIds },
    });
  });

  app.get("/.well-known/assetlinks.json", (c) => {
    if (!config.androidPackage || !config.androidCertSha256.length) return c.json({ error: "Not found." }, 404);
    return c.json([{
      relation: ["delegate_permission/common.handle_all_urls", "delegate_permission/common.get_login_creds"],
      target: { namespace: "android_app", package_name: config.androidPackage, sha256_cert_fingerprints: config.androidCertSha256 },
    }]);
  });
}
