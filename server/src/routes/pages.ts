// The key.zuxi.me pages (/login, /authorize, /link, /setup, /account), their assets and the
// two /.well-known/ app link files. See docs/pi-auth-service.md → App sign-in, TV sign-in,
// Opening /link in the mobile app, UI requirements.

import type { Hono } from "hono";
import { readFileSync } from "node:fs";
import { normalizeUserCode } from "../crypto.ts";
import { browserName } from "../devices.ts";
import { PLATFORMS, type Platform } from "../store.ts";
import { sameOrigin, sessionOf, setSession, type C, type Ctx, type Env } from "../http.ts";
import { ICON_SVG, TOKENS_CSS } from "../pages/generated.ts";
import {
  PLATFORM_LABELS, accountPage, authorizeLoginPage, authorizePage, errorPage, linkPage, loginPage, setupPage,
} from "../pages/render.ts";

const file = (rel: string) => readFileSync(new URL(rel, import.meta.url), "utf8");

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
  | { ok: true; redirectUri: string; state: string; challenge: string; deviceName: string; platform: Platform; fields: Record<string, string> }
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
  return {
    ok: true, redirectUri, state, challenge, deviceName, platform,
    fields: { redirect_uri: redirectUri, code_challenge: challenge, code_challenge_method: "S256", state, device_name: rawName, platform },
  };
}

const withParams = (uri: string, params: Record<string, string>) => `${uri}?${new URLSearchParams(params)}`;

export function registerPages(app: Hono<Env>, ctx: Ctx) {
  const { store, config, log } = ctx;

  const csp = (formAction = "'self'") =>
    `default-src 'none'; script-src 'self'; style-src 'self'; img-src 'self' data:; connect-src 'self'; ` +
    `form-action ${formAction}; frame-ancestors 'none'; base-uri 'none'`;

  const html = (c: C, body: string, status: 200 | 400 | 403 = 200, formAction?: string) => {
    c.header("Content-Security-Policy", csp(formAction));
    return c.html(body, status);
  };

  // ---- Assets -------------------------------------------------------------------------
  app.get("/assets/key.css", (c) => c.body(ASSETS.css, 200, { "Content-Type": "text/css; charset=utf-8" }));
  app.get("/assets/key.js", (c) => c.body(ASSETS.js, 200, { "Content-Type": "text/javascript; charset=utf-8" }));
  app.get("/assets/simplewebauthn.js", (c) => c.body(ASSETS.webauthn, 200, { "Content-Type": "text/javascript; charset=utf-8" }));
  app.get("/assets/icon.svg", (c) => c.body(ICON_SVG, 200, { "Content-Type": "image/svg+xml" }));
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
      if (!p.redirectUri) return html(c, errorPage("This sign-in link isn't valid", "Go back to the app and start signing in again."), 400);
      return c.redirect(withParams(p.redirectUri, { error: "invalid_request", ...(p.state ? { state: p.state } : {}) }), 302);
    }
    const auth = sessionOf(c, ctx);
    if (!auth) return html(c, authorizeLoginPage(p.deviceName, c.req.path + "?" + new URL(c.req.url).searchParams));
    // Never continues on its own: the person presses Continue or Cancel.
    const origin = /^https?:/.test(p.redirectUri) ? new URL(p.redirectUri).origin : p.redirectUri.split(":")[0] + ":";
    return html(c, authorizePage({ deviceName: p.deviceName, username: auth.user.username, fields: p.fields }), 200, `'self' ${origin}`);
  });

  app.post("/authorize", async (c) => {
    if (!sameOrigin(c, ctx)) return html(c, errorPage("This request isn't allowed", "Go back to the app and start signing in again."), 403);
    const form = await c.req.parseBody();
    const get = (k: string) => (typeof form[k] === "string" ? (form[k] as string) : undefined);
    const p = parseAuthorize(get, ctx);
    if (!p.ok) {
      if (!p.redirectUri) return html(c, errorPage("This sign-in link isn't valid", "Go back to the app and start signing in again."), 400);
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
    return html(c, setupPage(user ? { username: user.username, token: t } : null), user ? 200 : 400);
  });

  app.post("/setup", async (c) => {
    if (!sameOrigin(c, ctx)) return html(c, errorPage("This request isn't allowed", "Open your setup link again."), 403);
    const form = await c.req.parseBody();
    const t = typeof form.t === "string" ? form.t : "";
    const user = t ? store.takeSetupToken(t) : undefined;
    if (!user || user.disabled_at) return html(c, setupPage(null), 400);
    const { token } = store.addDevice(user.id, { kind: "web", platform: "web", name: browserName(c.req.header("user-agent")), version: "" }, true);
    setSession(c, token);
    log("auth.ok", { user: user.username, method: "setup_link", kind: "session" });
    return c.redirect("/account?setup=1", 303);
  });

  // ---- /account ---------------------------------------------------------------------------
  app.get("/account", (c) => {
    const auth = sessionOf(c, ctx);
    if (!auth) return c.redirect("/login?next=%2Faccount", 302);
    const hasPassword = !!auth.user.password_hash;
    const setup = c.req.query("setup") === "1" && !hasPassword && store.passkeysOf(auth.user.id).length === 0;
    return html(c, accountPage({ username: auth.user.username, hasPassword, setup }));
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
