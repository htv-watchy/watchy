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
  };
}
