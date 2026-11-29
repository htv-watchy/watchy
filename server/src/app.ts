import { Hono } from "hono";
import { bodyLimit } from "hono/body-limit";
import { cors } from "hono/cors";
import { getConnInfo } from "@hono/node-server/conninfo";
import type { Config } from "./config.ts";
import { err, type C, type Ctx, type Env } from "./http.ts";
import { silentLogger, type Logger } from "./log.ts";
import { createClientIp } from "./net.ts";
import { createPasswords, type Passwords } from "./passwords.ts";
import { FIFTEEN_MINUTES, createLimiter } from "./ratelimit.ts";
import { registerApi } from "./routes/api.ts";
import { registerNative } from "./routes/native.ts";
import { registerPages } from "./routes/pages.ts";
import { registerPasskeys } from "./routes/passkeys.ts";
import { createRelay, registerRemote, type RelayTiming } from "./remote.ts";
import { isMovedPage, onLegacyHost } from "./sites.ts";
import type { Store } from "./store.ts";
import { createResendMailer, type Mailer } from "./mail.ts";
import { registerEmail } from "./routes/email.ts";
import { registerProfile } from "./routes/profile.ts";
import { registerPreviews } from "./routes/previews.ts";
import { createPreviews, type Previews } from "./previews/service.ts";
import { createWriter } from "./previews/writer.ts";
import { AVATAR_MAX_BYTES } from "./profile.ts";
import { registerStats } from "./routes/stats.ts";
import { createStats, type Stats } from "./stats/service.ts";

export type AppOptions = {
  config: Config;
  store: Store;
  log?: Logger;
  passwords?: Passwords;
  /** Outgoing mail. Defaults to Resend with RESEND_API_KEY (off when the key is empty). */
  mailer?: Mailer;
  now?: () => number;
  /** The TCP peer address. Defaults to the Node socket's remote address. */
  peer?: (c: C) => string | undefined;
  /** Relay ping and timeout intervals (tests use short ones). */
  relayTiming?: RelayTiming;
  /** Game previews (docs/game-previews.md). Defaults to the real service, off without ANTHROPIC_API_KEY. */
  previews?: Previews;
  /** NHL stats collector (docs/nhl-stats.md). Defaults to the real one on STATS_DB. */
  stats?: Stats;
};

/** Routes that use a bearer token or no credentials: open to every origin (Tizen and other web clients). */
export const OPEN_CORS_PATHS = [
  "/auth/key", "/auth/health", "/api/health", "/api/password", "/api/token",
  "/api/device/start", "/api/device/poll", "/api/refresh", "/api/signout", "/api/remote/key", "/api/previews",
];

const socketPeer = (c: C) => {
  try {
    return getConnInfo(c).remote.address;
  } catch {
    return undefined;
  }
};

export function createApp(opts: AppOptions) {
  const now = opts.now ?? Date.now;
  const ctx: Ctx = {
    config: opts.config,
    store: opts.store,
    log: opts.log ?? silentLogger,
    passwords: opts.passwords ?? createPasswords(),
    now,
    mailer: opts.mailer ?? createResendMailer(opts.config.resendApiKey, opts.config.mailFrom),
    limits: {
      password: createLimiter(8, FIFTEEN_MINUTES, now),
      passkey: createLimiter(8, FIFTEEN_MINUTES, now),
      token: createLimiter(8, FIFTEEN_MINUTES, now),
      device: createLimiter(8, FIFTEEN_MINUTES, now),
      start: createLimiter(10, FIFTEEN_MINUTES, now),
      challenge: createLimiter(60, FIFTEEN_MINUTES, now),
      emailIp: createLimiter(5, FIFTEEN_MINUTES, now),
      emailTo: createLimiter(3, 60 * 60 * 1000, now),
      emailDay: createLimiter(50, 24 * 60 * 60 * 1000, now),
      emailCheck: createLimiter(10, FIFTEEN_MINUTES, now),
    },
  };
  const clientIp = createClientIp(opts.config.trustProxy);
  const peer = opts.peer ?? socketPeer;

  const app = new Hono<Env>();

  app.use("*", async (c, next) => {
    c.set("ip", clientIp(peer(c), c.req.header("x-forwarded-for")));
    await next();
    // Everything is no-store except what a route marks cacheable (the fonts).
    if (!c.res.headers.has("Cache-Control")) c.header("Cache-Control", "no-store");
    c.header("X-Content-Type-Options", "nosniff");
    // "same-origin", not "no-referrer": with no-referrer browsers send "Origin: null" on our own form
    // posts (Continue on /authorize), and sameOrigin() then rejects them. Other sites still get no referrer.
    c.header("Referrer-Policy", "same-origin");
    c.header("X-Frame-Options", "DENY");
  });

  // key.zuxi.me during the move: its pages live on watchy.zuxi.me now. Same path and query, so old
  // app builds that open key.zuxi.me/authorize?… and old TV QR codes land on the new page. The API,
  // the relay and the well-known files are not redirected (a 301 turns a POST into a GET).
  app.use("*", async (c, next) => {
    if ((c.req.method === "GET" || c.req.method === "HEAD") && isMovedPage(c.req.path) && onLegacyHost(c, ctx)) {
      const url = new URL(c.req.url);
      return c.redirect(ctx.config.publicOrigin + url.pathname + url.search, 301);
    }
    await next();
  });

  // Avatar uploads have their own, larger limit (checked again in the route with a clearer message).
  const small = bodyLimit({ maxSize: 64 * 1024, onError: (c) => err(c, 413, "That request is too large.") });
  const avatar = bodyLimit({ maxSize: AVATAR_MAX_BYTES, onError: (c) => err(c, 413, "That image is too large.") });
  app.use("*", (c, next) => (c.req.path === "/api/me/avatar" ? avatar(c, next) : small(c, next)));

  const open = cors({ origin: "*", allowMethods: ["GET", "POST", "OPTIONS"], allowHeaders: ["Authorization", "Content-Type"], maxAge: 600 });
  for (const path of OPEN_CORS_PATHS) app.use(path, open);

  registerApi(app, ctx);
  registerPasskeys(app, ctx);
  registerNative(app, ctx);
  registerEmail(app, ctx);
  registerProfile(app, ctx);
  registerPages(app, ctx);
  registerRemote(app, ctx);
  const previews = opts.previews ?? createPreviews({
    db: opts.store.db, log: ctx.log, now,
    writer: createWriter(opts.config.anthropicApiKey),
    playlistUrl: `${opts.config.htvBaseUrl}/${opts.config.htvSecret}/playlist.m3u`,
    dailyLimit: opts.config.previewsDailyLimit,
    monthlyBudget: opts.config.previewsMonthlyBudget,
  });
  registerPreviews(app, ctx, previews);
  const stats = opts.stats ?? createStats({ config: opts.config, log: ctx.log, now });
  registerStats(app, ctx, stats);

  app.notFound((c) => err(c, 404, "Not found."));
  app.onError((e, c) => {
    ctx.log("http.error", { method: c.req.method, path: c.req.path, error: e }, "error");
    return err(c, 500, "Something went wrong. Try again.");
  });

  return Object.assign(app, { ctx, previews, stats, relay: createRelay(ctx, opts.relayTiming) });
}

