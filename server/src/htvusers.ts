// HTV_USERS="alice:$2b$10$...,bob:$2b$10$..." (watchy-web's format). The v1 user list from the
// stream host uses the same `user:hash` pairs, one per line or comma-separated; `#` starts a comment.

import type { Store } from "./store.ts";
import { isBcrypt } from "./passwords.ts";

export type ImportResult = { username: string; status: "added" | "exists" | "needs-setup" | "invalid"; setupToken?: string };

export const USERNAME_RE = /^[a-z0-9][a-z0-9._@-]{0,63}$/;

export function parseUserList(text: string): { username: string; hash: string }[] {
  const out: { username: string; hash: string }[] = [];
  for (const line of text.split(/\r?\n/)) {
    const body = line.replace(/(^|\s)#.*$/, "");
    for (const entry of body.split(",")) {
      const i = entry.indexOf(":");
      if (i <= 0) continue;
      out.push({ username: entry.slice(0, i).trim().toLowerCase(), hash: entry.slice(i + 1).trim() });
    }
  }
  return out;
}

/** Adds users that don't exist yet. A user whose hash isn't bcrypt is added without a password and gets a setup link. */
export function importUsers(store: Store, text: string): ImportResult[] {
  return parseUserList(text).map(({ username, hash }): ImportResult => {
    if (!USERNAME_RE.test(username)) return { username, status: "invalid" };
    if (store.userByName(username)) return { username, status: "exists" };
    if (isBcrypt(hash)) {
      store.addUser(username, hash);
      return { username, status: "added" };
    }
    const user = store.addUser(username, "");
    return { username, status: "needs-setup", setupToken: store.addSetupToken(user.id) };
  });
}
