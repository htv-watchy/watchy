// Native passkeys in the phone app (Face ID, Touch ID, fingerprint): the app calls the OS passkey
// API (ASAuthorization on iOS, Credential Manager on Android) with rp.id key.zuxi.me, then sends
// the result here. No browser and no cookie: the challenge travels as `challenge_id`.
// See docs/pi-auth-service.md → Native passkeys in the phone app.

import type { Hono } from "hono";
import { generateAuthenticationOptions, type AuthenticationResponseJSON, type RegistrationResponseJSON } from "@simplewebauthn/server";
import { parseDevice } from "../devices.ts";
import { MSG, appBody, authenticate, err, readJson, str, type C, type Ctx, type Env } from "../http.ts";
import { needsPasskeyUpgrade, signInRpId, siteRpId, webOrigins } from "../sites.ts";
import { checkAssertion, cleanName, registrationOptions, savePasskey } from "./passkeys.ts";

const UNKNOWN_PASSKEY = "That passkey isn't registered.";
const TOO_SLOW = "That took too long. Try again.";

/**
 * The origin an Android app's passkey response carries: `android:apk-key-hash:` and the
 * base64url SHA-256 of its signing certificate. `fingerprint` is the hex form in assetlinks.json
 * (`AB:CD:…`).
 */
export function androidOrigin(fingerprint: string): string | undefined {
  const hex = fingerprint.replace(/:/g, "").trim();
  if (!/^[0-9a-fA-F]{64}$/.test(hex)) return undefined;
  return `android:apk-key-hash:${Buffer.from(hex, "hex").toString("base64url")}`;
}

/** Origins a native response may carry: key.zuxi.me (iOS, and Android via the web origin) and each Android signing cert. */
export function nativeOrigins(ctx: Ctx): string[] {
  const android = ctx.config.androidCertSha256.map(androidOrigin).filter((o): o is string => !!o);
  return [...webOrigins(ctx), ...android];
}

const isCredential = (v: unknown): v is { id: string } =>
  !!v && typeof v === "object" && typeof (v as { id?: unknown }).id === "string";

export function registerNative(app: Hono<Env>, ctx: Ctx) {
  const { store, log } = ctx;

  // ---- Sign-in ------------------------------------------------------------------------
  app.post("/api/passkey/native/options", async (c) => {
    const ip = c.get("ip");
    if (ctx.limits.challenge.blocked(ip)) return err(c, 429, MSG.tooMany);
    ctx.limits.challenge.hit(ip);
    // Discoverable credentials, and user verification required: the OS asks for Face ID or a fingerprint.
    // On watchy.zuxi.me, {"legacy": true} asks for a key.zuxi.me passkey (the app's fallback when
    // none is found for watchy.zuxi.me). Old builds call key.zuxi.me and get key.zuxi.me.
    const body = await readJson(c, true);
    const options = await generateAuthenticationOptions({
      rpID: signInRpId(c, ctx, body?.legacy === true), timeout: 60000, userVerification: "required", allowCredentials: [],
    });
    const challengeId = store.addChallenge("native_auth", options.challenge, null);
    return c.json({ challenge_id: challengeId, ...options, allowCredentials: [] });
  });

  app.post("/api/passkey/native/verify", async (c) => {
    const ip = c.get("ip");
    if (ctx.limits.passkey.blocked(ip)) return err(c, 429, MSG.tooMany);
    const fail = (reason: string, message = UNKNOWN_PASSKEY) => {
      ctx.limits.passkey.hit(ip);
      log("auth.fail", { reason, method: "native_passkey" });
      return err(c, 401, message);
    };
    const body = await readJson(c);
    const challengeId = str(body?.challenge_id, 200);
    const device = parseDevice(body?.device, "app");
    if (!challengeId || !isCredential(body?.credential) || !device || device.kind !== "app") return err(c, 400, MSG.malformed);
    const challenge = store.takeChallenge(challengeId, "native_auth");
    if (!challenge) return fail("no_challenge", TOO_SLOW);
    const user = await checkAssertion(ctx, body.credential as AuthenticationResponseJSON, challenge.challenge, nativeOrigins(ctx), true, (r) => fail(r));
    if (user instanceof Response) return user;
    const { device: d, token } = store.addDevice(user.id, device);
    log("auth.ok", { user: user.username, method: "native_passkey", kind: d.kind });
    return c.json({ ...appBody(ctx, token, d.id, user.username), passkey_upgrade: needsPasskeyUpgrade(ctx, user.id) });
  });

  // ---- Adding a passkey from the app (device token) ------------------------------------
  const bearer = (c: C) => authenticate(c, ctx, { bearer: true });

  app.post("/api/passkey/native/register/options", async (c) => {
    const auth = bearer(c);
    if (auth instanceof Response) return auth;
    const options = await registrationOptions(ctx, auth.user, "required", siteRpId(c, ctx));
    const challengeId = store.addChallenge("native_register", options.challenge, auth.user.id);
    return c.json({ challenge_id: challengeId, ...options });
  });

  app.post("/api/passkey/native/register/verify", async (c) => {
    const auth = bearer(c);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    const challengeId = str(body?.challenge_id, 200);
    if (!challengeId || !isCredential(body?.credential)) return err(c, 400, MSG.malformed);
    const challenge = store.takeChallenge(challengeId, "native_register");
    if (!challenge || challenge.user_id !== auth.user.id) return err(c, 400, TOO_SLOW);
    const name = cleanName(body?.name) || `Passkey on ${auth.device.name}`.slice(0, 60);
    const saved = await savePasskey(ctx, auth.user, body.credential as RegistrationResponseJSON, challenge.challenge, nativeOrigins(ctx), true, name);
    if (typeof saved === "string") return err(c, 400, saved);
    return c.json(saved);
  });
}
