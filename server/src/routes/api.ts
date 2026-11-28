// Migration step 1: the v1 shim, password sign-in, refresh, signout, the handoff token
// exchange, TV device codes and the device list. See docs/pi-auth-service.md.

import type { Hono } from "hono";
import { formatUserCode, normalizeUserCode, safeEqual, sha256, sha256b64url } from "../crypto.ts";
import { browserName, deviceJson, parseDevice } from "../devices.ts";
import {
  MSG, appBody, authenticate, clearSession, err, readJson, sameOrigin, setSession, str, streamInfo,
  type C, type Ctx, type Env,
} from "../http.ts";
import { PLATFORMS, type DeviceInfo, type Platform, type User } from "../store.ts";

/** Password check shared by /auth/key and /api/password. Returns the user, or the error response. */
export async function checkPassword(c: C, ctx: Ctx, username: string, password: string, method: string): Promise<User | Response> {
  const key = c.get("ip");
  if (ctx.limits.password.blocked(key)) {
    ctx.log("auth.fail", { reason: "rate_limited", method });
    return err(c, 429, MSG.tooMany);
  }
  const user = ctx.store.userByName(username);
  const usable = user && !user.disabled_at ? user.password_hash : undefined;
  const ok = await ctx.passwords.verify(password, usable);
  if (!ok || !user) {
    ctx.limits.password.hit(key);
    ctx.log("auth.fail", { reason: user ? (user.password_hash ? "bad_password" : "no_password") : "unknown_user", method });
    return err(c, 401, MSG.badLogin);
  }
  return user;
}

const PENDING_TTL_MSG = "That code has expired. Your TV shows a new code; enter that one.";
const BAD_CODE_MSG = "That code isn't valid. Check the code on your TV.";

export function registerApi(app: Hono<Env>, ctx: Ctx) {
  const { store, log, config } = ctx;

  app.get("/api/health", (c) => c.json({ ok: true }));
  app.get("/auth/health", (c) => c.json({ ok: true }));

  // ---- Legacy v1 shim -------------------------------------------------------------------
  app.post("/auth/key", async (c) => {
    const body = await readJson(c);
    const username = str(body?.username, 200);
    const password = str(body?.password);
    if (username === null || password === null) {
      log("auth.legacy", { ok: false, reason: "malformed" });
      return err(c, 400, MSG.malformed);
    }
    const user = await checkPassword(c, ctx, username, password, "legacy");
    log("auth.legacy", user instanceof Response ? { ok: false } : { ok: true, user: user.username });
    if (user instanceof Response) return user;
    return c.json({ base: config.htvBaseUrl, secret: config.htvSecret });
  });

  // ---- Password sign-in -----------------------------------------------------------------
  app.post("/api/password", async (c) => {
    const body = await readJson(c);
    const username = str(body?.username, 200);
    const password = str(body?.password);
    const device = parseDevice(body?.device);
    if (username === null || password === null || device === null) return err(c, 400, MSG.malformed);
    // Without a device this sets the key.zuxi.me session cookie, so it's a same-origin route.
    if (!device && !sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const user = await checkPassword(c, ctx, username, password, "password");
    if (user instanceof Response) return user;
    if (device) {
      const { device: d, token } = store.addDevice(user.id, device);
      log("auth.ok", { user: user.username, method: "password", kind: d.kind });
      return c.json(appBody(ctx, token, d.id, user.username));
    }
    const { token } = store.addDevice(user.id, { kind: "web", platform: "web", name: browserName(c.req.header("user-agent")), version: "" }, true);
    setSession(c, token);
    log("auth.ok", { user: user.username, method: "password", kind: "session" });
    return c.json({ ok: true, username: user.username });
  });

  // ---- Device tokens --------------------------------------------------------------------
  app.post("/api/refresh", async (c) => {
    const auth = authenticate(c, ctx, { bearer: true });
    if (auth instanceof Response) return auth;
    const body = await readJson(c, true);
    if (!body) return err(c, 400, MSG.malformed);
    if (body.device !== undefined) {
      const d = parseDevice(body.device, auth.device.kind);
      if (!d) return err(c, 400, MSG.malformed);
      store.updateDevice(auth.device.id, { name: d.name, platform: d.platform, version: d.version });
    }
    return c.json(streamInfo(ctx, auth.user.username));
  });

  app.post("/api/signout", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    store.revokeDevice(auth.device.id);
    log("device.revoked", { user: auth.user.username, device: auth.device.id, by: "signout" });
    if (auth.via === "cookie") clearSession(c);
    return c.body(null, 204);
  });

  app.get("/api/devices", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    return c.json(store.listDevices(auth.user.id).map((d) => deviceJson(d, auth.device.id)));
  });

  app.delete("/api/devices/:id", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    const id = c.req.param("id");
    const target = store.listDevices(auth.user.id).find((d) => d.id === id);
    if (!target) return err(c, 404, "That device isn't signed in.");
    store.revokeDevice(id);
    log("device.revoked", { user: auth.user.username, device: id, by: "account" });
    if (id === auth.device.id && auth.via === "cookie") clearSession(c);
    return c.body(null, 204);
  });

  // ---- App handoff (PKCE) token exchange ------------------------------------------------
  app.post("/api/token", async (c) => {
    const ip = c.get("ip");
    if (ctx.limits.token.blocked(ip)) return err(c, 429, MSG.tooMany);
    const body = await readJson(c);
    if (!body) return err(c, 400, MSG.malformed);
    if (body.grant_type !== "authorization_code") return err(c, 400, "unsupported_grant_type");
    const code = str(body.code, 200);
    const verifier = str(body.code_verifier, 200);
    const redirectUri = str(body.redirect_uri, 2048);
    if (!code || !verifier || !redirectUri) return err(c, 400, "invalid_request");
    const fail = (reason: string) => {
      ctx.limits.token.hit(ip);
      log("auth.fail", { reason, method: "handoff" });
      return err(c, 400, "invalid_grant");
    };
    const row = store.takeHandoffCode(code);
    if (!row) return fail("bad_code");
    if (row.redirect_uri !== redirectUri) return fail("redirect_mismatch");
    if (!/^[A-Za-z0-9._~-]{43,128}$/.test(verifier) || !safeEqual(sha256b64url(verifier), row.code_challenge)) {
      return fail("bad_verifier");
    }
    const user = store.userById(row.user_id);
    if (!user || user.disabled_at) return fail("no_user");
    const platform = (PLATFORMS as readonly string[]).includes(row.platform) ? (row.platform as Platform) : "web";
    const fallback: DeviceInfo = { kind: platform === "web" ? "web" : "app", platform, name: row.device_name, version: "" };
    const parsed = parseDevice(body.device, fallback.kind);
    if (parsed === null) return err(c, 400, MSG.malformed);
    const info = parsed ?? parseDevice(fallback)!;
    const { device, token } = store.addDevice(user.id, info);
    log("auth.ok", { user: user.username, method: "handoff", kind: device.kind });
    return c.json(appBody(ctx, token, device.id, user.username));
  });

  // ---- TV sign-in: device authorization grant ------------------------------------------
  app.post("/api/device/start", async (c) => {
    const ip = c.get("ip");
    if (ctx.limits.start.blocked(ip)) return err(c, 429, MSG.tooMany);
    ctx.limits.start.hit(ip);
    const body = await readJson(c);
    const info = parseDevice(body?.device, "tv");
    if (!info) return err(c, 400, MSG.malformed);
    const { deviceCode, userCode } = store.addDeviceCode(info);
    return c.json({
      device_code: deviceCode,
      user_code: formatUserCode(userCode),
      verification_uri: `${config.publicOrigin}/link`,
      verification_uri_complete: `${config.publicOrigin}/link?code=${userCode}`,
      expires_in: 600,
      interval: 5,
    });
  });

  /** Finds a pending code for lookup and approve. Failures count toward the shared limit. */
  const pendingCode = (c: C, raw: unknown) => {
    const ip = c.get("ip");
    if (ctx.limits.device.blocked(ip)) return err(c, 429, MSG.tooMany);
    const userCode = typeof raw === "string" ? normalizeUserCode(raw) : "";
    const row = userCode.length === 8 ? store.deviceCodeByUserCode(userCode) : undefined;
    if (!row || row.status !== "pending") {
      ctx.limits.device.hit(ip);
      return err(c, 404, BAD_CODE_MSG);
    }
    if (row.expires_at < ctx.now()) {
      ctx.limits.device.hit(ip);
      return err(c, 410, PENDING_TTL_MSG);
    }
    return row;
  };

  app.get("/api/device/lookup", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    const row = pendingCode(c, c.req.query("user_code"));
    if (row instanceof Response) return row;
    return c.json({ name: row.name, platform: row.platform, expires_in: Math.ceil((row.expires_at - ctx.now()) / 1000) });
  });

  app.post("/api/device/approve", async (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    if (!body || typeof body.approve !== "boolean" || typeof body.user_code !== "string") return err(c, 400, MSG.malformed);
    const row = pendingCode(c, body.user_code);
    if (row instanceof Response) return row;
    store.decideDeviceCode(row.user_code, auth.user.id, body.approve);
    log(body.approve ? "device.approved" : "device.denied", { user: auth.user.username, kind: row.kind, platform: row.platform });
    return c.json({ ok: true });
  });

  app.post("/api/device/poll", async (c) => {
    const body = await readJson(c);
    const deviceCode = str(body?.device_code, 200);
    if (!deviceCode) return err(c, 400, MSG.malformed);
    const row = store.deviceCodeByDeviceCode(deviceCode);
    const t = ctx.now();
    if (!row || row.expires_at < t) {
      if (row) store.deleteDeviceCode(row.device_code_hash);
      return err(c, 410, "expired");
    }
    if (row.status === "denied") {
      store.deleteDeviceCode(row.device_code_hash);
      return err(c, 410, "denied");
    }
    // The TV polls every 5 seconds; allow a second of jitter.
    const early = row.last_poll_at !== null && t - row.last_poll_at < 4000;
    store.touchDeviceCodePoll(row.device_code_hash);
    if (early) return err(c, 429, "slow_down");
    if (row.status === "pending") return c.json({ status: "pending" }, 202);
    if (!store.claimApprovedDeviceCode(sha256(deviceCode))) return err(c, 410, "expired");
    const user = row.user_id ? store.userById(row.user_id) : undefined;
    if (!user || user.disabled_at) return err(c, 410, "denied");
    const { device, token } = store.addDevice(user.id, { kind: row.kind, name: row.name, platform: row.platform, version: row.version });
    log("auth.ok", { user: user.username, method: "device_code", kind: device.kind });
    return c.json(appBody(ctx, token, device.id, user.username));
  });
}
