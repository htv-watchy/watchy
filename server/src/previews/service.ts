// Game previews: one short description per game that has streams (docs/game-previews.md).
//
// Every 10 minutes: read the stream host's playlist for the games that have streams, match each
// to the NHL schedule, and write a description the first time a game shows up. Facts are checked
// again every 3 hours until the game starts, and the description is rewritten at most once, when
// they change. No ANTHROPIC_API_KEY, a rate limit or an error: the game has no description.

import type { DatabaseSync } from "node:sqlite";
import type { Logger } from "../log.ts";
import {
  buildFacts, createPlayerCache, factsKey, fetchRail, fetchSchedule, fetchStandings, fetchVenue, matchupLine,
  type Facts, type Fetch, type PlayerCache, type ScheduledGame,
} from "./nhl.ts";
import { cost, type Lines, type Usage, type Writer } from "./writer.ts";

export const SWEEP_MS = 10 * 60 * 1000;
export const RECHECK_MS = 3 * 60 * 60 * 1000;
/** A game is matched when it starts between 8 hours ago and 2 days from now. */
const WINDOW_BEFORE = 8 * 60 * 60 * 1000;
const WINDOW_AFTER = 48 * 60 * 60 * 1000;
/** Rows are kept a day after the game starts. */
const KEEP_MS = 24 * 60 * 60 * 1000;
const RETRY_MS = 15 * 60 * 1000;
const MAX_ATTEMPTS = 5;
/** The first write plus one rewrite. */
export const MAX_WRITES = 2;

/** One game's description, as GET /api/previews serves it. Clients add the local start time to line 1. */
export type Preview = {
  game_id: number; away: string; home: string;
  /** Start time, ISO 8601 UTC. */
  start: string;
  venue: string | null; city: string | null;
  /** Line 1: "Edmonton Oilers at Seattle Kraken · Climate Pledge Arena, Seattle". */
  matchup: string;
  /** Line 2, only when a team streak is notable. */
  team_streaks: string | null;
  /** Line 3, only when a player has a milestone in reach or a scoring streak. */
  player_notes: string | null;
  updated_at: string;
};

type Row = {
  game_id: number; away: string; home: string; start_at: number;
  matchup: string | null; team_streaks: string | null; player_notes: string | null;
  venue: string | null; city: string | null; kind: string | null;
  facts_key: string | null; writes: number; attempts: number; checked_at: number; retry_at: number; updated_at: number;
};

const SCHEMA = `
CREATE TABLE IF NOT EXISTS previews (
  game_id INTEGER PRIMARY KEY,
  away TEXT NOT NULL,
  home TEXT NOT NULL,
  start_at INTEGER NOT NULL,
  matchup TEXT,
  team_streaks TEXT,
  player_notes TEXT,
  venue TEXT,
  city TEXT,
  kind TEXT,
  facts_key TEXT,
  writes INTEGER NOT NULL DEFAULT 0,
  attempts INTEGER NOT NULL DEFAULT 0,
  checked_at INTEGER NOT NULL DEFAULT 0,
  retry_at INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS preview_usage (
  day TEXT PRIMARY KEY,
  requests INTEGER NOT NULL DEFAULT 0,
  input_tokens INTEGER NOT NULL DEFAULT 0,
  output_tokens INTEGER NOT NULL DEFAULT 0,
  usd REAL NOT NULL DEFAULT 0
);
`;

export type UsageDay = { day: string; requests: number; input_tokens: number; output_tokens: number; usd: number };

export function previewTables(db: DatabaseSync, now: () => number = Date.now) {
  db.exec(SCHEMA);
  const day = () => new Date(now()).toISOString().slice(0, 10);
  return {
    get: (id: number) => db.prepare("SELECT * FROM previews WHERE game_id = ?").get(id) as Row | undefined,
    upsert(r: Row) {
      db.prepare(`INSERT OR REPLACE INTO previews (game_id, away, home, start_at, matchup, team_streaks, player_notes, venue, city,
          kind, facts_key, writes, attempts, checked_at, retry_at, updated_at)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
        .run(r.game_id, r.away, r.home, r.start_at, r.matchup, r.team_streaks, r.player_notes, r.venue, r.city,
          r.kind, r.facts_key, r.writes, r.attempts, r.checked_at, r.retry_at, r.updated_at);
    },
    /** Descriptions for games that haven't ended long ago. */
    current: (): Preview[] =>
      (db.prepare("SELECT * FROM previews WHERE matchup IS NOT NULL AND start_at > ? ORDER BY start_at, game_id").all(now() - WINDOW_BEFORE) as Row[])
        .map((r) => ({
          game_id: r.game_id, away: r.away, home: r.home, start: new Date(r.start_at).toISOString(),
          venue: r.venue, city: r.city, matchup: r.matchup!, team_streaks: r.team_streaks, player_notes: r.player_notes,
          updated_at: new Date(r.updated_at).toISOString(),
        })),
    prune: () => void db.prepare("DELETE FROM previews WHERE start_at < ?").run(now() - KEEP_MS),
    /** Adds one model call to today's total and returns the day's running total. */
    addUsage(u: Usage): UsageDay {
      const d = day();
      db.prepare(`INSERT INTO preview_usage (day, requests, input_tokens, output_tokens, usd) VALUES (?, 1, ?, ?, ?)
        ON CONFLICT(day) DO UPDATE SET requests = requests + 1, input_tokens = input_tokens + excluded.input_tokens,
          output_tokens = output_tokens + excluded.output_tokens, usd = usd + excluded.usd`)
        .run(d, u.input_tokens, u.output_tokens, cost(u));
      return db.prepare("SELECT * FROM preview_usage WHERE day = ?").get(d) as UsageDay;
    },
    today: () => (db.prepare("SELECT * FROM preview_usage WHERE day = ?").get(day()) as UsageDay | undefined),
    /** Spend so far this calendar month (UTC), in USD. */
    month: () => (db.prepare("SELECT COALESCE(SUM(usd), 0) AS usd FROM preview_usage WHERE day LIKE ?").get(day().slice(0, 7) + "%") as { usd: number }).usd,
    usage: (days = 14) => db.prepare("SELECT * FROM preview_usage ORDER BY day DESC LIMIT ?").all(days) as UsageDay[],
  };
}

export type PreviewTables = ReturnType<typeof previewTables>;

/** "AWY @ HOM" games in the stream host's playlist (the same titles every Watchy client parses). */
export function playlistGames(m3u: string): { away: string; home: string }[] {
  const seen = new Map<string, { away: string; home: string }>();
  for (const line of m3u.split(/\r?\n/)) {
    if (!line.startsWith("#EXTINF:")) continue;
    const name = /tvg-name="([^"]*)"/.exec(line)?.[1] ?? line.replace(/"[^"]*"/g, '""').split(",").slice(1).join(",").trim();
    const game = name.split(" · ")[0]!.trim();
    const m = /^([A-Z]{2,4})\s+@\s+([A-Z]{2,4})$/.exec(game);
    if (m) seen.set(`${m[1]}@${m[2]}`, { away: m[1]!, home: m[2]! });
  }
  return [...seen.values()];
}

/** The scheduled game a stream pair is for: the next one in the window, not finished. */
export function matchGame(pair: { away: string; home: string }, schedule: ScheduledGame[], now: number): ScheduledGame | undefined {
  const open = schedule
    .filter((g) => g.state !== "OFF" && g.state !== "FINAL" && g.start > now - WINDOW_BEFORE && g.start < now + WINDOW_AFTER)
    .sort((a, b) => a.start - b.start);
  return open.find((g) => g.away === pair.away && g.home === pair.home)
    ?? open.find((g) => g.away === pair.home && g.home === pair.away);
}

export type PreviewOptions = {
  db: DatabaseSync;
  log: Logger;
  writer: Writer | undefined;
  /** The stream host's playlist (contains the secret: never logged). */
  playlistUrl: string;
  fetch?: Fetch;
  now?: () => number;
  /** Most model calls a day. */
  dailyLimit?: number;
  /** No model calls once this month's spend reaches this (USD). */
  monthlyBudget?: number;
  players?: PlayerCache;
};

export function createPreviews(opts: PreviewOptions) {
  const now = opts.now ?? Date.now;
  const fetchFn: Fetch = opts.fetch ?? ((u, i) => fetch(u, i));
  const tables = previewTables(opts.db, now);
  const players = opts.players ?? createPlayerCache(fetchFn, now);
  const dailyLimit = opts.dailyLimit ?? 150;
  const monthlyBudget = opts.monthlyBudget ?? 10;
  const { log, writer } = opts;
  let running: Promise<void> | null = null;
  let authFailed = false;

  async function playlist(): Promise<{ away: string; home: string }[]> {
    let res: Response;
    try {
      res = await fetchFn(opts.playlistUrl, { signal: AbortSignal.timeout(15000) });
    } catch {
      throw new Error("playlist_unreachable");
    }
    if (!res.ok) throw new Error(`playlist_status_${res.status}`);
    return playlistGames(await res.text());
  }

  async function facts(game: ScheduledGame, standings: Awaited<ReturnType<typeof fetchStandings>>): Promise<Facts | undefined> {
    const [rail, place, awayN, homeN] = await Promise.all([
      fetchRail(fetchFn, game.id, game.away, game.home).catch(() => undefined),
      fetchVenue(fetchFn, game.id).catch(() => ({})),
      players.notes(game.away).catch(() => []),
      players.notes(game.home).catch(() => []),
    ]);
    return buildFacts(game, standings, rail, [...awayN, ...homeN], place);
  }

  type Out = { lines: Lines; kind: string } | "retry" | "stop";

  function logUsage(game: ScheduledGame, u: Usage) {
    const day = tables.addUsage(u);
    log("previews.cost", {
      game_id: game.id, model: u.model, input_tokens: u.input_tokens, output_tokens: u.output_tokens,
      usd: Number(cost(u).toFixed(6)), day: day.day, day_requests: day.requests,
      day_usd: Number(day.usd.toFixed(6)), month_usd: Number(tables.month().toFixed(6)),
    });
  }

  /** Lines 2 and 3 for one game. */
  async function write(game: ScheduledGame, f: Facts | undefined): Promise<Out> {
    if (!f) return { lines: { team_streaks: null, player_notes: null }, kind: "plain" };
    if (!f.teamNotes.length && !f.playerNotes.length) return { lines: { team_streaks: null, player_notes: null }, kind: "none" };
    if ((tables.today()?.requests ?? 0) >= dailyLimit || tables.month() >= monthlyBudget) {
      log("previews.limit", { game_id: game.id, daily_limit: dailyLimit, monthly_budget_usd: monthlyBudget }, "warn");
      return "retry";
    }
    const r = await writer!(f);
    for (const u of r.usage) logUsage(game, u);
    if (r.ok) {
      if (!r.checked) log("previews.plain_lines", { game_id: game.id, reason: "model text not backed by the facts" }, "warn");
      return { lines: r.lines, kind: r.checked ? "ai" : "plain" };
    }
    log("previews.write_failed", { game_id: game.id, reason: r.reason }, "warn");
    if (r.reason === "auth") {
      authFailed = true;
      return "stop";
    }
    return "retry";
  }

  async function sweepOnce() {
    if (!writer || authFailed) return;
    const t = now();
    tables.prune();
    const pairs = await playlist();
    if (!pairs.length) return;
    const schedule = await fetchSchedule(fetchFn);
    const games = pairs.map((p) => matchGame(p, schedule, t)).filter((g): g is ScheduledGame => !!g);
    const due = games.filter((g) => {
      const row = tables.get(g.id);
      if (!row) return true;
      if (row.matchup === null) return row.attempts < MAX_ATTEMPTS && row.retry_at <= t;
      // Rewrite only before the game starts, only once, and only after a fresh look at the facts.
      return row.writes < MAX_WRITES && g.start > t && t - row.checked_at >= RECHECK_MS;
    });
    if (!due.length) return;
    const standings = await fetchStandings(fetchFn);
    for (const g of due) {
      const row = tables.get(g.id);
      const f = await facts(g, standings);
      const key = f ? factsKey(f) : null;
      const base: Row = row ?? {
        game_id: g.id, away: g.away, home: g.home, start_at: g.start, matchup: null, team_streaks: null, player_notes: null,
        venue: null, city: null, kind: null, facts_key: null, writes: 0, attempts: 0, checked_at: 0, retry_at: 0, updated_at: 0,
      };
      base.start_at = g.start;
      if (row?.matchup && (key === null || key === row.facts_key)) {
        tables.upsert({ ...base, checked_at: t });
        continue;
      }
      const out = await write(g, f);
      if (out === "stop") {
        tables.upsert({ ...base, attempts: base.attempts + 1, retry_at: t + RETRY_MS, checked_at: t });
        return;
      }
      if (out === "retry") {
        // A rewrite that has to wait keeps the old lines and is tried again in 15 minutes.
        if (row?.matchup) tables.upsert({ ...base, checked_at: t - RECHECK_MS + RETRY_MS });
        else tables.upsert({ ...base, attempts: base.attempts + 1, retry_at: t + RETRY_MS, checked_at: t });
        continue;
      }
      tables.upsert({
        ...base, matchup: matchupLine(g, f), team_streaks: out.lines.team_streaks, player_notes: out.lines.player_notes,
        venue: f?.venue ?? g.venue ?? null, city: f?.city ?? null, kind: out.kind, facts_key: key,
        writes: base.writes + 1, attempts: base.attempts + 1, checked_at: t, retry_at: 0, updated_at: t,
      });
      log(row?.matchup ? "previews.rewritten" : "previews.written", { game_id: g.id, away: g.away, home: g.home, kind: out.kind });
    }
  }

  /** One sweep at a time; errors are logged, never thrown. */
  function sweep(): Promise<void> {
    running ??= sweepOnce()
      .catch((e) => log("previews.sweep_failed", { error: e instanceof Error ? e.message : "unknown" }, "warn"))
      .finally(() => { running = null; });
    return running;
  }

  return {
    sweep,
    current: tables.current,
    usage: tables.usage,
    month: tables.month,
    enabled: () => !!writer && !authFailed,
    start() {
      if (!writer) {
        log("previews.off", { reason: "ANTHROPIC_API_KEY is not set" }, "warn");
        return () => {};
      }
      const first = setTimeout(() => void sweep(), 30_000);
      const timer = setInterval(() => void sweep(), SWEEP_MS);
      first.unref();
      timer.unref();
      return () => { clearTimeout(first); clearInterval(timer); };
    },
  };
}

export type Previews = ReturnType<typeof createPreviews>;
