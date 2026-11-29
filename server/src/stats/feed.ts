// The public NHL stats feed behind https://www.nhl.com/stats (api.nhle.com/stats/rest). No key or
// token is involved. One polite client for every request the collector makes: one request at a
// time with a gap between them, a plain User-Agent, ETag revalidation, and backoff on 429/5xx.
// See docs/nhl-stats.md.

export const STATS_API = "https://api.nhle.com/stats/rest/en";
export const WEB_API = "https://api-web.nhle.com";
export const ASSETS = "https://assets.nhle.com";
/** No personal details: names the client and where it runs. */
export const USER_AGENT = "WatchyStats/1.0 (+https://watchy.zuxi.me)";
/** The stats feed caps a page at 100 rows. */
export const PAGE = 100;

export type Fetch = (url: string, init?: RequestInit) => Promise<Response>;
export type Sleep = (ms: number) => Promise<void>;

export type FeedOptions = {
  fetch?: Fetch;
  sleep?: Sleep;
  now?: () => number;
  /** Least time between two requests (STATS_GAP_MS, default 1000). */
  gapMs?: number;
  /** Retries after a 429, a 5xx or a network error (default 3). */
  retries?: number;
};

export class FeedError extends Error {
  status?: number;
  constructor(message: string, status?: number) {
    super(message);
    this.status = status;
  }
}

export function createFeed(opts: FeedOptions = {}) {
  const fetchFn: Fetch = opts.fetch ?? ((u, i) => fetch(u, i));
  const sleep: Sleep = opts.sleep ?? ((ms) => new Promise((r) => setTimeout(r, ms)));
  const now = opts.now ?? Date.now;
  const gap = opts.gapMs ?? 1000;
  const retries = opts.retries ?? 3;
  const etags = new Map<string, { etag: string; body: unknown }>();
  let last = 0;
  let queue: Promise<unknown> = Promise.resolve();
  let requests = 0;

  async function once(url: string): Promise<unknown> {
    for (let attempt = 0; ; attempt++) {
      const wait = last + gap - now();
      if (wait > 0) await sleep(wait);
      last = now();
      requests++;
      const cached = etags.get(url);
      const headers: Record<string, string> = { accept: "application/json", "user-agent": USER_AGENT };
      if (cached) headers["if-none-match"] = cached.etag;
      let res: Response | undefined;
      try {
        res = await fetchFn(url, { headers, redirect: "follow", signal: AbortSignal.timeout(20_000) });
      } catch {
        res = undefined;
      }
      if (res?.status === 304 && cached) return cached.body;
      if (res?.ok) {
        const body = await res.json();
        const etag = res.headers.get("etag");
        if (etag) etags.set(url, { etag, body });
        return body;
      }
      const problem = new FeedError(res ? `status_${res.status}` : "unreachable", res?.status);
      const retryable = !res || res.status === 429 || res.status >= 500;
      if (!retryable || attempt >= retries) throw problem;
      const after = Number(res?.headers.get("retry-after"));
      const backoff = Number.isFinite(after) && after > 0 ? after * 1000 : 5000 * 3 ** attempt;
      await sleep(Math.min(backoff, 120_000));
    }
  }

  /** GET a JSON document. Calls are queued, so there is never more than one request in flight. */
  function get<T = unknown>(url: string): Promise<T> {
    const run = queue.then(() => once(url));
    queue = run.catch(() => undefined);
    return run as Promise<T>;
  }

  return { get, requests: () => requests };
}

export type Feed = ReturnType<typeof createFeed>;

const enc = encodeURIComponent;

/** A leaders board: `/leaders/skaters/points?cayenneExp=…`, exactly as nhl.com/stats asks for it. */
export const leadersUrl = (kind: "skaters" | "goalies", attribute: string, cayenne: string) =>
  `${STATS_API}/leaders/${kind}/${attribute}?cayenneExp=${enc(cayenne)}`;

export type ReportQuery = {
  entity: "skater" | "goalie" | "team";
  report: string;
  game: boolean;
  cayenne: string;
  start: number;
  limit?: number;
  /** Sort property. Defaults to the row id, so paging is stable. */
  sort?: { property: string; direction: "ASC" | "DESC" }[];
  /** Extra filter on the facts, e.g. `gamesPlayed>=8`. */
  fact?: string;
};

export const idField = (entity: ReportQuery["entity"]) => (entity === "team" ? "teamId" : "playerId");

export function reportUrl(q: ReportQuery) {
  const sort = q.sort ?? [{ property: idField(q.entity), direction: "ASC" }];
  let url = `${STATS_API}/${q.entity}/${q.report}?isAggregate=false&isGame=${q.game}&start=${q.start}&limit=${q.limit ?? PAGE}`
    + `&sort=${enc(JSON.stringify(sort))}&cayenneExp=${enc(q.cayenne)}`;
  if (q.fact) url += `&factCayenneExp=${enc(q.fact)}`;
  return url;
}

/** The headshot nhl.com shows for a player: per season and per team. */
export const headshotUrl = (season: number, team: string | null | undefined, playerId: number) =>
  team ? `${ASSETS}/mugs/nhl/${season}/${team}/${playerId}.png` : null;

export const teamLogoUrl = (team: string | null | undefined) => (team ? `${ASSETS}/logos/nhl/svg/${team}_light.svg` : null);

/** A player's current team from `teamAbbrevs` ("NJD,WPG": the last one is the current team). */
export const lastTeam = (abbrevs: unknown) =>
  typeof abbrevs === "string" && abbrevs.trim() ? abbrevs.split(",").map((s) => s.trim()).filter(Boolean).at(-1)! : null;
