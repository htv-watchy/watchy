import { test } from "node:test";
import assert from "node:assert/strict";
import bcrypt from "bcryptjs";
import { runAdmin } from "../src/admin.ts";
import { parseUserList } from "../src/htvusers.ts";
import { createPasswords } from "../src/passwords.ts";
import { appDevice, setup } from "./helpers.ts";

function cli(s: ReturnType<typeof setup>, answers: string[] = [], files: Record<string, string> = {}) {
  const out: string[] = [];
  const errs: string[] = [];
  const run = (...argv: string[]) =>
    runAdmin(argv, s.store, s.config, createPasswords(4), {
      out: (l) => void out.push(l),
      err: (l) => void errs.push(l),
      readPassword: async () => answers.shift() ?? "",
      readFile: (p) => files[p] ?? "",
    });
  return { run, out, errs };
}

test("add without --password prints a one-time setup link valid for 24 hours", async () => {
  const s = setup();
  const c = cli(s);
  assert.equal(await c.run("add", "Alice"), 0);
  const link = c.out.find((l) => l.startsWith("https://key.zuxi.me/setup?t="))!;
  const t = new URL(link).searchParams.get("t")!;
  assert.equal(s.store.setupTokenUser(t)?.username, "alice");
  assert.equal(s.store.userByName("alice")!.password_hash, "");
  s.clock.advance(24 * 60 * 60 * 1000 + 1);
  assert.equal(s.store.setupTokenUser(t), undefined);
  assert.equal(await c.run("add", "alice"), 1);
  assert.equal(await c.run("add", "bad name!"), 1);
});

test("add --password and passwd set a bcrypt password that signs in", async () => {
  const s = setup();
  const c = cli(s, ["long enough pw", "long enough pw", "short", "another password", "another password"]);
  assert.equal(await c.run("add", "bob", "--password"), 0);
  assert.ok(bcrypt.compareSync("long enough pw", s.store.userByName("bob")!.password_hash));
  assert.equal(await c.run("passwd", "bob"), 1); // too short
  assert.match(c.errs.at(-1)!, /at least 10/);
  assert.equal(await c.run("passwd", "bob"), 0);
  const res = await s.req("POST", "/auth/key", { body: { username: "bob", password: "another password" } });
  assert.equal(res.status, 200);
});

test("list, devices, revoke and remove", async () => {
  const s = setup();
  const c = cli(s);
  s.addUser("alice", "correct horse");
  const { token, device_id } = await (await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device: appDevice } })).json();
  assert.equal(await c.run("list"), 0);
  assert.match(c.out.at(-1)!, /^alice\tpassword\t1 device\t/);
  assert.equal(await c.run("devices", "alice"), 0);
  assert.match(c.out.at(-1)!, new RegExp(`^${device_id}\tapp\tmacos\tTest Mac\t.*signed in$`));
  assert.equal(await c.run("revoke", device_id), 0);
  assert.equal((await s.req("POST", "/api/refresh", { token })).status, 401);
  assert.equal(await c.run("revoke", device_id), 1);
  assert.equal(await c.run("remove", "alice"), 0);
  assert.equal(s.store.userByName("alice"), undefined);
  assert.equal(await c.run("remove", "alice"), 1);
});

test("remove signs out every device", async () => {
  const s = setup();
  const c = cli(s);
  s.addUser("alice", "correct horse");
  const { token } = await (await s.req("POST", "/api/password", { body: { username: "alice", password: "correct horse", device: appDevice } })).json();
  await c.run("remove", "alice");
  assert.match(c.out.at(-1)!, /Signed out 1 device/);
  assert.equal((await s.req("POST", "/api/refresh", { token })).status, 401);
});

test("import-htv-users imports bcrypt users, gives the rest a setup link and leaves existing users alone", async () => {
  const hash = bcrypt.hashSync("correct horse", 4);
  const s = setup({ HTV_USERS: `alice:${hash},Bob:${hash}` });
  s.addUser("bob", "other password 1");
  const c = cli(s, [], { "/v1/users": `# v1 list\ncarol:${hash}\ndave:plaintext-or-sha\n` });
  assert.equal(await c.run("import-htv-users", "--file", "/v1/users"), 0);
  assert.deepEqual(c.out.map((l) => l.split(":")[0]), ["alice", "bob", "carol", "dave"]);
  assert.match(c.out[3]!, /setup link: https:\/\/key\.zuxi\.me\/setup\?t=/);
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "carol", password: "correct horse" } })).status, 200);
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "bob", password: "correct horse" } })).status, 401);
  assert.equal(s.store.userByName("dave")!.password_hash, "");
});

test("$2y$ hashes are read as bcrypt", async () => {
  const hash = bcrypt.hashSync("correct horse", 4).replace(/^\$2b\$/, "$2y$");
  const s = setup({ HTV_USERS: `erin:${hash}` });
  await cli(s).run("import-htv-users");
  assert.equal((await s.req("POST", "/auth/key", { body: { username: "erin", password: "correct horse" } })).status, 200);
});

test("parseUserList reads commas, lines and comments", () => {
  assert.deepEqual(parseUserList(" A:h1, b:h2\n# skip:me\nc:h3 # note\n\nnocolon"), [
    { username: "a", hash: "h1" }, { username: "b", hash: "h2" }, { username: "c", hash: "h3" },
  ]);
});
