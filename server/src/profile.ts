// Profile settings shared by every client: the optional display name, the avatar and the
// viewing preferences. Contract: docs/pi-auth-service.md → Profile, avatar and preferences.

/** Phosphor icon names a person can pick as their avatar (Regular weight in every app). */
export const AVATAR_ICONS = [
  "hockey", "trophy", "star", "lightning", "fire", "snowflake", "rocket", "crown",
  "ghost", "cat", "dog", "bird", "smiley", "popcorn", "game-controller", "heart",
] as const;
export type AvatarIcon = (typeof AVATAR_ICONS)[number];

/** Largest avatar upload in bytes, after the client has resized it. */
export const AVATAR_MAX_BYTES = 512 * 1024;
/** Largest avatar width and height in pixels. */
export const AVATAR_MAX_PX = 512;
export const DISPLAY_NAME_MAX = 40;

/** Trims and folds whitespace; control characters become spaces. "" means no display name. */
export const cleanDisplayName = (v: string) =>
  v.replace(/[\u0000-\u001f\u007f-\u009f\u2028\u2029]/g, " ").replace(/\s+/g, " ").trim();

export type Prefs = {
  autoplay: boolean;
  start_muted: boolean;
  auto_switch: boolean;
  preferred_feed: "any" | "home" | "away";
  time_format: "12h" | "24h";
  start_view: "home" | "schedule" | "guide";
  favourite_teams: string[];
};

export const DEFAULT_PREFS: Prefs = {
  autoplay: true,
  start_muted: false,
  auto_switch: true,
  preferred_feed: "any",
  time_format: "12h",
  start_view: "home",
  favourite_teams: [],
};

const ENUMS: Partial<Record<keyof Prefs, readonly string[]>> = {
  preferred_feed: ["any", "home", "away"],
  time_format: ["12h", "24h"],
  start_view: ["home", "schedule", "guide"],
};
const MAX_TEAMS = 12;
const TEAM_RE = /^[A-Z]{2,4}$/;

/** Stored prefs over the defaults. Unknown or invalid stored values fall back to the default. */
export function readPrefs(raw: string | null): Prefs {
  let stored: Record<string, unknown> = {};
  try { stored = raw ? (JSON.parse(raw) as Record<string, unknown>) : {}; } catch { /* default */ }
  const out = { ...DEFAULT_PREFS };
  for (const key of Object.keys(DEFAULT_PREFS) as (keyof Prefs)[]) {
    if (key in stored && checkPref(key, stored[key]) === undefined) (out as Record<string, unknown>)[key] = stored[key];
  }
  return out;
}

/** An error message for a bad value, or undefined when it is valid. */
function checkPref(key: keyof Prefs, v: unknown): string | undefined {
  const d = DEFAULT_PREFS[key];
  if (typeof d === "boolean") return typeof v === "boolean" ? undefined : `${key} must be true or false.`;
  if (key === "favourite_teams") {
    if (!Array.isArray(v) || v.length > MAX_TEAMS || !v.every((t) => typeof t === "string" && TEAM_RE.test(t))) {
      return `favourite_teams must be up to ${MAX_TEAMS} team codes like "TOR".`;
    }
    return new Set(v).size === v.length ? undefined : "favourite_teams has a team twice.";
  }
  const allowed = ENUMS[key]!;
  return typeof v === "string" && allowed.includes(v) ? undefined : `${key} must be one of ${allowed.join(", ")}.`;
}

/**
 * Applies a partial update: each key sets that preference; null resets it to the default.
 * Returns the new prefs, or the first error. Unknown keys are an error, so typos don't vanish.
 */
export function mergePrefs(current: Prefs, patch: Record<string, unknown>): { prefs: Prefs } | { error: string } {
  const next: Record<string, unknown> = { ...current };
  for (const [key, v] of Object.entries(patch)) {
    if (!(key in DEFAULT_PREFS)) return { error: `Unknown preference: ${key}.` };
    const k = key as keyof Prefs;
    if (v === null) { next[k] = DEFAULT_PREFS[k]; continue; }
    const problem = checkPref(k, v);
    if (problem) return { error: problem };
    next[k] = v;
  }
  return { prefs: next as Prefs };
}

/** Only the values that differ from the defaults are stored, so a new default reaches everyone. */
export function storedPrefs(p: Prefs): string {
  const out: Record<string, unknown> = {};
  for (const key of Object.keys(DEFAULT_PREFS) as (keyof Prefs)[]) {
    if (JSON.stringify(p[key]) !== JSON.stringify(DEFAULT_PREFS[key])) out[key] = p[key];
  }
  return JSON.stringify(out);
}
