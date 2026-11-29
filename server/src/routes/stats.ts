// The NHL stats database over HTTP (docs/nhl-stats.md).
// - /api/stats/*: read-only boards and tables for any signed-in client (bearer or cookie), like /api/previews.
// - /api/admin/stats/*: admin-only views. Read-only, except POST /pull, which starts one manual pull and answers at once.

import type { Hono } from "hono";
import { authenticate, err, readJson, type C, type Ctx, type Env } from "../http.ts";
import { SAFE_NAME } from "../stats/db.ts";
import type { Stats } from "../stats/service.ts";
import { createStatsReader } from "../stats/read.ts";

export function registerStats(app: Hono<Env>, ctx: Ctx, stats: Stats) {
  const admin = (c: C) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    return auth.user.is_admin ? auth : err(c, 403, "Only the admin account can do this.");
  };
  const iso = (ms: number | null) => (ms ? new Date(ms).toISOString() : null);
  const run = (r: ReturnType<Stats["db"]["runs"]>[number]) => ({ ...r, started_at: iso(r.started_at), finished_at: iso(r.finished_at) });

  const reader = createStatsReader(stats.db);
  const signedIn = (c: C) => authenticate(c, ctx);

  app.get("/api/stats/leaders", (c) => {
    const auth = signedIn(c);
    if (auth instanceof Response) return auth;
    return c.json(reader.leaders());
  });

  app.get("/api/stats/team/:abbrev", (c) => {
    const auth = signedIn(c);
    if (auth instanceof Response) return auth;
    const abbrev = (c.req.param("abbrev") ?? "").toUpperCase();
    if (!/^[A-Z]{2,4}$/.test(abbrev)) return err(c, 400, "Use a team code such as EDM.");
    return c.json(reader.team(abbrev));
  });

  app.get("/api/stats/table", (c) => {
    const auth = signedIn(c);
    if (auth instanceof Response) return auth;
    const entity = c.req.query("entity") ?? "skater";
    if (entity !== "skater" && entity !== "goalie") return err(c, 400, "entity is skater or goalie.");
    const dir = c.req.query("dir");
    const team = (c.req.query("team") ?? "").toUpperCase();
    return c.json(reader.table({
      entity, sort: c.req.query("sort") || undefined, dir: dir === "asc" || dir === "desc" ? dir : undefined,
      position: c.req.query("position") || undefined, team: /^[A-Z]{2,4}$/.test(team) ? team : undefined,
      rookies: c.req.query("rookies") === "1" || c.req.query("rookies") === "true", q: (c.req.query("q") ?? "").slice(0, 40) || undefined,
      limit: Number(c.req.query("limit")) || undefined, offset: Number(c.req.query("offset")) || undefined,
    }));
  });

  app.get("/api/admin/stats", (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    return c.json({
      schedule: stats.scheduled ? "on" : "off",
      categories: stats.categories.spec,
      runs: stats.db.runs(20).map(run),
      tables: stats.db.tables().map((t) => ({ name: t.name, level: t.level, rows: t.rows, columns: t.columns.length, updated_at: iso(t.updated_at) })),
    });
  });

  app.get("/api/admin/stats/runs/:id", (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    const r = stats.db.run(Number(c.req.param("id")));
    if (!r) return err(c, 404, "No such run.");
    return c.json({ run: run(r), items: stats.db.runItems(r.id) });
  });

  app.get("/api/admin/stats/leaders", (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    const board = c.req.query("board") || undefined;
    return c.json({ leaders: stats.db.leaders(board, Number(c.req.query("season")) || undefined, Number(c.req.query("game_type")) || undefined) });
  });

  app.get("/api/admin/stats/tables/:name", (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    const name = c.req.param("name") ?? "";
    const info = SAFE_NAME.test(name) ? stats.db.table(name) : undefined;
    if (!info) return err(c, 404, "No such table.");
    const dir = c.req.query("dir") === "asc" ? "asc" : "desc";
    const rows = stats.db.rowsOf(name, {
      limit: Number(c.req.query("limit")) || 50, offset: Number(c.req.query("offset")) || 0, sort: c.req.query("sort") || undefined, dir,
    });
    return c.json({ name, columns: JSON.parse(info.columns), rows });
  });

  app.get("/api/admin/stats/endpoints", (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    return c.json({ endpoints: stats.db.endpoints().map((e) => ({ ...e, updated_at: iso(e.updated_at) })) });
  });

  app.post("/api/admin/stats/pull", async (c) => {
    const auth = admin(c);
    if (auth instanceof Response) return auth;
    const body = (await readJson(c, true)) ?? {};
    const date = typeof body.date === "string" && /^\d{4}-\d{2}-\d{2}$/.test(body.date) ? body.date : undefined;
    const gameId = Number.isInteger(body.game_id) ? (body.game_id as number) : undefined;
    void stats.collector.pull({
      trigger: "manual", leaders: body.leaders !== false, season: body.season !== false,
      games: gameId ? { gameIds: [gameId] } : date ? { from: date, to: date } : undefined,
    }).catch(() => undefined);
    ctx.log("stats.pull_requested", { by: auth.user.username });
    return c.json({ started: true }, 202);
  });
}
