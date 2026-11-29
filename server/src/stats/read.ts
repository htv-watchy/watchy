// Read-only views of the stats database for signed-in clients (docs/nhl-stats.md → Client API):
// the leader boards, where one team's best player ranks on every board, and the full skater and
// goalie tables with sort and filters. Everything is read from what the collector stored; nothing
// here calls the NHL feed.

import { BOARDS, type Board } from "./catalog.ts";
import type { Row, StatsDb } from "./db.ts";
import { headshotUrl, lastTeam, teamLogoUrl } from "./feed.ts";

export type Group = "skaters" | "defense" | "rookies" | "goalies";
export type Format = "int" | "plusminus" | "dec2" | "pct1" | "svpct" | "toi";

/** Short names and formats for each board, in the order clients list them. */
export const BOARD_INFO: Record<string, { group: Group; stat: string; label: string; abbrev: string; format: Format; summary: string }> = {
  "leaders.skaters.points": { group: "skaters", stat: "points", label: "Points", abbrev: "PTS", format: "int", summary: "points" },
  "leaders.skaters.goals": { group: "skaters", stat: "goals", label: "Goals", abbrev: "G", format: "int", summary: "goals" },
  "leaders.skaters.assists": { group: "skaters", stat: "assists", label: "Assists", abbrev: "A", format: "int", summary: "assists" },
  "leaders.skaters.plusminus": { group: "skaters", stat: "plusMinus", label: "+/−", abbrev: "+/−", format: "plusminus", summary: "plusMinus" },
  "leaders.defense.points": { group: "defense", stat: "points", label: "Points", abbrev: "PTS", format: "int", summary: "points" },
  "leaders.defense.goals": { group: "defense", stat: "goals", label: "Goals", abbrev: "G", format: "int", summary: "goals" },
  "leaders.defense.assists": { group: "defense", stat: "assists", label: "Assists", abbrev: "A", format: "int", summary: "assists" },
  "leaders.rookies.points": { group: "rookies", stat: "points", label: "Points", abbrev: "PTS", format: "int", summary: "points" },
  "leaders.rookies.goals": { group: "rookies", stat: "goals", label: "Goals", abbrev: "G", format: "int", summary: "goals" },
  "leaders.rookies.assists": { group: "rookies", stat: "assists", label: "Assists", abbrev: "A", format: "int", summary: "assists" },
  "leaders.goalies.wins": { group: "goalies", stat: "wins", label: "Wins", abbrev: "W", format: "int", summary: "wins" },
  "leaders.goalies.gaa": { group: "goalies", stat: "gaa", label: "GAA", abbrev: "GAA", format: "dec2", summary: "goalsAgainstAverage" },
  "leaders.goalies.savepct": { group: "goalies", stat: "savePctg", label: "Save %", abbrev: "SV%", format: "svpct", summary: "savePct" },
  "leaders.goalies.shutouts": { group: "goalies", stat: "shutouts", label: "Shutouts", abbrev: "SO", format: "int", summary: "shutouts" },
};
export const BOARD_ORDER = Object.keys(BOARD_INFO);

export type Entry = {
  rank: string;
  position: number;
  player_id: number;
  first_name: string | null;
  last_name: string | null;
  full_name: string | null;
  position_code: string | null;
  sweater: number | null;
  team_abbrev: string | null;
  team_name: string | null;
  value: number | null;
  headshot_url: string | null;
  team_logo_url: string | null;
};

type Column = { key: string; label: string; field: string; format: Format; ascending?: boolean };

/** The full table's columns: the skater and goalie summary reports, as nhl.com/stats shows them. */
export const COLUMNS: Record<"skater" | "goalie", Column[]> = {
  skater: [
    { key: "gp", label: "GP", field: "gamesPlayed", format: "int" },
    { key: "g", label: "G", field: "goals", format: "int" },
    { key: "a", label: "A", field: "assists", format: "int" },
    { key: "pts", label: "PTS", field: "points", format: "int" },
    { key: "pm", label: "+/−", field: "plusMinus", format: "plusminus" },
    { key: "pim", label: "PIM", field: "penaltyMinutes", format: "int" },
    { key: "ppp", label: "PPP", field: "ppPoints", format: "int" },
    { key: "ppg", label: "P/GP", field: "pointsPerGame", format: "dec2" },
    { key: "s", label: "S", field: "shots", format: "int" },
    { key: "spct", label: "S%", field: "shootingPct", format: "pct1" },
    { key: "toi", label: "TOI/GP", field: "timeOnIcePerGame", format: "toi" },
  ],
  goalie: [
    { key: "gp", label: "GP", field: "gamesPlayed", format: "int" },
    { key: "gs", label: "GS", field: "gamesStarted", format: "int" },
    { key: "w", label: "W", field: "wins", format: "int" },
    { key: "l", label: "L", field: "losses", format: "int" },
    { key: "otl", label: "OT", field: "otLosses", format: "int" },
    { key: "sa", label: "SA", field: "shotsAgainst", format: "int" },
    { key: "sv", label: "SV", field: "saves", format: "int" },
    { key: "ga", label: "GA", field: "goalsAgainst", format: "int", ascending: true },
    { key: "gaa", label: "GAA", field: "goalsAgainstAverage", format: "dec2", ascending: true },
    { key: "svpct", label: "SV%", field: "savePct", format: "svpct" },
    { key: "so", label: "SO", field: "shutouts", format: "int" },
    { key: "toi", label: "TOI", field: "timeOnIce", format: "toi" },
  ],
};
const DEFAULT_SORT = { skater: "pts", goalie: "w" } as const;

const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : v === null || v === undefined || v === "" ? null : Number.isFinite(Number(v)) ? Number(v) : null);
const str = (v: unknown) => (typeof v === "string" && v.trim() ? v.trim() : null);
/** Rates are ranked as shown: GAA to 2 places, save % to 3 (as the collector ranks boards). */
const shown = (field: string, v: number | null) =>
  v === null ? null : field === "goalsAgainstAverage" || field === "gaa" ? Math.round(v * 100) / 100
    : field === "savePct" || field === "savePctg" ? Math.round(v * 1000) / 1000 : v;

/** "Connor McDavid" with last name "McDavid" → "Connor". */
function firstOf(full: string | null, last: string | null) {
  if (!full) return null;
  if (last && full.endsWith(last)) return full.slice(0, full.length - last.length).trim() || null;
  return full.split(" ")[0] ?? null;
}

/** nhl.com ranks: equal values share the best position, shown as T7. `rows` must be sorted. */
function ranks<T>(rows: T[], value: (r: T) => number | null) {
  const out = new Map<T, { position: number; rank: string }>();
  const count = new Map<number | null, number>();
  for (const r of rows) count.set(value(r), (count.get(value(r)) ?? 0) + 1);
  let prev: number | null | undefined;
  let pos = 0;
  rows.forEach((r, i) => {
    const v = value(r);
    if (i === 0 || v !== prev) pos = i + 1;
    prev = v;
    out.set(r, { position: pos, rank: `${(count.get(v) ?? 0) > 1 ? "T" : ""}${pos}` });
  });
  return out;
}

export function createStatsReader(db: StatsDb) {
  const sql = db.db;
  const hasTable = (name: string) => !!sql.prepare("SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?").get(name);

  /** The season shown: what nhl.com/stats shows now (cached by the collector), else the newest stored. */
  function current(): { season: number; gameType: number } | null {
    const raw = db.getMeta("disc_component_season");
    if (raw) {
      try {
        const v = (JSON.parse(raw) as { value: { seasonId: number; gameTypeId: number } }).value;
        if (v?.seasonId && v.gameTypeId) return { season: v.seasonId, gameType: v.gameTypeId };
      } catch { /* fall through */ }
    }
    const r = sql.prepare("SELECT season, game_type FROM leaders ORDER BY season DESC, _updated_at DESC LIMIT 1").get() as
      { season: number; game_type: number } | undefined;
    return r ? { season: r.season, gameType: r.game_type } : null;
  }

  function goalieMinGames(season: number) {
    const raw = db.getMeta(`disc_season_${season}`);
    try {
      return Number((JSON.parse(raw ?? "{}") as { value?: Record<string, number> }).value?.minimumRegularGamesForGoalieStatsLeaders) || 1;
    } catch {
      return 1;
    }
  }

  /** The season's rookies (player ids), stored by the collector with the season tables. */
  function rookies(season: number, gameType: number): Set<number> | null {
    const raw = db.getMeta(`rookies_${season}_${gameType}`);
    if (!raw) return null;
    try {
      return new Set(JSON.parse(raw) as number[]);
    } catch {
      return null;
    }
  }

  function seasonRows(entity: "skater" | "goalie", season: number, gameType: number): Row[] {
    const name = `${entity}_summary_season`;
    if (!hasTable(name)) return [];
    return sql.prepare(`SELECT * FROM "${name}" WHERE _season = ? AND _game_type = ?`).all(season, gameType) as Row[];
  }

  const updatedAt = (season: number, gameType: number) => {
    const r = sql.prepare("SELECT MAX(_updated_at) AS t FROM leaders WHERE season = ? AND game_type = ?").get(season, gameType) as { t: number | null };
    const run = sql.prepare("SELECT MAX(finished_at) AS t FROM stats_runs WHERE status != 'failed'").get() as { t: number | null };
    const t = Math.max(r.t ?? 0, run.t ?? 0);
    return t ? new Date(t).toISOString() : null;
  };

  /** A summary row as a board entry. */
  function entryOfRow(entity: "skater" | "goalie", r: Row, season: number, value: number | null, rank: { position: number; rank: string }): Entry {
    const team = lastTeam(r.teamAbbrevs);
    const full = str(r.skaterFullName) ?? str(r.goalieFullName);
    const last = str(r.lastName);
    const id = Number(r.playerId);
    return {
      rank: rank.rank, position: rank.position, player_id: id,
      first_name: firstOf(full, last), last_name: last ?? (full ? full.split(" ").slice(1).join(" ") || full : null), full_name: full,
      position_code: str(r.positionCode) ?? (entity === "goalie" ? "G" : null), sweater: null,
      team_abbrev: team, team_name: null, value,
      headshot_url: str(r._headshot_url) ?? headshotUrl(season, team, id), team_logo_url: str(r._team_logo_url) ?? teamLogoUrl(team),
    };
  }

  /** Every board, top 10 each, as stored from nhl.com/stats. */
  function leaders() {
    const cur = current();
    if (!cur) return { season: null, game_type: null, updated_at: null, boards: [] };
    const names = new Map<number, { first: string | null; last: string | null }>();
    for (const entity of ["skater", "goalie"] as const) {
      for (const r of seasonRows(entity, cur.season, cur.gameType)) {
        const full = str(r.skaterFullName) ?? str(r.goalieFullName);
        names.set(Number(r.playerId), { first: firstOf(full, str(r.lastName)), last: str(r.lastName) });
      }
    }
    const rows = db.leaders(undefined, cur.season, cur.gameType);
    const boards = BOARD_ORDER.filter((id) => BOARDS.some((b) => b.id === id)).map((id) => {
      const info = BOARD_INFO[id]!;
      const board = BOARDS.find((b) => b.id === id)!;
      const entries: Entry[] = rows.filter((r) => r.board === id).map((r) => {
        const n = names.get(r.player_id);
        const team = lastTeam(r.team_abbrev);
        return {
          rank: r.rank, position: r.position, player_id: r.player_id,
          first_name: r.first_name ?? n?.first ?? firstOf(r.full_name, r.last_name),
          last_name: r.last_name ?? n?.last ?? null, full_name: r.full_name,
          position_code: r.position_code, sweater: r.sweater_number, team_abbrev: team, team_name: r.team_name,
          value: r.value, headshot_url: r.headshot_url, team_logo_url: r.team_logo_url ?? teamLogoUrl(team),
        };
      });
      return { id, group: info.group, stat: info.stat, title: board.title, label: info.label, abbrev: info.abbrev, format: info.format,
        ascending: !!board.ascending, entries };
    }).filter((b) => b.entries.length);
    return { season: cur.season, game_type: cur.gameType, updated_at: updatedAt(cur.season, cur.gameType), boards };
  }

  /** The population a board ranks: defencemen, rookies or goalies over the games minimum. */
  function population(b: Board, cur: { season: number; gameType: number }): Row[] | null {
    const info = BOARD_INFO[b.id]!;
    const entity = b.kind === "goalies" ? "goalie" : "skater";
    let rows = seasonRows(entity, cur.season, cur.gameType).filter((r) => num(r[info.summary]) !== null);
    if (b.filter === "defense") rows = rows.filter((r) => r.positionCode === "D");
    if (b.filter === "rookies") {
      const set = rookies(cur.season, cur.gameType);
      if (!set) return null;
      rows = rows.filter((r) => set.has(Number(r.playerId)));
    }
    if (b.filter === "goalie_minimum" && cur.gameType !== 3) {
      const min = goalieMinGames(cur.season);
      rows = rows.filter((r) => (num(r.gamesPlayed) ?? 0) >= min);
    }
    return rows;
  }

  /** Where one team's best player ranks on every board, even outside the top 10. */
  function team(abbrev: string) {
    const cur = current();
    if (!cur) return { team: abbrev, season: null, game_type: null, updated_at: null, boards: [] };
    const stored = db.leaders(undefined, cur.season, cur.gameType);
    const boards = BOARD_ORDER.filter((id) => BOARDS.some((b) => b.id === id)).map((id) => {
      const b = BOARDS.find((x) => x.id === id)!;
      const info = BOARD_INFO[id]!;
      const head = { id, group: info.group, stat: info.stat, label: info.label, abbrev: info.abbrev, format: info.format };
      // In the top 10: the board's own rank, exactly as nhl.com shows it.
      const top = stored.find((r) => r.board === id && lastTeam(r.team_abbrev) === abbrev);
      const entity = b.kind === "goalies" ? "goalie" : "skater";
      const pop = population(b, cur);
      if (!pop) return { ...head, entry: null };
      const field = info.summary;
      const val = (r: Row) => shown(field, num(r[field]));
      const sorted = [...pop].sort((x, y) => {
        const a = val(x) ?? 0, c = val(y) ?? 0;
        return b.ascending ? a - c : c - a;
      });
      const rk = ranks(sorted, val);
      if (top) {
        const row = pop.find((r) => Number(r.playerId) === top.player_id);
        const full = row ? entryOfRow(entity, row, cur.season, top.value, top) : null;
        return { ...head, entry: {
          rank: top.rank, position: top.position, player_id: top.player_id,
          first_name: top.first_name ?? full?.first_name ?? firstOf(top.full_name, top.last_name), last_name: top.last_name ?? full?.last_name ?? null,
          full_name: top.full_name, position_code: top.position_code, sweater: top.sweater_number, team_abbrev: abbrev, team_name: top.team_name,
          value: top.value, headshot_url: top.headshot_url, team_logo_url: top.team_logo_url,
        } satisfies Entry };
      }
      const best = sorted.find((r) => lastTeam(r.teamAbbrevs) === abbrev);
      return { ...head, entry: best ? entryOfRow(entity, best, cur.season, num(best[field]), rk.get(best)!) : null };
    });
    return { team: abbrev, season: cur.season, game_type: cur.gameType, updated_at: updatedAt(cur.season, cur.gameType), boards };
  }

  type TableQuery = {
    entity: "skater" | "goalie"; sort?: string; dir?: "asc" | "desc"; position?: string; team?: string; rookies?: boolean; q?: string;
    limit?: number; offset?: number;
  };

  /** The full skater or goalie table (summary report), sorted and filtered, with nhl.com ranks for the sort column. */
  function table(o: TableQuery) {
    const cur = current();
    const cols = COLUMNS[o.entity];
    const sortCol = cols.find((c) => c.key === o.sort) ?? cols.find((c) => c.key === DEFAULT_SORT[o.entity])!;
    const dir = o.dir ?? (sortCol.ascending ? "asc" : "desc");
    const columns = cols.map(({ key, label, format }) => ({ key, label, format }));
    const base = { entity: o.entity, season: cur?.season ?? null, game_type: cur?.gameType ?? null, sort: sortCol.key, dir, columns };
    if (!cur) return { ...base, updated_at: null, rookies_available: false, total: 0, rows: [] };
    const rookieSet = rookies(cur.season, cur.gameType);
    let rows = seasonRows(o.entity, cur.season, cur.gameType);
    const pos = (o.position ?? "").toUpperCase();
    if (pos === "F") rows = rows.filter((r) => ["C", "L", "R"].includes(String(r.positionCode)));
    else if (["C", "L", "R", "D"].includes(pos)) rows = rows.filter((r) => r.positionCode === pos);
    if (o.team) rows = rows.filter((r) => String(r.teamAbbrevs ?? "").split(",").map((s) => s.trim()).includes(o.team!));
    if (o.rookies) rows = rookieSet ? rows.filter((r) => rookieSet.has(Number(r.playerId))) : [];
    const q = (o.q ?? "").trim().toLowerCase();
    if (q) rows = rows.filter((r) => String(r.skaterFullName ?? r.goalieFullName ?? "").toLowerCase().includes(q));
    const val = (r: Row) => shown(sortCol.field, num(r[sortCol.field]));
    rows.sort((x, y) => {
      const a = val(x), b = val(y);
      if (a === null && b === null) return Number(x.playerId) - Number(y.playerId);
      if (a === null) return 1;
      if (b === null) return -1;
      return (dir === "asc" ? a - b : b - a) || String(x.lastName ?? "").localeCompare(String(y.lastName ?? ""));
    });
    const rk = ranks(rows, val);
    const limit = Math.min(Math.max(o.limit ?? 50, 1), 1000);
    const offset = Math.max(o.offset ?? 0, 0);
    const page = rows.slice(offset, offset + limit).map((r) => {
      const e = entryOfRow(o.entity, r, cur.season, null, rk.get(r)!);
      const { value: _v, sweater: _s, team_name: _t, ...rest } = e;
      return {
        ...rest, team_abbrevs: str(r.teamAbbrevs), rookie: rookieSet ? rookieSet.has(Number(r.playerId)) : null,
        stats: Object.fromEntries(cols.map((c) => [c.key, num(r[c.field])])),
      };
    });
    return { ...base, updated_at: updatedAt(cur.season, cur.gameType), rookies_available: !!rookieSet, total: rows.length, rows: page };
  }

  return { current, leaders, team, table };
}

export type StatsReader = ReturnType<typeof createStatsReader>;
