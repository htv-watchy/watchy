// The stats commands of the admin CLI (`docker exec key node src/admin.ts stats-…`).
// docs/nhl-stats.md → Inspecting the data.

import { writeFileSync } from "node:fs";
import type { Config } from "../config.ts";
import { createLogger } from "../log.ts";
import { ALL_CATEGORIES } from "./catalog.ts";
import { openStatsReadOnly, type RunRow } from "./db.ts";
import { statsReport } from "./report.ts";
import { createStats } from "./service.ts";

export const STATS_USAGE = `
  stats-pull [--no-leaders] [--no-season] [--date YYYY-MM-DD | --game <id>]
                            Pull now (leader boards and season tables; game tables for a date or game)
  stats-pull --after-games YYYY-MM-DD [--only <gameId>]
                            Pull what the scheduler pulls after that date's games (or one game) go final
                            (boards, those games, and the season rows of the teams that played)
  stats-endpoints           The endpoint manifest: every feed request, its pages and rows
  stats-runs                The last 20 pulls
  stats-run <id>            One pull, per board and table: rows, feed total, new, changed, errors
  stats-tables              Every stats table with its row count
  stats-leaders [board]     The leader boards (e.g. leaders.skaters.points)
  stats-categories          The categories STATS_CATEGORIES can turn on and off, and which are on
  stats-sql "<SELECT …>"    A read-only SQL query on the stats database
  stats-report --out <file> Write an HTML page of every board and table (columns, rows, top 5)
`;

type Io = { out: (s: string) => void; err: (s: string) => void };

const tsv = (rows: Record<string, unknown>[]) => {
  if (!rows.length) return "(no rows)";
  const cols = Object.keys(rows[0]!);
  return [cols.join("\t"), ...rows.map((r) => cols.map((c) => String(r[c] ?? "")).join("\t"))].join("\n");
};
const summary = (r: RunRow) =>
  `Run #${r.id}: ${r.status} in ${Math.round((r.duration_ms ?? 0) / 1000)} s. ${r.requests} requests (${r.requests_skipped} skipped from cache), `
  + `${r.tables} boards/tables, ${r.rows} rows (${r.new_rows} new, ${r.changed_rows} changed, ${r.unchanged_rows} unchanged), `
  + `${r.failures} failures.${r.error ? ` Error: ${r.error}` : ""}`;
const when = (ms: number | null) => (ms ? new Date(ms).toISOString().replace(".000", "") : "");

export async function runStatsAdmin(argv: string[], config: Config, io: Io): Promise<number> {
  const [cmd, ...args] = argv;
  const flag = (n: string) => args.includes(n);
  const opt = (n: string) => { const i = args.indexOf(n); return i >= 0 ? args[i + 1] : undefined; };

  if (cmd === "stats-sql") {
    const sql = args.join(" ").trim();
    if (!/^\s*(select|with|pragma\s+table_info)\b/i.test(sql)) {
      io.err("Only SELECT (or WITH … SELECT) queries.");
      return 1;
    }
    const ro = openStatsReadOnly(config.statsDb);
    try {
      io.out(tsv(ro.prepare(sql).all() as Record<string, unknown>[]));
    } catch (e) {
      io.err(e instanceof Error ? e.message : "query failed");
      return 1;
    } finally {
      ro.close();
    }
    return 0;
  }

  const stats = createStats({ config, log: createLogger(config.htvSecret, (l) => io.err(l)) });
  try {
    switch (cmd) {
      case "stats-pull": {
        const after = opt("--after-games");
        if (after) {
          if (!/^\d{4}-\d{2}-\d{2}$/.test(after)) { io.err("--after-games takes YYYY-MM-DD."); return 1; }
          const only = Number(opt("--only"));
          const games = (await stats.collector.finishedGames(after)).filter((x) => !only || x.id === only);
          if (!games.length) { io.err(`No finished games on ${after}.`); return 1; }
          const run = await stats.collector.pull({ ...stats.collector.afterGames(games), trigger: "manual" });
          io.out(summary(run));
          return run.status === "failed" ? 1 : 0;
        }
        const date = opt("--date");
        const game = Number(opt("--game"));
        if (date && !/^\d{4}-\d{2}-\d{2}$/.test(date)) { io.err("--date takes YYYY-MM-DD."); return 1; }
        const run = await stats.collector.pull({
          trigger: "manual", leaders: !flag("--no-leaders"), season: !flag("--no-season"),
          games: game ? { gameIds: [game] } : date ? { from: date, to: date } : undefined,
        });
        io.out(summary(run));
        return run.status === "failed" ? 1 : 0;
      }
      case "stats-endpoints":
        io.out(tsv(stats.db.endpoints().map((e) => ({ ...e, updated_at: when(e.updated_at) }))));
        return 0;
      case "stats-runs":
        io.out(tsv(stats.db.runs(20).map((r) => ({ ...r, started_at: when(r.started_at), finished_at: when(r.finished_at) }))));
        return 0;
      case "stats-run": {
        const r = stats.db.run(Number(args[0]));
        if (!r) { io.err("No such run."); return 1; }
        io.out(tsv([{ ...r, started_at: when(r.started_at), finished_at: when(r.finished_at) }]));
        io.out("");
        io.out(tsv(stats.db.runItems(r.id)));
        return 0;
      }
      case "stats-tables":
        io.out(tsv(stats.db.tables().map((t) => ({ name: t.name, level: t.level, rows: t.rows, columns: t.columns.length, updated_at: when(t.updated_at) }))));
        return 0;
      case "stats-leaders":
        io.out(tsv(stats.db.leaders(args[0]).map((l) => ({
          board: l.board, season: l.season, rank: l.rank, player: l.full_name, team: l.team_abbrev, value: l.value, headshot: l.headshot_url,
        }))));
        return 0;
      case "stats-categories":
        io.out(`STATS_CATEGORIES=${stats.categories.spec}`);
        for (const c of ALL_CATEGORIES) io.out(`${stats.categories.enabled(c) ? "on " : "off"}  ${c}`);
        return 0;
      case "stats-report": {
        const out = opt("--out");
        if (!out) { io.err("Give --out <file.html>."); return 1; }
        writeFileSync(out, statsReport(stats.db));
        io.out(`Wrote ${out}`);
        return 0;
      }
      default:
        io.err(STATS_USAGE);
        return 1;
    }
  } finally {
    stats.db.close();
  }
}
