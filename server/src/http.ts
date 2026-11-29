// Shared request helpers: the error shape, JSON bodies, who is signed in, and the session cookie.

import type { Context } from "hono";
import { deleteCookie, getCookie, setCookie } from "hono/cookie";
import type { ContentfulStatusCode } from "hono/utils/http-status";
import type { Config } from "./config.ts";
import type { Logger } from "./log.ts";
import type { Mailer } from "./mail.ts";
import type { Passwords } from "./passwords.ts";
import type { Limiter } from "./ratelimit.ts";
import { siteOrigin } from "./sites.ts";
import { SESSION_IDLE, type Device, type Store, type User } from "./store.ts";

export type Env = { Variables: { ip: string } };
export type C = Context<Env>;

export type Ctx = {
  config: Config;
  store: Store;
  log: Logger;
  passwords: Passwords;
  now: () => number;
  mailer: Mailer;
  limits: {
    /** Password sign-in, the v1 shim and password change: 8 failures per IP per 15 minutes. */
    password: Limiter;
    passkey: Limiter;
    token: Limiter;
    /** device/lookup and device/approve share one limit. */
    device: Limiter;
    /** device/start: 10 calls per IP per 15 minutes. */
    start: Limiter;
    /** passkey/options: 60 challenges per IP per 15 minutes, so the table can't be flooded. */
    challenge: Limiter;
    /** Email code sends: 5 per IP per 15 minutes. */
    emailIp: Limiter;
    /** Email code sends: 3 per address per hour. */
    emailTo: Limiter;
    /** Every email the server sends: 50 a day, half of Resend's free daily allowance. */
    emailDay: Limiter;
    /** Wrong email codes: 10 per IP per 15 minutes (and 5 per code). */
    emailCheck: Limiter;
  };
};

export const SESSION_COOKIE = "key_session";

export const MSG = {
  badLogin: "Invalid username or password.",
  tooMany: "Too many attempts. Try again later.",
  malformed: "Malformed request.",
  signedOut: "You're signed out. Sign in again.",
  forbidden: "This request isn't allowed.",
} as const;

export const err = (c: C, status: ContentfulStatusCode, error: string) => c.json({ error }, status);

/** The JSON body as a plain object, or null when it's missing or malformed. */
export async function readJson(c: C, optional = false): Promise<Record<string, unknown> | null> {
  try {
    const text = await c.req.text();
    if (optional && !text.trim()) return {};
    const v: unknown = JSON.parse(text);
    return v && typeof v === "object" && !Array.isArray(v) ? (v as Record<string, unknown>) : null;
  } catch {
    return null;
  }
}

export const str = (v: unknown, max = 1024): string | null => (typeof v === "string" && v.length <= max ? v : null);

/** CSRF protection for cookie routes: an unsafe request must come from our own origin. */
export const sameOrigin = (c: C, ctx: Ctx) => c.req.header("origin") === siteOrigin(c, ctx);

export function setSession(c: C, token: string) {
  setCookie(c, SESSION_COOKIE, token, {
    httpOnly: true, secure: true, sameSite: "Lax", path: "/", maxAge: SESSION_IDLE / 1000,
  });
}

export const clearSession = (c: C) => deleteCookie(c, SESSION_COOKIE, { path: "/", secure: true });

export type Auth = { device: Device; user: User; via: "bearer" | "cookie"; token: string };

/**
 * Who is calling: `Authorization: Bearer <device token>` (apps) or the `key_session` cookie
 * (the backend's own pages). A cookie on an unsafe method must come with our Origin.
 * Returns a Response (401 or 403) when the caller isn't allowed.
 */
export function authenticate(c: C, ctx: Ctx, allow: { bearer?: boolean; cookie?: boolean } = { bearer: true, cookie: true }): Auth | Response {
  const header = c.req.header("authorization") ?? "";
  const bearer = /^Bearer\s+(\S+)$/i.exec(header)?.[1];
  if (bearer && allow.bearer) {
    const found = ctx.store.deviceByToken(bearer);
    return found ? { ...found, via: "bearer", token: bearer } : err(c, 401, MSG.signedOut);
  }
  const cookie = allow.cookie ? getCookie(c, SESSION_COOKIE) : undefined;
  if (cookie) {
    const unsafe = !["GET", "HEAD", "OPTIONS"].includes(c.req.method);
    if (unsafe && !sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const found = ctx.store.deviceByToken(cookie);
    if (found?.device.session) {
      setSession(c, cookie); // renewed on use
      return { ...found, via: "cookie", token: cookie };
    }
    clearSession(c);
  }
  return err(c, 401, MSG.signedOut);
}

/** The signed-in browser session, or undefined. For pages, which redirect instead of answering 401. */
export function sessionOf(c: C, ctx: Ctx): Auth | undefined {
  const cookie = getCookie(c, SESSION_COOKIE);
  if (!cookie) return undefined;
  const found = ctx.store.deviceByToken(cookie);
  if (!found?.device.session) return undefined;
  setSession(c, cookie);
  return { ...found, via: "cookie", token: cookie };
}

export function streamInfo(ctx: Ctx, username: string) {
  const { htvBaseUrl: base, htvSecret: secret } = ctx.config;
  return {
    base, secret, username,
    feeds: {
      playlist: `${base}/${secret}/playlist.m3u`,
      guide: `${base}/${secret}/guide.xml`,
      channels: `${base}/${secret}/channels.json`,
    },
  };
}

/** The app success body: password sign-in with a device, /api/token and /api/device/poll. */
export function appBody(ctx: Ctx, token: string, deviceId: string, username: string) {
  const { base, secret, feeds } = streamInfo(ctx, username);
  return { token, device_id: deviceId, username, base, secret, feeds };
}
