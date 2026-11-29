// The one account store (docs/pi-auth-service.md → Account store and admin CLI).
// A SQLite file on the /data volume, shared by the server and the admin CLI (WAL mode).
// Times are milliseconds since the epoch. Tokens and codes are stored as SHA-256 only.

import { DatabaseSync } from "node:sqlite";
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";
import { newDeviceToken, newId, newUserCode, randomToken, safeEqual, sha256 } from "./crypto.ts";

/** The account's remote key (docs/remote-control.md → Remote key). Served to its devices, so kept as is. */
export type RemoteKey = { key: string; key_id: string };

export const DAY = 24 * 60 * 60 * 1000;
/** Device tokens expire after 90 days without use; each use renews them. */
export const TOKEN_IDLE = 90 * DAY;
/** The key.zuxi.me browser session (`key_session`) lasts 30 days, renewed on use. */
export const SESSION_IDLE = 30 * DAY;
export const SETUP_TTL = DAY;
export const HANDOFF_TTL = 60 * 1000;
export const DEVICE_CODE_TTL = 10 * 60 * 1000;
export const CHALLENGE_TTL = 5 * 60 * 1000;
/** Emailed codes last 10 minutes. */
export const EMAIL_CODE_TTL = 10 * 60 * 1000;

export type DeviceKind = "web" | "app" | "tv";
export const DEVICE_KINDS: readonly DeviceKind[] = ["web", "app", "tv"];
export const PLATFORMS = ["web", "macos", "windows", "linux", "ios", "android", "androidtv", "tizen"] as const;
export type Platform = (typeof PLATFORMS)[number];

export type DeviceInfo = { kind: DeviceKind; name: string; platform: Platform; version: string };

export type User = {
  id: string;
  username: string;
  password_hash: string;
  webauthn_handle: string;
  created_at: number;
  disabled_at: number | null;
  /** Verified email, lower-cased; one account per email. Null until the person verifies one. */
  email: string | null;
  email_verified_at: number | null;
  /** 1 for the admin account: it manages the sign-up allowlist on /admin. */
  is_admin: number;
  /** Optional name shown instead of the username; null when not set. */
  display_name: string | null;
  /** Avatar: null (first letter), "icon:<phosphor name>" or "image" (row in avatars). */
  avatar: string | null;
  /** Viewing preferences that differ from the defaults, as JSON (src/profile.ts). */
  prefs: string | null;
};

export type AllowedEmail = { email: string; added_at: number; added_by: string; user_id: string | null; username: string | null };

export type EmailPurpose = "signup" | "verify" | "recover";

export type EmailCode = {
  flow_hash: string;
  purpose: EmailPurpose;
  email: string;
  user_id: string | null;
  code_hash: string;
  attempts: number;
  expires_at: number;
};

export type Device = {
  id: string;
  user_id: string;
  kind: DeviceKind;
  name: string;
  platform: Platform;
  version: string;
  session: number;
  created_at: number;
  last_seen_at: number;
  revoked_at: number | null;
};

export type Passkey = {
  credential_id: string;
  user_id: string;
  public_key: Uint8Array;
  sign_count: number;
  transports: string;
  name: string;
  created_at: number;
  last_used_at: number | null;
  /** The RP ID it was made for. Null for passkeys from before the move to watchy.zuxi.me. */
  rp_id: string | null;
};

export type DeviceCode = {
  device_code_hash: string;
  user_code: string;
  kind: DeviceKind;
  name: string;
  platform: Platform;
  version: string;
  status: "pending" | "approved" | "denied";
  user_id: string | null;
  created_at: number;
  expires_at: number;
  last_poll_at: number | null;
};

export type HandoffCode = {
  code_hash: string;
  user_id: string;
  code_challenge: string;
  redirect_uri: string;
  device_name: string;
  platform: string;
  expires_at: number;
};

const SCHEMA = `
CREATE TABLE IF NOT EXISTS meta (
  key TEXT PRIMARY KEY,
  value TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS users (
  id TEXT PRIMARY KEY,
  username TEXT NOT NULL UNIQUE,
  password_hash TEXT NOT NULL DEFAULT '',
  webauthn_handle TEXT NOT NULL UNIQUE,
  created_at INTEGER NOT NULL,
  disabled_at INTEGER
);
CREATE TABLE IF NOT EXISTS avatars (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  type TEXT NOT NULL,
  data BLOB NOT NULL,
  hash TEXT NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS passkeys (
  credential_id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  public_key BLOB NOT NULL,
  sign_count INTEGER NOT NULL DEFAULT 0,
  transports TEXT NOT NULL DEFAULT '',
  name TEXT NOT NULL,
  created_at INTEGER NOT NULL,
  last_used_at INTEGER
);
CREATE INDEX IF NOT EXISTS passkeys_user ON passkeys(user_id);
CREATE TABLE IF NOT EXISTS devices (
  id TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  kind TEXT NOT NULL,
  name TEXT NOT NULL,
  platform TEXT NOT NULL,
  version TEXT NOT NULL DEFAULT '',
  session INTEGER NOT NULL DEFAULT 0,
  token_hash TEXT NOT NULL UNIQUE,
  created_at INTEGER NOT NULL,
  last_seen_at INTEGER NOT NULL,
  revoked_at INTEGER
);
CREATE INDEX IF NOT EXISTS devices_user ON devices(user_id);
CREATE TABLE IF NOT EXISTS setup_tokens (
  token_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS handoff_codes (
  code_hash TEXT PRIMARY KEY,
  user_id TEXT NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  code_challenge TEXT NOT NULL,
  redirect_uri TEXT NOT NULL,
  device_name TEXT NOT NULL,
  platform TEXT NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS device_codes (
  device_code_hash TEXT PRIMARY KEY,
  user_code TEXT NOT NULL UNIQUE,
  kind TEXT NOT NULL,
  name TEXT NOT NULL,
  platform TEXT NOT NULL,
  version TEXT NOT NULL DEFAULT '',
  status TEXT NOT NULL DEFAULT 'pending',
  user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL,
  last_poll_at INTEGER
);
CREATE TABLE IF NOT EXISTS allowed_emails (
  email TEXT PRIMARY KEY,
  added_at INTEGER NOT NULL,
  added_by TEXT NOT NULL DEFAULT ''
);
CREATE TABLE IF NOT EXISTS email_codes (
  flow_hash TEXT PRIMARY KEY,
  purpose TEXT NOT NULL,
  email TEXT NOT NULL,
  user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
  code_hash TEXT NOT NULL,
  attempts INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL,
  expires_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS remote_keys (
  user_id TEXT PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
  key TEXT NOT NULL,
  key_id TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS challenges (
  id_hash TEXT PRIMARY KEY,
  purpose TEXT NOT NULL,
  challenge TEXT NOT NULL,
  user_id TEXT REFERENCES users(id) ON DELETE CASCADE,
  expires_at INTEGER NOT NULL
);
`;

export type Store = ReturnType<typeof openStore>;

export function openStore(path: string, now: () => number = Date.now) {
  if (path !== ":memory:") mkdirSync(dirname(path), { recursive: true });
  const db = new DatabaseSync(path);
  db.exec("PRAGMA busy_timeout = 5000");
  if (path !== ":memory:") db.exec("PRAGMA journal_mode = WAL");
  db.exec("PRAGMA foreign_keys = ON");
  db.exec(SCHEMA);
  // Columns added after the first release: added in place, so an existing key.db keeps its users.
  const userCols = new Set((db.prepare("PRAGMA table_info(users)").all() as { name: string }[]).map((r) => r.name));
  if (!userCols.has("email")) db.exec("ALTER TABLE users ADD COLUMN email TEXT");
  if (!userCols.has("email_verified_at")) db.exec("ALTER TABLE users ADD COLUMN email_verified_at INTEGER");
  if (!userCols.has("is_admin")) db.exec("ALTER TABLE users ADD COLUMN is_admin INTEGER NOT NULL DEFAULT 0");
  if (!userCols.has("display_name")) db.exec("ALTER TABLE users ADD COLUMN display_name TEXT");
  if (!userCols.has("avatar")) db.exec("ALTER TABLE users ADD COLUMN avatar TEXT");
  if (!userCols.has("prefs")) db.exec("ALTER TABLE users ADD COLUMN prefs TEXT");
  const passkeyCols = new Set((db.prepare("PRAGMA table_info(passkeys)").all() as { name: string }[]).map((r) => r.name));
  if (!passkeyCols.has("rp_id")) db.exec("ALTER TABLE passkeys ADD COLUMN rp_id TEXT");
  db.exec("CREATE UNIQUE INDEX IF NOT EXISTS users_email ON users(email) WHERE email IS NOT NULL");

  const one = <T>(sql: string, ...params: (string | number | null | Uint8Array)[]) =>
    db.prepare(sql).get(...params) as T | undefined;
  const all = <T>(sql: string, ...params: (string | number | null | Uint8Array)[]) =>
    db.prepare(sql).all(...params) as T[];
  const run = (sql: string, ...params: (string | number | null | Uint8Array)[]) => db.prepare(sql).run(...params);

  const tx = <T>(fn: () => T): T => {
    db.exec("BEGIN IMMEDIATE");
    try {
      const out = fn();
      db.exec("COMMIT");
      return out;
    } catch (e) {
      db.exec("ROLLBACK");
      throw e;
    }
  };

  /** Called after a device is revoked in this process, so the relay can close its socket. */
  const revokeListeners: ((deviceId: string, userId: string) => void)[] = [];

  const store = {
    db,
    onRevoke: (fn: (deviceId: string, userId: string) => void) => void revokeListeners.push(fn),
    close: () => db.close(),
    tx,

    // meta
    getMeta: (key: string) => one<{ value: string }>("SELECT value FROM meta WHERE key = ?", key)?.value,
    setMeta: (key: string, value: string) =>
      void run("INSERT INTO meta (key, value) VALUES (?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value", key, value),

    // users
    userByName: (username: string) => one<User>("SELECT * FROM users WHERE username = ?", username.trim().toLowerCase()),
    userById: (id: string) => one<User>("SELECT * FROM users WHERE id = ?", id),
    userByHandle: (handle: string) => one<User>("SELECT * FROM users WHERE webauthn_handle = ?", handle),
    listUsers: () =>
      all<User & { passkeys: number; devices: number }>(
        `SELECT u.*,
           (SELECT COUNT(*) FROM passkeys p WHERE p.user_id = u.id) AS passkeys,
           (SELECT COUNT(*) FROM devices d WHERE d.user_id = u.id AND d.revoked_at IS NULL) AS devices
         FROM users u ORDER BY u.username`,
      ),
    addUser(username: string, passwordHash = ""): User {
      const user: User = {
        id: newId("usr"),
        username: username.trim().toLowerCase(),
        password_hash: passwordHash,
        webauthn_handle: randomToken(16),
        created_at: now(),
        disabled_at: null,
        email: null,
        email_verified_at: null,
        is_admin: 0,
        display_name: null,
        avatar: null,
        prefs: null,
      };
      run(
        "INSERT INTO users (id, username, password_hash, webauthn_handle, created_at) VALUES (?, ?, ?, ?, ?)",
        user.id, user.username, user.password_hash, user.webauthn_handle, user.created_at,
      );
      return user;
    },
    userByEmail: (email: string) => one<User>("SELECT * FROM users WHERE email = ?", email),
    /** Sets the verified email. Throws when another account has it (unique index). */
    setEmail: (userId: string, email: string) => void run("UPDATE users SET email = ?, email_verified_at = ? WHERE id = ?", email, now(), userId),
    setAdmin: (userId: string, on: boolean) => void run("UPDATE users SET is_admin = ? WHERE id = ?", on ? 1 : 0, userId),
    setPasswordHash: (userId: string, hash: string) => void run("UPDATE users SET password_hash = ? WHERE id = ?", hash, userId),

    // profile
    setDisplayName: (userId: string, name: string | null) => void run("UPDATE users SET display_name = ? WHERE id = ?", name, userId),
    setPrefs: (userId: string, json: string) => void run("UPDATE users SET prefs = ? WHERE id = ?", json, userId),
    /** Sets the avatar to the first letter (null) or an icon ("icon:<name>"), dropping any image. */
    setAvatarChoice: (userId: string, avatar: string | null) => tx(() => {
      run("DELETE FROM avatars WHERE user_id = ?", userId);
      run("UPDATE users SET avatar = ? WHERE id = ?", avatar, userId);
    }),
    setAvatarImage: (userId: string, type: string, data: Uint8Array, hash: string) => tx(() => {
      run(
        `INSERT INTO avatars (user_id, type, data, hash, updated_at) VALUES (?, ?, ?, ?, ?)
         ON CONFLICT(user_id) DO UPDATE SET type = excluded.type, data = excluded.data, hash = excluded.hash, updated_at = excluded.updated_at`,
        userId, type, data, hash, now(),
      );
      run("UPDATE users SET avatar = 'image' WHERE id = ?", userId);
    }),
    avatarImage: (userId: string) => one<{ type: string; data: Uint8Array; hash: string }>("SELECT type, data, hash FROM avatars WHERE user_id = ?", userId),
    avatarHash: (userId: string) => one<{ hash: string }>("SELECT hash FROM avatars WHERE user_id = ?", userId)?.hash,
    /** Removes the user; their devices, passkeys and codes go with them (ON DELETE CASCADE). */
    removeUser(userId: string): number {
      const n = one<{ n: number }>("SELECT COUNT(*) AS n FROM devices WHERE user_id = ? AND revoked_at IS NULL", userId)!.n;
      run("DELETE FROM users WHERE id = ?", userId);
      return n;
    },

    // devices
    /** Creates a device and returns its token. The token is never stored. */
    addDevice(userId: string, info: DeviceInfo, session = false): { device: Device; token: string } {
      const token = newDeviceToken();
      const t = now();
      const device: Device = {
        id: newId("dev"),
        user_id: userId,
        kind: info.kind,
        name: info.name,
        platform: info.platform,
        version: info.version,
        session: session ? 1 : 0,
        created_at: t,
        last_seen_at: t,
        revoked_at: null,
      };
      run(
        `INSERT INTO devices (id, user_id, kind, name, platform, version, session, token_hash, created_at, last_seen_at)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`,
        device.id, userId, info.kind, info.name, info.platform, info.version, device.session, sha256(token), t, t,
      );
      return { device, token };
    },
    /** Finds the live device for a token and renews it. Revoked, idle-expired and disabled-user tokens give undefined. */
    deviceByToken(token: string): { device: Device; user: User } | undefined {
      if (!token.startsWith("wdt_")) return undefined;
      const row = one<Device & { token_hash: string }>(
        "SELECT * FROM devices WHERE token_hash = ? AND revoked_at IS NULL", sha256(token),
      );
      if (!row) return undefined;
      const t = now();
      if (t - row.last_seen_at > (row.session ? SESSION_IDLE : TOKEN_IDLE)) return undefined;
      const user = store.userById(row.user_id);
      if (!user || user.disabled_at) return undefined;
      run("UPDATE devices SET last_seen_at = ? WHERE id = ?", t, row.id);
      const { token_hash: _h, ...device } = row;
      return { device: { ...device, last_seen_at: t }, user };
    },
    deviceById: (id: string) => one<Device>("SELECT * FROM devices WHERE id = ?", id),
    updateDevice: (id: string, info: Partial<Pick<DeviceInfo, "name" | "platform" | "version">>) => {
      const d = store.deviceById(id);
      if (!d) return;
      run(
        "UPDATE devices SET name = ?, platform = ?, version = ? WHERE id = ?",
        info.name ?? d.name, info.platform ?? d.platform, info.version ?? d.version, id,
      );
    },
    /** Active devices: not revoked and not idle-expired. */
    listDevices(userId: string): Device[] {
      const t = now();
      return all<Device>(
        "SELECT * FROM devices WHERE user_id = ? AND revoked_at IS NULL ORDER BY last_seen_at DESC", userId,
      ).filter((d) => t - d.last_seen_at <= (d.session ? SESSION_IDLE : TOKEN_IDLE));
    },
    /** All devices including revoked ones, for the admin CLI. */
    allDevices: (userId: string) => all<Device>("SELECT * FROM devices WHERE user_id = ? ORDER BY created_at", userId),
    /** Signs a device out and rotates its account's remote key, so it can't pass the LAN handshake. */
    revokeDevice(id: string): boolean {
      const changed = Number(run("UPDATE devices SET revoked_at = ? WHERE id = ? AND revoked_at IS NULL", now(), id).changes) > 0;
      if (!changed) return false;
      const userId = store.deviceById(id)!.user_id;
      store.rotateRemoteKey(userId);
      for (const fn of revokeListeners) fn(id, userId);
      return true;
    },

    // remote key: created on first use; rotating drops it, so the next fetch makes a new key and key_id.
    // removeUser drops it too (ON DELETE CASCADE).
    remoteKey(userId: string): RemoteKey {
      run(
        "INSERT OR IGNORE INTO remote_keys (user_id, key, key_id, created_at) VALUES (?, ?, ?, ?)",
        userId, randomToken(32), "rk_" + randomToken(6), now(),
      );
      return one<RemoteKey>("SELECT key, key_id FROM remote_keys WHERE user_id = ?", userId)!;
    },
    rotateRemoteKey: (userId: string) => void run("DELETE FROM remote_keys WHERE user_id = ?", userId),

    // passkeys
    passkeysOf: (userId: string) => all<Passkey>("SELECT * FROM passkeys WHERE user_id = ? ORDER BY created_at", userId),
    passkeyById: (credentialId: string) => one<Passkey>("SELECT * FROM passkeys WHERE credential_id = ?", credentialId),
    addPasskey(p: Omit<Passkey, "created_at" | "last_used_at" | "rp_id"> & { rp_id?: string | null }) {
      run(
        `INSERT INTO passkeys (credential_id, user_id, public_key, sign_count, transports, name, created_at, rp_id)
         VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
        p.credential_id, p.user_id, p.public_key, p.sign_count, p.transports, p.name, now(), p.rp_id ?? null,
      );
    },
    /** Records a sign-in: the counter, the time and the RP ID the assertion carried. */
    usePasskey: (credentialId: string, signCount: number, rpId?: string) =>
      void run("UPDATE passkeys SET sign_count = ?, last_used_at = ?, rp_id = COALESCE(?, rp_id) WHERE credential_id = ?", signCount, now(), rpId ?? null, credentialId),
    renamePasskey: (credentialId: string, name: string) =>
      void run("UPDATE passkeys SET name = ? WHERE credential_id = ?", name, credentialId),
    removePasskey: (credentialId: string) => void run("DELETE FROM passkeys WHERE credential_id = ?", credentialId),

    // setup links (admin CLI → /setup)
    addSetupToken(userId: string): string {
      const token = randomToken(32);
      run("INSERT INTO setup_tokens (token_hash, user_id, expires_at) VALUES (?, ?, ?)", sha256(token), userId, now() + SETUP_TTL);
      return token;
    },
    /** Looks a setup token up without using it. */
    setupTokenUser(token: string): User | undefined {
      const row = one<{ user_id: string; expires_at: number }>("SELECT * FROM setup_tokens WHERE token_hash = ?", sha256(token));
      if (!row || row.expires_at < now()) return undefined;
      return store.userById(row.user_id);
    },
    /** Uses a setup token once. */
    takeSetupToken(token: string): User | undefined {
      const user = store.setupTokenUser(token);
      run("DELETE FROM setup_tokens WHERE token_hash = ?", sha256(token));
      return user;
    },

    // app handoff codes (/authorize → /api/token)
    addHandoffCode(c: Omit<HandoffCode, "code_hash" | "expires_at">): string {
      const code = randomToken(32);
      run(
        `INSERT INTO handoff_codes (code_hash, user_id, code_challenge, redirect_uri, device_name, platform, expires_at)
         VALUES (?, ?, ?, ?, ?, ?, ?)`,
        sha256(code), c.user_id, c.code_challenge, c.redirect_uri, c.device_name, c.platform, now() + HANDOFF_TTL,
      );
      return code;
    },
    /** Single use: the code is deleted whatever happens next. */
    takeHandoffCode(code: string): HandoffCode | undefined {
      return tx(() => {
        const row = one<HandoffCode>("SELECT * FROM handoff_codes WHERE code_hash = ?", sha256(code));
        if (!row) return undefined;
        run("DELETE FROM handoff_codes WHERE code_hash = ?", row.code_hash);
        return row.expires_at >= now() ? row : undefined;
      });
    },

    // TV device codes
    addDeviceCode(info: DeviceInfo): { deviceCode: string; userCode: string; expiresAt: number } {
      const deviceCode = randomToken(32);
      const t = now();
      for (let i = 0; ; i++) {
        const userCode = newUserCode();
        try {
          run(
            `INSERT INTO device_codes (device_code_hash, user_code, kind, name, platform, version, created_at, expires_at)
             VALUES (?, ?, ?, ?, ?, ?, ?, ?)`,
            sha256(deviceCode), userCode, info.kind, info.name, info.platform, info.version, t, t + DEVICE_CODE_TTL,
          );
          return { deviceCode, userCode, expiresAt: t + DEVICE_CODE_TTL };
        } catch (e) {
          // A clash with a live user code: drop expired rows and try a fresh code.
          if (i >= 5) throw e;
          run("DELETE FROM device_codes WHERE expires_at < ?", t);
        }
      }
    },
    deviceCodeByUserCode: (userCode: string) => one<DeviceCode>("SELECT * FROM device_codes WHERE user_code = ?", userCode),
    deviceCodeByDeviceCode: (deviceCode: string) =>
      one<DeviceCode>("SELECT * FROM device_codes WHERE device_code_hash = ?", sha256(deviceCode)),
    decideDeviceCode: (userCode: string, userId: string, approve: boolean) =>
      void run(
        "UPDATE device_codes SET status = ?, user_id = ? WHERE user_code = ? AND status = 'pending'",
        approve ? "approved" : "denied", userId, userCode,
      ),
    touchDeviceCodePoll: (hash: string) => void run("UPDATE device_codes SET last_poll_at = ? WHERE device_code_hash = ?", now(), hash),
    deleteDeviceCode: (hash: string) => void run("DELETE FROM device_codes WHERE device_code_hash = ?", hash),
    /** Takes an approved code exactly once, so two polls can't both get a token. */
    claimApprovedDeviceCode: (hash: string) =>
      Number(run("DELETE FROM device_codes WHERE device_code_hash = ? AND status = 'approved'", hash).changes) === 1,

    // sign-up allowlist (admin page and CLI)
    listAllowed: () =>
      all<AllowedEmail>(
        `SELECT a.email, a.added_at, a.added_by, u.id AS user_id, u.username AS username
         FROM allowed_emails a LEFT JOIN users u ON u.email = a.email ORDER BY a.added_at DESC`,
      ),
    isAllowed: (email: string) => !!one<{ email: string }>("SELECT email FROM allowed_emails WHERE email = ?", email),
    /** False when the email was already on the list. */
    allowEmail: (email: string, addedBy: string) =>
      Number(run("INSERT INTO allowed_emails (email, added_at, added_by) VALUES (?, ?, ?) ON CONFLICT(email) DO NOTHING", email, now(), addedBy).changes) > 0,
    disallowEmail: (email: string) => Number(run("DELETE FROM allowed_emails WHERE email = ?", email).changes) > 0,

    // email codes (sign-up, adding an email, recovery). The flow id is the handle the page keeps;
    // the code is mailed. Both are stored hashed.
    addEmailCode(purpose: EmailPurpose, email: string, userId: string | null, code: string, ttl: number): string {
      const flow = randomToken(24);
      const t = now();
      run(
        `INSERT INTO email_codes (flow_hash, purpose, email, user_id, code_hash, created_at, expires_at) VALUES (?, ?, ?, ?, ?, ?, ?)`,
        sha256(flow), purpose, email, userId, sha256(flow + ":" + code), t, t + ttl,
      );
      return flow;
    },
    /** A live flow, or undefined. */
    emailFlow(flow: string): EmailCode | undefined {
      const row = one<EmailCode>("SELECT * FROM email_codes WHERE flow_hash = ?", sha256(flow));
      return row && row.expires_at >= now() ? row : undefined;
    },
    /** True when the code matches. A wrong code counts an attempt; after `max` the flow is gone. */
    checkEmailCode(flow: string, code: string, max: number): "ok" | "wrong" | "gone" {
      return tx(() => {
        const row = one<EmailCode>("SELECT * FROM email_codes WHERE flow_hash = ?", sha256(flow));
        if (!row || row.expires_at < now() || row.attempts >= max) return "gone";
        if (safeEqual(row.code_hash, sha256(flow + ":" + code))) return "ok";
        run("UPDATE email_codes SET attempts = attempts + 1 WHERE flow_hash = ?", row.flow_hash);
        return row.attempts + 1 >= max ? "gone" : "wrong";
      });
    },
    deleteEmailFlow: (flow: string) => void run("DELETE FROM email_codes WHERE flow_hash = ?", sha256(flow)),

    // WebAuthn challenges, tied to the browser by the `watchy_chal` cookie
    addChallenge(purpose: string, challenge: string, userId: string | null): string {
      const id = randomToken(24);
      run(
        "INSERT INTO challenges (id_hash, purpose, challenge, user_id, expires_at) VALUES (?, ?, ?, ?, ?)",
        sha256(id), purpose, challenge, userId, now() + CHALLENGE_TTL,
      );
      return id;
    },
    /** Single use. */
    takeChallenge(id: string, purpose: string): { challenge: string; user_id: string | null } | undefined {
      return tx(() => {
        const row = one<{ challenge: string; user_id: string | null; purpose: string; expires_at: number }>(
          "SELECT * FROM challenges WHERE id_hash = ?", sha256(id),
        );
        if (!row) return undefined;
        run("DELETE FROM challenges WHERE id_hash = ?", sha256(id));
        return row.purpose === purpose && row.expires_at >= now() ? row : undefined;
      });
    },

    /** Drops expired short-lived rows. Run now and then. */
    sweep() {
      const t = now();
      run("DELETE FROM setup_tokens WHERE expires_at < ?", t);
      run("DELETE FROM handoff_codes WHERE expires_at < ?", t);
      run("DELETE FROM device_codes WHERE expires_at < ?", t);
      run("DELETE FROM challenges WHERE expires_at < ?", t);
      run("DELETE FROM email_codes WHERE expires_at < ?", t);
    },
  };
  return store;
}

