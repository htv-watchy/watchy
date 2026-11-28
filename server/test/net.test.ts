import { test } from "node:test";
import assert from "node:assert/strict";
import { createClientIp } from "../src/net.ts";
import { createLogger } from "../src/log.ts";
import { loadConfig } from "../src/config.ts";
import { browserName, parseDevice } from "../src/devices.ts";
import { USER_CODE_ALPHABET, newUserCode, normalizeUserCode } from "../src/crypto.ts";

test("client IP uses X-Forwarded-For only behind a trusted proxy", () => {
  const ip = createClientIp(["172.16.0.0/12", "::1"]);
  assert.equal(ip("203.0.113.1", "1.2.3.4"), "203.0.113.1");
  assert.equal(ip("172.18.0.2", "1.2.3.4"), "1.2.3.4");
  assert.equal(ip("::ffff:172.18.0.2", "6.6.6.6, 1.2.3.4"), "1.2.3.4");
  assert.equal(ip("172.18.0.2", "1.2.3.4, 172.18.0.9"), "1.2.3.4");
  assert.equal(ip("::1", "2001:db8::1"), "2001:db8::1");
  assert.equal(ip("172.18.0.2", undefined), "172.18.0.2");
  assert.equal(createClientIp([])("172.18.0.2", "1.2.3.4"), "172.18.0.2");
  assert.throws(() => createClientIp(["nope"]));
});

test("the logger redacts the secret and device tokens", () => {
  const lines: string[] = [];
  const log = createLogger("topsecretpath", (l) => void lines.push(l));
  log("x", { a: "https://tv.zuxi.me/topsecretpath/guide.xml", t: "wdt_" + "a".repeat(43) });
  assert.ok(!lines[0]!.includes("topsecretpath"));
  assert.ok(!lines[0]!.includes("a".repeat(43)));
});

test("config defaults follow the contract", () => {
  const c = loadConfig({});
  assert.equal(c.htvBaseUrl, "https://tv.zuxi.me");
  assert.equal(c.publicOrigin, "https://key.zuxi.me");
  assert.equal(c.rpId, "key.zuxi.me");
  assert.equal(c.keyDb, "/data/key.db");
  assert.equal(c.port, 8790);
  assert.deepEqual(c.allowedReturnOrigins, ["https://watchy.zuxi.me"]);
  assert.equal(loadConfig({ HTV_BASE_URL: "https://tv.example/" }).htvBaseUrl, "https://tv.example");
});

test("user codes use the TV alphabet and ignore case and dashes", () => {
  for (let i = 0; i < 200; i++) {
    const c = newUserCode();
    assert.equal(c.length, 8);
    for (const ch of c) assert.ok(USER_CODE_ALPHABET.includes(ch));
  }
  assert.equal(normalizeUserCode("wxyz-2345"), "WXYZ2345");
});

test("device names fall back to the platform and browsers get readable names", () => {
  assert.deepEqual(parseDevice({ kind: "tv", platform: "tizen" }), { kind: "tv", platform: "tizen", name: "Samsung TV", version: "" });
  assert.equal(parseDevice(undefined), undefined);
  assert.equal(parseDevice({ kind: "tv" }), null);
  assert.equal(browserName("Mozilla/5.0 (iPhone; CPU iPhone OS 18_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/18.0 Mobile/15E148 Safari/604.1"), "Safari on iPhone");
  assert.equal(browserName("Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0 Safari/537.36 Edg/131.0"), "Edge on Windows");
});
