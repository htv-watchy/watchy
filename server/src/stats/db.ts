// The stats database: its own SQLite file (STATS_DB, default /data/stats.db) on the same volume as
// the account store, so a bad pull can never touch accounts. docs/nhl-stats.md → Database.
//
// - `leaders`: one row per board, season, game type and rank, as nhl.com/stats shows it.
// - one table per report and level, e.g. `skater_summary_season`, `team_powerplay_game`. Columns
//   follow the feed: a field the feed adds becomes a new column on the next pull.
// - `stats_tables`: what each report table holds (columns, rows, last pull).
// - `stats_runs` and `stats_run_items`: the run log.
// - `stats_games`: finished games seen by the scheduler and when their stats were pulled.

import { DatabaseSync } from "node:sqlite";
import { createHash } from "node:crypto";
import { mkdirSync } from "node:fs";
import { dirname } from "node:path";

const SCHEMA = `
CREATE TABLE IF NOT EXISTS leaders (
  board TEXT NOT NULL,
  season INTEGER NOT NULL,
  game_type INTEGER NOT NULL,
  position INTEGER NOT NULL,
  rank TEXT NOT NULL,
  player_id INTEGER NOT NULL,
  first_name TEXT, last_name TEXT, full_name TEXT,
  position_code TEXT, sweater_number INTEGER,
  team_id INTEGER, team_abbrev TEXT, team_name TEXT,
  value REAL,
  headshot_url TEXT, team_logo_url TEXT,
  _hash TEXT NOT NULL,
  _first_seen INTEGER NOT NULL,
  _updated_at INTEGER NOT NULL,
  _run_id INTEGER NOT NULL,
  PRIMARY KEY (board, season, game_type, player_id)
);
CREATE TABLE IF NOT EXISTS stats_tables (
  name TEXT PRIMARY KEY,
  entity TEXT NOT NULL,
  report TEXT NOT NULL,
  level TEXT NOT NULL,
  columns TEXT NOT NULL DEFAULT '[]',
  updated_at INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS stats_runs (
  id INTEGER PRIMARY KEY AUTOINCREMENT,
  trigger TEXT NOT NULL,
  scope TEXT NOT NULL,
  started_at INTEGER NOT NULL,
  finished_at INTEGER,
  status TEXT NOT NULL DEFAULT 'running',
  requests INTEGER NOT NULL DEFAULT 0,
  tables INTEGER NOT NULL DEFAULT 0,
  rows INTEGER NOT NULL DEFAULT 0,
  new_rows INTEGER NOT NULL DEFAULT 0,
  changed_rows INTEGER NOT NULL DEFAULT 0,
  failures INTEGER NOT NULL DEFAULT 0,
  error TEXT
);
CREATE TABLE IF NOT EXISTS stats_run_items (
  run_id INTEGER NOT NULL,
  name TEXT NOT NULL,
  rows INTEGER NOT NULL DEFAULT 0,
  expected INTEGER,
  new_rows INTEGER NOT NULL DEFAULT 0,
  changed_rows INTEGER NOT NULL DEFAULT 0,
  pages INTEGER NOT NULL DEFAULT 0,
  error TEXT,
  PRIMARY KEY (run_id, name)
);
CREATE TABLE IF NOT EXISTS stats_games (
  game_id INTEGER PRIMARY KEY,
  date TEXT NOT NULL,
  game_type INTEGER NOT NULL,
  state TEXT NOT NULL,
  seen_final_at INTEGER,
  pulled_at INTEGER,
  attempts INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS stats_meta (key TEXT PRIMARY KEY, value TEXT NOT NULL);
CREATE TABLE IF NOT EXISTS stats_endpoints (
  name TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  url TEXT NOT NULL,
  pages INTEGER NOT NULL DEFAULT 0,
  rows INTEGER NOT NULL DEFAULT 0,
  status TEXT NOT NULL DEFAULT 'ok',
  ms INTEGER NOT NULL DEFAULT 0,
  updated_at INTEGER NOT NULL DEFAULT 0
);
CREATE TABLE IF NOT EXISTS stats_page_cache (
  url TEXT PRIMARY KEY,
  hash TEXT NOT NULL,
  rows INTEGER NOT NULL,
  fetched_at INTEGER NOT NULL
);
`;

/** Columns added after the first release, added in place so an existing stats.db keeps its data. */
const MIGRATIONS: [table: string, column: string, type: string][] = [
  ["stats_runs", "requests_skipped", "INTEGER NOT NULL DEFAULT 0"],
  ["stats_runs", "unchanged_rows", "INTEGER NOT NULL DEFAULT 0"],
  ["stats_runs", "duration_ms", "INTEGER"],
  ["stats_run_items", "unchanged_rows", "INTEGER NOT NULL DEFAULT 0"],
  ["stats_run_items", "pages_unchanged", "INTEGER NOT NULL DEFAULT 0"],
  ["stats_games", "away", "TEXT"],
  ["stats_games", "home", "TEXT"],
];

export type Row = Record<string, unknown>;
export type Counts = { rows: number; new_rows: number; changed_rows: number; unchanged_rows?: number };
export type Endpoint = { name: string; kind: string; url: string; pages: number; rows: number; status: string; ms: number; updated_at: number };

export type RunRow = {
  id: number; trigger: string; scope: string; started_at: number; finished_at: number | null; status: string;
  requests: number; requests_skipped: number; tables: number; rows: number; new_rows: number; changed_rows: number; unchanged_rows: number;
  failures: number; error: string | null; duration_ms: number | null;
};
export type RunItem = {
  run_id: number; name: string; rows: number; expected: number | null; new_rows: number; changed_rows: number; unchanged_rows: number;
  pages: number; pages_unchanged: number; error: string | null;
};
export type LeaderRow = {
  board: string; season: number; game_type: number; position: number; rank: string; player_id: number;
  first_name: string | null; last_name: string | null; full_name: string | null; position_code: string | null;
  sweater_number: number | null; team_id: number | null; team_abbrev: string | null; team_name: string | null;
  value: number | null; headshot_url: string | null; team_logo_url: string | null;
};
export type TableInfo = { name: string; entity: string; report: string; level: string; columns: string[]; rows: number; updated_at: number };

/** Report table names are built from our own catalog, never from a request, but are checked anyway. */
export const SAFE_NAME = /^[a-z][a-z0-9_]{0,63}$/;
const safeColumn = (k: string) => k.replace(/[^A-Za-z0-9_]/g, "_").slice(0, 64);
const quote = (n: string) => `"${n.replace(/"/g, '""')}"`;

/** A stable hash of a row's fields (key order doesn't matter). */
export const rowHash = (row: Row) =>
  createHash("sha256").update(JSON.stringify(Object.keys(row).sort().map((k) => [k, row[k]]))).digest("hex").slice(0, 32);

const sqlValue = (v: unknown): string | number | null => {
  if (v === null || v === undefined) return null;
  if (typeof v === "number") return Number.isFinite(v) ? v : null;
  if (typeof v === "boolean") return v ? 1 : 0;
  if (typeof v === "string") return v;
  return JSON.stringify(v);
};

export function openStatsDb(path: string, now: () => number = Date.now) {
  if (path !== ":memory:") mkdirSync(dirname(path), { recursive: true });
  const db = new DatabaseSync(path);
  db.exec("PRAGMA busy_timeout = 5000");
  if (path !== ":memory:") db.exec("PRAGMA journal_mode = WAL");
  db.exec(SCHEMA);
  for (const [table, column, type] of MIGRATIONS) {
    const have = (db.prepare(`PRAGMA table_info(${table})`).all() as { name: string }[]).some((r) => r.name === column);
    if (!have) db.exec(`ALTER TABLE ${table} ADD COLUMN ${column} ${type}`);
  }

  const columnsOf = (table: string) =>
    new Set((db.prepare(`PRAGMA table_info(${quote(table)})`).all() as { name: string }[]).map((r) => r.name));

  function ensureTable(name: string, entity: string, report: string, level: string, sample: Row[]) {
    if (!SAFE_NAME.test(name)) throw new Error("bad_table_name");
    db.exec(`CREATE TABLE IF NOT EXISTS ${quote(name)} (
      _key TEXT PRIMARY KEY, _season INTEGER, _game_type INTEGER,
      _headshot_url TEXT, _team_logo_url TEXT,
      _hash TEXT NOT NULL, _first_seen INTEGER NOT NULL, _updated_at INTEGER NOT NULL, _run_id INTEGER NOT NULL)`);
    const have = columnsOf(name);
    for (const row of sample) {
      for (const [k, v] of Object.entries(row)) {
        const col = safeColumn(k);
        if (have.has(col)) continue;
        const type = typeof v === "number" ? (Number.isInteger(v) ? "INTEGER" : "REAL") : "TEXT";
        db.exec(`ALTER TABLE ${quote(name)} ADD COLUMN ${quote(col)} ${type}`);
        have.add(col);
      }
    }
    const feedCols = [...have].filter((c) => !c.startsWith("_"));
    db.prepare(`INSERT INTO stats_tables (name, entity, report, level, columns, updated_at) VALUES (?, ?, ?, ?, ?, ?)
      ON CONFLICT(name) DO UPDATE SET columns = excluded.columns, updated_at = excluded.updated_at`)
      .run(name, entity, report, level, JSON.stringify(feedCols), now());
  }

  type Keyed = { key: string; season: number | null; gameType: number | null; headshot: string | null; logo: string | null; row: Row };

  /** Writes rows into a report table and counts the new and changed ones. */
  function upsertReport(name: string, entity: string, report: string, level: string, rows: Keyed[], runId: number): Counts {
    const counts: Counts = { rows: rows.length, new_rows: 0, changed_rows: 0, unchanged_rows: 0 };
    if (!rows.length) return counts;
    ensureTable(name, entity, report, level, rows.map((r) => r.row));
    const t = now();
    const prev = db.prepare(`SELECT _hash FROM ${quote(name)} WHERE _key = ?`);
    db.exec("BEGIN");
    try {
      for (const r of rows) {
        const hash = rowHash(r.row);
        const old = prev.get(r.key) as { _hash: string } | undefined;
        if (old?._hash === hash) {
          counts.unchanged_rows = (counts.unchanged_rows ?? 0) + 1;
          continue;
        }
        if (old) counts.changed_rows++;
        else counts.new_rows++;
        const cols = Object.keys(r.row).map(safeColumn);
        const meta = ["_key", "_season", "_game_type", "_headshot_url", "_team_logo_url", "_hash", "_updated_at", "_run_id"];
        const all = [...meta, "_first_seen", ...cols];
        const values = [r.key, r.season, r.gameType, r.headshot, r.logo, hash, t, runId, t, ...Object.values(r.row).map(sqlValue)];
        const updates = [...meta.slice(1), ...cols].map((c) => `${quote(c)} = excluded.${quote(c)}`).join(", ");
        db.prepare(`INSERT INTO ${quote(name)} (${all.map(quote).join(", ")}) VALUES (${all.map(() => "?").join(", ")})
          ON CONFLICT(_key) DO UPDATE SET ${updates}`).run(...values);
      }
      db.exec("COMMIT");
    } catch (e) {
      db.exec("ROLLBACK");
      throw e;
    }
    return counts;
  }

  /** Replaces one board (board, season, game type) and counts the new and changed rows. */
  function replaceBoard(board: string, season: number, gameType: number, rows: Omit<LeaderRow, "board" | "season" | "game_type">[], runId: number): Counts {
    const counts: Counts = { rows: rows.length, new_rows: 0, changed_rows: 0, unchanged_rows: 0 };
    const t = now();
    const old = new Map((db.prepare("SELECT player_id, _hash, _first_seen FROM leaders WHERE board = ? AND season = ? AND game_type = ?")
      .all(board, season, gameType) as { player_id: number; _hash: string; _first_seen: number }[]).map((r) => [r.player_id, r]));
    db.exec("BEGIN");
    try {
      db.prepare("DELETE FROM leaders WHERE board = ? AND season = ? AND game_type = ?").run(board, season, gameType);
      const ins = db.prepare(`INSERT INTO leaders (board, season, game_type, position, rank, player_id, first_name, last_name, full_name,
        position_code, sweater_number, team_id, team_abbrev, team_name, value, headshot_url, team_logo_url, _hash, _first_seen, _updated_at, _run_id)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`);
      for (const r of rows) {
        const hash = rowHash(r as unknown as Row);
        const before = old.get(r.player_id);
        if (!before) counts.new_rows++;
        else if (before._hash !== hash) counts.changed_rows++;
        else counts.unchanged_rows = (counts.unchanged_rows ?? 0) + 1;
        ins.run(board, season, gameType, r.position, r.rank, r.player_id, r.first_name, r.last_name, r.full_name, r.position_code,
          r.sweater_number, r.team_id, r.team_abbrev, r.team_name, r.value, r.headshot_url, r.team_logo_url, hash,
          before?._first_seen ?? t, t, runId);
      }
      db.exec("COMMIT");
    } catch (e) {
      db.exec("ROLLBACK");
      throw e;
    }
    return counts;
  }

  /** Deletes a season's rows of one table whose key is not in `keep`. */
  function pruneSeason(name: string, season: number, gameType: number, keep: string[]) {
    if (!SAFE_NAME.test(name)) throw new Error("bad_table_name");
    const keepSet = new Set(keep);
    const del = db.prepare(`DELETE FROM ${quote(name)} WHERE _key = ?`);
    for (const r of db.prepare(`SELECT _key FROM ${quote(name)} WHERE _season = ? AND _game_type = ?`).all(season, gameType) as { _key: string }[]) {
      if (!keepSet.has(r._key)) del.run(r._key);
    }
  }

  return {
    db,
    upsertReport,
    pruneSeason,
    replaceBoard,
    startRun(trigger: string, scope: string): number {
      return Number(db.prepare("INSERT INTO stats_runs (trigger, scope, started_at) VALUES (?, ?, ?)").run(trigger, scope, now()).lastInsertRowid);
    },
    item(runId: number, i: Omit<RunItem, "run_id">) {
      db.prepare(`INSERT OR REPLACE INTO stats_run_items (run_id, name, rows, expected, new_rows, changed_rows, unchanged_rows, pages, pages_unchanged, error)
        VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?)`)
        .run(runId, i.name, i.rows, i.expected, i.new_rows, i.changed_rows, i.unchanged_rows, i.pages, i.pages_unchanged, i.error);
    },
    finishRun(runId: number, requests: number, skipped: number, error: string | null): RunRow {
      const s = db.prepare(`SELECT COUNT(*) AS tables, COALESCE(SUM(rows),0) AS rows, COALESCE(SUM(new_rows),0) AS new_rows,
        COALESCE(SUM(changed_rows),0) AS changed_rows, COALESCE(SUM(unchanged_rows),0) AS unchanged_rows,
        COALESCE(SUM(error IS NOT NULL),0) AS failures FROM stats_run_items WHERE run_id = ?`)
        .get(runId) as { tables: number; rows: number; new_rows: number; changed_rows: number; unchanged_rows: number; failures: number };
      const status = error ? "failed" : s.failures ? "partial" : "ok";
      const t = now();
      db.prepare(`UPDATE stats_runs SET finished_at = ?, status = ?, requests = ?, requests_skipped = ?, tables = ?, rows = ?, new_rows = ?,
        changed_rows = ?, unchanged_rows = ?, failures = ?, error = ?, duration_ms = ? - started_at WHERE id = ?`)
        .run(t, status, requests, skipped, s.tables, s.rows, s.new_rows, s.changed_rows, s.unchanged_rows, s.failures, error, t, runId);
      return db.prepare("SELECT * FROM stats_runs WHERE id = ?").get(runId) as RunRow;
    },
    /** The endpoint manifest: every feed request the collector makes, with its last result. */
    endpoint(e: Omit<Endpoint, "updated_at">) {
      db.prepare(`INSERT INTO stats_endpoints (name, kind, url, pages, rows, status, ms, updated_at) VALUES (?, ?, ?, ?, ?, ?, ?, ?)
        ON CONFLICT(name) DO UPDATE SET kind = excluded.kind, url = excluded.url, pages = excluded.pages, rows = excluded.rows,
          status = excluded.status, ms = excluded.ms, updated_at = excluded.updated_at`)
        .run(e.name, e.kind, e.url, e.pages, e.rows, e.status, e.ms, now());
    },
    endpoints: () => db.prepare("SELECT * FROM stats_endpoints ORDER BY kind, name").all() as Endpoint[],
    /** The page cache: a hash of each page's rows, so a page that hasn't changed is not written again. */
    pageHash: (url: string) => (db.prepare("SELECT hash FROM stats_page_cache WHERE url = ?").get(url) as { hash: string } | undefined)?.hash,
    setPageHash: (url: string, hash: string, rows: number) =>
      void db.prepare("INSERT OR REPLACE INTO stats_page_cache (url, hash, rows, fetched_at) VALUES (?, ?, ?, ?)").run(url, hash, rows, now()),
    runs: (limit = 20) => db.prepare("SELECT * FROM stats_runs ORDER BY id DESC LIMIT ?").all(limit) as RunRow[],
    run: (id: number) => db.prepare("SELECT * FROM stats_runs WHERE id = ?").get(id) as RunRow | undefined,
    runItems: (id: number) => db.prepare("SELECT * FROM stats_run_items WHERE run_id = ? ORDER BY name").all(id) as RunItem[],
    tables(): TableInfo[] {
      const infos = db.prepare("SELECT * FROM stats_tables ORDER BY name").all() as (Omit<TableInfo, "columns" | "rows"> & { columns: string })[];
      return infos.map((t) => ({
        ...t, columns: JSON.parse(t.columns) as string[],
        rows: (db.prepare(`SELECT COUNT(*) AS n FROM ${quote(t.name)}`).get() as { n: number }).n,
      }));
    },
    table: (name: string) => db.prepare("SELECT * FROM stats_tables WHERE name = ?").get(name) as { name: string; columns: string } | undefined,
    /** Rows of one report table. `sort` must be one of its columns. */
    rowsOf(name: string, o: { limit?: number; offset?: number; sort?: string; dir?: "asc" | "desc" } = {}): Row[] {
      const info = db.prepare("SELECT columns FROM stats_tables WHERE name = ?").get(name) as { columns: string } | undefined;
      if (!info || !SAFE_NAME.test(name)) return [];
      const cols = new Set([...(JSON.parse(info.columns) as string[]), "_key", "_updated_at", "_season"]);
      const order = o.sort && cols.has(o.sort) ? `${quote(o.sort)} ${o.dir === "asc" ? "ASC" : "DESC"}, _key` : "_key";
      return db.prepare(`SELECT * FROM ${quote(name)} ORDER BY ${order} LIMIT ? OFFSET ?`)
        .all(Math.min(Math.max(o.limit ?? 50, 1), 1000), Math.max(o.offset ?? 0, 0)) as Row[];
    },
    leaders(board?: string, season?: number, gameType?: number): (LeaderRow & { _updated_at: number })[] {
      const where: string[] = [];
      const args: (string | number)[] = [];
      if (board) { where.push("board = ?"); args.push(board); }
      if (season) { where.push("season = ?"); args.push(season); }
      if (gameType) { where.push("game_type = ?"); args.push(gameType); }
      return db.prepare(`SELECT * FROM leaders ${where.length ? "WHERE " + where.join(" AND ") : ""} ORDER BY board, season DESC, game_type, position`)
        .all(...args) as (LeaderRow & { _updated_at: number })[];
    },
    getMeta: (k: string) => (db.prepare("SELECT value FROM stats_meta WHERE key = ?").get(k) as { value: string } | undefined)?.value,
    setMeta: (k: string, v: string) => void db.prepare("INSERT OR REPLACE INTO stats_meta (key, value) VALUES (?, ?)").run(k, v),
    games: {
      seen(g: { id: number; date: string; type: number; state: string; away: string; home: string }, final: boolean) {
        db.prepare(`INSERT INTO stats_games (game_id, date, game_type, state, seen_final_at, away, home) VALUES (?, ?, ?, ?, ?, ?, ?)
          ON CONFLICT(game_id) DO UPDATE SET state = excluded.state, away = excluded.away, home = excluded.home,
            seen_final_at = COALESCE(stats_games.seen_final_at, excluded.seen_final_at)`)
          .run(g.id, g.date, g.type, g.state, final ? now() : null, g.away, g.home);
      },
      due: (before: number, maxAttempts: number) =>
        db.prepare(`SELECT * FROM stats_games WHERE seen_final_at IS NOT NULL AND seen_final_at <= ? AND pulled_at IS NULL AND attempts < ?
          ORDER BY seen_final_at`).all(before, maxAttempts) as { game_id: number; date: string; game_type: number; away: string | null; home: string | null }[],
      pulled: (id: number, ok: boolean) =>
        void db.prepare(`UPDATE stats_games SET attempts = attempts + 1, pulled_at = CASE WHEN ? THEN ? ELSE pulled_at END WHERE game_id = ?`)
          .run(ok ? 1 : 0, now(), id),
    },
    /** Read-only SQL for the admin CLI (a separate read-only connection). */
    close: () => db.close(),
  };
}

export type StatsDb = ReturnType<typeof openStatsDb>;

/** A read-only connection for ad-hoc queries (`admin.ts stats-sql`). Writes fail. */
export function openStatsReadOnly(path: string) {
  return new DatabaseSync(path, { readOnly: true });
}
