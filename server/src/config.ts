// Settings come from the environment, so one compose `.env` configures the stream host and
// this service together. See docs/pi-auth-service.md → Backend service.

export type Config = {
  htvSecret: string;
  htvBaseUrl: string;
  publicOrigin: string;
  rpId: string;
  /**
   * The old public origin (key.zuxi.me) while accounts move to watchy.zuxi.me. Empty: off. On
   * this host, pages answer 301 to `publicOrigin`; the API, the relay and the well-known files stay.
   */
  legacyOrigin: string;
  /** The RP ID passkeys made on `legacyOrigin` belong to. Defaults to its host; empty when off. */
  legacyRpId: string;
  keyDb: string;
  port: number;
  trustProxy: string[];
  allowedReturnOrigins: string[];
  appleAppIds: string[];
  androidPackage: string;
  androidCertSha256: string[];
  htvUsers: string;
  /** Resend API key. Empty: email is off (sign-up, email verification and recovery answer 503). */
  resendApiKey: string;
  mailFrom: string;
  /** Anthropic API key for game previews. Empty: previews are off (games have no description). */
  anthropicApiKey: string;
  /** Most preview model calls a day (PREVIEWS_DAILY_LIMIT, default 150). */
  previewsDailyLimit: number;
  /** No preview model calls once this month's spend reaches this, in USD (PREVIEWS_MONTHLY_BUDGET_USD, default 10). */
  previewsMonthlyBudget: number;
  /** The NHL stats database (STATS_DB, default /data/stats.db). docs/nhl-stats.md. */
  statsDb: string;
  /** Which boards and tables to pull (STATS_CATEGORIES; default: all). */
  statsCategories: string | undefined;
  /** Pull after each final and nightly (STATS_SCHEDULE=on). Off by default: pulls are manual. */
  statsSchedule: boolean;
  /** UTC hour of the nightly catch-up (STATS_NIGHTLY_HOUR_UTC, default 10, about 5 AM Eastern). */
  statsNightlyHourUtc: number;
  /** Least time between two NHL requests, in ms (STATS_GAP_MS, default 1000). */
  statsGapMs: number;
};

const list = (v: string | undefined) =>
  (v ?? "").split(",").map((s) => s.trim()).filter(Boolean);

const origin = (v: string | undefined, fallback: string) => {
  const raw = (v ?? "").trim() || fallback;
  return new URL(raw).origin;
};

function legacy(env: Record<string, string | undefined>) {
  const raw = (env.LEGACY_ORIGIN ?? "").trim();
  if (!raw) return { legacyOrigin: "", legacyRpId: "" };
  const legacyOrigin = new URL(raw).origin;
  return { legacyOrigin, legacyRpId: (env.LEGACY_RP_ID ?? "").trim() || new URL(legacyOrigin).hostname };
}

export function loadConfig(env: Record<string, string | undefined> = process.env): Config {
  return {
    htvSecret: (env.HTV_SECRET ?? "").trim(),
    htvBaseUrl: ((env.HTV_BASE_URL ?? "").trim() || "https://tv.zuxi.me").replace(/\/+$/, ""),
    publicOrigin: origin(env.PUBLIC_ORIGIN, "https://key.zuxi.me"),
    rpId: (env.RP_ID ?? "").trim() || "key.zuxi.me",
    ...legacy(env),
    keyDb: (env.KEY_DB ?? "").trim() || "/data/key.db",
    port: Number(env.PORT) || 8790,
    trustProxy: list(env.TRUST_PROXY),
    allowedReturnOrigins: list(env.ALLOWED_RETURN_ORIGINS ?? "https://watchy.zuxi.me").map((o) => new URL(o).origin),
    appleAppIds: list(env.APPLE_APP_IDS),
    androidPackage: (env.ANDROID_PACKAGE ?? "").trim(),
    androidCertSha256: list(env.ANDROID_CERT_SHA256),
    htvUsers: env.HTV_USERS ?? "",
    resendApiKey: (env.RESEND_API_KEY ?? "").trim(),
    mailFrom: (env.MAIL_FROM ?? "").trim() || "Watchy <noreply@notifications.zuxi.me>",
    anthropicApiKey: (env.ANTHROPIC_API_KEY ?? "").trim(),
    previewsDailyLimit: Math.max(0, Math.floor(Number(env.PREVIEWS_DAILY_LIMIT ?? "150"))) || 150,
    previewsMonthlyBudget: Number(env.PREVIEWS_MONTHLY_BUDGET_USD) > 0 ? Number(env.PREVIEWS_MONTHLY_BUDGET_USD) : 10,
    statsDb: (env.STATS_DB ?? "").trim() || "/data/stats.db",
    statsCategories: (env.STATS_CATEGORIES ?? "").trim() || undefined,
    statsSchedule: /^(on|1|true|yes)$/i.test((env.STATS_SCHEDULE ?? "").trim()),
    statsNightlyHourUtc: (() => { const h = Number(env.STATS_NIGHTLY_HOUR_UTC ?? "10"); return Number.isInteger(h) && h >= 0 && h < 24 ? h : 10; })(),
    statsGapMs: Math.max(250, Number(env.STATS_GAP_MS) || 1000),
  };
}
