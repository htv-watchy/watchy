// Entry point: `node src/server.ts` (Node 24 runs the TypeScript directly).

import { serve } from "@hono/node-server";
import { createApp } from "./app.ts";
import { loadConfig } from "./config.ts";
import { importUsers } from "./htvusers.ts";
import { createLogger } from "./log.ts";
import { openStore } from "./store.ts";

const config = loadConfig();
const log = createLogger(config.htvSecret);

if (!config.htvSecret) {
  log("server.config", { error: "HTV_SECRET is not set" }, "error");
  process.exit(1);
}

const store = openStore(config.keyDb);

// HTV_USERS is imported once, on the first start that sees it. Later edits to it are ignored,
// so removing a user with the CLI sticks. `import-htv-users` imports it again on purpose.
if (config.htvUsers.trim() && !store.getMeta("htv_users_imported")) {
  const results = importUsers(store, config.htvUsers);
  store.setMeta("htv_users_imported", new Date().toISOString());
  for (const r of results) {
    // Setup links are credentials, so they're never logged: make one with `admin.ts setup-link <user>`.
    log("user.imported", { user: r.username, status: r.status });
  }
}

// The first admin: when there is no admin yet and exactly one account, that account is it.
// Otherwise pick one with `admin.ts make-admin <user>`.
const users = store.listUsers();
if (users.length === 1 && !users.some((u) => u.is_admin)) {
  store.setAdmin(users[0]!.id, true);
  log("user.admin", { user: users[0]!.username, reason: "only_account" });
}
if (!config.resendApiKey) log("mail.off", { reason: "RESEND_API_KEY is not set" }, "warn");

const app = createApp({ config, store, log });
const stopPreviews = app.previews.start();
const stopStats = app.stats.start();
store.sweep();
const sweeper = setInterval(() => store.sweep(), 10 * 60 * 1000);
sweeper.unref();

const server = serve({ fetch: app.fetch, port: config.port, hostname: "0.0.0.0" }, (info) => {
  log("server.start", { port: info.port, origin: config.publicOrigin, rp_id: config.rpId });
});

// WebSocket upgrades for /api/remote/ws go to the relay (docs/remote-control.md → Relay path).
server.on("upgrade", app.relay.upgrade);

const stop = () => {
  app.relay.close();
  stopPreviews();
  stopStats();
  server.close(() => {
    store.close();
    app.stats.db.close();
    process.exit(0);
  });
  setTimeout(() => process.exit(0), 5000).unref();
};
process.on("SIGTERM", stop);
process.on("SIGINT", stop);
