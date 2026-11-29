import { test } from "node:test";
import assert from "node:assert/strict";
import { DatabaseSync } from "node:sqlite";
import Anthropic from "@anthropic-ai/sdk";
import { milestonesFor, parseSeries, parseStandings, buildFacts, teamNotes, playerNotes, matchupLine, type Fetch } from "../src/previews/nhl.ts";
import { createPreviews, matchGame, playlistGames, RECHECK_MS } from "../src/previews/service.ts";
import { checkLine, createWriter, factsText, namesSupported, numbersSupported, type Lines, type Writer } from "../src/previews/writer.ts";
import { setup, appDevice } from "./helpers.ts";

const T0 = Date.parse("2026-11-28T20:00:00Z");
const START = Date.parse("2026-11-29T03:00:00Z");

const standing = (abbrev: string, name: string, o: Record<string, unknown> = {}) => ({
  teamAbbrev: { default: abbrev }, teamName: { default: name },
  wins: 14, losses: 10, otLosses: 4, points: 32, gamesPlayed: 28, divisionName: "Pacific", divisionSequence: 3, conferenceSequence: 6,
  streakCode: "L", streakCount: 2, l10Wins: 5, l10Losses: 4, l10OtLosses: 1,
  homeWins: 8, homeLosses: 4, homeOtLosses: 2, roadWins: 6, roadLosses: 6, roadOtLosses: 2, ...o,
});

const fixtures = (o: { standings?: unknown[]; streak?: number; quiet?: boolean } = {}) => {
  const playlist = [
    "#EXTM3U",
    '#EXTINF:-1 tvg-id="htv-1" tvg-name="EDM @ SEA · Home" tvg-chno="1",EDM @ SEA · Home',
    "https://tv.example/s3cr3t-stream-path/ch_1/index.m3u8",
    '#EXTINF:-1 tvg-id="htv-2" tvg-name="EDM @ SEA · Away" tvg-chno="2",EDM @ SEA · Away',
    "https://tv.example/s3cr3t-stream-path/ch_2/index.m3u8",
  ].join("\n");
  const schedule = { gameWeek: [{ date: "2026-11-28", games: [{
    id: 2026020427, gameType: 2, gameDate: "2026-11-28", startTimeUTC: new Date(START).toISOString(), gameState: "FUT",
    venue: { default: "Climate Pledge Arena" },
    awayTeam: { abbrev: "EDM", placeName: { default: "Edmonton" }, commonName: { default: "Oilers" } },
    homeTeam: { abbrev: "SEA", placeName: { default: "Seattle" }, commonName: { default: "Kraken" } },
  }] }] };
  const standings = { standings: o.standings ?? [
    standing("EDM", "Edmonton Oilers", { streakCount: o.streak ?? 2 }),
    standing("SEA", "Seattle Kraken", { wins: 12, losses: 12, streakCode: "W", streakCount: 1 }),
  ] };
  const rail = { seasonSeries: [
    { id: 1, gameDate: "2026-10-03", gameState: "OFF", awayTeam: { abbrev: "SEA", score: 1 }, homeTeam: { abbrev: "EDM", score: 3 }, gameOutcome: { lastPeriodType: "REG" } },
    { id: 2, gameDate: "2026-11-27", gameState: "OFF", awayTeam: { abbrev: "SEA", score: 4 }, homeTeam: { abbrev: "EDM", score: 2 }, gameOutcome: { lastPeriodType: "REG" } },
    { id: 3, gameDate: "2026-11-28", gameState: "FUT", awayTeam: { abbrev: "EDM" }, homeTeam: { abbrev: "SEA" } },
  ], last10Record: {
    awayTeam: { pastGameResults: ["L", "L", "SOL", "L", "L", "W", "W", "W", "OTW", "W"].map((gameResult) => ({ gameResult })) },
    homeTeam: { pastGameResults: ["W", "L", "W", "L", "W", "L", "L", "L", "OTW", "L"].map((gameResult) => ({ gameResult })) },
  } };
  const landing = { venue: { default: "Climate Pledge Arena" }, venueLocation: { default: "Seattle" } };
  const rosters: Record<string, unknown> = { EDM: { forwards: [{ id: 97 }] }, SEA: { goalies: [{ id: 31 }] } };
  const players: Record<number, unknown> = {
    97: { playerId: 97, isActive: true, position: "C", firstName: { default: "Connor" }, lastName: { default: "McDavid" },
      careerTotals: { regularSeason: { gamesPlayed: 822, goals: 424, assists: 856, points: o.quiet ? 1250 : 1298 } },
      last5Games: (o.quiet ? [1, 0, 2, 1, 0] : [1, 1, 2, 1, 0]).map((points) => ({ gameDate: "2026-11-27", points, goals: 0, teamAbbrev: "EDM" })) },
    31: { playerId: 31, isActive: true, position: "G", firstName: { default: "Joey" }, lastName: { default: "Daccord" },
      careerTotals: { regularSeason: { gamesPlayed: o.quiet ? 150 : 199, wins: 90, shutouts: o.quiet ? 5 : 9 } } },
  };
  const calls: string[] = [];
  const fetchFn: Fetch = async (url) => {
    calls.push(url);
    const ok = (b: unknown) => new Response(typeof b === "string" ? b : JSON.stringify(b));
    if (url.endsWith("/playlist.m3u")) return ok(playlist);
    if (url.endsWith("/v1/schedule/now")) return ok(schedule);
    if (url.endsWith("/v1/standings/now")) return ok(standings);
    if (url.includes("/right-rail")) return ok(rail);
    if (url.includes("/landing") && url.includes("/gamecenter/")) return ok(landing);
    const r = /\/v1\/roster\/(\w+)\/current$/.exec(url);
    if (r) return ok(rosters[r[1]!] ?? {});
    const p = /\/v1\/player\/(\d+)\/landing$/.exec(url);
    if (p) return ok(players[Number(p[1])] ?? {});
    return new Response("nope", { status: 404 });
  };
  return { fetchFn, calls, standings };
};

const L = (team_streaks: string | null, player_notes: string | null = null): Lines => ({ team_streaks, player_notes });
const okWriter = (lines: Lines[]) => {
  const seen: string[] = [];
  const w: Writer = async (f) => {
    seen.push(factsText(f));
    return { ok: true, checked: true, lines: lines[Math.min(seen.length - 1, lines.length - 1)]!, usage: [{ model: "claude-haiku-5-5", input_tokens: 1000, output_tokens: 200 }] };
  };
  return { w, seen };
};

const make = (writer: Writer | undefined, fx = fixtures()) => {
  let t = T0;
  const lines: string[] = [];
  const db = new DatabaseSync(":memory:");
  const p = createPreviews({
    db, writer, fetch: fx.fetchFn, now: () => t, playlistUrl: "https://tv.example/s3cr3t-stream-path/playlist.m3u",
    log: (event, fields = {}) => void lines.push(JSON.stringify({ event, ...fields })),
  });
  return { p, lines, db, advance: (ms: number) => void (t += ms), fx };
};

test("playlist titles give the stream pairs once each", () => {
  assert.deepEqual(playlistGames('#EXTINF:-1 tvg-name="TOR @ MTL · French",x\n#EXTINF:-1 tvg-name="TOR @ MTL · Home",x\n#EXTINF:-1 tvg-name="NHL Network",x'), [{ away: "TOR", home: "MTL" }]);
});

test("a pair matches the next unfinished game, either way round", () => {
  const g = (id: number, away: string, home: string, start: number, state = "FUT") => ({ id, type: 2, date: "", start, state, away, home });
  const s = [g(1, "TOR", "MTL", T0 - 3600_000, "OFF"), g(2, "TOR", "MTL", T0 + 3600_000), g(3, "BOS", "NYR", T0)];
  assert.equal(matchGame({ away: "TOR", home: "MTL" }, s, T0)?.id, 2);
  assert.equal(matchGame({ away: "NYR", home: "BOS" }, s, T0)?.id, 3);
  assert.equal(matchGame({ away: "CHI", home: "DAL" }, s, T0), undefined);
});

test("milestones: round numbers within reach only", () => {
  const p = (c: Record<string, number>, position = "C") => ({ playerId: 1, position, firstName: { default: "A" }, lastName: { default: "B" }, careerTotals: { regularSeason: c } });
  assert.deepEqual(milestonesFor(p({ gamesPlayed: 499, goals: 10, assists: 20, points: 30 }), "TOR").map((m) => [m.stat, m.target]), [["games", 500]]);
  assert.deepEqual(milestonesFor(p({ gamesPlayed: 10, goals: 198, assists: 297, points: 499 }), "TOR").map((m) => [m.stat, m.target, m.needed]),
    [["points", 500, 1], ["goals", 200, 2], ["assists", 300, 3]]);
  assert.deepEqual(milestonesFor(p({ gamesPlayed: 10, goals: 46, points: 96 }), "TOR"), []); // under the minimums
  assert.deepEqual(milestonesFor(p({ gamesPlayed: 50, wins: 149, shutouts: 19 }, "G"), "TOR").map((m) => m.stat), ["wins", "shutouts"]);
});

test("series is counted from the scores", () => {
  const s = parseSeries({ seasonSeries: [
    { id: 1, gameDate: "2026-10-01", gameState: "OFF", awayTeam: { abbrev: "A", score: 2 }, homeTeam: { abbrev: "B", score: 3 }, gameOutcome: { lastPeriodType: "OT" } },
  ] }, "B", "A");
  assert.deepEqual(s, { played: 1, awayWins: 1, homeWins: 0, last: { date: "2026-10-01", winner: "B", score: "3-2", ending: "OT" } });
});

test("team streaks: only notable ones", () => {
  const t = (code: string, count: number, last10 = "5-4-1") => ({ name: "Oilers", streak: { type: code, count }, last10 }) as never;
  assert.deepEqual(teamNotes(t("W", 2), ["W", "W", "L"]), []);
  assert.deepEqual(teamNotes(t("W", 4), ["W", "W", "W", "W", "L"]), ["Oilers have won 4 straight games"]);
  assert.deepEqual(teamNotes(t("L", 3), ["L", "L", "L", "W"]), ["Oilers have lost 3 straight games in regulation"]);
  assert.deepEqual(teamNotes(t("OT", 1), ["OTL", "W", "W", "OTW", "SOL", "L"]), ["Oilers have earned a point in 5 straight games"]);
  assert.deepEqual(teamNotes(t("L", 1), ["L", "OTL", "SOL", "L", "W"]), ["Oilers are winless in 4 straight games"]);
  assert.deepEqual(teamNotes(t("W", 1, "8-1-1"), Array(10).fill("W").map((r, i) => (i ? r : "W"))).at(-1), "Oilers are 8-1-1 in their last 10 games");
});

test("player notes: milestones and scoring streaks", () => {
  const p = (last: number[], goals: number[] = []) => ({ playerId: 1, position: "C", firstName: { default: "A" }, lastName: { default: "B" },
    careerTotals: { regularSeason: { gamesPlayed: 10, goals: 1, assists: 1, points: 2 } },
    last5Games: last.map((points, i) => ({ gameDate: "", points, goals: goals[i] ?? 0 })) });
  assert.deepEqual(playerNotes(p([1, 1, 1, 0, 1]), "TOR"), []);
  assert.deepEqual(playerNotes(p([1, 1, 1, 1, 1]), "TOR").map((n) => n.text), ["A B (TOR) has a point in each of his last 5 games"]);
  assert.deepEqual(playerNotes(p([1, 1, 1, 1, 0], [1, 1, 1]), "TOR").map((n) => n.text), ["A B (TOR) has scored a goal in 3 straight games"]);
});

test("writer checks: numbers and names must come from the facts", () => {
  const facts = "Game: Edmonton Oilers at Seattle Kraken\n- Edmonton Oilers have lost 2 straight\n- Connor McDavid (EDM) has 1298 career points, 2 away from 1300";
  assert.ok(numbersSupported("Oilers lost 2 straight", facts));
  assert.ok(!numbersSupported("McDavid has 1301 points", facts));
  assert.ok(namesSupported("The Oilers have dropped 2 straight. McDavid sits 2 away from 1300 points.", facts));
  assert.ok(!namesSupported("The Oilers are without Draisaitl tonight.", facts));
  assert.equal(checkLine("**Bold** line", facts, 200), undefined);
  assert.equal(checkLine("  Connor McDavid is 2 points away from 1300.  ", facts, 200), "Connor McDavid is 2 points away from 1300.");
});

test("first sight: three lines from the facts; the feed serves them", async () => {
  const { w, seen } = okWriter([L("The Oilers have lost 2 straight.", "Connor McDavid is 2 away from 1300 career points.")]);
  const { p, lines } = make(w);
  await p.sweep();
  assert.equal(seen.length, 1);
  assert.match(seen[0]!, /Edmonton Oilers are winless in 5 straight games/);
  assert.doesNotMatch(seen[0]!, /Seattle Kraken have/);
  assert.match(seen[0]!, /Connor McDavid \(EDM\) has 1298 career points, 2 away from 1300/);
  assert.match(seen[0]!, /Joey Daccord \(SEA\) has played 199 career NHL games; tonight would be game 200/);
  assert.match(seen[0]!, /Joey Daccord \(SEA\) has 9 career shutouts, 1 away from 10/);
  const cur = p.current();
  assert.equal(cur.length, 1);
  assert.deepEqual({ ...cur[0], updated_at: undefined }, {
    game_id: 2026020427, away: "EDM", home: "SEA", start: "2026-11-29T03:00:00.000Z",
    venue: "Climate Pledge Arena", city: "Seattle",
    matchup: "Edmonton Oilers at Seattle Kraken · Climate Pledge Arena, Seattle",
    team_streaks: "The Oilers have lost 2 straight.", player_notes: "Connor McDavid is 2 away from 1300 career points.",
    updated_at: undefined,
  });
  const costLine = lines.map((l) => JSON.parse(l)).find((l) => l.event === "previews.cost");
  assert.equal(costLine.usd, 0.0002);
  assert.equal(costLine.day_requests, 1);
  assert.equal(costLine.month_usd, 0.0002);
  assert.ok(!lines.join("\n").includes("s3cr3t"));
  await p.sweep(); // the next sweep doesn't call the model again
  assert.equal(seen.length, 1);
});

test("nothing notable: matchup line only, no model call", async () => {
  const { w, seen } = okWriter([L("x")]);
  const fx = fixtures({ quiet: true });
  (fx.standings.standings[0] as Record<string, unknown>).streakCount = 1;
  // EDM's last 10 still has a winless run; drop it for this test.
  const real = fx.fetchFn;
  const { p: p2 } = make(w, { ...fx, fetchFn: async (u, i) => (u.includes("right-rail") ? new Response("{}") : real(u, i)) });
  await p2.sweep();
  assert.equal(seen.length, 0);
  assert.deepEqual([p2.current()[0]!.team_streaks, p2.current()[0]!.player_notes], [null, null]);
});

test("rewritten at most once, only when facts change", async () => {
  const fx = fixtures();
  const { w, seen } = okWriter([L("First line here."), L("Second line here."), L("Third.")]);
  const { p, advance } = make(w, fx);
  await p.sweep();
  advance(RECHECK_MS);
  await p.sweep(); // same facts: no call
  assert.equal(seen.length, 1);
  (fx.standings.standings[0] as Record<string, unknown>).streakCode = "L";
  (fx.standings.standings[0] as Record<string, unknown>).streakCount = 3;
  advance(RECHECK_MS);
  await p.sweep();
  assert.equal(seen.length, 2);
  assert.equal(p.current()[0]!.team_streaks, "Second line here.");
  (fx.standings.standings[0] as Record<string, unknown>).streakCount = 4;
  advance(RECHECK_MS);
  await p.sweep();
  assert.equal(seen.length, 2);
});

test("thin facts: matchup line only, no model call", async () => {
  const { w, seen } = okWriter([L("x")]);
  const { p } = make(w, fixtures({ standings: [] }));
  await p.sweep();
  assert.equal(seen.length, 0);
  assert.equal(p.current()[0]!.matchup, "Edmonton Oilers at Seattle Kraken · Climate Pledge Arena");
});

test("no API key: no descriptions and no requests", async () => {
  const { p, fx } = make(undefined);
  await p.sweep();
  assert.deepEqual(p.current(), []);
  assert.equal(fx.calls.length, 0);
  assert.equal(createWriter(""), undefined);
});

test("rate limits and errors leave the game without a description, then retry", async () => {
  let n = 0;
  const w: Writer = async () => (++n === 1 ? { ok: false, reason: "rate_limited", usage: [] }
    : { ok: true, checked: true, lines: L("Now it works."), usage: [] });
  const { p, advance } = make(w);
  await p.sweep();
  assert.deepEqual(p.current(), []);
  await p.sweep(); // before the retry time
  assert.equal(n, 1);
  advance(15 * 60 * 1000);
  await p.sweep();
  assert.equal(p.current()[0]!.team_streaks, "Now it works.");
});

test("monthly budget stops model calls", async () => {
  const { w, seen } = okWriter([L("x line")]);
  const fx = fixtures();
  let t = T0;
  const db = new DatabaseSync(":memory:");
  const p = createPreviews({ db, writer: w, fetch: fx.fetchFn, now: () => t, playlistUrl: "https://x/playlist.m3u", log: () => {}, monthlyBudget: 0.0001 });
  db.exec("CREATE TABLE IF NOT EXISTS preview_usage (day TEXT PRIMARY KEY, requests INTEGER NOT NULL DEFAULT 0, input_tokens INTEGER NOT NULL DEFAULT 0, output_tokens INTEGER NOT NULL DEFAULT 0, usd REAL NOT NULL DEFAULT 0)");
  db.prepare("INSERT INTO preview_usage VALUES ('2026-11-01', 1, 1, 1, 0.001)").run();
  await p.sweep();
  assert.equal(seen.length, 0);
  assert.equal(p.month(), 0.001);
  void t;
});

test("the real writer: Haiku first, Sonnet when Haiku's text isn't backed, plain facts last", async () => {
  const fx = fixtures();
  const facts = buildFacts(
    { id: 1, type: 2, date: "2026-11-28", start: START, state: "FUT", away: "EDM", home: "SEA" },
    parseStandings(fx.standings as never), { awayResults: [], homeResults: [] },
    [{ player: "Connor McDavid", team: "EDM", rank: 2, text: "Connor McDavid (EDM) has 1298 career points, 2 away from 1300" }],
  )!;
  assert.equal(facts.teamNotes.length, 0);
  const reply = (o: Record<string, string>, stop = "end_turn") => ({ content: [{ type: "text", text: JSON.stringify(o) }], stop_reason: stop, usage: { input_tokens: 900, output_tokens: 80 } });
  const fake = (rs: (() => unknown)[]) => {
    const models: string[] = [];
    return { models, client: { messages: { create: async (body: Record<string, unknown>) => {
      models.push(body.model as string);
      return rs[models.length - 1]!();
    } } } as never };
  };
  let f = fake([() => reply({ team_streaks: "", player_notes: "Connor McDavid could reach 1300 career points tonight; he is 2 away." })]);
  let r = await createWriter("", f.client)!(facts);
  assert.deepEqual(r.ok && r.lines, { team_streaks: null, player_notes: "Connor McDavid could reach 1300 career points tonight; he is 2 away." });
  assert.deepEqual(f.models, ["claude-haiku-5-5"]);

  f = fake([() => reply({ team_streaks: "", player_notes: "McDavid has 7 goals in his last 5 games." }), () => reply({ team_streaks: "", player_notes: "Connor McDavid is 2 points shy of 1300." })]);
  r = await createWriter("", f.client)!(facts);
  assert.deepEqual(f.models, ["claude-haiku-5-5", "claude-sonnet-5-5"]);
  assert.equal(r.ok && r.lines.player_notes, "Connor McDavid is 2 points shy of 1300.");
  assert.equal(r.usage.length, 2);

  f = fake([() => reply({ team_streaks: "", player_notes: "Wayne Gretzky watches." }), () => reply({}, "refusal")]);
  r = await createWriter("", f.client)!(facts);
  assert.deepEqual(r.ok && [r.checked, r.lines.player_notes], [false, "Connor McDavid (EDM) has 1298 career points, 2 away from 1300."]);

  f = fake([() => { throw new Anthropic.RateLimitError(429, {}, "slow down", new Headers()); }]);
  r = await createWriter("", f.client)!(facts);
  assert.deepEqual(r, { ok: false, reason: "rate_limited", usage: [] });
  assert.equal(matchupLine({ id: 1, type: 2, date: "", start: 0, state: "FUT", away: "EDM", home: "SEA", venue: "Climate Pledge Arena" }, facts),
    "Edmonton Oilers at Seattle Kraken · Climate Pledge Arena");
});

test("GET /api/previews needs a signed-in device", async () => {
  const { req, addUser, store } = setup();
  assert.equal((await req("GET", "/api/previews")).status, 401);
  const u = addUser("alice", "pw");
  const { token } = store.addDevice(u.id, appDevice as never);
  const res = await req("GET", "/api/previews", { token });
  assert.equal(res.status, 200);
  assert.deepEqual(await res.json(), { previews: [] });
});
