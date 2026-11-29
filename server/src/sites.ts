// The two hosts during the move from key.zuxi.me to watchy.zuxi.me (docs/pi-auth-service.md →
// Moving to watchy.zuxi.me). The request's Host header says which one is serving: the reverse
// proxy must pass it through. With LEGACY_ORIGIN unset there is one host and nothing changes.

import type { C, Ctx } from "./http.ts";
import type { Passkey } from "./store.ts";

/** True when this request came in on the legacy host (key.zuxi.me). */
export function onLegacyHost(c: C, ctx: Ctx): boolean {
  const { legacyOrigin, publicOrigin } = ctx.config;
  if (!legacyOrigin || legacyOrigin === publicOrigin) return false;
  let host: string;
  try {
    host = new URL(c.req.url).host;
  } catch {
    return false;
  }
  return host === new URL(legacyOrigin).host;
}

/** The origin of the host serving this request: what a same-origin request's Origin header is. */
export const siteOrigin = (c: C, ctx: Ctx) => (onLegacyHost(c, ctx) ? ctx.config.legacyOrigin : ctx.config.publicOrigin);

/** The RP ID new passkeys and default sign-ins use on this host. */
export const siteRpId = (c: C, ctx: Ctx) => (onLegacyHost(c, ctx) ? ctx.config.legacyRpId : ctx.config.rpId);

/**
 * The RP ID for a sign-in ceremony. `legacy` asks for the old RP ID from the new host: the
 * browser allows that through /.well-known/webauthn (Related Origin Requests), the phone app
 * through its Associated Domains and assetlinks for both hosts.
 */
export const signInRpId = (c: C, ctx: Ctx, legacy: boolean) =>
  legacy && ctx.config.legacyRpId ? ctx.config.legacyRpId : siteRpId(c, ctx);

/** Every RP ID an assertion or registration may carry. */
export const allRpIds = (ctx: Ctx) => [...new Set([ctx.config.rpId, ctx.config.legacyRpId].filter(Boolean))];

/** Every web origin a passkey response may carry. */
export const webOrigins = (ctx: Ctx) => [...new Set([ctx.config.publicOrigin, ctx.config.legacyOrigin].filter(Boolean))];

/**
 * The RP ID a stored passkey belongs to. Passkeys from before the move have none stored: they
 * were made for the legacy RP ID (or, before the move is configured, for the only one).
 */
export const passkeyRpId = (ctx: Ctx, p: Passkey) => p.rp_id || ctx.config.legacyRpId || ctx.config.rpId;

/** An old passkey: one the person should replace with a passkey for the new RP ID. */
export const isLegacyPasskey = (ctx: Ctx, p: Passkey) => passkeyRpId(ctx, p) !== ctx.config.rpId;

/** The person has old passkeys and no new one yet: the site and the app offer a one-tap re-add. */
export function needsPasskeyUpgrade(ctx: Ctx, userId: string): boolean {
  if (!ctx.config.legacyRpId) return false;
  const keys = ctx.store.passkeysOf(userId);
  return keys.some((p) => isLegacyPasskey(ctx, p)) && !keys.some((p) => !isLegacyPasskey(ctx, p));
}

/** Page paths that move to the website. On the legacy host a GET answers 301 to the same path there. */
export const MOVED_PAGES = ["/", "/login", "/signup", "/recover", "/authorize", "/link", "/setup", "/account", "/admin"];

export const isMovedPage = (path: string) =>
  MOVED_PAGES.includes(path) || MOVED_PAGES.some((p) => p !== "/" && path.startsWith(p + "/"));
