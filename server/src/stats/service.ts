// Wires the stats collector together: its database, the polite feed client and the categories.

import type { Config } from "../config.ts";
import type { Logger } from "../log.ts";
import { parseCategories } from "./catalog.ts";
import { createCollector } from "./collector.ts";
import { openStatsDb } from "./db.ts";
import { createFeed, type Fetch, type Sleep } from "./feed.ts";

export function createStats(o: { config: Config; log: Logger; now?: () => number; fetch?: Fetch; sleep?: Sleep }) {
  const db = openStatsDb(o.config.statsDb, o.now);
  const categories = parseCategories(o.config.statsCategories);
  const feed = createFeed({ fetch: o.fetch, sleep: o.sleep, now: o.now, gapMs: o.config.statsGapMs });
  const collector = createCollector({ db, feed, log: o.log, categories, now: o.now });
  return {
    db, categories, collector,
    start: () => collector.start({ enabled: o.config.statsSchedule, nightlyHourUtc: o.config.statsNightlyHourUtc }),
    scheduled: o.config.statsSchedule,
  };
}

export type Stats = ReturnType<typeof createStats>;
