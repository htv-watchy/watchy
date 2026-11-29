// Shared test setup: an in-memory store, a fake clock and a cheap bcrypt cost.
// (node --test also runs this file; it has no tests of its own.)

import bcrypt from "bcryptjs";
import { createApp } from "../src/app.ts";
import { loadConfig } from "../src/config.ts";
import { createPasswords } from "../src/passwords.ts";
import { openStore } from "../src/store.ts";
import type { Mailer } from "../src/mail.ts";

export const ORIGIN = "https://key.zuxi.me";
export const SECRET = "s3cr3t-stream-path";

export function setup(env: Record<string, string> = {}, extra: { mailer?: Mailer } = {}) {
  let t = Date.parse("2026-11-28T12:00:00Z");
  const clock = { now: () => t, advance: (ms: number) => void (t += ms) };
  const config = loadConfig({ HTV_SECRET: SECRET, STATS_DB: ":memory:", ...env });
  const store = openStore(":memory:", clock.now);
  const lines: string[] = [];
  const log = (event: string, fields: Record<string, unknown> = {}) => void lines.push(JSON.stringify({ event, ...fields }));
  const passwords = createPasswords(4);
  let peer = "203.0.113.7";
  const app = createApp({ config, store, log, passwords, now: clock.now, peer: () => peer, mailer: extra.mailer });

  const addUser = (username: string, password?: string) =>
    store.addUser(username, password ? bcrypt.hashSync(password, 4) : "");

  const req = (method: string, path: string, opts: { body?: unknown; token?: string; cookie?: string; origin?: string; headers?: Record<string, string> } = {}) => {
    const headers: Record<string, string> = { ...opts.headers };
    if (opts.body !== undefined) headers["content-type"] = "application/json";
    if (opts.token) headers.authorization = `Bearer ${opts.token}`;
    if (opts.cookie) headers.cookie = `key_session=${opts.cookie}`;
    if (opts.origin) headers.origin = opts.origin;
    return app.request(path, {
      method, headers,
      body: opts.body === undefined ? undefined : typeof opts.body === "string" ? opts.body : JSON.stringify(opts.body),
    });
  };

  return { app, store, config, clock, lines, addUser, req, setPeer: (p: string) => void (peer = p) };
}

export const appDevice = { kind: "app", name: "Test Mac", platform: "macos", version: "1.0.0" };
export const tvDevice = { kind: "tv", name: "Living room TV", platform: "androidtv", version: "2.1.0" };

/** The key_session value from a response's Set-Cookie, or undefined. */
export function sessionCookie(res: Response): string | undefined {
  const raw = res.headers.get("set-cookie") ?? "";
  return /key_session=([^;]+)/.exec(raw)?.[1];
}
