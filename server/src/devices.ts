import { DEVICE_KINDS, PLATFORMS, type Device, type DeviceInfo, type DeviceKind, type Platform } from "./store.ts";

const PLATFORM_NAMES: Record<Platform, string> = {
  web: "Browser", macos: "Mac", windows: "Windows PC", linux: "Linux PC", ios: "iPhone",
  android: "Android phone", androidtv: "Android TV", tizen: "Samsung TV",
};

const clean = (v: unknown, max: number) =>
  typeof v === "string" ? v.replace(/[\u0000-\u001f\u007f]/g, " ").replace(/\s+/g, " ").trim().slice(0, max) : "";

/**
 * Reads the `device` object apps send when they sign in. Returns undefined when it's missing
 * and null when it's there but malformed (a 400).
 */
export function parseDevice(v: unknown, fallbackKind?: DeviceKind): DeviceInfo | null | undefined {
  if (v === undefined || v === null) return undefined;
  if (typeof v !== "object" || Array.isArray(v)) return null;
  const d = v as Record<string, unknown>;
  const kind = (d.kind ?? fallbackKind) as DeviceKind;
  const platform = d.platform as Platform;
  if (!DEVICE_KINDS.includes(kind) || !PLATFORMS.includes(platform)) return null;
  if (d.name !== undefined && typeof d.name !== "string") return null;
  if (d.version !== undefined && typeof d.version !== "string") return null;
  return { kind, platform, name: clean(d.name, 80) || PLATFORM_NAMES[platform], version: clean(d.version, 40) };
}

/** A readable name for a key.zuxi.me browser session, such as "Safari on iPhone". */
export function browserName(ua: string | undefined): string {
  const s = ua ?? "";
  const browser = /Edg\//.test(s) ? "Edge" : /Firefox\//.test(s) ? "Firefox" : /OPR\//.test(s) ? "Opera"
    : /Chrome\//.test(s) ? "Chrome" : /Safari\//.test(s) ? "Safari" : "Browser";
  const os = /iPhone/.test(s) ? "iPhone" : /iPad/.test(s) ? "iPad" : /Android/.test(s) ? "Android"
    : /Mac OS X|Macintosh/.test(s) ? "Mac" : /Windows/.test(s) ? "Windows" : /CrOS/.test(s) ? "ChromeOS"
    : /Linux/.test(s) ? "Linux" : "";
  return os ? `${browser} on ${os}` : browser;
}

const iso = (t: number | null) => (t === null ? null : new Date(t).toISOString());

export const deviceJson = (d: Device, currentId?: string) => ({
  id: d.id, kind: d.kind, name: d.name, platform: d.platform,
  created_at: iso(d.created_at), last_seen_at: iso(d.last_seen_at), current: d.id === currentId,
});

export { iso };
