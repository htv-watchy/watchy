// Remote control: the account's remote key and the relay at /api/remote/ws
// (docs/remote-control.md → Remote key, Relay path). The relay only routes: it never reads `msg`.

import type { IncomingMessage } from "node:http";
import type { Duplex } from "node:stream";
import { WebSocketServer, type RawData, type WebSocket } from "ws";
import type { Hono } from "hono";
import { authenticate, err, type Ctx, type Env } from "./http.ts";
import { createClientIp } from "./net.ts";
import { FIFTEEN_MINUTES, createLimiter } from "./ratelimit.ts";
import type { Platform } from "./store.ts";

export const RELAY_PATH = "/api/remote/ws";

export const CLOSE = {
  badRequest: 4400,
  auth: 4401,
  replaced: 4409,
  limited: 4429,
} as const;

export type RelayTiming = {
  /** Ping every … ms; each tick also re-checks that the device is still signed in (the admin CLI runs in another process). */
  pingMs: number;
  /** A socket that hasn't answered a ping for … ms is closed. */
  deadMs: number;
  /** No `join` within … ms closes with 4400. */
  joinMs: number;
};

export const DEFAULT_TIMING: RelayTiming = { pingMs: 25_000, deadMs: 60_000, joinMs: 10_000 };

const MAX_FRAME = 64 * 1024;
const MAX_MSG = 16 * 1024;
const FRAMES_PER_SECOND = 20;
const SOCKETS_PER_ACCOUNT = 16;

type Lan = { addrs: string[]; port: number };

type Peer = {
  ws: WebSocket;
  deviceId: string;
  userId: string;
  role: "receiver" | "controller";
  name: string;
  kind: string;
  platform: Platform;
  lan?: Lan;
  lastPong: number;
  frames: { start: number; n: number };
};

/** GET /api/remote/key: the account's remote key, made on first use. */
export function registerRemote(app: Hono<Env>, ctx: Ctx) {
  app.get("/api/remote/key", (c) => {
    const auth = authenticate(c, ctx, { bearer: true });
    if (auth instanceof Response) return auth;
    const { key, key_id } = ctx.store.remoteKey(auth.user.id);
    return c.json({ key, key_id, device_id: auth.device.id });
  });
  // A plain GET (no upgrade) reaches Hono; upgrades are taken by the relay before it.
  app.get(RELAY_PATH, (c) => err(c, 426, "This address takes a WebSocket."));
}

const clean = (v: unknown, max: number) =>
  typeof v === "string" ? v.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim().slice(0, max) : "";

/** `lan` from a join or update: undefined when absent, null when malformed. */
function parseLan(v: unknown): Lan | null | undefined {
  if (v === undefined || v === null) return undefined;
  if (typeof v !== "object" || Array.isArray(v)) return null;
  const { addrs, port } = v as Record<string, unknown>;
  if (!Array.isArray(addrs) || addrs.length > 8) return null;
  if (!addrs.every((a) => typeof a === "string" && /^[0-9A-Fa-f.:%a-z]{2,64}$/.test(a))) return null;
  if (!Number.isInteger(port) || (port as number) < 1 || (port as number) > 65535) return null;
  return { addrs: addrs as string[], port: port as number };
}

const isObject = (v: unknown): v is Record<string, unknown> => !!v && typeof v === "object" && !Array.isArray(v);

export type Relay = ReturnType<typeof createRelay>;

export function createRelay(ctx: Ctx, timing: RelayTiming = DEFAULT_TIMING) {
  const { store, log } = ctx;
  const clientIp = createClientIp(ctx.config.trustProxy);
  // Failed joins (bad token) per IP, like the other sign-in limits.
  const badJoins = createLimiter(20, FIFTEEN_MINUTES, ctx.now);
  const wss = new WebSocketServer({ noServer: true, maxPayload: MAX_FRAME });
  const byDevice = new Map<string, Peer>();
  const byUser = new Map<string, Set<Peer>>();
  let ticker: ReturnType<typeof setInterval> | undefined;

  const send = (ws: WebSocket, v: unknown) => {
    if (ws.readyState === ws.OPEN) ws.send(JSON.stringify(v));
  };

  const peersOf = (userId: string) => [...(byUser.get(userId) ?? [])];

  const presence = (userId: string) => ({
    type: "presence",
    receivers: peersOf(userId).filter((p) => p.role === "receiver").map((p) => ({
      device_id: p.deviceId, name: p.name, kind: p.kind, platform: p.platform, ...(p.lan ? { lan: p.lan } : {}),
    })),
  });

  const broadcastPresence = (userId: string) => {
    const body = presence(userId);
    for (const p of peersOf(userId)) if (p.role === "controller") send(p.ws, body);
  };

  const drop = (peer: Peer) => {
    if (byDevice.get(peer.deviceId) !== peer) return;
    byDevice.delete(peer.deviceId);
    const set = byUser.get(peer.userId)!;
    set.delete(peer);
    if (!set.size) byUser.delete(peer.userId);
    if (peer.role === "receiver") broadcastPresence(peer.userId);
    if (!byDevice.size && ticker) {
      clearInterval(ticker);
      ticker = undefined;
    }
  };

  const tick = () => {
    const t = Date.now();
    for (const peer of [...byDevice.values()]) {
      const d = store.deviceById(peer.deviceId);
      const user = d && store.userById(d.user_id);
      if (!d || d.revoked_at || !user || user.disabled_at) {
        log("remote.leave", { device: peer.deviceId, reason: "revoked" });
        drop(peer);
        peer.ws.close(CLOSE.auth, "revoked");
      } else if (t - peer.lastPong > timing.deadMs) {
        log("remote.leave", { device: peer.deviceId, reason: "timeout" });
        drop(peer);
        peer.ws.terminate();
      } else {
        peer.ws.ping();
      }
    }
  };

  const join = (ws: WebSocket, frame: Record<string, unknown>, ip: string): Peer | undefined => {
    if (badJoins.blocked(ip)) return void ws.close(CLOSE.limited, "rate_limited");
    const role = frame.role;
    const lan = parseLan(frame.lan);
    if (typeof frame.token !== "string" || (role !== "receiver" && role !== "controller") || lan === null) {
      return void ws.close(CLOSE.badRequest, "bad_join");
    }
    const found = store.deviceByToken(frame.token);
    if (!found) {
      badJoins.hit(ip);
      log("remote.join_fail", { reason: "bad_token" }, "warn");
      return void ws.close(CLOSE.auth, "bad_token");
    }
    const { device, user } = found;
    const old = byDevice.get(device.id);
    const others = peersOf(user.id).filter((p) => p !== old).length;
    if (others >= SOCKETS_PER_ACCOUNT) {
      log("remote.join_fail", { device: device.id, reason: "account_limit" }, "warn");
      return void ws.close(CLOSE.limited, "too_many_sockets");
    }
    const peer: Peer = {
      ws, deviceId: device.id, userId: user.id, role,
      name: clean(frame.name, 80) || device.name, kind: device.kind, platform: device.platform,
      lan: role === "receiver" ? lan : undefined,
      lastPong: Date.now(), frames: { start: Date.now(), n: 0 },
    };
    if (old) {
      drop(old);
      old.ws.close(CLOSE.replaced, "replaced");
    }
    byDevice.set(device.id, peer);
    if (!byUser.has(user.id)) byUser.set(user.id, new Set());
    byUser.get(user.id)!.add(peer);
    ticker ??= setInterval(tick, timing.pingMs);
    ticker.unref?.();
    log("remote.join", { device: device.id, role });
    send(ws, { type: "ready", device_id: device.id });
    if (role === "controller") send(ws, presence(user.id));
    else broadcastPresence(user.id);
    return peer;
  };

  const handle = (peer: Peer, frame: Record<string, unknown>) => {
    const bad = () => send(peer.ws, { type: "error", code: "bad_request" });
    switch (frame.type) {
      case "send":
      case "publish": {
        const msg = frame.msg;
        if (!isObject(msg) || JSON.stringify(msg).length > MAX_MSG) return bad();
        const out = { type: "msg", from: peer.deviceId, msg };
        if (frame.type === "publish") {
          if (peer.role !== "receiver") return send(peer.ws, { type: "error", code: "not_receiver" });
          for (const p of peersOf(peer.userId)) if (p.role === "controller") send(p.ws, out);
          return;
        }
        if (typeof frame.to !== "string") return bad();
        const target = byDevice.get(frame.to);
        // Another account's device is reported offline too, so ids of other accounts can't be probed.
        if (!target || target.userId !== peer.userId) return send(peer.ws, { type: "error", code: "offline", to: frame.to });
        return send(target.ws, out);
      }
      case "update": {
        if (peer.role !== "receiver") return bad();
        const lan = parseLan(frame.lan);
        if (lan === null) return bad();
        if (frame.name !== undefined) peer.name = clean(frame.name, 80) || peer.name;
        if (frame.lan !== undefined) peer.lan = lan;
        return broadcastPresence(peer.userId);
      }
      default:
        return bad();
    }
  };

  wss.on("connection", (ws: WebSocket, ip: string) => {
    let peer: Peer | undefined;
    let closed = false;
    const joinTimer = setTimeout(() => {
      if (!peer && !closed) ws.close(CLOSE.badRequest, "join_timeout");
    }, timing.joinMs);

    ws.on("pong", () => {
      if (peer) peer.lastPong = Date.now();
    });
    ws.on("message", (data: RawData, isBinary: boolean) => {
      if (closed) return;
      let frame: unknown;
      try {
        frame = isBinary ? undefined : JSON.parse(data.toString());
      } catch {
        frame = undefined;
      }
      if (!peer) {
        if (!isObject(frame) || frame.type !== "join") return void ws.close(CLOSE.badRequest, "join_first");
        clearTimeout(joinTimer);
        peer = join(ws, frame, ip);
        return;
      }
      const t = Date.now();
      if (t - peer.frames.start >= 1000) peer.frames = { start: t, n: 0 };
      if (++peer.frames.n > FRAMES_PER_SECOND) {
        log("remote.leave", { device: peer.deviceId, reason: "rate_limited" }, "warn");
        drop(peer);
        return void ws.close(CLOSE.limited, "rate_limited");
      }
      if (!isObject(frame)) return send(ws, { type: "error", code: "bad_request" });
      handle(peer, frame);
    });
    ws.on("close", (code: number) => {
      closed = true;
      clearTimeout(joinTimer);
      if (peer && byDevice.get(peer.deviceId) === peer) {
        log("remote.leave", { device: peer.deviceId, code });
        drop(peer);
      }
    });
    ws.on("error", () => {});
  });

  // Sign-out and the account page revoke in this process: close at once. The CLI is caught by the tick.
  store.onRevoke((deviceId) => {
    const peer = byDevice.get(deviceId);
    if (!peer) return;
    log("remote.leave", { device: deviceId, reason: "revoked" });
    drop(peer);
    peer.ws.close(CLOSE.auth, "revoked");
  });

  return {
    /** Attach to the HTTP server: `server.on("upgrade", relay.upgrade)`. */
    upgrade(req: IncomingMessage, socket: Duplex, head: Buffer) {
      const path = (req.url ?? "").split("?")[0];
      if (path !== RELAY_PATH) return void socket.destroy();
      const ip = clientIp(req.socket.remoteAddress, req.headers["x-forwarded-for"] as string | undefined);
      wss.handleUpgrade(req, socket, head, (ws) => wss.emit("connection", ws, ip));
    },
    /** Connected device ids, for tests. */
    connected: () => [...byDevice.keys()],
    close() {
      if (ticker) clearInterval(ticker);
      ticker = undefined;
      for (const p of byDevice.values()) p.ws.terminate();
      byDevice.clear();
      byUser.clear();
      wss.close();
    },
  };
}
