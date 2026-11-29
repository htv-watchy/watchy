// A readable HTML page of everything in the stats database: every leader board and every table,
// with its columns, row count and top 5 rows. `admin.ts stats-report --out <file>` writes it.

import { BOARDS } from "./catalog.ts";
import type { StatsDb } from "./db.ts";

const esc = (v: unknown) =>
  String(v ?? "").replace(/[&<>"']/g, (ch) => ({ "&": "&amp;", "<": "&lt;", ">": "&gt;", '"': "&quot;", "'": "&#39;" })[ch]!);

/** Which column a table's top 5 is sorted by: the first of these it has. */
const SORT_PREFERENCE = [
  "points", "wins", "goals", "pointPct", "saves", "hits", "timeOnIce", "totalFaceoffs", "penaltyMinutes", "ppTimeOnIce",
  "shTimeOnIce", "satTotal", "shootoutGoals", "shootoutWins", "penaltyShotsGoals", "penaltyShotsSaves", "goalsFor", "goalsAgainst",
  "gamesPlayed",
];
const NAME_COLS = ["skaterFullName", "goalieFullName", "teamFullName"];

const fmt = (v: unknown) => (typeof v === "number" && !Number.isInteger(v) ? Number(v.toFixed(3)) : v);

export function statsReport(db: StatsDb, o: { title?: string; runId?: number } = {}) {
  const run = o.runId ? db.run(o.runId) : db.runs(1)[0];
  const items = run ? db.runItems(run.id) : [];
  const leaders = db.leaders();
  const tables = db.tables();
  const css = `body{font:14px/1.45 system-ui,sans-serif;margin:24px;color:#111;background:#fafafa}h1{font-size:22px}h2{margin-top:36px;border-bottom:2px solid #ddd}
h3{margin:22px 0 4px;font-size:16px}code{background:#eee;padding:1px 4px;border-radius:3px}.meta{color:#555;font-size:13px}
.wrap{overflow-x:auto;max-width:100%;border:1px solid #ddd;background:#fff}table{border-collapse:collapse;font-size:12px}
th,td{padding:4px 8px;border-bottom:1px solid #eee;white-space:nowrap;text-align:left}th{background:#f2f2f2;position:sticky;top:0}
img.h{width:36px;height:36px;border-radius:50%;background:#e8e8e8;vertical-align:middle}img.l{width:24px;height:24px;vertical-align:middle}
.cols{font-size:12px;color:#333;columns:4;max-width:1100px}.bad{color:#b00020}.grid{display:grid;grid-template-columns:repeat(auto-fill,minmax(360px,1fr));gap:12px}
.card{background:#fff;border:1px solid #ddd;padding:8px 12px}`;
  const out: string[] = [];
  out.push(`<!DOCTYPE html><html lang="en"><head><meta charset="utf-8"><title>${esc(o.title ?? "Watchy NHL stats pull")}</title><style>${css}</style></head><body>`);
  out.push(`<h1>${esc(o.title ?? "Watchy NHL stats pull")}</h1>`);
  if (run) {
    out.push(`<p class="meta">Run #${run.id} (${esc(run.trigger)}: ${esc(run.scope)}), ${esc(new Date(run.started_at).toISOString())} to ${esc(run.finished_at ? new Date(run.finished_at).toISOString() : "…")}.
      Status <b>${esc(run.status)}</b>. ${run.requests} requests to the NHL feed, ${run.tables} boards and tables, ${run.rows} rows
      (${run.new_rows} new, ${run.changed_rows} changed), ${run.failures} failures.</p>`);
  }
  out.push(`<p class="meta">Source: the public feed behind nhl.com/stats (<code>api.nhle.com/stats/rest</code>). No NHL EDGE tracking data.
    To turn a board or table off, add its category with a minus to <code>STATS_CATEGORIES</code>, e.g. <code>leaders,skater,-skater.shootout</code>.
    Images: headshots <code>assets.nhle.com/mugs/nhl/&lt;season&gt;/&lt;team&gt;/&lt;playerId&gt;.png</code>, logos <code>assets.nhle.com/logos/nhl/svg/&lt;team&gt;_light.svg</code>.</p>`);

  // Contents
  out.push(`<h2>Contents</h2><p>${BOARDS.length} leader boards, ${tables.length} tables.</p><ul>`);
  out.push(`<li><a href="#leaders">Leader boards</a></li>`);
  for (const level of ["season", "game"]) {
    const ts = tables.filter((t) => t.level === level);
    if (ts.length) out.push(`<li><a href="#${level}">${level === "season" ? "Season tables" : "Game tables (one row per player or team per game)"}</a> (${ts.length})</li>`);
  }
  out.push(`</ul>`);

  // Leader boards
  out.push(`<h2 id="leaders">Leader boards</h2>
    <p class="meta">Table <code>leaders</code>. Columns: board, season, game_type, position, rank, player_id, first_name, last_name, full_name,
    position_code, sweater_number, team_id, team_abbrev, team_name, value, headshot_url, team_logo_url (plus _first_seen, _updated_at, _run_id).
    The first twelve are the boards on nhl.com/stats; +/- and goalie wins aren't on that page, so they come from the summary reports.</p><div class="grid">`);
  for (const b of BOARDS) {
    const rows = leaders.filter((l) => l.board === b.id);
    const item = items.find((i) => i.name === b.id);
    out.push(`<div class="card"><h3>${esc(b.title)}</h3><div class="meta">Category <code>${esc(b.id)}</code> · ${rows.length} rows${item?.error ? ` · <span class="bad">${esc(item.error)}</span>` : ""}</div>`);
    if (rows.length) {
      out.push(`<table><tr><th>Rank</th><th></th><th>Player</th><th>Team</th><th>${esc(b.attribute)}</th></tr>`);
      for (const r of rows.slice(0, 5)) {
        out.push(`<tr><td>${esc(r.rank)}</td><td>${r.headshot_url ? `<img class="h" loading="lazy" src="${esc(r.headshot_url)}" alt="">` : ""}</td>
          <td>${esc(r.full_name)} <span class="meta">#${esc(r.sweater_number ?? "")} ${esc(r.position_code)}</span></td>
          <td>${r.team_logo_url ? `<img class="l" loading="lazy" src="${esc(r.team_logo_url)}" alt=""> ` : ""}${esc(r.team_abbrev)}</td>
          <td><b>${esc(fmt(r.value))}</b></td></tr>`);
      }
      out.push(`</table>`);
    }
    out.push(`</div>`);
  }
  out.push(`</div>`);

  // Tables
  for (const level of ["season", "game"] as const) {
    const ts = tables.filter((t) => t.level === level);
    if (!ts.length) continue;
    out.push(`<h2 id="${level}">${level === "season" ? "Season tables" : "Game tables"}</h2>`);
    for (const t of ts) {
      const item = items.find((i) => i.name === t.name);
      const sort = SORT_PREFERENCE.find((c) => t.columns.includes(c));
      const top = db.rowsOf(t.name, { limit: 5, sort, dir: "desc" });
      const name = NAME_COLS.find((c) => t.columns.includes(c));
      const cols = t.columns.filter((c) => c !== name);
      out.push(`<h3 id="${esc(t.name)}">${esc(t.name)}</h3><div class="meta">Category <code>${esc(t.entity)}.${esc(t.report)}</code>${level === "game" ? " + <code>games</code>" : ""}
        · ${t.rows} rows${item?.expected != null ? ` (feed total ${item.expected}, ${item.pages} pages)` : ""} · ${t.columns.length} columns${sort ? ` · top 5 by <code>${esc(sort)}</code>` : ""}
        ${item?.error ? ` · <span class="bad">${esc(item.error)}</span>` : ""}</div>`);
      out.push(`<details><summary>Columns</summary><div class="cols">${t.columns.map((c) => esc(c)).join("<br>")}</div></details>`);
      out.push(`<div class="wrap"><table><tr><th></th>${name ? `<th>${esc(name)}</th>` : ""}${cols.map((c) => `<th>${esc(c)}</th>`).join("")}</tr>`);
      for (const r of top) {
        const img = r._headshot_url ? `<img class="h" loading="lazy" src="${esc(r._headshot_url)}" alt="">`
          : r._team_logo_url ? `<img class="l" loading="lazy" src="${esc(r._team_logo_url)}" alt="">` : "";
        out.push(`<tr><td>${img}</td>${name ? `<td><b>${esc(r[name])}</b></td>` : ""}${cols.map((c) => `<td>${esc(fmt(r[c]))}</td>`).join("")}</tr>`);
      }
      out.push(`</table></div>`);
    }
  }

  // Failures
  const failed = items.filter((i) => i.error);
  if (failed.length) {
    out.push(`<h2>Failures</h2><ul>${failed.map((i) => `<li><code>${esc(i.name)}</code>: ${esc(i.error)}</li>`).join("")}</ul>`);
  }
  out.push(`</body></html>`);
  return out.join("\n");
}
