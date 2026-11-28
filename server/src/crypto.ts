import { createHash, randomBytes, timingSafeEqual } from "node:crypto";

export const b64url = (buf: Uint8Array) => Buffer.from(buf).toString("base64url");
export const randomToken = (bytes = 32) => b64url(randomBytes(bytes));
export const sha256 = (s: string) => createHash("sha256").update(s).digest("hex");
export const sha256b64url = (s: string) => createHash("sha256").update(s).digest("base64url");

/** Device token: `wdt_` + 32 random bytes in base64url (43 chars). Shown once, stored as SHA-256. */
export const newDeviceToken = () => "wdt_" + randomToken(32);
export const newId = (prefix: string) => `${prefix}_${randomToken(12)}`;

/** TV short code alphabet: no vowels, no 0, O, 1 or I. */
export const USER_CODE_ALPHABET = "BCDFGHJKLMNPQRSTVWXZ23456789";

export function newUserCode(): string {
  // Rejection sampling keeps every letter equally likely.
  const out: string[] = [];
  const n = USER_CODE_ALPHABET.length;
  const limit = 256 - (256 % n);
  while (out.length < 8) {
    for (const b of randomBytes(16)) {
      if (b < limit && out.length < 8) out.push(USER_CODE_ALPHABET[b % n]!);
    }
  }
  return out.join("");
}

/** Case and the dash (and any spaces) are ignored when a code is typed. */
export const normalizeUserCode = (s: string) => s.toUpperCase().replace(/[^A-Z0-9]/g, "");
export const formatUserCode = (c: string) => `${c.slice(0, 4)}-${c.slice(4)}`;

export function safeEqual(a: string, b: string): boolean {
  const x = Buffer.from(a);
  const y = Buffer.from(b);
  return x.length === y.length && timingSafeEqual(x, y);
}
