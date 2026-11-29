import { test } from "node:test";
import assert from "node:assert/strict";
import { loadConfig } from "../src/config.ts";
import { silentLogger } from "../src/log.ts";
import { ALL_CATEGORIES, BOARDS, REPORTS, parseCategories } from "../src/stats/catalog.ts";
import { AFTER_FINAL_MS, createCollector, rankRows } from "../src/stats/collector.ts";
import { openStatsDb } from "../src/stats/db.ts";
import { USER_AGENT, createFeed, type Fetch } from "../src/stats/feed.ts";
import { statsReport } from "../src/stats/report.ts";
import { createStats } from "../src/stats/service.ts";
import { runStatsAdmin } from "../src/stats/admin.ts";
import { createStatsReader } from "../src/stats/read.ts";
import { setup, appDevice } from "./helpers.ts";

const SEASON = 20262027;

const leader = (id: number, last: string, tri: string, value: Record<string, number>) => ({
  ...value,
  player: { id, firstName: "P", lastName: last, fullName: `P ${last}`, positionCode: "C", sweaterNumber: 9 },
  team: { id: 22, fullName: "Edmonton Oilers", triCode: tri, logos: [{ background: "light", startSeason: 20222023, endSeason: SEASON, secureUrl: `https://assets.nhle.com/logos/nhl/svg/${tri}_light.svg` }] },
});

/** A fake NHL feed. `skaters` controls how many skater rows each skater report has. */
function fakeNhl(o: { skaters?: number; bump?: boolean; fail?: (url: string) => number | undefined; schedule?: unknown } = {}) {
  const calls: { url: string; ua: string | null }[] = [];
  const fetchFn: Fetch = async (url, init) => {
    calls.push({ url, ua: new Headers(init?.headers).get("user-agent") });
    const code = o.fail?.(url);
    if (code) return new Response("{}", { status: code });
    const ok = (b: unknown) => new Response(JSON.stringify(b), { headers: { "content-type": "application/json" } });
    const u = new URL(url);
    if (u.pathname.endsWith("/componentSeason")) return ok({ data: [{ seasonId: SEASON, gameTypeId: 2 }] });
    if (u.pathname.endsWith("/en/season")) return ok({ data: [{ id: SEASON, minimumRegularGamesForGoalieStatsLeaders: 8, minimumPlayoffMinutesForGoalieStatsLeaders: 30 }] });
    if (u.pathname.endsWith("/en/team")) return ok({ data: [{ id: 22, triCode: "EDM" }, { id: 10, triCode: "TOR" }] });
    if (u.pathname.startsWith("/v1/schedule/")) return ok(o.schedule ?? { gameWeek: [] });
    const m = /\/leaders\/(skaters|goalies)\/(\w+)/.exec(u.pathname);
    if (m) {
      const attr = m[2]!;
      const extra = o.bump ? 1 : 0;
      return ok({ data: [
        leader(8478402, "McDavid", "EDM", { [attr]: 62 + extra }),
        leader(8477934, "Draisaitl", "EDM", { [attr]: 50 }),
        leader(1, "Tied", "TOR", { [attr]: 35 }),
        leader(2, "Tied2", "TOR", { [attr]: 35 }),
      ], total: 4 });
    }
    const r = /\/en\/(skater|goalie|team)\/(\w+)$/.exec(u.pathname);
    if (r) {
      const entity = r[1]!;
      const isGame = u.searchParams.get("isGame") === "true";
      const start = Number(u.searchParams.get("start"));
      const limit = Number(u.searchParams.get("limit"));
      const total = entity === "skater" ? (o.skaters ?? 150) : entity === "goalie" ? 3 : 2;
      const rows = [];
      for (let i = start; i < Math.min(total, start + limit); i++) {
        const base = entity === "team" ? { teamId: i === 0 ? 22 : 10, teamFullName: i === 0 ? "Edmonton Oilers" : "Toronto Maple Leafs" }
          : { playerId: 8470000 + i, [entity === "skater" ? "skaterFullName" : "goalieFullName"]: `Player ${i}`, teamAbbrevs: i % 2 ? "TOR" : "NJD,EDM", positionCode: entity === "goalie" ? "G" : "C" };
        if (u.pathname.endsWith("/daysbetweengames")) { for (const daysRest of [0, 1, 2]) rows.push({ ...base, seasonId: SEASON, daysRest, wins: daysRest }); continue; }
        rows.push({ ...base, ...(isGame ? { gameId: 2026020411, gameDate: "2026-11-27" } : { seasonId: SEASON }),
          gamesPlayed: 20, points: 100 - i + (o.bump && i === 3 ? 1 : 0), wins: 10 - i, plusMinus: 5 - i, savePct: 0.915 });
      }
      return ok({ data: rows, total });
    }
    return new Response("{}", { status: 404 });
  };
  return { fetchFn, calls };
}

function harness(o: Parameters<typeof fakeNhl>[0] = {}, categories?: string) {
  let t = Date.parse("2026-11-29T06:00:00Z");
  const clock = { now: () => t, advance: (ms: number) => void (t += ms) };
  const nhl = fakeNhl(o);
  const db = openStatsDb(":memory:", clock.now);
  const feed = createFeed({ fetch: nhl.fetchFn, now: clock.now, sleep: async (ms) => clock.advance(ms), gapMs: 1500 });
  const collector = createCollector({ db, feed, log: silentLogger, categories: parseCategories(categories), now: clock.now });
  return { db, feed, collector, nhl, clock };
}

test("categories: everything by default, '-' turns items off, later items win", () => {
  const all = parseCategories(undefined);
  assert.equal(all.boards().length, BOARDS.length);
  assert.equal(all.reports().length, REPORTS.skater.length + REPORTS.goalie.length + REPORTS.team.length);
  assert.equal(all.games(), true);
  const some = parseCategories("leaders.skaters, leaders.goalies.gaa, skater, -skater.shootout, -games");
  assert.deepEqual(some.boards().map((b) => b.id), ["leaders.skaters.points", "leaders.skaters.goals", "leaders.skaters.assists", "leaders.skaters.plusminus", "leaders.goalies.gaa"]);
  assert.equal(some.reports().length, REPORTS.skater.length - 1);
  assert.ok(!some.reports().some((r) => r.report === "shootout"));
  assert.equal(some.games(), false);
  assert.equal(parseCategories("leaders,-leaders,leaders.rookies").boards().length, 3);
  assert.ok(ALL_CATEGORIES.includes("team.powerplay"));
});

test("the report list matches nhl.com/stats: 18 skater, 8 goalie and 24 team reports", () => {
  assert.equal(REPORTS.skater.length, 18);
  assert.equal(REPORTS.goalie.length, 8);
  assert.equal(REPORTS.team.length, 24);
  assert.equal(BOARDS.filter((b) => !b.report).length, 12);
});

test("ranks: ties share a position and show T, like nhl.com", () => {
  const r = rankRows([10, 9, 9, 7], (v) => v).map((x) => x.rank);
  assert.deepEqual(r, ["1", "T2", "T2", "4"]);
});

test("a pull fills the leader boards with the same queries nhl.com/stats makes", async () => {
  const h = harness({}, "leaders");
  const run = await h.collector.pull({ trigger: "manual", leaders: true });
  assert.equal(run.status, "ok");
  assert.equal(run.tables, BOARDS.length);
  const urls = h.nhl.calls.map((c) => decodeURIComponent(c.url));
  assert.ok(urls.includes("https://api.nhle.com/stats/rest/en/leaders/skaters/points?cayenneExp=season=20262027 and gameType=2"));
  assert.ok(urls.includes("https://api.nhle.com/stats/rest/en/leaders/goalies/gaa?cayenneExp=season=20262027 and gameType=2 and gamesPlayed >= 8"));
  assert.ok(urls.includes("https://api.nhle.com/stats/rest/en/leaders/skaters/assists?cayenneExp=season=20262027 and gameType=2 and player.positionCode = 'D'"));
  assert.ok(urls.includes("https://api.nhle.com/stats/rest/en/leaders/skaters/goals?cayenneExp=season=20262027 and gameType=2 and isRookie = 'Y'"));
  assert.ok(h.nhl.calls.every((c) => c.ua === USER_AGENT));

  const pts = h.db.leaders("leaders.skaters.points");
  assert.equal(pts.length, 4);
  assert.equal(pts[0]!.full_name, "P McDavid");
  assert.equal(pts[0]!.value, 62);
  assert.equal(pts[0]!.headshot_url, "https://assets.nhle.com/mugs/nhl/20262027/EDM/8478402.png");
  assert.equal(pts[0]!.team_logo_url, "https://assets.nhle.com/logos/nhl/svg/EDM_light.svg");
  assert.deepEqual(pts.map((p) => p.rank), ["1", "2", "T3", "T3"]);

  // +/- and goalie wins come from the summary reports, sorted by that field.
  const pm = h.db.leaders("leaders.skaters.plusminus");
  assert.equal(pm[0]!.value, 5);
  assert.equal(pm[0]!.team_abbrev, "NJD,EDM");
  assert.equal(pm[0]!.headshot_url, "https://assets.nhle.com/mugs/nhl/20262027/EDM/8470000.png");
  assert.ok(urls.some((u) => u.includes("/goalie/summary?") && u.includes('"property":"wins","direction":"DESC"')));

  // Requests are spaced out: one at a time, at least the gap apart.
  assert.ok(run.finished_at! - run.started_at >= (h.nhl.calls.length - 1) * 1500);
});

test("report tables page through the feed, keep every field, and count new and changed rows", async () => {
  const h = harness({ skaters: 150 }, "skater.summary,skater.bios,team.summary,games");
  const run = await h.collector.pull({ trigger: "manual", season: true, games: { from: "2026-11-27", to: "2026-11-27" } });
  assert.equal(run.status, "ok");
  const items = h.db.runItems(run.id);
  const sum = items.find((i) => i.name === "skater_summary_season")!;
  assert.equal(sum.rows, 150);
  assert.equal(sum.expected, 150);
  assert.equal(sum.pages, 2);
  assert.equal(sum.new_rows, 150);
  // Bios have no per-game table.
  assert.ok(items.some((i) => i.name === "skater_summary_game"));
  assert.ok(!items.some((i) => i.name === "skater_bios_game"));

  const rows = h.db.rowsOf("skater_summary_season", { sort: "points", dir: "desc", limit: 2 });
  assert.equal(rows[0]!.skaterFullName, "Player 0");
  assert.equal(rows[0]!._key, `8470000:${SEASON}:2`);
  assert.equal(rows[0]!._headshot_url, "https://assets.nhle.com/mugs/nhl/20262027/EDM/8470000.png");
  const team = h.db.rowsOf("team_summary_season", { sort: "points" });
  assert.equal(team.find((r) => r.teamId === 22)!._team_logo_url, "https://assets.nhle.com/logos/nhl/svg/EDM_light.svg");
  const game = h.db.rowsOf("skater_summary_game", { limit: 1 });
  assert.equal(game[0]!._key, "8470000:2026020411");

  // A second pull with one changed row.
  const h2 = { ...h };
  const again = await createCollector({
    db: h.db, log: silentLogger, categories: parseCategories("skater.summary"), now: h.clock.now,
    feed: createFeed({ fetch: fakeNhl({ skaters: 151, bump: true }).fetchFn, now: h2.clock.now, sleep: async (ms) => h2.clock.advance(ms) }),
  }).pull({ trigger: "manual", season: true });
  const item = h.db.runItems(again.id).find((i) => i.name === "skater_summary_season")!;
  assert.equal(item.rows, 151);
  assert.equal(item.new_rows, 1);
  assert.equal(item.changed_rows, 1);
  assert.equal(again.new_rows, 1);
  assert.equal(again.changed_rows, 1);
});

test("the feed backs off on 429 and 5xx, and a dead feed fails the run fast", async () => {
  let n = 0;
  const h = harness({ fail: (u) => (u.includes("/leaders/skaters/points") && n++ < 2 ? 429 : undefined) }, "leaders.skaters.points");
  const run = await h.collector.pull({ trigger: "manual", leaders: true });
  assert.equal(run.status, "ok");
  assert.equal(h.db.leaders("leaders.skaters.points").length, 4);

  const dead = harness({ fail: (u) => (u.includes("/leaders/") ? 503 : undefined) }, "leaders");
  const r = await dead.collector.pull({ trigger: "manual", leaders: true });
  assert.equal(r.status, "partial");
  const items = dead.db.runItems(r.id);
  assert.equal(items.filter((i) => i.error?.startsWith("status_503")).length, 3);
  assert.ok(items.filter((i) => i.error === "skipped: feed failing").length >= 8);
  // 3 boards × 4 tries, nothing more.
  assert.equal(dead.nhl.calls.filter((c) => c.url.includes("/leaders/")).length, 12);

  const down = harness({ fail: () => 500 });
  const f = await down.collector.pull({ trigger: "manual", leaders: true });
  assert.equal(f.status, "failed");
  assert.equal(f.error, "status_500");
});

test("the scheduler pulls the games that went final in one run (only the teams that played), then a nightly", async () => {
  const start = Date.parse("2026-11-29T00:00:00Z");
  const game = (id: number, away: string, home: string) => ({
    id, gameType: 2, gameDate: "2026-11-28", startTimeUTC: new Date(start).toISOString(), gameState: "OFF",
    awayTeam: { abbrev: away }, homeTeam: { abbrev: home },
  });
  const schedule = { gameWeek: [{ date: "2026-11-28", games: [game(2026020427, "EDM", "SEA"), game(2026020428, "TOR", "MTL")] }] };
  const h = harness({ schedule }, "leaders.skaters.points,skater.summary,skater.bios,games");
  await h.collector.tick({ nightlyHourUtc: 10 });
  assert.equal(h.db.runs().length, 0);
  h.clock.advance(AFTER_FINAL_MS);
  const before = h.nhl.calls.length;
  await h.collector.tick({ nightlyHourUtc: 10 });
  const runs = h.db.runs();
  assert.equal(runs.length, 1);
  assert.equal(runs[0]!.trigger, "after_final");
  assert.equal(runs[0]!.scope, "leaders, season (EDM SEA TOR MTL), games 2026020427 2026020428");
  const urls = h.nhl.calls.slice(before).map((c) => decodeURIComponent(c.url));
  assert.ok(urls.some((u) => u.includes("/skater/summary?") && u.includes("isGame=false") && u.includes("teamId in (22,10)")));
  assert.ok(urls.some((u) => u.includes("/skater/summary?") && u.includes("isGame=true") && u.includes("gameId in (2026020427,2026020428)")));
  assert.ok(!urls.some((u) => u.includes("/skater/bios")), "bios wait for the nightly");
  await h.collector.tick({ nightlyHourUtc: 10 });
  assert.equal(h.db.runs().length, 1);
  h.clock.advance(4 * 3600 * 1000); // 10:20 UTC
  await h.collector.tick({ nightlyHourUtc: 10 });
  assert.equal(h.db.runs()[0]!.trigger, "nightly");
  assert.equal(h.db.runs()[0]!.scope, "leaders, season, games 2026-11-28..2026-11-28");
  await h.collector.tick({ nightlyHourUtc: 10 });
  assert.equal(h.db.runs().length, 2);
});

test("a second pull reuses the season and team lookups and writes nothing when the pages are the same", async () => {
  const h = harness({ skaters: 150 }, "leaders.skaters,skater.summary,team.summary");
  const first = await h.collector.pull({ trigger: "manual", leaders: true, season: true });
  assert.equal(first.requests_skipped, 0);
  assert.ok(first.new_rows > 0);
  const n = h.nhl.calls.length;
  const second = await h.collector.pull({ trigger: "manual", leaders: true, season: true });
  assert.equal(second.status, "ok");
  assert.equal(second.requests_skipped, 3); // componentSeason, season, team
  assert.equal(second.requests, h.nhl.calls.length - n);
  assert.equal(second.requests, first.requests - 3);
  assert.equal(second.new_rows, 0);
  assert.equal(second.changed_rows, 0);
  assert.equal(second.unchanged_rows, second.rows);
  const item = h.db.runItems(second.id).find((i) => i.name === "skater_summary_season")!;
  assert.equal(item.pages_unchanged, 2);
  assert.ok(second.duration_ms !== null && second.duration_ms >= 0);
  // The manifest lists every request the collector makes.
  const names = h.db.endpoints().map((e) => e.name);
  for (const x of ["discovery.component_season", "discovery.teams", "leaders.skaters.points", "skater_summary_season", "team_summary_season"]) assert.ok(names.includes(x), x);
  assert.equal(h.db.endpoints().find((e) => e.name === "skater_summary_season")!.pages, 2);
  // After 12 hours the lookups are fetched again.
  h.clock.advance(13 * 3600 * 1000);
  assert.equal((await h.collector.pull({ trigger: "manual", leaders: true })).requests_skipped, 0);
});

test("the scheduler is off unless STATS_SCHEDULE=on", () => {
  assert.equal(loadConfig({}).statsSchedule, false);
  assert.equal(loadConfig({ STATS_SCHEDULE: "on" }).statsSchedule, true);
  assert.equal(loadConfig({}).statsDb, "/data/stats.db");
  const lines: string[] = [];
  const s = createStats({ config: loadConfig({ STATS_DB: ":memory:" }), log: (e) => void lines.push(e) });
  s.start()();
  assert.deepEqual(lines, ["stats.schedule_off"]);
});

test("admin endpoints: only the admin account sees the stats", async () => {
  const s = setup();
  s.addUser("alice", "correct horse battery");
  s.addUser("bob", "correct horse battery");
  const login = async (u: string) =>
    ((await (await s.req("POST", "/api/password", { body: { username: u, password: "correct horse battery", device: appDevice } })).json()) as { token: string }).token;
  s.store.setAdmin(s.store.userByName("alice")!.id, true);
  const a = await login("alice");
  const b = await login("bob");
  assert.equal((await s.req("GET", "/api/admin/stats")).status, 401);
  assert.equal((await s.req("GET", "/api/admin/stats", { token: b })).status, 403);
  const res = await s.req("GET", "/api/admin/stats", { token: a });
  assert.equal(res.status, 200);
  const body = (await res.json()) as { schedule: string; runs: unknown[]; tables: unknown[] };
  assert.equal(body.schedule, "off");
  assert.deepEqual(body.runs, []);
  assert.equal((await s.req("GET", "/api/admin/stats/tables/nope", { token: a })).status, 404);
  assert.equal((await s.req("GET", "/api/admin/stats/tables/users;drop", { token: a })).status, 404);
  assert.equal((await s.req("GET", "/api/admin/stats/runs/1", { token: a })).status, 404);
});

test("the HTML report lists every board and table with top rows and images", async () => {
  const h = harness({ skaters: 12 }, "leaders,skater.summary,team.summary");
  await h.collector.pull({ trigger: "manual", leaders: true, season: true });
  const html = statsReport(h.db);
  assert.match(html, /Skaters: Points/);
  assert.match(html, /Rookies: Assists/);
  assert.match(html, /skater_summary_season/);
  assert.match(html, /team_summary_season/);
  assert.match(html, /mugs\/nhl\/20262027\/EDM\/8478402\.png/);
  assert.ok(!html.includes("<script"));
});

test("stats-sql is read-only", async () => {
  const out: string[] = [];
  const errs: string[] = [];
  const io = { out: (s: string) => void out.push(s), err: (s: string) => void errs.push(s) };
  assert.equal(await runStatsAdmin(["stats-sql", "DELETE FROM leaders"], loadConfig({ STATS_DB: ":memory:" }), io), 1);
  assert.match(errs[0]!, /Only SELECT/);
});

test("reports with several rows per team keep them all (days between games), and duplicate keys fail the table", async () => {
  const h = harness({}, "team.daysbetweengames,team.summary");
  const run = await h.collector.pull({ trigger: "manual", season: true });
  const item = h.db.runItems(run.id).find((i) => i.name === "team_daysbetweengames_season")!;
  assert.equal(item.rows, 6);
  assert.equal(item.new_rows, 6);
  assert.equal(item.changed_rows, 0);
  assert.equal(item.error, null);
  assert.ok(h.db.rowsOf("team_daysbetweengames_season").some((r) => r._key === `22:${SEASON}:2:1`));
  // Pages are sorted by team and days rest, so rows can't shift between pages.
  assert.ok(h.nhl.calls.some((c) => c.url.includes("/team/daysbetweengames?") &&
    decodeURIComponent(c.url).includes('[{"property":"teamId","direction":"ASC"},{"property":"daysRest","direction":"ASC"}]')));
  // A row stored under the old key (no days-rest part) is removed on the next pull.
  h.db.db.exec("DELETE FROM stats_page_cache"); // as right after the upgrade: no page hashes yet
  h.db.db.prepare(`INSERT INTO team_daysbetweengames_season (_key, _season, _game_type, _hash, _first_seen, _updated_at, _run_id) VALUES (?, ?, 2, 'x', 0, 0, 0)`).run(`22:${SEASON}:2`, SEASON);
  await h.collector.pull({ trigger: "manual", season: true });
  assert.equal(h.db.rowsOf("team_daysbetweengames_season", { limit: 100 }).length, 6);
});

test("client API: leader boards, a team's ranks and the full table come from the stored pull", async () => {
  const h = harness({ skaters: 12 }, "leaders,skater.summary,goalie.summary");
  await h.collector.pull({ trigger: "manual", leaders: true, season: true });
  const read = createStatsReader(h.db);

  const lead = read.leaders();
  assert.equal(lead.season, SEASON);
  assert.equal(lead.game_type, 2);
  assert.deepEqual(lead.boards.map((b) => b.id).slice(0, 5), ["leaders.skaters.points", "leaders.skaters.goals", "leaders.skaters.assists", "leaders.skaters.plusminus", "leaders.defense.points"]);
  const pts = lead.boards[0]!;
  assert.equal(pts.label, "Points");
  assert.equal(pts.abbrev, "PTS");
  assert.equal(pts.entries[0]!.last_name, "McDavid");
  assert.equal(pts.entries[0]!.first_name, "P");
  assert.equal(pts.entries[0]!.headshot_url, "https://assets.nhle.com/mugs/nhl/20262027/EDM/8478402.png");
  assert.deepEqual(pts.entries.map((e) => e.rank), ["1", "2", "T3", "T3"]);
  // Boards built from the summary report fill first names from the season table.
  const pm = lead.boards.find((b) => b.id === "leaders.skaters.plusminus")!;
  assert.equal(pm.entries[0]!.full_name, "Player 0");
  assert.equal(pm.entries[0]!.team_abbrev, "EDM");

  // In the top 10: the board's own rank. TOR's "Tied" is T3 on the stored board.
  assert.equal(read.team("TOR").boards.find((b) => b.id === "leaders.skaters.points")!.entry!.rank, "T3");
  // Not on the stored board: ranked from the season table, ties shared (99 points, like Player 1).
  h.db.upsertReport("skater_summary_season", "skater", "summary", "season", [{ key: `999:${SEASON}:2`, season: SEASON, gameType: 2, headshot: null, logo: null,
    row: { playerId: 999, skaterFullName: "Sea Guy", lastName: "Guy", teamAbbrevs: "SEA", positionCode: "C", points: 99, gamesPlayed: 20 } }], 1);
  const sea = read.team("SEA").boards.find((b) => b.id === "leaders.skaters.points")!.entry!;
  assert.equal(sea.player_id, 999);
  assert.equal(sea.rank, "T2");
  assert.equal(sea.first_name, "Sea");
  assert.equal(sea.headshot_url, "https://assets.nhle.com/mugs/nhl/20262027/SEA/999.png");
  const edm = read.team("EDM");
  assert.equal(edm.boards.find((b) => b.id === "leaders.skaters.points")!.entry!.last_name, "McDavid");
  // Goalies below the games minimum aren't ranked on rate boards; the fake goalies have 20 GP (minimum 8).
  assert.ok(edm.boards.find((b) => b.id === "leaders.goalies.savepct")!.entry);
  assert.equal(read.team("SJS").boards.find((b) => b.id === "leaders.skaters.points")!.entry, null);

  const t = read.table({ entity: "skater" });
  assert.equal(t.sort, "pts");
  assert.equal(t.dir, "desc");
  assert.equal(t.total, 13);
  assert.equal(t.rows[0]!.stats.pts, 100);
  assert.equal(t.rows[0]!.rank, "1");
  assert.equal(t.rows[0]!.team_abbrev, "EDM");
  assert.equal(t.rookies_available, true);
  const asc = read.table({ entity: "skater", sort: "pm", dir: "asc", team: "TOR", limit: 2 });
  assert.equal(asc.total, 6);
  assert.equal(asc.rows.length, 2);
  assert.equal(asc.rows[0]!.stats.pm, -6);
  assert.equal(read.table({ entity: "skater", q: "player 1" }).total, 3); // 1, 10, 11
  assert.equal(read.table({ entity: "skater", position: "D" }).total, 0);
  assert.equal(read.table({ entity: "goalie" }).sort, "w");
  assert.equal(read.table({ entity: "goalie", sort: "gaa" }).dir, "asc");
});

test("client API: any signed-in device can read /api/stats, signed-out callers get 401", async () => {
  const s = setup();
  s.addUser("bob", "correct horse battery");
  const token = ((await (await s.req("POST", "/api/password", { body: { username: "bob", password: "correct horse battery", device: appDevice } })).json()) as { token: string }).token;
  for (const path of ["/api/stats/leaders", "/api/stats/team/EDM", "/api/stats/table?entity=skater"]) {
    assert.equal((await s.req("GET", path)).status, 401, path);
    assert.equal((await s.req("GET", path, { token })).status, 200, path);
  }
  assert.equal((await s.req("GET", "/api/stats/team/edmonton", { token })).status, 400);
  assert.equal((await s.req("GET", "/api/stats/table?entity=team", { token })).status, 400);
  const empty = (await (await s.req("GET", "/api/stats/leaders", { token })).json()) as { boards: unknown[] };
  assert.deepEqual(empty.boards, []);
});
