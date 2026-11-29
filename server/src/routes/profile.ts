// Display name, avatar and viewing preferences, plus "sign out other devices". Every client can
// use these with its device token; the website uses the key_session cookie.
// Contract: docs/pi-auth-service.md → Profile, avatar and preferences.

import type { Hono } from "hono";
import { sha256 } from "../crypto.ts";
import { authenticate, err, MSG, readJson, type Ctx, type Env } from "../http.ts";
import { imageInfo } from "../images.ts";
import {
  AVATAR_ICONS, AVATAR_MAX_BYTES, AVATAR_MAX_PX, DISPLAY_NAME_MAX, cleanDisplayName, mergePrefs, readPrefs, storedPrefs,
} from "../profile.ts";
import type { Store, User } from "../store.ts";

export type AvatarJson = { kind: "letter" } | { kind: "icon"; icon: string } | { kind: "image"; url: string };

/** The avatar as clients see it. An image URL changes whenever the image does. */
export function avatarJson(store: Store, user: User): AvatarJson {
  if (user.avatar?.startsWith("icon:")) return { kind: "icon", icon: user.avatar.slice(5) };
  if (user.avatar === "image") {
    const hash = store.avatarHash(user.id);
    if (hash) return { kind: "image", url: `/api/me/avatar?v=${hash.slice(0, 16)}` };
  }
  return { kind: "letter" };
}

export const profileJson = (store: Store, user: User) => ({
  display_name: user.display_name, avatar: avatarJson(store, user),
});

const TOO_BIG = `That image is too large. Use one under ${AVATAR_MAX_BYTES / 1024} KB and up to ${AVATAR_MAX_PX}×${AVATAR_MAX_PX} pixels.`;

export function registerProfile(app: Hono<Env>, ctx: Ctx) {
  const { store, log } = ctx;
  const fresh = (id: string) => store.userById(id)!;

  app.get("/api/me/profile", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    return c.json(profileJson(store, auth.user));
  });

  app.patch("/api/me/profile", async (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    if (!body) return err(c, 400, MSG.malformed);
    const { user } = auth;

    let name: string | null | undefined;
    if ("display_name" in body) {
      const v = body.display_name;
      if (v !== null && typeof v !== "string") return err(c, 400, MSG.malformed);
      const clean = v === null ? "" : cleanDisplayName(v);
      if (clean.length > DISPLAY_NAME_MAX) return err(c, 400, `Use ${DISPLAY_NAME_MAX} characters or fewer.`);
      name = clean || null;
    }

    let avatar: string | null | undefined;
    if ("avatar" in body) {
      const a = body.avatar as { kind?: unknown; icon?: unknown } | null;
      if (a?.kind === "letter") avatar = null;
      else if (a?.kind === "icon" && typeof a.icon === "string" && (AVATAR_ICONS as readonly string[]).includes(a.icon)) avatar = `icon:${a.icon}`;
      else if (a?.kind === "icon") return err(c, 400, "Pick one of the icons on the list.");
      else return err(c, 400, MSG.malformed);
    }

    if (name !== undefined) store.setDisplayName(user.id, name);
    if (avatar !== undefined) store.setAvatarChoice(user.id, avatar);
    if (name !== undefined || avatar !== undefined) log("profile.changed", { user: user.username, name: name !== undefined, avatar: avatar !== undefined });
    return c.json(profileJson(store, fresh(user.id)));
  });

  // The raw image bytes as the body (Content-Type image/png, image/jpeg or image/webp).
  app.put("/api/me/avatar", async (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    const declared = Number(c.req.header("content-length") ?? "0");
    if (declared > AVATAR_MAX_BYTES) return err(c, 413, TOO_BIG);
    const data = new Uint8Array(await c.req.arrayBuffer());
    if (data.length > AVATAR_MAX_BYTES) return err(c, 413, TOO_BIG);
    if (!data.length) return err(c, 400, "Choose an image to upload.");
    const info = imageInfo(data);
    if (!info) return err(c, 415, "Use a PNG, JPEG or WebP image.");
    if (info.width > AVATAR_MAX_PX || info.height > AVATAR_MAX_PX) return err(c, 400, TOO_BIG);
    store.setAvatarImage(auth.user.id, info.type, data, sha256(Buffer.from(data).toString("base64")));
    log("profile.changed", { user: auth.user.username, avatar: "image", bytes: data.length });
    return c.json(profileJson(store, fresh(auth.user.id)));
  });

  app.delete("/api/me/avatar", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    store.setAvatarChoice(auth.user.id, null);
    log("profile.changed", { user: auth.user.username, avatar: "letter" });
    return c.json(profileJson(store, fresh(auth.user.id)));
  });

  app.get("/api/me/avatar", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    const img = auth.user.avatar === "image" ? store.avatarImage(auth.user.id) : undefined;
    if (!img) return err(c, 404, "No avatar image.");
    const versioned = c.req.query("v") === img.hash.slice(0, 16);
    c.header("Content-Type", img.type);
    c.header("Content-Security-Policy", "default-src 'none'; sandbox");
    c.header("Cache-Control", versioned ? "private, max-age=31536000, immutable" : "private, no-cache");
    return c.body(Buffer.from(img.data));
  });

  app.get("/api/me/prefs", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    return c.json(readPrefs(auth.user.prefs));
  });

  app.patch("/api/me/prefs", async (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    const body = await readJson(c);
    if (!body) return err(c, 400, MSG.malformed);
    const merged = mergePrefs(readPrefs(auth.user.prefs), body);
    if ("error" in merged) return err(c, 400, merged.error);
    store.setPrefs(auth.user.id, storedPrefs(merged.prefs));
    return c.json(merged.prefs);
  });

  /** Signs out every other device and browser; this one stays signed in. */
  app.post("/api/devices/revoke-others", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    let revoked = 0;
    for (const d of store.listDevices(auth.user.id)) {
      if (d.id !== auth.device.id && store.revokeDevice(d.id)) revoked++;
    }
    log("device.revoked", { user: auth.user.username, count: revoked, by: "revoke_others" });
    return c.json({ revoked });
  });
}
