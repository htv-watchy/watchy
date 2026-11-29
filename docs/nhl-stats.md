# NHL stats collector

The key backend (`server/`) pulls the stats shown on <https://www.nhl.com/stats> into its own
SQLite database, and serves them read-only to signed-in clients (Client API below). Code: `server/src/stats/`.

## Source

nhl.com/stats is a JavaScript app over a public JSON feed, `https://api.nhle.com/stats/rest/en`.
No key or token. The collector asks that feed the same questions the page asks, so nothing is scraped
from HTML (all fourteen boards come straight from the feed, so no page-reading fallback is needed).
**No NHL EDGE** (puck and player tracking) data is pulled.

- **Leader boards** (front page of nhl.com/stats), `/leaders/{skaters|goalies}/{attribute}?cayenneExp=season=<id> and gameType=<n>…`:
  - skaters: points, goals, assists;
  - goalies: GAA, save % (`savePctg`), shutouts, with `gamesPlayed >= <min>`, where the minimum is the season's
    `minimumRegularGamesForGoalieStatsLeaders` from `/season` (8 in 2026-27, so far);
  - defencemen (`player.positionCode = 'D'`) and rookies (`isRookie = 'Y'`): points, goals, assists.
  - Also +/- and goalie wins. They aren't on the page and the leaders feed answers 500 for them, so they are the top 10 of
    the skater and goalie summary reports sorted by that field.
- **Report tables**, `/{skater|goalie|team}/{report}?isAggregate=false&isGame=<bool>&start&limit=100&sort&cayenneExp`:
  18 skater, 8 goalie and 24 team reports (the list in `/config`), at season level and per game (bios have no per-game table).
- The current season and game type come from `/componentSeason`; team ids to abbreviations from `/team`.
- **Images:** headshot `https://assets.nhle.com/mugs/nhl/<season>/<TEAM>/<playerId>.png` (the pattern the page uses),
  team logo `https://assets.nhle.com/logos/nhl/svg/<TEAM>_light.svg` (from the feed's `logos` where it gives one).

Politeness: one request at a time, at least `STATS_GAP_MS` (1 s) apart; `User-Agent: WatchyStats/1.0 (+https://watchy.zuxi.me)`;
on 429, 5xx or a network error it waits (Retry-After, else 5 s, 15 s, 45 s) and tries up to 3 more times;
after 3 boards or tables in a row fail, the rest of the run is skipped.

## Endpoint manifest and caching

- **Manifest** (`stats_endpoints`, `admin.ts stats-endpoints`, `GET /api/admin/stats/endpoints`): every feed request the
  collector makes (boards, reports, the team-filtered after-game variants, and the discovery lookups), with its first-page URL,
  pages, rows and last update. The boards and reports are fixed in `catalog.ts`, so a pull never re-discovers them from `/config`.
- **Discovery cache:** the current season and game type (`/componentSeason`), the season's goalie minimum (`/season`) and the team
  list (`/team`) are kept in `stats_meta` for 12 hours, so most pulls skip those requests (`requests_skipped`).
- **Page cache** (`stats_page_cache`): a hash of each page's rows. When every page of a board or table matches last time,
  nothing is written. Otherwise only rows whose hash changed are written. The feed sends no ETag or Last-Modified (only
  `Cache-Control: max-age=60`), so conditional requests don't help. The page hash is the cache.
- **Run log:** each run records requests made and skipped, rows new, changed and unchanged, pages unchanged per table, and `duration_ms`.

## Database

`STATS_DB` (default `/data/stats.db`), a separate file on the same volume as `key.db`.

| Table | Holds |
|---|---|
| `leaders` | One row per board, season, game type and player: `position`, `rank` (`T7` for ties, as on the page), player, team, `value`, `headshot_url`, `team_logo_url` |
| `<entity>_<report>_season` | One row per player (or team) per season and game type, every field the feed gives. `_key` is `<id>:<season>:<gameType>` (team days between games adds `:<daysRest>`: one row per team per days-rest bucket) |
| `<entity>_<report>_game` | One row per player (or team) per game. `_key` is `<id>:<gameId>` |
| `stats_tables` | Each report table's columns and last pull |
| `stats_runs`, `stats_run_items` | The run log: trigger, scope, requests, and per board/table the rows, the feed's total, new and changed rows, pages and error |
| `stats_games`, `stats_meta` | Scheduler state: finished games and when they were pulled |

Every report row also has `_headshot_url`, `_team_logo_url`, `_hash`, `_first_seen`, `_updated_at` and `_run_id`. A field the
feed adds later becomes a new column on the next pull. A row counts as changed when any field differs.

## Categories

`STATS_CATEGORIES` is a comma list of what to pull. A name turns on itself and everything under it; `-name` turns it off;
later items win. Default: `leaders,skater,goalie,team,games` (everything).

- `leaders`, `leaders.skaters`, `leaders.goalies`, `leaders.defense`, `leaders.rookies`, or one board such as `leaders.goalies.gaa`
- `skater`, `goalie`, `team`, or one report such as `skater.summary`, `team.powerplay`
- `games`: the per-game tables of the reports that are on

Example: `leaders,skater.summary,goalie.summary,team.summary,-leaders.skaters.plusminus`. `admin.ts stats-categories` lists every name.

## When it pulls

`STATS_SCHEDULE` is **off** by default: pulls happen only by hand (CLI or admin endpoint). With `STATS_SCHEDULE=on`:

- every 10 minutes it reads the NHL schedule (`api-web.nhle.com/v1/schedule/<yesterday>`). Every regular-season or playoff game
  first seen `OFF`/`FINAL` at least 20 minutes ago goes into one **after-game run**: the leader boards, those games' per-game
  tables (`gameId in (…)`), and the season tables for only the teams that played (`teamId in (…)`; bios wait for the nightly);
- once a day after `STATS_NIGHTLY_HOUR_UTC` (default 10, about 5 AM Eastern) it pulls the boards, the season tables and
  yesterday's per-game tables (catching late corrections).

## Client API

Read-only, for **any signed-in caller**: a device token (`Authorization: Bearer …`) or the `key_session` cookie, like
`/api/previews`. Signed out: 401. Nothing here calls the NHL feed; it reads what the collector stored. On watchy.zuxi.me the
reverse proxy sends `/api/stats/*` to the key backend. Code: `server/src/stats/read.ts`, routes in `server/src/routes/stats.ts`.
The season shown is the one nhl.com/stats shows now (`season` e.g. `20262027`, `game_type` 2 regular season, 3 playoffs).
Before the first pull every list is empty and `season` is null.

**Entry** (one player on a board): `{rank: "1" | "T7", position, player_id, first_name, last_name, full_name, position_code,
sweater, team_abbrev, team_name, value, headshot_url, team_logo_url}`. `first_name`, `sweater` and `team_name` can be null.
`format` says how to show a value: `int`, `plusminus` (+26, 0, −3), `dec2` (GAA, P/GP), `pct1` (a fraction shown ×100 to 1 place:
0.211 → 21.1), `svpct` (.915), `toi` (seconds → mm:ss).

- `GET /api/stats/leaders` → `{season, game_type, updated_at, boards: [{id, group, stat, title, label, abbrev, format, ascending, entries: [Entry]}]}`.
  Top 10 per board, ranked as nhl.com shows them. Order: skaters points, goals, assists, +/−; defencemen points, goals, assists;
  rookies points, goals, assists; goalies wins, GAA, save %, shutouts. `group` is `skaters`, `defense`, `rookies` or `goalies`;
  `label` is the short name ("Points", "Save %"), `abbrev` the column name ("PTS", "SV%"). Boards the collector hasn't pulled are left out.
- `GET /api/stats/team/:abbrev` (e.g. `EDM`) → `{team, season, game_type, updated_at, boards: [{id, group, stat, label, abbrev, format, entry: Entry | null}]}`.
  On every board, the team's best player and their league rank, even outside the top 10: the board's own rank when they're
  in its top 10, otherwise ranked from the season summary table over the same players the board ranks (defencemen; rookies;
  goalies at or over the games minimum on GAA, save % and shutouts), with ties as `T`. `entry` is null when the team has no one there.
- `GET /api/stats/table?entity=skater|goalie&sort=&dir=asc|desc&position=F|C|L|R|D&team=EDM&rookies=1&q=&limit=50&offset=0` →
  `{entity, season, game_type, updated_at, sort, dir, columns: [{key, label, format}], rookies_available, total, rows: [Row]}`.
  The season summary report, filtered, then sorted by `sort` (a column key; default `pts` for skaters, `w` for goalies; `dir`
  defaults to descending, ascending for GA and GAA). `rank` is the rank on the sort column within the filtered list (ties `T`).
  `q` matches the player's name. `limit` is at most 1000. Row: Entry fields without `value`, `sweater` and `team_name`, plus
  `team_abbrevs` (every team this season, "NJD,WPG"), `rookie` (true/false, null before the rookie list is pulled) and `stats: {<key>: number | null}`.
  - Skater keys: `gp`, `g`, `a`, `pts`, `pm`, `pim`, `ppp`, `ppg` (P/GP), `s`, `spct` (S%), `toi` (TOI/GP, seconds).
  - Goalie keys: `gp`, `gs`, `w`, `l`, `otl`, `sa`, `sv`, `ga`, `gaa`, `svpct`, `so`, `toi` (seconds).

**Rookies:** with the season tables (and `skater.summary` on), each full pull also asks the summary report for the season's
rookies (`isRookie` filter) and keeps their ids in `stats_meta` (`rookies_<season>_<gameType>`, run item `rookies`). The rookie
filter and the rookie boards' team ranks use it.

## Inspecting the data

Admin CLI (`docker exec key node src/admin.ts <command>`):

| Command | Does |
|---|---|
| `stats-pull [--no-leaders] [--no-season] [--date YYYY-MM-DD \| --game <id>]` | Pull now |
| `stats-pull --after-games YYYY-MM-DD [--only <gameId>]` | Pull what an after-game run pulls for that date's finished games (or one) |
| `stats-endpoints` | The endpoint manifest |
| `stats-runs` / `stats-run <id>` | The run log / one run per board and table |
| `stats-tables` | Tables and row counts |
| `stats-leaders [board]` | The boards |
| `stats-categories` | Which categories are on |
| `stats-sql "<SELECT …>"` | Read-only SQL |
| `stats-report --out <file.html>` | A page of every board and table: columns, row counts, top 5 rows, headshots |

Admin endpoints (the admin account, bearer or `key_session` cookie): `GET /api/admin/stats` (schedule, categories,
last 20 runs, tables), `GET /api/admin/stats/runs/:id`, `GET /api/admin/stats/leaders?board=&season=&game_type=`,
`GET /api/admin/stats/tables/:name?limit=&offset=&sort=&dir=`, `GET /api/admin/stats/endpoints`, `POST /api/admin/stats/pull`
(`{"leaders":true,"season":true,"date":"YYYY-MM-DD"}` or `{"game_id":…}`, answers 202 at once).

Each run also logs one `stats.run` line (trigger, scope, status, requests, tables, rows, new and changed rows, failures, seconds).
