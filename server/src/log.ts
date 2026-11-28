// One JSON object per line. Callers pass event names and small fields only: never the
// secret, passwords, tokens, codes, challenges or request bodies (docs/pi-auth-service.md →
// Security rules). redact() is a second line of defence for the stream secret.

export type Fields = Record<string, unknown>;
export type Logger = (event: string, fields?: Fields, level?: "info" | "warn" | "error") => void;

export function createLogger(secret: string, write: (line: string) => void = (l) => process.stdout.write(l + "\n")): Logger {
  return (event, fields = {}, level = "info") => {
    let line = JSON.stringify({ ts: new Date().toISOString(), level, event, ...fields }, (_k, v) =>
      v instanceof Error ? { name: v.name, message: v.message } : v,
    );
    if (secret.length >= 4) line = line.split(secret).join("[redacted]");
    line = line.replace(/wdt_[A-Za-z0-9_-]{20,}/g, "wdt_[redacted]");
    write(line);
  };
}

export const silentLogger: Logger = () => {};
