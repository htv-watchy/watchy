// GET /api/previews: the short game descriptions (docs/game-previews.md). Signed-in callers only,
// like the stream info. Reads the cache; it never calls the model.

import type { Hono } from "hono";
import { authenticate, type Ctx, type Env } from "../http.ts";
import type { Previews } from "../previews/service.ts";

export function registerPreviews(app: Hono<Env>, ctx: Ctx, previews: Previews) {
  app.get("/api/previews", (c) => {
    const auth = authenticate(c, ctx);
    if (auth instanceof Response) return auth;
    return c.json({ previews: previews.current() });
  });
}
