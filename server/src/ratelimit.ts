// In memory, per process: one key backend serves every client, so that's enough.

export type Limiter = ReturnType<typeof createLimiter>;

export function createLimiter(max: number, windowMs: number, now: () => number = Date.now) {
  const hits = new Map<string, { n: number; reset: number }>();
  const sweep = () => {
    if (hits.size < 5000) return;
    const t = now();
    for (const [k, v] of hits) if (v.reset <= t) hits.delete(k);
  };
  return {
    /** True when the key has used up its allowance in the current window. */
    blocked(key: string): boolean {
      const h = hits.get(key);
      return !!h && h.reset > now() && h.n >= max;
    },
    hit(key: string) {
      sweep();
      const t = now();
      const h = hits.get(key);
      if (!h || h.reset <= t) hits.set(key, { n: 1, reset: t + windowMs });
      else h.n++;
    },
    clear: (key: string) => void hits.delete(key),
  };
}

export const FIFTEEN_MINUTES = 15 * 60 * 1000;
