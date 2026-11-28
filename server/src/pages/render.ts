// Server-rendered HTML for the key.zuxi.me pages, in the Split layout: "Sign in with a passkey"
// is the main button and the username and password form is the fallback. One stylesheet
// (/assets/key.css) and one script (/assets/key.js, with the bundled @simplewebauthn/browser).

import { WORDMARK_SVG } from "./generated.ts";

export const esc = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");

const KEY_ICON =
  '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true"><circle cx="8" cy="15" r="4"/><path d="M10.85 12.15 19 4"/><path d="m18 5 2 2"/><path d="m15 8 2 2"/></svg>';

export const PLATFORM_LABELS: Record<string, string> = {
  web: "browser", macos: "Mac", windows: "Windows", linux: "Linux", ios: "iPhone or iPad",
  android: "Android", androidtv: "Android TV", tizen: "Samsung TV",
};

type LayoutOpts = { title: string; page: string; data?: Record<string, string>; wide?: boolean; scripts?: boolean };

export function layout(body: string, o: LayoutOpts): string {
  const data = Object.entries(o.data ?? {}).map(([k, v]) => ` data-${k}="${esc(v)}"`).join("");
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark light">
<meta name="robots" content="noindex">
<title>${esc(o.title)} · Watchy</title>
<link rel="icon" href="/assets/icon.svg" type="image/svg+xml">
<link rel="stylesheet" href="/assets/key.css">
</head>
<body data-page="${esc(o.page)}"${data}>
<a class="brand" href="/account">${WORDMARK_SVG}</a>
<main class="card${o.wide ? " wide" : ""}">
${body}
</main>
${o.scripts === false ? "" : '<script src="/assets/simplewebauthn.js" defer></script>\n<script src="/assets/key.js" defer></script>'}
</body>
</html>
`;
}

/** The Split sign-in: passkey first, then the password form. Used by /login and by /authorize when signed out. */
export function loginBody(o: { heading?: string; lead?: string } = {}): string {
  return `<div id="signin">
<h1>${esc(o.heading ?? "Sign in to Watchy")}</h1>
${o.lead ? `<p class="lead">${esc(o.lead)}</p>` : ""}
<button class="btn btn-primary" id="passkey" type="button">${KEY_ICON}Sign in with a passkey</button>
<div class="divider" aria-hidden="true">or</div>
<form id="password-form" novalidate>
<div class="field"><label for="username">Username</label>
<input id="username" name="username" type="text" autocomplete="username webauthn" autocapitalize="none" autocorrect="off" spellcheck="false" required></div>
<div class="field"><label for="password">Password</label>
<input id="password" name="password" type="password" autocomplete="current-password" required></div>
<button class="btn btn-secondary" type="submit">Sign in</button>
</form>
<p class="alert" role="alert" id="error"></p>
</div>
<div id="offer" hidden>
<h1>Add a passkey for faster sign-in</h1>
<p class="lead">Next time, sign in with your face, fingerprint or screen lock instead of typing a password.</p>
<div class="row"><button class="btn btn-quiet" id="offer-skip" type="button">Not now</button><button class="btn btn-primary" id="offer-add" type="button">Add</button></div>
<p class="alert" role="alert" id="offer-error"></p>
</div>`;
}

export const loginPage = (next: string) =>
  layout(loginBody(), { title: "Sign in", page: "login", data: { next } });

export function authorizePage(o: { deviceName: string; username: string; fields: Record<string, string> }): string {
  const hidden = Object.entries(o.fields).map(([k, v]) => `<input type="hidden" name="${esc(k)}" value="${esc(v)}">`).join("\n");
  return layout(
    `<h1>Sign in to Watchy on ${esc(o.deviceName)}?</h1>
<p class="lead">You're signed in as <strong>${esc(o.username)}</strong>. Continue only if you started this sign-in yourself.</p>
<form method="post" action="/authorize">
${hidden}
<div class="row"><button class="btn btn-quiet" name="action" value="cancel" type="submit">Cancel</button><button class="btn btn-primary" name="action" value="continue" type="submit">Continue</button></div>
</form>`,
    { title: "Sign in", page: "authorize", scripts: false },
  );
}

export function authorizeLoginPage(deviceName: string, next: string): string {
  return layout(loginBody({ lead: `to continue on ${deviceName}` }), { title: "Sign in", page: "login", data: { next } });
}

export function linkPage(o: { code: string; username: string }): string {
  return layout(
    `<div id="enter">
<h1>Sign in on your TV</h1>
<p class="lead">Enter the code shown on your TV.</p>
<form id="code-form" novalidate>
<div class="field"><label for="code">Code</label>
<input id="code" class="code" name="code" type="text" inputmode="text" autocomplete="off" autocapitalize="characters" autocorrect="off" spellcheck="false" maxlength="12" value="${esc(o.code)}" required></div>
<button class="btn btn-primary" type="submit">Continue</button>
</form>
</div>
<div id="approve" hidden>
<h1 id="approve-title"></h1>
<p class="code-display" id="approve-code"></p>
<p class="warning">Only approve if this code is on your TV right now.</p>
<div class="row"><button class="btn btn-quiet" id="deny" type="button">Deny</button><button class="btn btn-primary" id="approve-btn" type="button">Approve</button></div>
</div>
<div id="done" hidden>
<h1 id="done-title"></h1>
<p class="lead" id="done-text"></p>
</div>
<p class="alert" role="alert" id="error"></p>
<p class="faint footer">Signed in as ${esc(o.username)} · <a href="/account">Your account</a></p>`,
    { title: "Sign in on your TV", page: "link" },
  );
}

export function setupPage(o: { username: string; token: string } | null): string {
  if (!o) {
    return layout(
      `<h1>This setup link doesn't work</h1>
<p class="lead">Setup links work once, for 24 hours. Ask for a new one.</p>
<a class="btn btn-secondary" href="/login">Sign in</a>`,
      { title: "Set up", page: "setup", scripts: false },
    );
  }
  return layout(
    `<h1>Set up Watchy</h1>
<p class="lead">Hi ${esc(o.username)}. Next you'll add a passkey or a password, so you can sign in on your TV, phone and computer.</p>
<form method="post" action="/setup">
<input type="hidden" name="t" value="${esc(o.token)}">
<button class="btn btn-primary" type="submit">Continue</button>
</form>`,
    { title: "Set up", page: "setup", scripts: false },
  );
}

export function accountPage(o: { username: string; hasPassword: boolean; setup: boolean }): string {
  return layout(
    `<div class="head"><h1>Your account</h1><button class="btn btn-quiet btn-sm" id="signout" type="button">Sign out</button></div>
<p class="dim">Signed in as <strong>${esc(o.username)}</strong></p>
${o.setup ? `<div class="notice" id="setup-notice"><strong>Almost done.</strong> Add a passkey or set a password below, so you can sign in next time.</div>` : ""}
<section aria-labelledby="pk-h">
<h2 id="pk-h">Passkeys</h2>
<p class="dim">Sign in with your face, fingerprint or screen lock. No password to type.</p>
<ul class="items" id="passkeys" aria-live="polite"></ul>
<button class="btn btn-secondary" id="add-passkey" type="button">Add a passkey</button>
<p class="alert" role="alert" id="pk-error"></p>
</section>
<section aria-labelledby="pw-h">
<h2 id="pw-h">Password</h2>
<form id="password-change" novalidate>
<div class="field"${o.hasPassword ? "" : " hidden"}><label for="current">Current password</label>
<input id="current" name="current" type="password" autocomplete="current-password"></div>
<div class="field"><label for="new">${o.hasPassword ? "New password" : "Password"}</label>
<input id="new" name="new" type="password" autocomplete="new-password" minlength="10" aria-describedby="new-hint" required>
<p class="faint" id="new-hint">At least 10 characters.</p></div>
<button class="btn btn-secondary" type="submit">${o.hasPassword ? "Change password" : "Set password"}</button>
<p class="alert" role="alert" id="pw-error"></p>
<p class="status" role="status" id="pw-status"></p>
</form>
</section>
<section aria-labelledby="dev-h">
<h2 id="dev-h">Devices</h2>
<p class="dim">Everywhere you're signed in to Watchy.</p>
<ul class="items" id="devices" aria-live="polite"></ul>
<p class="alert" role="alert" id="dev-error"></p>
</section>`,
    { title: "Your account", page: "account", wide: true, data: { "has-password": o.hasPassword ? "1" : "0" } },
  );
}

export function errorPage(title: string, message: string): string {
  return layout(`<h1>${esc(title)}</h1>\n<p class="lead">${esc(message)}</p>`, { title, page: "error", scripts: false });
}
