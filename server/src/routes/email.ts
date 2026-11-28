// Email-verified accounts: sign-up from the allowlist, adding an email to an existing account,
// recovery by email, and the admin allowlist. See docs/pi-auth-service.md → Email and sign-up.
//
// Codes are 6 digits, mailed, valid 10 minutes and 5 tries. The page keeps an opaque `flow`
// handle; the code alone is useless without it. Sign-up and recovery answer the same way
// whether or not the address is invited or has an account, so the pages don't reveal either.

import type { Hono } from "hono";
import { randomInt } from "node:crypto";
import { browserName, iso } from "../devices.ts";
import { USERNAME_RE } from "../htvusers.ts";
import { MSG, authenticate, err, readJson, sameOrigin, setSession, str, type C, type Ctx, type Env } from "../http.ts";
import { codeMail, inviteMail, type Mail } from "../mail.ts";
import { EMAIL_CODE_TTL, type EmailPurpose, type User } from "../store.ts";

export const MAX_CODE_TRIES = 5;
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]+$/;
const PURPOSES: readonly EmailPurpose[] = ["signup", "verify", "recover"];

/** Lower-cased and trimmed, or null when it isn't an email address. */
export const cleanEmail = (v: unknown): string | null => {
  if (typeof v !== "string") return null;
  const e = v.trim().toLowerCase();
  return e.length <= 254 && EMAIL_RE.test(e) ? e : null;
};

const newCode = () => String(randomInt(0, 1_000_000)).padStart(6, "0");

const NO_MAIL = "Email isn't set up on this Watchy server yet.";
const SEND_FAILED = "The email couldn't be sent. Try again in a few minutes.";
const WRONG_CODE = "That code isn't right. Check the email and try again.";
const CODE_GONE = "That code has expired or was tried too many times. Send a new one.";

export function registerEmail(app: Hono<Env>, ctx: Ctx) {
  const { store, log, mailer, limits } = ctx;

  /** Counts toward the daily cap, then sends. False when the cap is used up or the send fails. */
  async function send(m: Mail, kind: string): Promise<boolean> {
    if (limits.emailDay.blocked("all")) {
      log("mail.capped", { kind }, "warn");
      return false;
    }
    limits.emailDay.hit("all");
    try {
      await mailer.send(m);
      log("mail.sent", { kind });
      return true;
    } catch (e) {
      log("mail.fail", { kind, error: e }, "error");
      return false;
    }
  }

  const newSession = (c: C, user: User) => {
    const { token } = store.addDevice(user.id, { kind: "web", platform: "web", name: browserName(c.req.header("user-agent")), version: "" }, true);
    setSession(c, token);
  };

  // ---- Send a code ----------------------------------------------------------------------
  app.post("/api/email/start", async (c) => {
    if (!sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const body = await readJson(c);
    const purpose = body?.purpose as EmailPurpose;
    const email = cleanEmail(body?.email);
    if (!body || !PURPOSES.includes(purpose)) return err(c, 400, MSG.malformed);
    if (!email) return err(c, 400, "Enter a valid email address.");

    let user: User | undefined;
    if (purpose === "verify") {
      const auth = authenticate(c, ctx, { cookie: true });
      if (auth instanceof Response) return auth;
      user = auth.user;
      if (user.email === email) return err(c, 400, "That's already the email on your account.");
      const other = store.userByEmail(email);
      if (other && other.id !== user.id) return err(c, 409, "That email is on another Watchy account.");
    }
    if (!mailer.enabled) return err(c, 503, NO_MAIL);

    const ip = c.get("ip");
    if (limits.emailIp.blocked(ip) || limits.emailTo.blocked(email)) return err(c, 429, "Too many codes sent. Wait a few minutes and try again.");
    limits.emailIp.hit(ip);
    limits.emailTo.hit(email);

    // Who actually gets a code. Everyone else gets a flow whose code was never sent.
    let target: User | null = null;
    let deliver = false;
    if (purpose === "signup") deliver = store.isAllowed(email) && !store.userByEmail(email);
    else if (purpose === "recover") {
      const owner = store.userByEmail(email);
      if (owner && !owner.disabled_at) { target = owner; deliver = true; }
    } else { target = user!; deliver = true; }

    const code = newCode();
    const flow = store.addEmailCode(purpose, email, target?.id ?? null, code, EMAIL_CODE_TTL);
    if (deliver && !(await send(codeMail(email, purpose, code), purpose))) {
      store.deleteEmailFlow(flow);
      return err(c, 502, SEND_FAILED);
    }
    if (!deliver) log("email.not_sent", { purpose });
    return c.json({ flow, expires_in: EMAIL_CODE_TTL / 1000 });
  });

  // ---- Check a code ---------------------------------------------------------------------
  app.post("/api/email/verify", async (c) => {
    if (!sameOrigin(c, ctx)) return err(c, 403, MSG.forbidden);
    const ip = c.get("ip");
    if (limits.emailCheck.blocked(ip)) return err(c, 429, MSG.tooMany);
    const body = await readJson(c);
    const flowId = str(body?.flow, 200);
    const code = typeof body?.code === "string" ? body.code.replace(/\s/g, "") : "";
    if (!flowId) return err(c, 400, MSG.malformed);
    if (!/^\d{6}$/.test(code)) return err(c, 400, "Enter the 6-digit code from the email.");
    const flow = store.emailFlow(flowId);
    if (!flow) return err(c, 400, CODE_GONE);

    // Checked before the code, so a taken username doesn't use up a try.
    let username = "";
    let auth;
    if (flow.purpose === "signup") {
      username = (typeof body?.username === "string" ? body.username : "").trim().toLowerCase();
      if (!USERNAME_RE.test(username)) return err(c, 400, "Pick a username: lower-case letters, digits, '.', '_' or '-', up to 64 characters.");
      if (store.userByName(username)) return err(c, 409, "That username is taken. Pick another one.");
    } else if (flow.purpose === "verify") {
      auth = authenticate(c, ctx, { cookie: true });
      if (auth instanceof Response) return auth;
      if (auth.user.id !== flow.user_id) return err(c, 400, CODE_GONE);
    }

    const result = store.checkEmailCode(flowId, code, MAX_CODE_TRIES);
    if (result !== "ok") {
      limits.emailCheck.hit(ip);
      log("auth.fail", { reason: "bad_email_code", method: `email_${flow.purpose}` });
      return err(c, 400, result === "wrong" ? WRONG_CODE : CODE_GONE);
    }
    store.deleteEmailFlow(flowId);

    if (flow.purpose === "signup") {
      // Checked again: the list or the accounts may have changed while the code was out.
      if (!store.isAllowed(flow.email) || store.userByEmail(flow.email)) return err(c, 400, CODE_GONE);
      let user: User;
      try {
        user = store.tx(() => {
          const u = store.addUser(username);
          store.setEmail(u.id, flow.email);
          return store.userById(u.id)!;
        });
      } catch {
        return err(c, 409, "That username is taken. Pick another one.");
      }
      newSession(c, user);
      log("user.signed_up", { user: user.username });
      log("auth.ok", { user: user.username, method: "email_signup", kind: "session" });
      return c.json({ ok: true, username: user.username });
    }

    if (flow.purpose === "verify") {
      const user = (auth as Exclude<typeof auth, Response | undefined>).user;
      const other = store.userByEmail(flow.email);
      if (other && other.id !== user.id) return err(c, 409, "That email is on another Watchy account.");
      store.setEmail(user.id, flow.email);
      log("email.verified", { user: user.username });
      return c.json({ ok: true, email: flow.email });
    }

    // recover
    const user = flow.user_id ? store.userById(flow.user_id) : undefined;
    if (!user || user.disabled_at || user.email !== flow.email) return err(c, 400, CODE_GONE);
    newSession(c, user);
    log("auth.ok", { user: user.username, method: "email_recovery", kind: "session" });
    return c.json({ ok: true, username: user.username });
  });

  // ---- Admin: the sign-up allowlist -----------------------------------------------------
  const admin = (c: C) => {
    const auth = authenticate(c, ctx, { cookie: true });
    if (auth instanceof Response) return auth;
    return auth.user.is_admin ? auth : err(c, 403, "Only the admin account can do this.");
  };

  app.get("/api/admin/allowlist", (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    return c.json(store.listAllowed().map((a) => ({ email: a.email, added_at: iso(a.added_at), username: a.username })));
  });

  app.post("/api/admin/allowlist", async (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    const email = cleanEmail(body?.email);
    if (!email) return err(c, 400, "Enter a valid email address.");
    const added = store.allowEmail(email, auth.user.username);
    if (added) log("allowlist.added", { by: auth.user.username });
    let invited = false;
    if (body?.invite === true && !store.userByEmail(email)) {
      if (!mailer.enabled) return c.json({ email, added, invited, error: NO_MAIL }, added ? 201 : 200);
      const link = `${ctx.config.publicOrigin}/signup?email=${encodeURIComponent(email)}`;
      invited = await send(inviteMail(email, link), "invite");
      if (!invited) return c.json({ email, added, invited, error: SEND_FAILED }, added ? 201 : 200);
    }
    return c.json({ email, added, invited }, added ? 201 : 200);
  });

  app.delete("/api/admin/allowlist/:email", (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    const email = cleanEmail(decodeURIComponent(c.req.param("email") ?? ""));
    if (!email || !store.disallowEmail(email)) return err(c, 404, "That email isn't on the list.");
    log("allowlist.removed", { by: auth.user.username });
    return c.body(null, 204);
  });
}
