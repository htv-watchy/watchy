import { test } from "node:test";
import assert from "node:assert/strict";
import { imageInfo } from "../src/images.ts";
import { AVATAR_MAX_BYTES } from "../src/profile.ts";
import { ORIGIN, appDevice, setup } from "./helpers.ts";

function signedIn() {
  const s = setup();
  const user = s.addUser("alice", "correct horse");
  const { token } = s.store.addDevice(user.id, appDevice as never);
  const { token: cookie } = s.store.addDevice(user.id, { kind: "web", name: "Safari on Mac", platform: "web", version: "" } as never, true);
  return { ...s, user, token, cookie };
}

// A PNG header: signature, IHDR length and type, then width and height.
function png(w: number, h: number, extra = 0) {
  const b = new Uint8Array(33 + extra);
  b.set([0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]);
  new DataView(b.buffer).setUint32(16, w);
  new DataView(b.buffer).setUint32(20, h);
  return b;
}
function jpeg(w: number, h: number) {
  // SOI, an APP0 segment, then SOF0 with height and width.
  return new Uint8Array([0xff, 0xd8, 0xff, 0xe0, 0, 4, 0, 0, 0xff, 0xc0, 0, 11, 8, h >> 8, h & 255, w >> 8, w & 255, 3, 0, 0, 0]);
}

const put = (s: ReturnType<typeof signedIn>, body: Uint8Array, headers: Record<string, string> = {}) =>
  s.app.request("/api/me/avatar", { method: "PUT", body: body as Uint8Array<ArrayBuffer>, headers: { authorization: `Bearer ${s.token}`, "content-type": "image/png", ...headers } });

test("imageInfo reads the type and size from the file, not the name", () => {
  assert.deepEqual(imageInfo(png(512, 400)), { type: "image/png", width: 512, height: 400 });
  assert.deepEqual(imageInfo(jpeg(300, 200)), { type: "image/jpeg", width: 300, height: 200 });
  assert.equal(imageInfo(new TextEncoder().encode("<svg xmlns='http://www.w3.org/2000/svg'/>")), undefined);
});

test("a new account has no display name and a letter avatar", async () => {
  const s = signedIn();
  const me = await (await s.req("GET", "/api/me", { cookie: s.cookie })).json();
  assert.equal(me.display_name, null);
  assert.deepEqual(me.avatar, { kind: "letter" });
  const p = await (await s.req("GET", "/api/me/profile", { token: s.token })).json();
  assert.deepEqual(p, { display_name: null, avatar: { kind: "letter" } });
});

test("display name is trimmed, optional and capped at 40 characters", async () => {
  const s = signedIn();
  let r = await s.req("PATCH", "/api/me/profile", { token: s.token, body: { display_name: "  Marcus \n Fan " } });
  assert.equal((await r.json()).display_name, "Marcus Fan");
  r = await s.req("PATCH", "/api/me/profile", { token: s.token, body: { display_name: "x".repeat(41) } });
  assert.equal(r.status, 400);
  r = await s.req("PATCH", "/api/me/profile", { token: s.token, body: { display_name: "   " } });
  assert.equal((await r.json()).display_name, null);
});

test("the cookie session needs our Origin to change the profile", async () => {
  const s = signedIn();
  let r = await s.req("PATCH", "/api/me/profile", { cookie: s.cookie, body: { display_name: "M" } });
  assert.equal(r.status, 403);
  r = await s.req("PATCH", "/api/me/profile", { cookie: s.cookie, origin: ORIGIN, body: { display_name: "M" } });
  assert.equal(r.status, 200);
});

test("an icon avatar must be on the list", async () => {
  const s = signedIn();
  let r = await s.req("PATCH", "/api/me/profile", { token: s.token, body: { avatar: { kind: "icon", icon: "hockey" } } });
  assert.deepEqual((await r.json()).avatar, { kind: "icon", icon: "hockey" });
  r = await s.req("PATCH", "/api/me/profile", { token: s.token, body: { avatar: { kind: "icon", icon: "../../etc" } } });
  assert.equal(r.status, 400);
  r = await s.req("PATCH", "/api/me/profile", { token: s.token, body: { avatar: { kind: "letter" } } });
  assert.deepEqual((await r.json()).avatar, { kind: "letter" });
});

test("an uploaded image is checked, stored and served back with a versioned URL", async () => {
  const s = signedIn();
  const img = png(512, 512, 100);
  const r = await put(s, img);
  assert.equal(r.status, 200);
  const { avatar } = await r.json();
  assert.equal(avatar.kind, "image");
  assert.match(avatar.url, /^\/api\/me\/avatar\?v=[0-9a-f]{16}$/);
  const got = await s.app.request(avatar.url, { headers: { authorization: `Bearer ${s.token}` } });
  assert.equal(got.status, 200);
  assert.equal(got.headers.get("content-type"), "image/png");
  assert.match(got.headers.get("cache-control")!, /immutable/);
  assert.deepEqual(new Uint8Array(await got.arrayBuffer()), img);
  // Picking an icon drops the image.
  await s.req("PATCH", "/api/me/profile", { token: s.token, body: { avatar: { kind: "icon", icon: "star" } } });
  assert.equal(s.store.avatarImage(s.user.id), undefined);
  assert.equal((await s.app.request("/api/me/avatar", { headers: { authorization: `Bearer ${s.token}` } })).status, 404);
});

test("uploads over 512 px, over the byte limit or not an image are refused", async () => {
  const s = signedIn();
  assert.equal((await put(s, png(513, 100))).status, 400);
  assert.equal((await put(s, png(100, 100, AVATAR_MAX_BYTES))).status, 413);
  assert.equal((await put(s, new TextEncoder().encode("<svg/>"), { "content-type": "image/png" })).status, 415);
  assert.equal(s.store.avatarImage(s.user.id), undefined);
});

test("JPEG uploads work and the type comes from the bytes", async () => {
  const s = signedIn();
  const r = await put(s, jpeg(200, 200), { "content-type": "image/png" });
  assert.equal(r.status, 200);
  const got = await s.app.request("/api/me/avatar", { headers: { authorization: `Bearer ${s.token}` } });
  assert.equal(got.headers.get("content-type"), "image/jpeg");
});

test("DELETE /api/me/avatar goes back to the letter", async () => {
  const s = signedIn();
  await put(s, png(64, 64));
  const r = await s.app.request("/api/me/avatar", { method: "DELETE", headers: { authorization: `Bearer ${s.token}` } });
  assert.deepEqual((await r.json()).avatar, { kind: "letter" });
});

test("prefs default, merge, reset with null and reject bad values", async () => {
  const s = signedIn();
  let p = await (await s.req("GET", "/api/me/prefs", { token: s.token })).json();
  assert.equal(p.autoplay, true);
  assert.deepEqual(p.favourite_teams, []);
  let r = await s.req("PATCH", "/api/me/prefs", { token: s.token, body: { start_muted: true, favourite_teams: ["EDM", "TOR"] } });
  p = await r.json();
  assert.equal(p.start_muted, true);
  assert.deepEqual(p.favourite_teams, ["EDM", "TOR"]);
  assert.equal(s.store.userById(s.user.id)!.prefs, JSON.stringify({ start_muted: true, favourite_teams: ["EDM", "TOR"] }));
  r = await s.req("PATCH", "/api/me/prefs", { token: s.token, body: { start_muted: null } });
  assert.equal((await r.json()).start_muted, false);
  for (const bad of [{ autoplay: "yes" }, { time_format: "13h" }, { favourite_teams: ["toronto"] }, { favourite_teams: ["TOR", "TOR"] }, { colour: "red" }]) {
    assert.equal((await s.req("PATCH", "/api/me/prefs", { token: s.token, body: bad })).status, 400, JSON.stringify(bad));
  }
});

test("revoke-others signs out every other device and keeps this one", async () => {
  const s = signedIn();
  s.store.addDevice(s.user.id, appDevice as never);
  const r = await s.req("POST", "/api/devices/revoke-others", { cookie: s.cookie, origin: ORIGIN });
  assert.deepEqual(await r.json(), { revoked: 2 });
  assert.equal((await s.req("GET", "/api/me/prefs", { token: s.token })).status, 401);
  assert.equal((await s.req("GET", "/api/me", { cookie: s.cookie })).status, 200);
});
