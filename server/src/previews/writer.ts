// Writes lines 2 and 3 of a game preview (team streaks, player notes) from the facts in nhl.ts,
// and nothing else. Line 1 (the matchup) is built from the schedule, not by a model.
//
// Claude Haiku writes first. A line that mentions a number or name the facts don't contain is
// thrown away; then Claude Sonnet tries once, and if its line fails too, the plain facts are used.

import Anthropic from "@anthropic-ai/sdk";
import type { Facts } from "./nhl.ts";

export const MODELS = {
  "claude-haiku-5-5": { input: 0.1, output: 0.5 },
  "claude-sonnet-5-5": { input: 2, output: 10 },
} as const;
export type Model = keyof typeof MODELS;
export const FIRST: Model = "claude-haiku-5-5";
export const SECOND: Model = "claude-sonnet-5-5";

export type Usage = { model: Model; input_tokens: number; output_tokens: number };
export type Lines = { team_streaks: string | null; player_notes: string | null };
export type WriteResult =
  | { ok: true; lines: Lines; usage: Usage[]; checked: boolean }
  | { ok: false; reason: "rate_limited" | "auth" | "error"; usage: Usage[] };

export type Writer = (facts: Facts) => Promise<WriteResult>;

/** USD for one call. */
export const cost = (u: Usage) => (u.input_tokens * MODELS[u.model].input + u.output_tokens * MODELS[u.model].output) / 1e6;

const SYSTEM = `You write two short lines for an NHL game preview in a TV guide.

You get two lists of facts: team streaks and player notes. Rewrite each list as one smooth line.
- Use only the facts given. Never add a name, number, date, record, streak, opponent, injury, storyline or opinion that isn't stated.
- team_streaks: one sentence, at most 25 words, covering the team facts. Empty string if the list is empty.
- player_notes: one or two sentences, at most 30 words, covering the player facts. Empty string if the list is empty.
- A milestone is only in reach: say the player could reach it tonight or is N away, never that they will.
- Plain text, numbers as digits exactly as given, no markdown or emoji, no predictions or betting talk.`;

const SCHEMA = {
  type: "object",
  properties: { team_streaks: { type: "string" }, player_notes: { type: "string" } },
  required: ["team_streaks", "player_notes"],
  additionalProperties: false,
};

export function factsText(f: Facts): string {
  const team = f.teamNotes.length ? f.teamNotes.map((t) => `- ${t}`).join("\n") : "(none)";
  const players = f.playerNotes.length ? f.playerNotes.map((p) => `- ${p.text}`).join("\n") : "(none)";
  return `Game: ${f.away.name} at ${f.home.name}\n\nTeam streaks:\n${team}\n\nPlayer notes:\n${players}`;
}

/** Every number in `text` must appear in the facts. Catches invented stats. */
export function numbersSupported(text: string, facts: string): boolean {
  const known = new Set(facts.match(/\d+/g) ?? []);
  for (const n of text.match(/\d+/g) ?? []) if (!known.has(n)) return false;
  return true;
}

/** Capitalised words, other than a sentence's first word, must appear in the facts. Catches invented names. */
export function namesSupported(text: string, facts: string): boolean {
  const norm = (w: string) => w.toLowerCase().replace(/['’]s$/, "").replace(/[.'’-]+$/, "");
  const known = new Set((facts.match(/[\p{L}'’.-]+/gu) ?? []).map(norm));
  for (const sentence of text.split(/(?<=[.!?;:])\s+/)) {
    const words = sentence.match(/[\p{L}][\p{L}'’.-]*/gu) ?? [];
    for (const w of words.slice(1)) if (/^\p{Lu}/u.test(w) && !known.has(norm(w))) return false;
  }
  return true;
}

/** A line the facts back up, or undefined. */
export function checkLine(raw: string, facts: string, maxLen: number): string | undefined {
  const t = raw.replace(/\s+/g, " ").replace(/^["“]|["”]$/g, "").trim();
  if (!t || t.length > maxLen || /[*#`_]|https?:/.test(t)) return undefined;
  return numbersSupported(t, facts) && namesSupported(t, facts) ? t : undefined;
}

/** The plain fallback for a line: the facts themselves, joined. */
export const plainLines = (f: Facts): Lines => ({
  team_streaks: f.teamNotes.length ? f.teamNotes.join(". ") + "." : null,
  player_notes: f.playerNotes.length ? f.playerNotes.map((p) => p.text).join(". ") + "." : null,
});

type Client = Pick<Anthropic, "messages">;

async function ask(client: Client, model: Model, input: string): Promise<{ raw?: Lines; usage?: Usage } | { fail: "rate_limited" | "auth" | "error" }> {
  let msg: Anthropic.Message;
  try {
    msg = await client.messages.create({
      model,
      max_tokens: 4000,
      system: SYSTEM,
      output_config: { effort: "low", format: { type: "json_schema", schema: SCHEMA } },
      messages: [{ role: "user", content: input }],
    });
  } catch (e) {
    if (e instanceof Anthropic.RateLimitError) return { fail: "rate_limited" };
    if (e instanceof Anthropic.AuthenticationError || e instanceof Anthropic.PermissionDeniedError) return { fail: "auth" };
    return { fail: "error" };
  }
  const usage = { model, input_tokens: msg.usage.input_tokens, output_tokens: msg.usage.output_tokens };
  if (msg.stop_reason !== "end_turn") return { usage };
  try {
    const v = JSON.parse(msg.content.map((b) => (b.type === "text" ? b.text : "")).join("")) as Record<string, unknown>;
    const str = (x: unknown) => (typeof x === "string" ? x : "");
    return { usage, raw: { team_streaks: str(v.team_streaks), player_notes: str(v.player_notes) } };
  } catch {
    return { usage };
  }
}

export function createWriter(apiKey: string, client?: Client): Writer | undefined {
  if (!apiKey && !client) return undefined;
  const anthropic = client ?? new Anthropic({ apiKey, maxRetries: 1, timeout: 60_000 });
  return async (f) => {
    const input = factsText(f);
    const plain = plainLines(f);
    const usage: Usage[] = [];
    const check = (raw: Lines | undefined): Lines | undefined => {
      if (!raw) return undefined;
      const team = plain.team_streaks ? checkLine(raw.team_streaks ?? "", input, 220) : null;
      const players = plain.player_notes ? checkLine(raw.player_notes ?? "", input, 260) : null;
      return team === undefined || players === undefined ? undefined : { team_streaks: team, player_notes: players };
    };
    for (const model of [FIRST, SECOND]) {
      const r = await ask(anthropic, model, input);
      if ("fail" in r) {
        if (usage.length) break; // the first model's text was rejected: use the plain facts
        return { ok: false, reason: r.fail, usage };
      }
      if (r.usage) usage.push(r.usage);
      const lines = check(r.raw);
      if (lines) return { ok: true, lines, usage, checked: true };
    }
    return { ok: true, lines: plain, usage, checked: false };
  };
}
