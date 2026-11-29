// What the collector pulls: the leader boards on the nhl.com/stats front page, then the full
// skater, goalie and team report tables. Every item has a category name, and STATS_CATEGORIES
// turns them on and off (docs/nhl-stats.md → Categories). No NHL EDGE (tracking) data.

export type Board = {
  /** Category name, e.g. `leaders.skaters.points`. */
  id: string;
  title: string;
  kind: "skaters" | "goalies";
  /** The value field in each row, e.g. `points`, `gaa`, `savePctg`. */
  attribute: string;
  /** Extra cayenne filter on top of season and game type. */
  filter?: "defense" | "rookies" | "goalie_minimum";
  /** Lower is better (GAA). */
  ascending?: boolean;
  /**
   * Boards that nhl.com doesn't show on its front page and that the leaders feed doesn't serve
   * (it answers 500): built from the summary report, sorted the same way the site's tables are.
   */
  report?: { entity: "skater" | "goalie"; field: string };
};

/** The twelve boards on https://www.nhl.com/stats (verified against the page's own requests), plus +/- and goalie wins. */
export const BOARDS: Board[] = [
  { id: "leaders.skaters.points", title: "Skaters: Points", kind: "skaters", attribute: "points" },
  { id: "leaders.skaters.goals", title: "Skaters: Goals", kind: "skaters", attribute: "goals" },
  { id: "leaders.skaters.assists", title: "Skaters: Assists", kind: "skaters", attribute: "assists" },
  { id: "leaders.skaters.plusminus", title: "Skaters: +/-", kind: "skaters", attribute: "plusMinus", report: { entity: "skater", field: "plusMinus" } },
  { id: "leaders.goalies.gaa", title: "Goalies: GAA", kind: "goalies", attribute: "gaa", filter: "goalie_minimum", ascending: true },
  { id: "leaders.goalies.savepct", title: "Goalies: Save %", kind: "goalies", attribute: "savePctg", filter: "goalie_minimum" },
  { id: "leaders.goalies.shutouts", title: "Goalies: Shutouts", kind: "goalies", attribute: "shutouts", filter: "goalie_minimum" },
  { id: "leaders.goalies.wins", title: "Goalies: Wins", kind: "goalies", attribute: "wins", report: { entity: "goalie", field: "wins" } },
  { id: "leaders.defense.points", title: "Defencemen: Points", kind: "skaters", attribute: "points", filter: "defense" },
  { id: "leaders.defense.goals", title: "Defencemen: Goals", kind: "skaters", attribute: "goals", filter: "defense" },
  { id: "leaders.defense.assists", title: "Defencemen: Assists", kind: "skaters", attribute: "assists", filter: "defense" },
  { id: "leaders.rookies.points", title: "Rookies: Points", kind: "skaters", attribute: "points", filter: "rookies" },
  { id: "leaders.rookies.goals", title: "Rookies: Goals", kind: "skaters", attribute: "goals", filter: "rookies" },
  { id: "leaders.rookies.assists", title: "Rookies: Assists", kind: "skaters", attribute: "assists", filter: "rookies" },
];

/** The report tables, per entity, as nhl.com/stats lists them (`/stats/rest/en/config`). */
export const REPORTS: Record<"skater" | "goalie" | "team", string[]> = {
  skater: [
    "summary", "bios", "faceoffpercentages", "faceoffwins", "goalsForAgainst", "realtime", "penalties", "penaltykill",
    "penaltyShots", "powerplay", "puckPossessions", "summaryshooting", "percentages", "scoringRates", "scoringpergame",
    "shootout", "shottype", "timeonice",
  ],
  goalie: ["summary", "advanced", "bios", "daysrest", "penaltyShots", "savesByStrength", "shootout", "startedVsRelieved"],
  team: [
    "summary", "faceoffpercentages", "daysbetweengames", "faceoffwins", "goalsagainstbystrength", "goalsbyperiod",
    "goalsforbystrength", "goalsagainstbystrengthgoaliepull", "goalsforbystrengthgoaliepull", "leadingtrailing", "realtime",
    "outshootoutshotby", "penalties", "penaltykill", "penaltykilltime", "powerplay", "powerplaytime", "summaryshooting",
    "percentages", "scoretrailfirst", "shootout", "shottype", "goalgames", "savePercentage",
  ],
};

/** Bios don't change game to game, so they have no per-game table. */
export const hasGameLevel = (report: string) => report !== "bios";

/** The default for STATS_CATEGORIES: everything (Marcus filters from the sample pull). */
export const DEFAULT_CATEGORIES = "leaders,skater,goalie,team,games";

/**
 * Parses STATS_CATEGORIES: a comma list of names, each optionally starting with `-` to turn it off.
 * A name turns on itself and everything under it: `leaders` is every board, `leaders.rookies` the
 * three rookie boards, `skater` every skater report, `skater.summary` one report. `games` turns on
 * the per-game tables of the reports that are on. Later items win: `skater,-skater.shootout`.
 */
export function parseCategories(spec: string | undefined) {
  const items = (spec ?? DEFAULT_CATEGORIES).split(",").map((s) => s.trim().toLowerCase()).filter(Boolean);
  const rules = items.map((s) => (s.startsWith("-") ? { on: false, name: s.slice(1) } : { on: true, name: s }));
  const enabled = (name: string) => {
    const n = name.toLowerCase();
    let on = false;
    for (const r of rules) if (n === r.name || n.startsWith(r.name + ".")) on = r.on;
    return on;
  };
  return {
    spec: items.join(","),
    enabled,
    boards: () => BOARDS.filter((b) => enabled(b.id)),
    reports: () =>
      (Object.keys(REPORTS) as (keyof typeof REPORTS)[]).flatMap((entity) =>
        REPORTS[entity].filter((r) => enabled(`${entity}.${r}`)).map((report) => ({ entity, report }))),
    games: () => enabled("games"),
  };
}

export type Categories = ReturnType<typeof parseCategories>;

/** Every category name, for the docs and the CLI. */
export const ALL_CATEGORIES = [
  ...BOARDS.map((b) => b.id),
  ...(Object.keys(REPORTS) as (keyof typeof REPORTS)[]).flatMap((e) => REPORTS[e].map((r) => `${e}.${r}`)),
  "games",
];
