// Pulls NHL stats into the stats database: the leader boards first, then the report tables.
// One pull is one logged run. The scheduler (STATS_SCHEDULE=on, off by default) pulls after each
// game goes final and once a night. docs/nhl-stats.md.

import type { Logger } from "../log.ts";
import { parseSchedule, type ScheduledGame } from "../previews/nhl.ts";
import { BOARDS, hasGameLevel, type Board, type Categories } from "./catalog.ts";
import type { Counts, LeaderRow, Row, StatsDb } from "./db.ts";
import {
  STATS_API, WEB_API, headshotUrl, idField, lastTeam, leadersUrl, reportUrl, teamLogoUrl, PAGE,
  type Feed, type ReportQuery,
} from "./feed.ts";

export const TICK_MS = 10 * 60 * 1000;
/** Stats settle a little after the final horn: pull a game this long after it is first seen final. */
export const AFTER_FINAL_MS = 20 * 60 * 1000;
const MAX_GAME_ATTEMPTS = 4;
/** After this many items in a row fail, the rest of the run is skipped (the feed is down). */
const MAX_FAILS_IN_A_ROW = 3;
/** Fields added to a row's key for reports that have more than one row per player or team. */
export const KEY_EXTRAS: Record<string, string[]> = { "team.daysbetweengames": ["daysRest"] };

export type Season = { season: number; gameType: number; goalieMinGames: number; goalieMinPlayoffMinutes: number };

export type PullScope = {
  trigger: "manual" | "after_final" | "nightly" | "date_done";
  leaders?: boolean;
  /** Season-level report tables. */
  season?: boolean;
  /** Game-level report tables for one game, or one NHL date (or a range). */
  games?: { gameId: number } | { from: string; to: string };
  /** Override the season and game type (defaults to what nhl.com/stats shows now). */
  seasonId?: number;
  gameType?: number;
};

type Raw = { data?: Row[]; total?: number };
type LeaderRaw = {
  player?: { id: number; firstName?: string; lastName?: string; fullName?: string; positionCode?: string; sweaterNumber?: number };
  team?: { id: number; triCode?: string; fullName?: string; logos?: { background: string; endSeason: number; startSeason: number; secureUrl: string }[] };
  [k: string]: unknown;
};

/** NHL game days are Eastern dates. */
export const nhlDate = (ms: number) =>
  new Intl.DateTimeFormat("en-CA", { timeZone: "America/New_York", year: "numeric", month: "2-digit", day: "2-digit" }).format(ms);

const seasonOfGame = (gameId: unknown) => {
  const y = Number(String(gameId).slice(0, 4));
  return Number.isFinite(y) && y > 1900 ? y * 10000 + y + 1 : null;
};

/** nhl.com ranks ties as "T7": equal values share the first position. */
export function rankRows<T>(rows: T[], value: (r: T) => number | null): { position: number; rank: string; row: T }[] {
  const out: { position: number; rank: string; row: T }[] = [];
  rows.forEach((row, i) => {
    const v = value(row);
    const first = rows.findIndex((r) => value(r) === v);
    const tied = rows.filter((r) => value(r) === v).length > 1;
    const position = (first >= 0 ? first : i) + 1;
    out.push({ position, rank: `${tied ? "T" : ""}${position}`, row });
  });
  return out;
}

export function createCollector(o: { db: StatsDb; feed: Feed; log: Logger; categories: Categories; now?: () => number }) {
  const { db, feed, log, categories } = o;
  const now = o.now ?? Date.now;
  let chain: Promise<unknown> = Promise.resolve();
  let ticking = false;
  let teams: Map<number, string> | null = null;

  async function currentSeason(seasonId?: number, gameType?: number): Promise<Season> {
    let season = seasonId;
    let type = gameType;
    if (!season || !type) {
      const comp = await feed.get<{ data?: { seasonId: number; gameTypeId: number }[] }>(`${STATS_API}/componentSeason`);
      const c = comp.data?.[0];
      if (!c) throw new Error("no_component_season");
      season ??= c.seasonId;
      type ??= c.gameTypeId;
    }
    const s = await feed.get<{ data?: Record<string, number>[] }>(`${STATS_API}/season?cayenneExp=${encodeURIComponent(`id=${season}`)}`);
    const row = s.data?.[0] ?? {};
    return {
      season, gameType: type,
      goalieMinGames: Number(row.minimumRegularGamesForGoalieStatsLeaders) || 1,
      goalieMinPlayoffMinutes: Number(row.minimumPlayoffMinutesForGoalieStatsLeaders) || 0,
    };
  }

  async function teamMap(): Promise<Map<number, string>> {
    if (teams) return teams;
    const t = await feed.get<{ data?: { id: number; triCode: string }[] }>(`${STATS_API}/team`);
    teams = new Map((t.data ?? []).map((x) => [x.id, x.triCode]));
    return teams;
  }

  /** The cayenne filter nhl.com/stats uses for a board. */
  function boardFilter(b: Board, s: Season) {
    let exp = `season=${s.season} and gameType=${s.gameType}`;
    if (b.filter === "defense") exp += " and player.positionCode = 'D'";
    if (b.filter === "rookies") exp += " and isRookie = 'Y'";
    if (b.filter === "goalie_minimum") {
      exp += s.gameType === 3 ? ` and timeOnIce >= ${s.goalieMinPlayoffMinutes * 60}` : ` and gamesPlayed >= ${s.goalieMinGames}`;
    }
    return exp;
  }

  async function pullBoard(b: Board, s: Season, runId: number, tm: Map<number, string>): Promise<Counts> {
    let rows: Omit<LeaderRow, "board" | "season" | "game_type">[];
    if (b.report) {
      const res = await feed.get<Raw>(reportUrl({
        entity: b.report.entity, report: "summary", game: false, start: 0, limit: 10,
        cayenne: `gameTypeId=${s.gameType} and seasonId<=${s.season} and seasonId>=${s.season}`,
        sort: [{ property: b.report.field, direction: "DESC" }, { property: "playerId", direction: "ASC" }],
      }));
      const byTri = new Map([...tm].map(([id, tri]) => [tri, id]));
      const data = (res.data ?? []).slice(0, 10);
      rows = rankRows(data, (r) => Number(r[b.report!.field])).map(({ position, rank, row: r }) => {
        const team = lastTeam(r.teamAbbrevs);
        const id = Number(r.playerId);
        return {
          position, rank, player_id: id,
          first_name: null, last_name: (r.lastName as string) ?? null,
          full_name: (r.skaterFullName ?? r.goalieFullName ?? null) as string | null,
          position_code: (r.positionCode as string) ?? (b.kind === "goalies" ? "G" : null), sweater_number: null,
          team_id: team ? byTri.get(team) ?? null : null, team_abbrev: (r.teamAbbrevs as string) ?? null, team_name: null,
          value: Number(r[b.report!.field]), headshot_url: headshotUrl(s.season, team, id), team_logo_url: teamLogoUrl(team),
        };
      });
    } else {
      const res = await feed.get<{ data?: LeaderRaw[] }>(leadersUrl(b.kind, b.attribute, boardFilter(b, s)));
      const data = res.data ?? [];
      rows = rankRows(data, (r) => {
        const v = Number(r[b.attribute]);
        // Rates are ranked as shown (GAA to 2 places, save % to 3).
        return b.attribute === "gaa" ? Math.round(v * 100) / 100 : b.attribute === "savePctg" ? Math.round(v * 1000) / 1000 : v;
      }).map(({ position, rank, row: r }) => {
        const tri = r.team?.triCode ?? null;
        const logo = r.team?.logos?.find((l) => l.background === "light" && l.startSeason <= s.season && l.endSeason >= s.season)?.secureUrl;
        const id = r.player?.id ?? 0;
        return {
          position, rank, player_id: id,
          first_name: r.player?.firstName ?? null, last_name: r.player?.lastName ?? null, full_name: r.player?.fullName ?? null,
          position_code: r.player?.positionCode ?? null, sweater_number: r.player?.sweaterNumber ?? null,
          team_id: r.team?.id ?? null, team_abbrev: tri, team_name: r.team?.fullName ?? null,
          value: Number(r[b.attribute]), headshot_url: headshotUrl(s.season, tri, id), team_logo_url: logo ?? teamLogoUrl(tri),
        };
      });
    }
    if (!rows.length || rows.some((r) => !r.player_id)) throw new Error("empty_or_unparsed_board");
    return db.replaceBoard(b.id, s.season, s.gameType, rows, runId);
  }

  async function pullReport(entity: ReportQuery["entity"], report: string, level: "season" | "game", cayenne: string, s: Season,
    runId: number, tm: Map<number, string>): Promise<Counts & { expected: number; pages: number }> {
    const all: Row[] = [];
    let total = 0;
    let pages = 0;
    for (let start = 0; ; start += PAGE) {
      const res = await feed.get<Raw>(reportUrl({ entity, report, game: level === "game", cayenne, start }));
      pages++;
      total = Number(res.total) || 0;
      const data = res.data ?? [];
      all.push(...data);
      if (!data.length || start + PAGE >= total || pages >= 100) break;
    }
    const id = idField(entity);
    // Reports with more than one row per team or player (team days between games: one row per days-rest bucket).
    const extra = KEY_EXTRAS[`${entity}.${report}`] ?? [];
    const part = (row: Row) => extra.map((f) => `:${row[f]}`).join("");
    const keyed = all.map((row) => {
      const rowSeason = level === "season" ? s.season : seasonOfGame(row.gameId) ?? s.season;
      const key = (level === "season" ? `${row[id]}:${s.season}:${s.gameType}` : `${row[id]}:${row.gameId}`) + part(row);
      const team = entity === "team" ? tm.get(Number(row.teamId)) ?? null
        : ((row.teamAbbrev as string) ?? lastTeam(row.teamAbbrevs) ?? (row.currentTeamAbbrev as string) ?? null);
      return {
        key, season: rowSeason, gameType: s.gameType, row,
        headshot: entity === "team" ? null : headshotUrl(rowSeason, team, Number(row.playerId)),
        logo: teamLogoUrl(team),
      };
    });
    const name = `${entity}_${report.toLowerCase()}_${level}`;
    const dupes = keyed.length - new Set(keyed.map((k) => k.key)).size;
    if (dupes) log("stats.duplicate_keys", { table: name, duplicates: dupes }, "warn");
    const counts = db.upsertReport(name, entity, report, level, keyed, runId);
    if (dupes) throw new Error(`duplicate_keys_${dupes}`);
    // Rows keyed before a table had key extras (one row per team) are replaced by the new keys.
    if (extra.length && level === "season" && keyed.length) db.pruneSeason(name, s.season, s.gameType, keyed.map((k) => k.key));
    return { ...counts, expected: total, pages };
  }

  async function pullOnce(scope: PullScope) {
    const label = [scope.leaders && "leaders", scope.season && "season",
      scope.games && ("gameId" in scope.games ? `game ${scope.games.gameId}` : `games ${scope.games.from}..${scope.games.to}`)]
      .filter(Boolean).join(", ");
    const runId = db.startRun(scope.trigger, label || "nothing");
    const before = feed.requests();
    let fatal: string | null = null;
    let fails = 0;
    const item = async (name: string, fn: () => Promise<Counts & { expected?: number; pages?: number }>) => {
      if (fails >= MAX_FAILS_IN_A_ROW) {
        db.item(runId, { name, rows: 0, expected: null, new_rows: 0, changed_rows: 0, pages: 0, error: "skipped: feed failing" });
        return;
      }
      try {
        const c = await fn();
        fails = 0;
        db.item(runId, { name, rows: c.rows, expected: c.expected ?? null, new_rows: c.new_rows, changed_rows: c.changed_rows, pages: c.pages ?? 1, error: null });
      } catch (e) {
        fails++;
        const error = e instanceof Error ? e.message : "unknown";
        log("stats.item_failed", { run: runId, name, error }, "warn");
        db.item(runId, { name, rows: 0, expected: null, new_rows: 0, changed_rows: 0, pages: 0, error });
      }
    };
    try {
      const s = await currentSeason(scope.seasonId, scope.gameType);
      const tm = await teamMap();
      if (scope.leaders) for (const b of categories.boards()) await item(b.id, () => pullBoard(b, s, runId, tm));
      const reports = categories.reports();
      if (scope.season) {
        const cay = `gameTypeId=${s.gameType} and seasonId<=${s.season} and seasonId>=${s.season}`;
        for (const r of reports) await item(`${r.entity}_${r.report.toLowerCase()}_season`, () => pullReport(r.entity, r.report, "season", cay, s, runId, tm));
      }
      if (scope.games && categories.games()) {
        const g = scope.games;
        const cay = "gameId" in g ? `gameId=${g.gameId}` : `gameTypeId=${s.gameType} and gameDate>="${g.from}" and gameDate<="${g.to}"`;
        for (const r of reports.filter((x) => hasGameLevel(x.report))) {
          await item(`${r.entity}_${r.report.toLowerCase()}_game`, () => pullReport(r.entity, r.report, "game", cay, s, runId, tm));
        }
      }
    } catch (e) {
      fatal = e instanceof Error ? e.message : "unknown";
    }
    const run = db.finishRun(runId, feed.requests() - before, fatal);
    log("stats.run", {
      run: run.id, trigger: run.trigger, scope: run.scope, status: run.status, requests: run.requests, tables: run.tables,
      rows: run.rows, new_rows: run.new_rows, changed_rows: run.changed_rows, failures: run.failures, error: run.error,
      seconds: Math.round(((run.finished_at ?? now()) - run.started_at) / 1000),
    }, run.status === "ok" ? "info" : "warn");
    return run;
  }

  /** One pull at a time; a second call waits for the first. */
  function pull(scope: PullScope) {
    const p = chain.then(() => pullOnce(scope));
    chain = p.catch(() => undefined);
    return p;
  }

  /* ------------------------------ Scheduler ------------------------------ */

  async function tick(opts: { nightlyHourUtc: number }) {
    if (ticking) return;
    ticking = true;
    try {
      await tickOnce(opts);
    } finally {
      ticking = false;
    }
  }

  async function tickOnce(opts: { nightlyHourUtc: number }) {
    const t = now();
    // Yesterday's NHL date: the week from it covers late games that end after midnight Eastern.
    const res = await feed.get<{ gameWeek?: { date: string; games?: never[] }[] }>(`${WEB_API}/v1/schedule/${nhlDate(t - 24 * 3600 * 1000)}`);
    const games: ScheduledGame[] = parseSchedule(res).filter((g) => g.type === 2 || g.type === 3);
    for (const g of games) if (g.start < t) db.games.seen(g, g.state === "OFF" || g.state === "FINAL");

    for (const g of db.games.due(t - AFTER_FINAL_MS, MAX_GAME_ATTEMPTS)) {
      const run = await pull({ trigger: "after_final", leaders: true, games: { gameId: g.game_id }, gameType: g.game_type });
      db.games.pulled(g.game_id, run.status !== "failed");
      if (db.games.dateDone(g.date) && !db.getMeta(`season_done_${g.date}`)) {
        const r = await pull({ trigger: "date_done", season: true });
        if (r.status !== "failed") db.setMeta(`season_done_${g.date}`, String(r.id));
      }
    }

    const today = new Date(t).toISOString().slice(0, 10);
    if (new Date(t).getUTCHours() >= opts.nightlyHourUtc && !db.getMeta(`nightly_${today}`)) {
      const day = nhlDate(t - 24 * 3600 * 1000);
      const r = await pull({ trigger: "nightly", leaders: true, season: true, games: { from: day, to: day } });
      if (r.status !== "failed") db.setMeta(`nightly_${today}`, String(r.id));
    }
  }

  return {
    pull,
    tick,
    currentSeason,
    /** Starts the scheduler. Off unless STATS_SCHEDULE=on. */
    start(opts: { enabled: boolean; nightlyHourUtc: number }) {
      if (!opts.enabled) {
        log("stats.schedule_off", { reason: "STATS_SCHEDULE is not on", categories: categories.spec });
        return () => {};
      }
      log("stats.schedule_on", { nightly_hour_utc: opts.nightlyHourUtc, categories: categories.spec, boards: BOARDS.length });
      const go = () => void tick(opts).catch((e) => log("stats.tick_failed", { error: e instanceof Error ? e.message : "unknown" }, "warn"));
      const first = setTimeout(go, 60_000);
      const timer = setInterval(go, TICK_MS);
      first.unref();
      timer.unref();
      return () => { clearTimeout(first); clearInterval(timer); };
    },
  };
}

export type Collector = ReturnType<typeof createCollector>;
