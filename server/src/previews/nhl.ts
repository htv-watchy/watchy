// Facts for game previews, from the public NHL API (api-web.nhle.com). No secret is involved.
// Every fact the writer may use comes from here: the model gets these and nothing else
// (docs/game-previews.md).

export const NHL_API = "https://api-web.nhle.com";

export type Fetch = (url: string, init?: RequestInit) => Promise<Response>;

/** One scheduled game, from /v1/schedule. */
export type ScheduledGame = {
  id: number;
  type: number; // 1 pre, 2 regular, 3 playoffs
  date: string; // NHL game day, YYYY-MM-DD
  start: number; // epoch ms
  state: string; // FUT | PRE | LIVE | CRIT | FINAL | OFF
  away: string;
  home: string;
  awayName?: string; // "Edmonton Oilers"
  homeName?: string;
  venue?: string;
};

export type Streak = { type: "W" | "L" | "OT"; count: number };

export type TeamFacts = {
  abbrev: string;
  name: string;
  record: string; // W-L-OTL
  points: number;
  gamesPlayed: number;
  division: string;
  divisionRank: number;
  conferenceRank: number;
  streak?: Streak;
  last10: string; // W-L-OTL
  /** Home record for the home team, road record for the away team. */
  venueRecord: string;
};

export type Milestone = {
  player: string;
  team: string;
  stat: "points" | "goals" | "assists" | "games" | "wins" | "shutouts";
  career: number;
  target: number;
  needed: number;
};

export type Series = {
  played: number;
  awayWins: number;
  homeWins: number;
  last?: { date: string; winner: string; score: string; ending?: "OT" | "SO" };
};

/** One player fact worth a line: a milestone in reach tonight or a scoring streak. */
export type PlayerNote = { player: string; team: string; text: string; rank: number };

export type Facts = {
  gameId: number;
  gameType: number;
  date: string;
  start: number;
  venue?: string;
  city?: string;
  away: TeamFacts;
  home: TeamFacts;
  series?: Series;
  /** Notable team streaks, already judged notable here (empty: no team line). */
  teamNotes: string[];
  /** Notable player facts, closest first (empty: no player line). */
  playerNotes: PlayerNote[];
};

const json = async <T>(fetchFn: Fetch, path: string): Promise<T> => {
  let res: Response;
  try {
    res = await fetchFn(`${NHL_API}${path}`, { signal: AbortSignal.timeout(15000), headers: { accept: "application/json" } });
  } catch {
    throw new Error("nhl_unreachable");
  }
  if (!res.ok) throw new Error(`nhl_status_${res.status}`);
  return (await res.json()) as T;
};

/* ------------------------------ Schedule ------------------------------ */

type RawSide = { abbrev: string; placeName?: { default: string }; commonName?: { default: string } };
type RawGame = {
  id: number; gameType: number; gameDate?: string; startTimeUTC: string; gameState: string;
  venue?: { default: string }; awayTeam: RawSide; homeTeam: RawSide;
};

const fullName = (s: RawSide) =>
  s.placeName?.default && s.commonName?.default ? `${s.placeName.default} ${s.commonName.default}` : undefined;

export function parseSchedule(raw: { gameWeek?: { date: string; games?: RawGame[] }[] }): ScheduledGame[] {
  const out: ScheduledGame[] = [];
  for (const day of raw.gameWeek ?? []) {
    for (const g of day.games ?? []) {
      const start = Date.parse(g.startTimeUTC);
      if (!g.awayTeam?.abbrev || !g.homeTeam?.abbrev || !Number.isFinite(start)) continue;
      out.push({
        id: g.id, type: g.gameType, date: g.gameDate ?? day.date, start, state: g.gameState,
        away: g.awayTeam.abbrev, home: g.homeTeam.abbrev,
        awayName: fullName(g.awayTeam), homeName: fullName(g.homeTeam), venue: g.venue?.default,
      });
    }
  }
  return out;
}

/** This week's games (/v1/schedule/now covers seven days from today). */
export const fetchSchedule = async (fetchFn: Fetch) => parseSchedule(await json(fetchFn, "/v1/schedule/now"));

/* ------------------------------ Standings ----------------------------- */

type RawStanding = {
  teamAbbrev: { default: string }; teamName: { default: string };
  wins: number; losses: number; otLosses: number; points: number; gamesPlayed: number;
  divisionName: string; divisionSequence: number; conferenceSequence: number;
  streakCode?: string; streakCount?: number;
  l10Wins: number; l10Losses: number; l10OtLosses: number;
  homeWins: number; homeLosses: number; homeOtLosses: number;
  roadWins: number; roadLosses: number; roadOtLosses: number;
};

export type Standing = Omit<TeamFacts, "venueRecord"> & { home: string; road: string };

export function parseStandings(raw: { standings?: RawStanding[] }): Map<string, Standing> {
  const out = new Map<string, Standing>();
  for (const s of raw.standings ?? []) {
    const abbrev = s.teamAbbrev?.default;
    if (!abbrev) continue;
    const code = s.streakCode;
    const streak = (code === "W" || code === "L" || code === "OT") && (s.streakCount ?? 0) > 0
      ? { type: code, count: s.streakCount! } as Streak : undefined;
    out.set(abbrev, {
      abbrev, name: s.teamName.default,
      record: `${s.wins}-${s.losses}-${s.otLosses}`,
      points: s.points, gamesPlayed: s.gamesPlayed,
      division: s.divisionName, divisionRank: s.divisionSequence, conferenceRank: s.conferenceSequence,
      streak,
      last10: `${s.l10Wins}-${s.l10Losses}-${s.l10OtLosses}`,
      home: `${s.homeWins}-${s.homeLosses}-${s.homeOtLosses}`,
      road: `${s.roadWins}-${s.roadLosses}-${s.roadOtLosses}`,
    });
  }
  return out;
}

export const fetchStandings = async (fetchFn: Fetch) => parseStandings(await json(fetchFn, "/v1/standings/now"));

/* ------------------------------ Season series ------------------------- */

type RawSeriesGame = {
  id: number; gameDate: string; gameState: string;
  awayTeam: { abbrev: string; score?: number }; homeTeam: { abbrev: string; score?: number };
  gameOutcome?: { lastPeriodType?: string };
};

/** This season's earlier meetings, from the game's right rail. Counted from the scores. */
export function parseSeries(raw: { seasonSeries?: RawSeriesGame[] }, away: string, home: string): Series | undefined {
  const done = (raw.seasonSeries ?? [])
    .filter((g) => (g.gameState === "OFF" || g.gameState === "FINAL") && g.awayTeam.score !== undefined && g.homeTeam.score !== undefined)
    .sort((a, b) => a.gameDate.localeCompare(b.gameDate));
  if (!done.length) return undefined;
  const wins: Record<string, number> = { [away]: 0, [home]: 0 };
  for (const g of done) {
    const winner = g.awayTeam.score! > g.homeTeam.score! ? g.awayTeam.abbrev : g.homeTeam.abbrev;
    wins[winner] = (wins[winner] ?? 0) + 1;
  }
  const g = done[done.length - 1]!;
  const awayWon = g.awayTeam.score! > g.homeTeam.score!;
  const hi = Math.max(g.awayTeam.score!, g.homeTeam.score!);
  const lo = Math.min(g.awayTeam.score!, g.homeTeam.score!);
  const end = g.gameOutcome?.lastPeriodType;
  return {
    played: done.length,
    awayWins: wins[away] ?? 0,
    homeWins: wins[home] ?? 0,
    last: {
      date: g.gameDate,
      winner: awayWon ? g.awayTeam.abbrev : g.homeTeam.abbrev,
      score: `${hi}-${lo}`,
      ending: end === "OT" || end === "SO" ? end : undefined,
    },
  };
}

type RawRail = {
  seasonSeries?: RawSeriesGame[];
  last10Record?: { awayTeam?: { pastGameResults?: { gameResult: string }[] }; homeTeam?: { pastGameResults?: { gameResult: string }[] } };
};

/** Results of the last 10 games, newest first: W, L, OTW, OTL, SOW, SOL. */
export type Rail = { series?: Series; awayResults: string[]; homeResults: string[] };

export function parseRail(raw: RawRail, away: string, home: string): Rail {
  const res = (x?: { pastGameResults?: { gameResult: string }[] }) => (x?.pastGameResults ?? []).map((r) => r.gameResult).filter(Boolean);
  return { series: parseSeries(raw, away, home), awayResults: res(raw.last10Record?.awayTeam), homeResults: res(raw.last10Record?.homeTeam) };
}

export const fetchRail = async (fetchFn: Fetch, gameId: number, away: string, home: string) =>
  parseRail(await json<RawRail>(fetchFn, `/v1/gamecenter/${gameId}/right-rail`), away, home);

/** Venue and city, from the game's landing page. */
export async function fetchVenue(fetchFn: Fetch, gameId: number): Promise<{ venue?: string; city?: string }> {
  const raw = await json<{ venue?: { default: string }; venueLocation?: { default: string } }>(fetchFn, `/v1/gamecenter/${gameId}/landing`);
  return { venue: raw.venue?.default, city: raw.venueLocation?.default };
}

/* ------------------------------ Team streaks -------------------------- */

const WIN = new Set(["W", "OTW", "SOW"]);
const POINT = new Set(["W", "OTW", "SOW", "OTL", "SOL"]);
const run = (results: string[], ok: (r: string) => boolean) => {
  let n = 0;
  for (const r of results) { if (!ok(r)) break; n++; }
  return n;
};

/**
 * The team streaks worth a line, as plain facts. Notable: 3+ straight wins or regulation losses,
 * a point streak of 5+ that is longer than the win streak, a winless run of 4+ that is longer than
 * the losing streak, or 8+ (or 2 or fewer) wins in the last 10.
 */
export function teamNotes(t: Standing | TeamFacts, results: string[]): string[] {
  const out: string[] = [];
  const name = t.name;
  const s = t.streak;
  const shown = results.length;
  const wins = run(results, (r) => WIN.has(r));
  const points = run(results, (r) => POINT.has(r));
  const winless = run(results, (r) => !WIN.has(r));
  if (s?.type === "W" && s.count >= 3) out.push(`${name} have won ${s.count} straight games`);
  if (s?.type === "L" && s.count >= 3) out.push(`${name} have lost ${s.count} straight games in regulation`);
  if (points >= 5 && points > Math.max(wins, s?.type === "W" ? s.count : 0)) {
    out.push(`${name} have earned a point in ${points === shown ? `each of their last ${points}` : `${points} straight`} games`);
  }
  if (winless >= 4 && winless > (s?.type === "L" ? s.count : 0)) {
    out.push(`${name} are winless in ${winless === shown ? `each of their last ${winless}` : `${winless} straight`} games`);
  }
  const [w] = t.last10.split("-").map(Number);
  if (shown >= 10 && w !== undefined && (w >= 8 || w <= 2)) out.push(`${name} are ${t.last10} in their last 10 games`);
  return out;
}

/* ------------------------------ Milestones ---------------------------- */

type RawPlayer = { id: number };
type RawRoster = { forwards?: RawPlayer[]; defensemen?: RawPlayer[]; goalies?: RawPlayer[] };
type RawCareer = { gamesPlayed?: number; goals?: number; assists?: number; points?: number; wins?: number; shutouts?: number };
export type RawLanding = {
  playerId: number; isActive?: boolean; position?: string;
  firstName?: { default: string }; lastName?: { default: string };
  careerTotals?: { regularSeason?: RawCareer };
  /** Newest first. */
  last5Games?: { gameDate: string; goals?: number; points?: number; teamAbbrev?: string }[];
};

/** Round numbers a player can reach tonight, and how close counts as "in reach". */
const RULES: { stat: Milestone["stat"]; every: number; min: number; within: number; goalie: boolean }[] = [
  { stat: "points", every: 100, min: 100, within: 3, goalie: false },
  { stat: "goals", every: 50, min: 100, within: 2, goalie: false },
  { stat: "assists", every: 100, min: 100, within: 3, goalie: false },
  { stat: "wins", every: 50, min: 100, within: 1, goalie: true },
  { stat: "shutouts", every: 10, min: 10, within: 1, goalie: true },
];

export function milestonesFor(p: RawLanding, team: string): Milestone[] {
  const c = p.careerTotals?.regularSeason;
  const name = [p.firstName?.default, p.lastName?.default].filter(Boolean).join(" ");
  if (!c || !name || p.isActive === false) return [];
  const goalie = p.position === "G";
  const out: Milestone[] = [];
  // Games played: tonight would be game N, a round number (every 100, from 100).
  const gp = c.gamesPlayed ?? 0;
  if (gp >= 99 && (gp + 1) % 100 === 0) out.push({ player: name, team, stat: "games", career: gp, target: gp + 1, needed: 1 });
  for (const r of RULES) {
    if (r.goalie !== goalie) continue;
    const v = c[r.stat as keyof RawCareer];
    if (typeof v !== "number") continue;
    const target = (Math.floor(v / r.every) + 1) * r.every;
    const needed = target - v;
    if (target >= r.min && needed >= 1 && needed <= r.within) out.push({ player: name, team, stat: r.stat, career: v, target, needed });
  }
  return out;
}

const STAT_WORDS: Record<Milestone["stat"], string> = {
  points: "career points", goals: "career goals", assists: "career assists", games: "career NHL games",
  wins: "career wins", shutouts: "career shutouts",
};

/** The player facts worth a line: milestones in reach and scoring streaks (from the last 5 games). */
export function playerNotes(p: RawLanding, team: string): PlayerNote[] {
  const name = [p.firstName?.default, p.lastName?.default].filter(Boolean).join(" ");
  if (!name || p.isActive === false) return [];
  const out: PlayerNote[] = milestonesFor(p, team).map((m) => ({
    player: name, team, rank: m.needed,
    text: m.stat === "games"
      ? `${name} (${team}) has played ${m.career} career NHL games; tonight would be game ${m.target}`
      : `${name} (${team}) has ${m.career} ${STAT_WORDS[m.stat]}, ${m.needed} away from ${m.target}`,
  }));
  if (p.position !== "G") {
    const games = (p.last5Games ?? []).filter((g) => !g.teamAbbrev || g.teamAbbrev === team);
    const shown = games.length;
    const pts = run(games.map((g) => ((g.points ?? 0) > 0 ? "y" : "n")), (r) => r === "y");
    const goals = run(games.map((g) => ((g.goals ?? 0) > 0 ? "y" : "n")), (r) => r === "y");
    const each = (n: number) => (n === shown ? `each of his last ${n}` : `${n} straight`);
    if (goals >= 3) out.push({ player: name, team, rank: 1.5, text: `${name} (${team}) has scored a goal in ${each(goals)} games` });
    else if (pts >= 4) out.push({ player: name, team, rank: 2.5, text: `${name} (${team}) has a point in ${each(pts)} games` });
  }
  return out;
}

export function rosterIds(raw: RawRoster): number[] {
  return [...(raw.forwards ?? []), ...(raw.defensemen ?? []), ...(raw.goalies ?? [])].map((p) => p.id).filter(Number.isInteger);
}

/** Runs `fn` over `items`, at most `n` at a time. */
async function pool<T, R>(items: T[], n: number, fn: (t: T) => Promise<R>): Promise<R[]> {
  const out: R[] = [];
  let i = 0;
  await Promise.all(Array.from({ length: Math.min(n, items.length) }, async () => {
    while (i < items.length) {
      const k = i++;
      out[k] = await fn(items[k]!);
    }
  }));
  return out;
}

/**
 * Career totals change at most once a day, so player pages are cached per day: a team's roster
 * is read once a day however many of its games show up.
 */
export function createPlayerCache(fetchFn: Fetch, now: () => number = Date.now) {
  const day = () => new Date(now()).toISOString().slice(0, 10);
  let cacheDay = day();
  const players = new Map<number, Promise<RawLanding | null>>();
  const rosters = new Map<string, Promise<number[]>>();
  const roll = () => {
    if (day() !== cacheDay) { cacheDay = day(); players.clear(); rosters.clear(); }
  };
  const player = (id: number) => {
    let p = players.get(id);
    if (!p) {
      p = json<RawLanding>(fetchFn, `/v1/player/${id}/landing`).catch(() => null);
      players.set(id, p);
    }
    return p;
  };
  const roster = (team: string) => {
    let r = rosters.get(team);
    if (!r) {
      r = json<RawRoster>(fetchFn, `/v1/roster/${team}/current`).then(rosterIds);
      r.catch(() => rosters.delete(team));
      rosters.set(team, r);
    }
    return r;
  };
  return {
    async notes(team: string): Promise<PlayerNote[]> {
      roll();
      const ids = await roster(team);
      const pages = await pool(ids, 4, player);
      return pages.flatMap((p) => (p ? playerNotes(p, team) : []));
    },
  };
}

export type PlayerCache = ReturnType<typeof createPlayerCache>;

/* ------------------------------ Facts --------------------------------- */

/** The closest player notes first, at most `max`. */
export const pickNotes = (all: PlayerNote[], max = 3) => [...all].sort((a, b) => a.rank - b.rank).slice(0, max);

export function buildFacts(
  game: ScheduledGame, standings: Map<string, Standing>, rail: Rail | undefined,
  notes: PlayerNote[], place: { venue?: string; city?: string } = {},
): Facts | undefined {
  const a = standings.get(game.away);
  const h = standings.get(game.home);
  if (!a || !h) return undefined;
  const { home: _ah, road: aRoad, ...away } = a;
  const { home: hHome, road: _hr, ...home } = h;
  return {
    gameId: game.id, gameType: game.type, date: game.date, start: game.start,
    venue: place.venue ?? game.venue, city: place.city,
    away: { ...away, venueRecord: aRoad },
    home: { ...home, venueRecord: hHome },
    series: rail?.series,
    teamNotes: [...teamNotes(a, rail?.awayResults ?? []), ...teamNotes(h, rail?.homeResults ?? [])],
    playerNotes: pickNotes(notes),
  };
}

/** What would make a new description worth writing: the notable streaks and player notes. */
export function factsKey(f: Facts): string {
  return JSON.stringify([f.venue ?? "", f.city ?? "", f.teamNotes, f.playerNotes.map((n) => n.text)]);
}

/** Line 1, from the schedule: both teams, the arena and the city. Clients add the start time. */
export function matchupLine(game: ScheduledGame, f?: Facts): string {
  const away = f?.away.name ?? game.awayName ?? game.away;
  const home = f?.home.name ?? game.homeName ?? game.home;
  const venue = f?.venue ?? game.venue;
  const where = [venue, f?.city].filter(Boolean).join(", ");
  return where ? `${away} at ${home} · ${where}` : `${away} at ${home}`;
}
