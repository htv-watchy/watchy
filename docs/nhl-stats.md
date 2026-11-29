# NHL stats collector

The key backend (`server/`) pulls the stats shown on <https://www.nhl.com/stats> into its own
SQLite database. Backend only: no client shows them yet. Code: `server/src/stats/`.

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

Politeness: one request at a time, at least `STATS_GAP_MS` (1.5 s) apart; `User-Agent: WatchyStats/1.0 (+https://watchy.zuxi.me)`;
ETag revalidation; on 429, 5xx or a network error it waits (Retry-After, else 5 s, 15 s, 45 s) and tries up to 3 more times;
after 3 boards or tables in a row fail, the rest of the run is skipped.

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

- every 10 minutes it reads the NHL schedule (`api-web.nhle.com/v1/schedule/<yesterday>`); 20 minutes after a regular-season
  or playoff game is first seen `OFF`/`FINAL`, it pulls the leader boards and that game's per-game tables;
- when every game of a date is pulled, it refreshes the season tables once;
- once a day after `STATS_NIGHTLY_HOUR_UTC` (default 10, about 5 AM Eastern) it pulls the boards, the season tables and
  yesterday's per-game tables (catching late corrections).

## Inspecting the data

Admin CLI (`docker exec key node src/admin.ts <command>`):

| Command | Does |
|---|---|
| `stats-pull [--no-leaders] [--no-season] [--date YYYY-MM-DD \| --game <id>]` | Pull now |
| `stats-runs` / `stats-run <id>` | The run log / one run per board and table |
| `stats-tables` | Tables and row counts |
| `stats-leaders [board]` | The boards |
| `stats-categories` | Which categories are on |
| `stats-sql "<SELECT …>"` | Read-only SQL |
| `stats-report --out <file.html>` | A page of every board and table: columns, row counts, top 5 rows, headshots |

Admin endpoints (the admin account, bearer or `key_session` cookie): `GET /api/admin/stats` (schedule, categories,
last 20 runs, tables), `GET /api/admin/stats/runs/:id`, `GET /api/admin/stats/leaders?board=&season=&game_type=`,
`GET /api/admin/stats/tables/:name?limit=&offset=&sort=&dir=`, `POST /api/admin/stats/pull`
(`{"leaders":true,"season":true,"date":"YYYY-MM-DD"}` or `{"game_id":…}`, answers 202 at once).

Each run also logs one `stats.run` line (trigger, scope, status, requests, tables, rows, new and changed rows, failures, seconds).
