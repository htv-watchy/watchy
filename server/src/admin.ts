// Admin CLI: `docker exec -it key node src/admin.ts <command>`. The admin account also manages
// the sign-up allowlist on /admin.
// See docs/pi-auth-service.md → Account store and admin CLI.

import { readFileSync } from "node:fs";
import { loadConfig, type Config } from "./config.ts";
import { iso } from "./devices.ts";
import { USERNAME_RE, importUsers } from "./htvusers.ts";
import { checkNewPassword, createPasswords, type Passwords } from "./passwords.ts";
import { openStore, type Store } from "./store.ts";
import { cleanEmail } from "./routes/email.ts";
import { previewTables } from "./previews/service.ts";
import { STATS_USAGE, runStatsAdmin } from "./stats/admin.ts";

const USAGE = `Usage: node src/admin.ts <command>

  add <user> [--password]   Add a user. Without --password, prints a one-time setup link (24 hours)
  remove <user>             Remove the user, their devices and their passkeys
  passwd <user>             Set or change a password
  setup-link <user>         Print a new one-time setup link (24 hours) for an existing user
  list                      List users
  devices <user>            List a user's devices
  revoke <device-id>        Sign out one device
  make-admin <user>         Make the user the admin (manages the sign-up allowlist on /admin)
  allow <email>             Let this email sign up on /signup
  disallow <email>          Take an email off the sign-up allowlist
  allowlist                 List the emails that can sign up
  previews-cost             Game preview spend per day (last 14 days) and this month
  import-htv-users [--file <path>]
                            Import users from HTV_USERS and, with --file, the v1 user list
                            (user:bcrypt-hash pairs). Existing users are left alone.
${STATS_USAGE}`;

export type AdminIo = {
  out: (s: string) => void;
  err: (s: string) => void;
  /** Asks for a password without echoing it. */
  readPassword: (prompt: string) => Promise<string>;
  readFile: (path: string) => string;
};

export async function runAdmin(argv: string[], store: Store, config: Config, passwords: Passwords, io: AdminIo): Promise<number> {
  const [cmd, ...args] = argv;
  if (cmd?.startsWith("stats-")) return runStatsAdmin(argv, config, io);
  const flags = new Set(args.filter((a) => a.startsWith("--")));
  const pos = args.filter((a) => !a.startsWith("--"));
  const setupLink = (userId: string) => `${config.publicOrigin}/setup?t=${store.addSetupToken(userId)}`;
  const need = (name: string | undefined) => {
    const user = name ? store.userByName(name) : undefined;
    if (!user) io.err(name ? `No user named ${name.toLowerCase()}.` : USAGE);
    return user;
  };
  const askNewPassword = async (): Promise<string | null> => {
    const pw = await io.readPassword("New password: ");
    const problem = checkNewPassword(pw);
    if (problem) {
      io.err(problem);
      return null;
    }
    const again = await io.readPassword("Repeat it: ");
    if (again !== pw) {
      io.err("The passwords don't match.");
      return null;
    }
    return pw;
  };

  switch (cmd) {
    case "add": {
      const name = pos[0]?.trim().toLowerCase();
      if (!name || !USERNAME_RE.test(name)) {
        io.err("Give a username: lower-case letters, digits, '.', '_', '-' or '@', up to 64 characters.");
        return 1;
      }
      if (store.userByName(name)) {
        io.err(`${name} already exists.`);
        return 1;
      }
      if (flags.has("--password")) {
        const pw = await askNewPassword();
        if (pw === null) return 1;
        store.addUser(name, await passwords.hash(pw));
        io.out(`Added ${name} with a password.`);
        return 0;
      }
      const user = store.addUser(name);
      io.out(`Added ${name}. Send them this link to add a passkey or a password (valid 24 hours, once):`);
      io.out(setupLink(user.id));
      return 0;
    }
    case "remove": {
      const user = need(pos[0]);
      if (!user) return 1;
      const n = store.removeUser(user.id);
      io.out(`Removed ${user.username}. Signed out ${n} device${n === 1 ? "" : "s"} and removed their passkeys.`);
      return 0;
    }
    case "passwd": {
      const user = need(pos[0]);
      if (!user) return 1;
      const pw = await askNewPassword();
      if (pw === null) return 1;
      store.setPasswordHash(user.id, await passwords.hash(pw));
      io.out(`Password set for ${user.username}.`);
      return 0;
    }
    case "setup-link": {
      const user = need(pos[0]);
      if (!user) return 1;
      io.out(setupLink(user.id));
      return 0;
    }
    case "list": {
      const users = store.listUsers();
      if (!users.length) io.out("No users yet. Add one with: add <user>");
      for (const u of users) {
        const how = [u.password_hash ? "password" : "", u.passkeys ? `${u.passkeys} passkey${u.passkeys === 1 ? "" : "s"}` : ""]
          .filter(Boolean).join(" + ") || "no sign-in yet";
        io.out(`${u.username}\t${how}\t${u.devices} device${u.devices === 1 ? "" : "s"}\t${u.email ?? "no email"}\tadded ${iso(u.created_at)?.slice(0, 10)}${u.is_admin ? "\tadmin" : ""}${u.disabled_at ? "\tdisabled" : ""}`);
      }
      return 0;
    }
    case "devices": {
      const user = need(pos[0]);
      if (!user) return 1;
      const live = new Set(store.listDevices(user.id).map((d) => d.id));
      const devices = store.allDevices(user.id);
      if (!devices.length) io.out(`${user.username} has no devices.`);
      for (const d of devices) {
        const state = live.has(d.id) ? "signed in" : d.revoked_at ? `signed out ${iso(d.revoked_at)}` : "expired";
        io.out(`${d.id}\t${d.session ? "key.zuxi.me" : d.kind}\t${d.platform}\t${d.name}\tlast seen ${iso(d.last_seen_at)}\t${state}`);
      }
      return 0;
    }
    case "revoke": {
      const id = pos[0];
      if (!id) {
        io.err(USAGE);
        return 1;
      }
      if (!store.revokeDevice(id)) {
        io.err(`No signed-in device ${id}.`);
        return 1;
      }
      io.out(`Signed out ${id}.`);
      return 0;
    }
    case "make-admin": {
      const user = need(pos[0]);
      if (!user) return 1;
      store.setAdmin(user.id, true);
      io.out(`${user.username} is now the admin. Sign in and open ${config.publicOrigin}/admin to manage who can sign up.`);
      return 0;
    }
    case "allow":
    case "disallow": {
      const email = cleanEmail(pos[0]);
      if (!email) {
        io.err("Give an email address.");
        return 1;
      }
      if (cmd === "allow") {
        io.out(store.allowEmail(email, "cli") ? `${email} can sign up at ${config.publicOrigin}/signup` : `${email} is already on the list.`);
        return 0;
      }
      if (!store.disallowEmail(email)) {
        io.err(`${email} isn't on the list.`);
        return 1;
      }
      io.out(`${email} can no longer sign up. An account already made with it stays.`);
      return 0;
    }
    case "previews-cost": {
      const t = previewTables(store.db);
      for (const d of t.usage(14)) io.out(`${d.day}  ${String(d.requests).padStart(4)} calls  ${d.input_tokens} in / ${d.output_tokens} out  $${d.usd.toFixed(4)}`);
      io.out(`This month: $${t.month().toFixed(4)}`);
      return 0;
    }
    case "allowlist": {
      const rows = store.listAllowed();
      if (!rows.length) io.out("No emails on the sign-up allowlist. Add one with: allow <email>");
      for (const a of rows) io.out(`${a.email}\t${a.username ? `signed up as ${a.username}` : "not signed up"}\tadded ${iso(a.added_at)?.slice(0, 10)}`);
      return 0;
    }
    case "import-htv-users": {
      let text = config.htvUsers;
      const i = args.indexOf("--file");
      if (i >= 0) {
        const path = args[i + 1];
        if (!path) {
          io.err("--file needs a path.");
          return 1;
        }
        text += "\n" + io.readFile(path);
      }
      const results = importUsers(store, text);
      if (!results.length) io.out("Nothing to import: HTV_USERS is empty and no --file was given.");
      for (const r of results) {
        if (r.status === "added") io.out(`${r.username}: added with their password`);
        else if (r.status === "exists") io.out(`${r.username}: already exists, left alone`);
        else if (r.status === "invalid") io.out(`${r.username}: skipped, not a valid username`);
        else io.out(`${r.username}: added; their hash isn't bcrypt, so send them this setup link: ${config.publicOrigin}/setup?t=${r.setupToken}`);
      }
      store.setMeta("htv_users_imported", new Date().toISOString());
      return 0;
    }
    default:
      io.err(USAGE);
      return cmd ? 1 : 0;
  }
}

/** Reads a password from the terminal without echo, or one line from stdin when it isn't a TTY. */
let pipedLines: string[] | undefined;
let lastPiped = "";
async function readPassword(prompt: string): Promise<string> {
  const stdin = process.stdin;
  if (!stdin.isTTY) {
    if (!pipedLines) {
      let data = "";
      for await (const chunk of stdin) data += chunk;
      pipedLines = data.replace(/\r?\n$/, "").split(/\r?\n/);
    }
    // Piped input: one line per question; once the lines run out the last one is reused,
    // so `echo 'pw' | … passwd alice` answers "Repeat it" too.
    lastPiped = pipedLines.length ? pipedLines.shift()! : lastPiped;
    return lastPiped;
  }
  process.stderr.write(prompt);
  stdin.setRawMode(true);
  stdin.resume();
  stdin.setEncoding("utf8");
  return new Promise((resolve) => {
    let value = "";
    const onData = (s: string) => {
      for (const ch of s) {
        if (ch === "\r" || ch === "\n") {
          stdin.setRawMode(false);
          stdin.pause();
          stdin.off("data", onData);
          process.stderr.write("\n");
          resolve(value);
          return;
        }
        if (ch === "\u0003") process.exit(130);
        if (ch === "\u007f" || ch === "\b") value = value.slice(0, -1);
        else value += ch;
      }
    };
    stdin.on("data", onData);
  });
}

if (import.meta.main) {
  const config = loadConfig();
  const store = openStore(config.keyDb);
  const code = await runAdmin(process.argv.slice(2), store, config, createPasswords(), {
    out: (s) => process.stdout.write(s + "\n"),
    err: (s) => process.stderr.write(s + "\n"),
    readPassword,
    readFile: (p) => readFileSync(p, "utf8"),
  });
  store.close();
  process.exit(code);
}
