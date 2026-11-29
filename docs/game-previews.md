# Game previews (AI game descriptions)

Every live or upcoming game that has streams gets a short description, shown with the game on
every client: watchy-web (hero, game cards and sheet), watchy-app (phone and desktop) and
watchy-tv (Android TV and Tizen details). The key backend (`server/`) writes and caches them and
serves them at `GET /api/previews`.

## The three lines

| Field | Line | When |
|---|---|---|
| `matchup` | 1. Both teams, the arena and the city: `Edmonton Oilers at Seattle Kraken · Climate Pledge Arena, Seattle`. Clients add the start time from `start`, in the viewer's local time. | Always |
| `team_streaks` | 2. Notable team streaks | Only when one is notable, else `null` |
| `player_notes` | 3. Player milestones in reach in this game, or scoring streaks | Only when there is one, else `null` |

Line 1 is built from the NHL schedule, not by a model. Lines 2 and 3 are written by a model from
facts the server fetched; the server decides what is notable, so the model never invents a
streak.

## Facts (public NHL API, `api-web.nhle.com`)

- `/v1/schedule/now`: which game a stream belongs to (the playlist's `AWY @ HOM` titles), start time.
- `/v1/gamecenter/{id}/landing`: arena (`venue`) and city (`venueLocation`).
- `/v1/standings/now`: records, the current streak (W / L / OT), last 10.
- `/v1/gamecenter/{id}/right-rail`: last 10 results per team (point and winless runs) and the season series.
- `/v1/roster/{team}/current` and `/v1/player/{id}/landing` (cached per day): career totals and the last 5 games.

**Notable team streaks:** 3+ straight wins, 3+ straight regulation losses, a point streak of 5+
longer than the win streak, a winless run of 4+ longer than the losing streak, or 8+ (or 2 or
fewer) wins in the last 10.
**Player notes:** career points or assists within 3 of a multiple of 100, goals within 2 of a
multiple of 50 (from 100), goalie wins within 1 of a multiple of 50 (from 100), shutouts within 1
of a multiple of 10, tonight being career game 100, 200…; a goal in 3+ straight games or a point
in 4+ straight. At most 3, closest first.

## Writing

1. `claude-haiku-5-5` (effort low, JSON output with `team_streaks` and `player_notes`) gets only
   the facts lists and a prompt that allows nothing else.
2. Each line is checked: every number and every capitalised name in it must appear in the facts,
   at most 220 / 260 characters, plain text. If a line fails, `claude-sonnet-5-5` tries once.
3. If that fails too (or the model refuses), the facts themselves are used as the line.
4. No team or player facts: no model call, line 1 only. Standings missing: line 1 only.

## Caching and rewrites

- SQLite tables `previews` and `preview_usage` in `KEY_DB`. One row per NHL game id.
- Every 10 minutes the server reads `{HTV_BASE_URL}/{HTV_SECRET}/playlist.m3u` (never logged) and
  writes a description the first time a game shows up.
- Until the game starts, the facts are checked again every 3 hours. When the notable streaks or
  player notes change, the lines are rewritten, **at most once** (2 writes per game).
- Rows are dropped a day after the game starts. `GET /api/previews` serves games that started
  less than 8 hours ago or haven't started.

## Failure handling

- `ANTHROPIC_API_KEY` empty: previews are off, no requests are made, `GET /api/previews` answers
  `{"previews": []}` (log `previews.off`).
- Rate limit or API error: that game has no description; tried again after 15 minutes, at most 5 times.
- Bad key (401/403): previews stop until the service restarts (log `previews.write_failed` with `reason: "auth"`).
- NHL API down: the sweep is skipped (log `previews.sweep_failed`).

## Cost

- Every model call logs `previews.cost` with the model, tokens, `usd`, and the running `day_usd`
  and `month_usd`. `docker exec key node src/admin.ts previews-cost` prints the last 14 days and
  the month.
- `PREVIEWS_MONTHLY_BUDGET_USD` (default `10`): no model calls once the month's spend reaches it
  (the Anthropic workspace is capped at $15 a month). `PREVIEWS_DAILY_LIMIT` (default `150`) caps
  calls a day. A Haiku call costs about $0.0002; a typical day is well under $0.05.

## API

`GET /api/previews` with `Authorization: Bearer <device token>` or the `key_session` cookie (401 otherwise). CORS open, like `/api/refresh`.

```json
{
  "previews": [
    {
      "game_id": 2026020427,
      "away": "EDM",
      "home": "SEA",
      "start": "2026-11-29T03:00:00.000Z",
      "venue": "Climate Pledge Arena",
      "city": "Seattle",
      "matchup": "Edmonton Oilers at Seattle Kraken · Climate Pledge Arena, Seattle",
      "team_streaks": "The Oilers are winless in their last 5 games.",
      "player_notes": "Connor McDavid is 2 points from 1300 for his career.",
      "updated_at": "2026-11-28T20:00:00.000Z"
    }
  ]
}
```

Clients match a preview to a game by `away` and `home` (the playlist's team codes), taking the
one whose `start` is closest to the game's start. Clients refresh it with the guide (every few
minutes) and show nothing when the call fails.

**Reverse proxy:** on watchy.zuxi.me, `/api/previews` goes to `http://key:8790` like the other
API paths (add it to the Caddy `@key` matcher). key.zuxi.me already sends every path there.
