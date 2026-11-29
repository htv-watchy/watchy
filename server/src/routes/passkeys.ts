// Migration step 2: passkey sign-in on key.zuxi.me, passkey and password management.
// See docs/pi-auth-service.md → Passkey sign-in, Passkey and password management.

import type { Hono } from "hono";
import { deleteCookie, getCookie, setCookie } from "hono/cookie";
import {
  generateAuthenticationOptions, generateRegistrationOptions, verifyAuthenticationResponse, verifyRegistrationResponse,
  type AuthenticationResponseJSON, type RegistrationResponseJSON,
} from "@simplewebauthn/server";
import { browserName, iso } from "../devices.ts";
import { MSG, authenticate, err, readJson, sameOrigin, setSession, str, type C, type Ctx, type Env } from "../http.ts";
import { checkNewPassword } from "../passwords.ts";
import { allRpIds, isLegacyPasskey, needsPasskeyUpgrade, signInRpId, siteRpId, webOrigins } from "../sites.ts";
import { CHALLENGE_TTL, type Passkey, type User } from "../store.ts";

const CHALLENGE_COOKIE = "watchy_chal";
const UNKNOWN_PASSKEY = "That passkey isn't registered.";

/** `legacy`: made for key.zuxi.me before the move; the site asks the person to replace it. */
const passkeyJson = (ctx: Ctx, p: Passkey) => ({
  id: p.credential_id, name: p.name, created_at: iso(p.created_at), last_used_at: iso(p.last_used_at), legacy: isLegacyPasskey(ctx, p),
});

/**
 * Checks a passkey assertion against a challenge: the credential, its user, the origin, the RP ID
 * and the clone counter. Shared by the web sign-in and the native app sign-in.
 * Returns the user, or the response from `fail`.
 */
export async function checkAssertion(
  ctx: Ctx, credential: AuthenticationResponseJSON, challenge: string, origins: string[], requireUV: boolean,
  fail: (reason: string) => Response,
): Promise<User | Response> {
  const { store, log } = ctx;
  const passkey = store.passkeyById(credential.id);
  if (!passkey) return fail("unknown_passkey");
  const user = store.userById(passkey.user_id);
  if (!user || user.disabled_at) return fail("no_user");
  const handle = credential.response?.userHandle;
  if (handle && handle !== user.webauthn_handle) return fail("handle_mismatch");

  let result;
  try {
    result = await verifyAuthenticationResponse({
      response: credential,
      expectedChallenge: challenge,
      expectedOrigin: origins,
      // Either RP ID during the move: passkeys made for key.zuxi.me and for watchy.zuxi.me.
      expectedRPID: allRpIds(ctx),
      // Counter 0 turns the library's own counter check off; the clone check is below, so it can be logged.
      credential: { id: passkey.credential_id, publicKey: new Uint8Array(passkey.public_key), counter: 0, transports: passkey.transports ? (passkey.transports.split(",") as never) : undefined },
      requireUserVerification: requireUV,
    });
  } catch {
    return fail("bad_assertion");
  }
  if (!result.verified) return fail("bad_assertion");
  const { newCounter } = result.authenticationInfo;
  if (passkey.sign_count !== 0 && newCounter <= passkey.sign_count) {
    log("auth.passkey_clone", { user: user.username, passkey: passkey.name });
    return fail("passkey_clone");
  }
  store.usePasskey(passkey.credential_id, newCounter, result.authenticationInfo.rpID);
  return user;
}

/** The registration options for a signed-in user (web and native share them). */
export function registrationOptions(ctx: Ctx, user: User, userVerification: "preferred" | "required", rpId: string) {
  const existing = ctx.store.passkeysOf(user.id);
  return generateRegistrationOptions({
    rpName: "Watchy",
    rpID: rpId,
    userID: new Uint8Array(Buffer.from(user.webauthn_handle, "base64url")),
    userName: user.username,
    userDisplayName: user.username,
    timeout: 60000,
    attestationType: "none",
    excludeCredentials: existing.map((p) => ({ id: p.credential_id, transports: p.transports ? p.transports.split(",") as never : undefined })),
    authenticatorSelection: { residentKey: "required", userVerification },
    supportedAlgorithmIDs: [-7, -257],
  });
}

/**
 * Verifies a registration response and stores the new passkey. Returns `{id, name}`, or an error
 * message for a 400.
 */
export async function savePasskey(
  ctx: Ctx, user: User, credential: RegistrationResponseJSON, challenge: string, origins: string[], requireUV: boolean, name: string,
): Promise<{ id: string; name: string } | string> {
  let result;
  try {
    result = await verifyRegistrationResponse({
      response: credential,
      expectedChallenge: challenge,
      expectedOrigin: origins,
      expectedRPID: allRpIds(ctx),
      requireUserVerification: requireUV,
      supportedAlgorithmIDs: [-7, -257],
    });
  } catch {
    return "That passkey couldn't be added. Try again.";
  }
  if (!result.verified) return "That passkey couldn't be added. Try again.";
  const cred = result.registrationInfo.credential;
  if (ctx.store.passkeyById(cred.id)) return "That passkey is already added.";
  ctx.store.addPasskey({
    credential_id: cred.id, user_id: user.id, public_key: cred.publicKey, sign_count: cred.counter,
    transports: (cred.transports ?? []).join(","), name, rp_id: result.registrationInfo.rpID ?? null,
  });
  ctx.log("passkey.added", { user: user.username });
  return { id: cred.id, name };
}

export const cleanName = (v: unknown) =>
  typeof v === "string" ? v.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim().slice(0, 60) : "";

function setChallenge(c: C, id: string) {
  setCookie(c, CHALLENGE_COOKIE, id, {
    httpOnly: true, secure: true, sameSite: "Strict", path: "/api/passkey", maxAge: CHALLENGE_TTL / 1000,
  });
}

/** The challenge tied to this browser, used once. */
function takeChallenge(c: C, ctx: Ctx, purpose: "auth" | "register") {
  const id = getCookie(c, CHALLENGE_COOKIE);
  deleteCookie(c, CHALLENGE_COOKIE, { path: "/api/passkey", secure: true });
  return id ? ctx.store.takeChallenge(id, purpose) : undefined;
}

/** A passkey's default name, from the browser that made it: "Passkey on iPhone". */
const defaultName = (ua: string | undefined) => {
  const name = browserName(ua);
  const on = name.split(" on ")[1];
  return on ? `Passkey on ${on}` : "Passkey";
};

export function registerPasskeys(app: Hono<Env>, ctx: Ctx) {
  const { store, log, config } = ctx;

  // ---- Sign-in ------------------------------------------------------------------------
  app.post("/api/passkey/options", async (c) => {
    if (!sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const ip = c.get("ip");
    if (ctx.limits.challenge.blocked(ip)) return err(c, 429, MSG.tooMany);
    ctx.limits.challenge.hit(ip);
    // Discoverable credentials: no username, empty allowCredentials, so autofill can offer passkeys.
    // {"legacy": true} asks for a key.zuxi.me passkey from watchy.zuxi.me (Related Origin Requests).
    const body = await readJson(c, true);
    const options = await generateAuthenticationOptions({
      rpID: signInRpId(c, ctx, body?.legacy === true), timeout: 60000, userVerification: "preferred", allowCredentials: [],
    });
    setChallenge(c, store.addChallenge("auth", options.challenge, null));
    return c.json({ ...options, allowCredentials: [] });
  });

  app.post("/api/passkey/verify", async (c) => {
    if (!sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const ip = c.get("ip");
    if (ctx.limits.passkey.blocked(ip)) return err(c, 429, MSG.tooMany);
    const fail = (reason: string, message = UNKNOWN_PASSKEY) => {
      ctx.limits.passkey.hit(ip);
      log("auth.fail", { reason, method: "passkey" });
      return err(c, 401, message);
    };
    const body = await readJson(c);
    const credential = body?.credential as AuthenticationResponseJSON | undefined;
    if (!credential || typeof credential !== "object" || typeof credential.id !== "string") return err(c, 400, MSG.malformed);
    const challenge = takeChallenge(c, ctx, "auth");
    if (!challenge) return fail("no_challenge", "That took too long. Try again.");
    const user = await checkAssertion(ctx, credential, challenge.challenge, webOrigins(ctx), false, fail);
    if (user instanceof Response) return user;
    const { token } = store.addDevice(user.id, { kind: "web", platform: "web", name: browserName(c.req.header("user-agent")), version: "" }, true);
    setSession(c, token);
    log("auth.ok", { user: user.username, method: "passkey", kind: "session" });
    return c.json({ ok: true, username: user.username, passkey_upgrade: needsPasskeyUpgrade(ctx, user.id) });
  });

  // ---- Management (session cookie only) -------------------------------------------------
  const session = (c: C) => authenticate(c, ctx, { cookie: true });

  app.post("/api/passkey/register/options", async (c) => {
    const auth = session(c);
    if (auth instanceof Response) return auth;
    const options = await registrationOptions(ctx, auth.user, "preferred", siteRpId(c, ctx));
    setChallenge(c, store.addChallenge("register", options.challenge, auth.user.id));
    return c.json(options);
  });

  app.post("/api/passkey/register/verify", async (c) => {
    const auth = session(c);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    const credential = body?.credential as RegistrationResponseJSON | undefined;
    if (!credential || typeof credential !== "object" || typeof credential.id !== "string") return err(c, 400, MSG.malformed);
    const challenge = takeChallenge(c, ctx, "register");
    if (!challenge || challenge.user_id !== auth.user.id) return err(c, 400, "That took too long. Try again.");
    const name = cleanName(body?.name) || defaultName(c.req.header("user-agent"));
    const saved = await savePasskey(ctx, auth.user, credential, challenge.challenge, webOrigins(ctx), false, name);
    if (typeof saved === "string") return err(c, 400, saved);
    return c.json(saved);
  });

  app.get("/api/passkeys", (c) => {
    const auth = session(c);
    if (auth instanceof Response) return auth;
    return c.json(store.passkeysOf(auth.user.id).map((p) => passkeyJson(ctx, p)));
  });

  const ownPasskey = (c: C, userId: string) => {
    const p = store.passkeyById(c.req.param("id") ?? "");
    return p && p.user_id === userId ? p : undefined;
  };

  app.patch("/api/passkeys/:id", async (c) => {
    const auth = session(c);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    const name = cleanName(body?.name);
    if (!name) return err(c, 400, "Give the passkey a name.");
    const p = ownPasskey(c, auth.user.id);
    if (!p) return err(c, 404, "That passkey isn't on your account.");
    store.renamePasskey(p.credential_id, name);
    return c.json({ id: p.credential_id, name });
  });

  app.delete("/api/passkeys/:id", (c) => {
    const auth = session(c);
    if (auth instanceof Response) return auth;
    const p = ownPasskey(c, auth.user.id);
    if (!p) return err(c, 404, "That passkey isn't on your account.");
    if (!auth.user.password_hash && store.passkeysOf(auth.user.id).length <= 1) {
      return err(c, 400, "Add a password or another passkey first.");
    }
    store.removePasskey(p.credential_id);
    log("passkey.removed", { user: auth.user.username });
    return c.body(null, 204);
  });

  app.post("/api/password/change", async (c) => {
    const auth = session(c);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    if (!body) return err(c, 400, MSG.malformed);
    const next = body.new;
    if (auth.user.password_hash) {
      const ip = c.get("ip");
      if (ctx.limits.password.blocked(ip)) return err(c, 429, MSG.tooMany);
      const current = str(body.current);
      if (current === null || !(await ctx.passwords.verify(current, auth.user.password_hash))) {
        ctx.limits.password.hit(ip);
        log("auth.fail", { reason: "bad_password", method: "password_change" });
        return err(c, 401, "Current password is wrong.");
      }
    }
    const problem = checkNewPassword(next);
    if (problem) return err(c, 400, problem);
    store.setPasswordHash(auth.user.id, await ctx.passwords.hash(next as string));
    log("password.changed", { user: auth.user.username });
    return c.json({ ok: true });
  });
}
