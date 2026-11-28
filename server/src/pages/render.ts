// Server-rendered HTML for the key.zuxi.me pages, drawn on the "key.zuxi.me" page of the Watchy
// Figma file. Sign-in pages (/login, /authorize, /link, /setup) use the Split layout: the art
// panel (always Dark) and a 400 px content column. /account has its own full-width layout.
// One stylesheet (/assets/key.css) and one script (/assets/key.js, with the bundled
// @simplewebauthn/browser).

import { WORDMARK_SVG } from "./generated.ts";

export const esc = (s: string) =>
  s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;").replace(/'/g, "&#39;");

// Key/Icon/* from the Figma file, 16 px, recoloured with currentColor.
const svg = (inner: string, size = 16) =>
  `<svg class="icon" width="${size}" height="${size}" viewBox="0 0 16 16" fill="none" aria-hidden="true" focusable="false">${inner}</svg>`;
export const ICONS = {
  key: (size?: number) => svg('<path fill="currentColor" d="M5.983 11.343C5.983 10.989 6.123 10.65 6.373 10.4C6.623 10.15 6.963 10.009 7.316 10.009H7.431C7.608 10.009 7.777 9.939 7.902 9.814L8.445 9.271L8.516 9.209C8.692 9.077 8.924 9.039 9.136 9.113C9.92 9.386 10.773 9.385 11.556 9.11C12.34 8.835 13.006 8.302 13.448 7.599C13.889 6.896 14.078 6.064 13.985 5.239C13.892 4.414 13.521 3.644 12.934 3.057C12.347 2.47 11.579 2.1 10.754 2.007C9.929 1.913 9.096 2.103 8.393 2.544C7.69 2.985 7.157 3.652 6.882 4.436C6.607 5.219 6.607 6.073 6.88 6.857C6.964 7.098 6.902 7.366 6.721 7.547L2.178 12.089C2.053 12.214 1.983 12.385 1.983 12.561V14.009H3.983V13.343C3.983 12.989 4.123 12.65 4.373 12.4C4.623 12.15 4.963 12.009 5.316 12.009H5.983V11.343ZM7.316 12.009C7.316 12.363 7.176 12.702 6.926 12.952C6.676 13.202 6.336 13.343 5.983 13.343H5.316V14.009C5.316 14.363 5.176 14.702 4.926 14.952C4.676 15.202 4.336 15.343 3.983 15.343H1.983C1.629 15.342 1.291 15.202 1.041 14.952C0.791 14.702 0.65 14.363 0.65 14.009V12.561C0.65 12.03 0.861 11.521 1.236 11.146L5.496 6.886C5.253 5.933 5.297 4.927 5.624 3.994C5.999 2.926 6.725 2.016 7.684 1.414C8.643 0.813 9.778 0.555 10.903 0.682C12.028 0.809 13.077 1.314 13.877 2.114C14.678 2.915 15.183 3.964 15.31 5.089C15.437 6.214 15.179 7.348 14.577 8.307C13.976 9.266 13.066 9.992 11.998 10.368C11.065 10.695 10.059 10.738 9.106 10.495L8.845 10.757C8.47 11.132 7.962 11.342 7.431 11.343H7.316V12.009ZM12.316 7.15C12.777 7.15 13.15 6.777 13.15 6.317C13.15 5.857 12.777 5.483 12.316 5.483C11.856 5.483 11.483 5.857 11.483 6.317C11.483 6.777 11.856 7.15 12.316 7.15Z"/>', size),
  check: (size?: number) => svg('<path d="M3 8.5L6.5 12L13 4.5" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"/>', size),
  tv: (size?: number) => svg('<path d="M2.75 2.25H13.25C14.0784 2.25 14.75 2.92157 14.75 3.75V10.25C14.75 11.0784 14.0784 11.75 13.25 11.75H2.75C1.92157 11.75 1.25 11.0784 1.25 10.25V3.75C1.25 2.92157 1.92157 2.25 2.75 2.25Z" stroke="currentColor" stroke-width="1.5"/><path d="M5 14.25H11" stroke="currentColor" stroke-width="1.5" stroke-linecap="round"/>', size),
  error: (size?: number) => svg('<circle cx="8" cy="8" r="6.25" stroke="currentColor" stroke-width="1.5"/><rect x="7" y="4" width="2" height="5" rx="1" fill="currentColor"/><circle cx="8" cy="11.5" r="1" fill="currentColor"/>', size),
};

/** Short names, used in sentences ("Sign in to Watchy on your Mac?"). */
export const PLATFORM_LABELS: Record<string, string> = {
  web: "browser", macos: "Mac", windows: "Windows", linux: "Linux", ios: "iPhone or iPad",
  android: "Android", androidtv: "Android TV", tizen: "Samsung TV",
};

/** The platform labels on client and device cards ("macOS · Watchy app", "Android TV"). */
export const OS_LABELS: Record<string, string> = {
  web: "Web browser", macos: "macOS", windows: "Windows", linux: "Linux", ios: "iOS",
  android: "Android", androidtv: "Android TV", tizen: "Samsung TV",
};

const PASSKEY_HINT = "Passkeys use Face ID, Touch ID, Windows Hello or your phone.";
const TAGLINE = "Live NHL, every broadcast";

type LayoutOpts = { title: string; page: string; data?: Record<string, string>; scripts?: boolean };

function head(title: string): string {
  return `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<meta name="color-scheme" content="dark light">
<meta name="robots" content="noindex">
<title>${esc(title)} · Watchy</title>
<link rel="icon" href="/assets/icon.svg" type="image/svg+xml">
<link rel="preload" href="/assets/fonts/pt-sans-latin-400-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="preload" href="/assets/fonts/barlow-latin-700-normal.woff2" as="font" type="font/woff2" crossorigin>
<link rel="stylesheet" href="/assets/key.css">
</head>`;
}

const dataAttrs = (data: Record<string, string> = {}) =>
  Object.entries(data).map(([k, v]) => ` data-${k}="${esc(v)}"`).join("");

const scripts = (on = true) =>
  on ? '<script src="/assets/simplewebauthn.js" defer></script>\n<script src="/assets/key.js" defer></script>\n' : "";

/** The Split layout: art panel (pinned Dark) and the content column. */
export function layout(body: string, o: LayoutOpts): string {
  return `${head(o.title)}
<body class="split" data-page="${esc(o.page)}"${dataAttrs(o.data)}>
<header class="art theme-dark">
<a class="brand" href="/account">${WORDMARK_SVG}</a>
<p class="tagline">${TAGLINE}</p>
</header>
<main class="content">
<div class="column">
${body}
</div>
</main>
${scripts(o.scripts)}</body>
</html>
`;
}

const signedIn = (username: string) => `<p class="signed-in">Signed in as ${esc(username)}</p>`;

const tile = (icon: string) => `<span class="tile" aria-hidden="true">${icon}</span>`;

const field = (o: { id: string; label: string; type?: string; attrs?: string; hint?: string; errorId?: string; hidden?: boolean; cls?: string }) => {
  const describedBy = [o.hint ? `${o.id}-hint` : "", o.errorId ?? ""].filter(Boolean).join(" ");
  return `<div class="field"${o.hidden ? " hidden" : ""}>
<label for="${o.id}">${esc(o.label)}</label>
<input id="${o.id}" name="${o.id}" type="${o.type ?? "text"}"${o.cls ? ` class="${o.cls}"` : ""}${describedBy ? ` aria-describedby="${describedBy}"` : ""} ${o.attrs ?? ""}>
${o.hint ? `<p class="hint" id="${o.id}-hint">${esc(o.hint)}</p>\n` : ""}${o.errorId ? `<p class="field-error" role="alert" id="${o.errorId}"></p>\n` : ""}</div>`;
};

/** The Split sign-in: passkey first, then the password form. Used by /login and by /authorize when signed out. */
export function loginBody(): string {
  return `<div class="stack" id="signin">
<h1>Sign in</h1>
<div class="group">
<button class="btn btn-primary btn-icon" id="passkey" type="button">${ICONS.key()}Sign in with a passkey</button>
<p class="hint" id="passkey-hint" role="status">${PASSKEY_HINT}</p>
<p class="alert-box" role="alert" id="passkey-error"></p>
</div>
<div class="divider" aria-hidden="true">or</div>
<form class="form" id="password-form" novalidate>
${field({ id: "username", label: "Username", attrs: 'placeholder="username" autocomplete="username webauthn" autocapitalize="none" autocorrect="off" spellcheck="false" required' })}
${field({ id: "password", label: "Password", type: "password", attrs: 'autocomplete="current-password" required', errorId: "error" })}
<button class="btn btn-secondary" type="submit">Sign in</button>
</form>
<p class="links"><a class="btn btn-text" id="signup-link" href="/signup">Create an account</a><a class="btn btn-text" id="recover-link" href="/recover">Lost your passkey?</a></p>
</div>
<div class="stack" id="offer" hidden>
<p class="signed-in" id="offer-user"></p>
<div class="group">
${tile(ICONS.key(20))}
<div class="heading-group"><h1 tabindex="-1">Add a passkey for faster sign-in</h1>
<p class="hint">${PASSKEY_HINT}</p></div>
</div>
<div class="group-tight">
<button class="btn btn-primary btn-icon" id="offer-add" type="button">${ICONS.key()}Add</button>
<button class="btn btn-text btn-center" id="offer-skip" type="button">Not now</button>
</div>
<p class="alert-box" role="alert" id="offer-error"></p>
</div>`;
}

export const loginPage = (next: string) =>
  layout(loginBody(), { title: "Sign in", page: "login", data: { next } });

/** A client or device card: tile, name, platform line, and optionally the TV code. */
const deviceCard = (o: { name: string; meta: string; code?: string; ids?: { name: string; meta: string; code: string } }) =>
  `<div class="device-card">
${tile(ICONS.tv(20))}
<div class="device-text"><p class="device-name"${o.ids ? ` id="${o.ids.name}"` : ""}>${esc(o.name)}</p><p class="device-meta"${o.ids ? ` id="${o.ids.meta}"` : ""}>${esc(o.meta)}</p></div>
${o.code !== undefined ? `<p class="device-code"${o.ids ? ` id="${o.ids.code}"` : ""}>${esc(o.code)}</p>` : ""}
</div>`;

export function authorizePage(o: { deviceName: string; clientLabel: string; username: string; fields: Record<string, string> }): string {
  const hidden = Object.entries(o.fields).map(([k, v]) => `<input type="hidden" name="${esc(k)}" value="${esc(v)}">`).join("\n");
  return layout(
    `<div class="stack">
<div class="intro">${signedIn(o.username)}
<h1>Sign in to Watchy on ${esc(o.deviceName)}?</h1></div>
${deviceCard({ name: o.deviceName, meta: o.clientLabel })}
<form class="group" method="post" action="/authorize" id="authorize-form">
${hidden}
<div class="buttons">
<button class="btn btn-primary" name="action" value="continue" type="submit" autofocus>Continue</button>
<button class="btn btn-secondary" name="action" value="cancel" type="submit">Cancel</button>
</div>
<p class="status" role="status" id="authorize-status"></p>
</form>
</div>`,
    { title: "Sign in", page: "authorize" },
  );
}

export function linkPage(o: { code: string; username: string }): string {
  return layout(
    `<div class="stack" id="enter">
<div class="intro">${signedIn(o.username)}
<h1>Enter the code on your TV</h1></div>
<form class="form" id="code-form" novalidate>
${field({ id: "code", label: "Code", cls: "code", errorId: "error", attrs: `placeholder="XXXX-XXXX" inputmode="text" autocomplete="one-time-code" autocapitalize="characters" autocorrect="off" spellcheck="false" maxlength="12" value="${esc(o.code)}" required` })}
<button class="btn btn-primary" type="submit">Continue</button>
</form>
</div>
<div class="stack" id="approve" hidden>
<div class="intro">${signedIn(o.username)}
<h1 id="approve-title" tabindex="-1"></h1></div>
${deviceCard({ name: "", meta: "", code: "", ids: { name: "approve-name", meta: "approve-platform", code: "approve-code" } })}
<p class="warning">${ICONS.error()}<span>Only approve if this code is on your TV right now.</span></p>
<div class="group">
<div class="buttons">
<button class="btn btn-primary" id="approve-btn" type="button">Approve</button>
<button class="btn btn-secondary" id="deny" type="button">Deny</button>
</div>
<p class="alert-box" role="alert" id="approve-error"></p>
</div>
</div>
<div class="stack" id="done" hidden>
<div class="group" role="status">
<span class="tile" id="done-tile" aria-hidden="true">${ICONS.check(20)}</span>
<div class="heading-group"><h1 id="done-title" tabindex="-1"></h1>
<p class="body" id="done-text"></p></div>
</div>
</div>`,
    { title: "Sign in on your TV", page: "link" },
  );
}

export function setupPage(o: { username: string; token: string } | null): string {
  if (!o) {
    return layout(
      `<div class="stack"><div class="heading-group"><h1>This setup link has expired</h1>
<p class="body">Setup links work once and for 24 hours. Ask the person who runs your Watchy server for a new one.</p></div></div>`,
      { title: "Set up", page: "setup", scripts: false },
    );
  }
  const account = `<p class="signed-in">Account: ${esc(o.username)}</p>`;
  return layout(
    `<div class="stack" id="choose">
<div class="intro">${account}
<div class="heading-group"><h1 tabindex="-1">Set up your Watchy account</h1>
<p class="body">Add a passkey to sign in without a password. You can add a password too, or use only a password.</p></div></div>
<form class="stack" method="post" action="/setup" id="setup-form">
<input type="hidden" name="t" value="${esc(o.token)}">
<div class="group">
<button class="btn btn-primary btn-icon" id="create-passkey" name="action" value="passkey" type="submit">${ICONS.key()}Create passkey</button>
<p class="hint" id="passkey-hint" role="status">${PASSKEY_HINT}</p>
<p class="alert-box" role="alert" id="passkey-error"></p>
</div>
<div class="divider" aria-hidden="true">or</div>
<button class="btn btn-secondary" id="use-password" name="action" value="password" type="submit">Use a password instead</button>
</form>
</div>
<div class="stack" id="password-step" hidden>
<div class="intro">${account}
<h1 tabindex="-1">Set a password</h1></div>
<form class="form" id="setup-password" novalidate>
${field({ id: "new", label: "New password", type: "password", hint: "At least 10 characters.", errorId: "password-error", attrs: 'autocomplete="new-password" minlength="10" required' })}
<div class="group-tight">
<button class="btn btn-primary" type="submit">Save password</button>
<button class="btn btn-text btn-center" id="password-back" type="button">Back</button>
</div>
</form>
</div>
<div class="stack" id="passkey-done" hidden>
<div class="group">
${tile(ICONS.check(20))}
<div class="heading-group"><h1 tabindex="-1">Your passkey is ready</h1>
<p class="body">You can sign in with it now. Add a password too if you want a backup.</p></div>
</div>
<div class="group-tight">
<a class="btn btn-primary" href="/account">Go to your account</a>
<button class="btn btn-text btn-center" id="add-password" type="button">Add a password</button>
</div>
</div>
<div class="stack" id="password-done" hidden>
<div class="group">
${tile(ICONS.check(20))}
<div class="heading-group"><h1 tabindex="-1">Your password is set</h1>
<p class="body">You can sign in with your username and password. A passkey is faster: add one any time from your account.</p></div>
</div>
<a class="btn btn-primary" href="/account">Go to your account</a>
</div>`,
    { title: "Set up", page: "setup" },
  );
}

const topbar = (username: string, isAdmin: boolean, onAdmin = false) => `<header class="topbar">
<a class="brand" href="/account">${WORDMARK_SVG}</a>
<div class="topbar-user">${isAdmin ? (onAdmin ? '<a class="btn btn-text" href="/account">Account</a>' : '<a class="btn btn-text" id="admin-link" href="/admin">Admin</a>') : ""}<p class="who"><span class="who-prefix">Signed in as </span>${esc(username)}</p>
<button class="btn btn-text btn-danger" id="signout" type="button">Sign out</button></div>
</header>`;

const NO_EMAIL = "Add an email so you can get back in if you lose your passkey.";

/** /account: full-width page with the signed-in header and one 720 px column. */
export function accountPage(o: { username: string; hasPassword: boolean; email?: string | null; isAdmin?: boolean }): string {
  const email = o.email ?? "";
  return `${head("Your account")}
<body class="page-account" data-page="account" data-has-password="${o.hasPassword ? "1" : "0"}">
${topbar(o.username, !!o.isAdmin)}
<main class="account">
<h1>Account</h1>
${email ? "" : `<p class="warning notice" id="email-prompt">${ICONS.error()}<span>Add your email to your account. It's how you get back in if you lose your passkey.</span></p>
`}<section class="section" aria-labelledby="em-h">
<div class="section-head"><div class="section-text"><h2 id="em-h">Email</h2>
<p id="em-text">${email ? esc(email) : NO_EMAIL}</p></div>
<button class="btn btn-secondary btn-hug" id="em-open" type="button" aria-expanded="false" aria-controls="email-change">${email ? "Change email" : "Add email"}</button></div>
<form class="panel form" id="email-change" novalidate hidden>
${field({ id: "em-address", label: "Email", type: "email", errorId: "em-address-error", attrs: 'autocomplete="email" autocapitalize="none" spellcheck="false" required' })}
${field({ id: "em-code", label: "6-digit code", cls: "code", hint: "We sent it to the address above. It works for 10 minutes.", errorId: "em-code-error", hidden: true, attrs: 'inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="000000"' })}
<div class="row">
<button class="btn btn-primary btn-hug" id="em-submit" type="submit">Send code</button>
<button class="btn btn-text" id="em-cancel" type="button">Cancel</button>
</div>
</form>
<p class="status" role="status" id="em-status"></p>
</section>
<section class="section" aria-labelledby="pk-h">
<div class="section-head"><div class="section-text"><h2 id="pk-h">Passkeys</h2>
<p>Sign in with Face ID, Touch ID, Windows Hello or your phone.</p></div>
<button class="btn btn-secondary btn-hug" id="add-passkey" type="button">Add a passkey</button></div>
<p class="alert-box" role="alert" id="pk-error"></p>
<p class="status" role="status" id="pk-status"></p>
<ul class="list" id="passkeys"></ul>
</section>
<section class="section" aria-labelledby="pw-h">
<div class="section-head"><div class="section-text"><h2 id="pw-h">Password</h2>
<p id="pw-text">${o.hasPassword ? "A backup for when a passkey isn't at hand." : "No password yet. Add one as a backup to your passkeys."}</p></div>
<button class="btn btn-secondary btn-hug" id="pw-open" type="button" aria-expanded="false" aria-controls="password-change">${o.hasPassword ? "Change password" : "Set a password"}</button></div>
<form class="panel form" id="password-change" novalidate hidden>
${field({ id: "current", label: "Current password", type: "password", errorId: "current-error", hidden: !o.hasPassword, attrs: 'autocomplete="current-password"' })}
${field({ id: "new", label: "New password", type: "password", hint: "At least 10 characters.", errorId: "new-error", attrs: 'autocomplete="new-password" minlength="10" required' })}
<div class="row">
<button class="btn btn-primary btn-hug" type="submit">Save password</button>
<button class="btn btn-text" id="pw-cancel" type="button">Cancel</button>
</div>
</form>
<p class="status" role="status" id="pw-status"></p>
</section>
<section class="section" aria-labelledby="dev-h">
<div class="section-head"><div class="section-text"><h2 id="dev-h">Devices</h2>
<p>Apps, TVs and browsers signed in to your account. A device you sign out has to sign in again.</p></div></div>
<p class="alert-box" role="alert" id="dev-error"></p>
<p class="status" role="status" id="dev-status"></p>
<ul class="list" id="devices"></ul>
</section>
</main>
<dialog class="dialog" id="confirm" aria-labelledby="confirm-title" aria-describedby="confirm-body">
<form method="dialog">
<h2 id="confirm-title"></h2>
<p id="confirm-body"></p>
<div class="dialog-actions">
<button class="btn btn-secondary btn-hug" value="cancel" id="confirm-cancel" autofocus>Cancel</button>
<button class="btn btn-text btn-danger" value="ok" id="confirm-ok"></button>
</div>
</form>
</dialog>
${scripts()}</body>
</html>
`;
}

export function errorPage(title: string, message: string, help?: string): string {
  return layout(
    `<div class="stack">
<h1>${esc(title)}</h1>
<p class="alert-box" role="alert">${esc(message)}</p>
${help ? `<p class="body">${esc(help)}</p>` : ""}
<a class="btn btn-text btn-start" href="/account">Go to your account</a>
</div>`,
    { title, page: "error", scripts: false },
  );
}

/** /signup and /recover: email, then the mailed code, then a passkey. */
export function emailFlowPage(o: { purpose: "signup" | "recover"; next: string; email?: string }): string {
  const signup = o.purpose === "signup";
  const login = `/login?next=${encodeURIComponent(o.next)}`;
  const start = signup
    ? { h1: "Create your Watchy account", text: "Sign-up is by invitation. Use the email address you were invited with.", button: "Send code" }
    : { h1: "Sign in with your email", text: "Lost your passkey or password? We'll email a code to the address on your account. Then you can add a new passkey.", button: "Send code" };
  return layout(
    `<div class="stack" id="start">
<div class="heading-group"><h1 tabindex="-1">${start.h1}</h1>
<p class="body">${start.text}</p></div>
<form class="form" id="email-form" novalidate>
${field({ id: "email", label: "Email", type: "email", errorId: "email-error", attrs: `autocomplete="email" autocapitalize="none" spellcheck="false" required value="${esc(o.email ?? "")}"` })}
<button class="btn btn-primary" type="submit">${start.button}</button>
</form>
<p class="links"><a class="btn btn-text" href="${esc(login)}">${signup ? "Already have an account? Sign in" : "Back to sign in"}</a></p>
</div>
<div class="stack" id="code" hidden>
<div class="heading-group"><h1 tabindex="-1">Check your email</h1>
<p class="body" id="code-text"></p></div>
<form class="form" id="code-form" novalidate>
${field({ id: "otp", label: "6-digit code", cls: "code", errorId: "otp-error", attrs: 'inputmode="numeric" autocomplete="one-time-code" maxlength="6" placeholder="000000" required' })}
${signup ? field({ id: "username", label: "Username", hint: "Shown in the apps. Lower-case letters, digits, '.', '_' or '-'.", errorId: "username-error", attrs: 'autocomplete="username" autocapitalize="none" autocorrect="off" spellcheck="false" maxlength="64" required' }) : ""}
<button class="btn btn-primary" type="submit">${signup ? "Create account" : "Sign in"}</button>
</form>
<p class="status" role="status" id="resend-status"></p>
<p class="links"><button class="btn btn-text" id="resend" type="button">Send a new code</button><button class="btn btn-text" id="other-email" type="button">Use another email</button></p>
</div>
<div class="stack" id="passkey-step" hidden>
<p class="signed-in" id="passkey-user"></p>
<div class="group">
${tile(ICONS.key(20))}
<div class="heading-group"><h1 tabindex="-1">${signup ? "Create a passkey" : "Add a passkey on this device"}</h1>
<p class="hint" id="passkey-hint" role="status">${PASSKEY_HINT}</p></div>
</div>
<div class="group-tight">
<button class="btn btn-primary btn-icon" id="create-passkey" type="button">${ICONS.key()}Create passkey</button>
<button class="btn btn-text btn-center" id="passkey-skip" type="button">Not now</button>
</div>
<p class="alert-box" role="alert" id="passkey-error"></p>
</div>`,
    { title: signup ? "Create an account" : "Sign in with email", page: o.purpose, data: { next: o.next } },
  );
}

/** /admin: the sign-up allowlist, for the admin account. */
export function adminPage(o: { username: string }): string {
  return `${head("Admin")}
<body class="page-account" data-page="admin">
${topbar(o.username, true, true)}
<main class="account">
<h1>Admin</h1>
<section class="section" aria-labelledby="al-h">
<div class="section-head"><div class="section-text"><h2 id="al-h">Who can sign up</h2>
<p>Only these emails can create an account, one account each. Removing an email stops new sign-ups with it; an account already made with it stays.</p></div></div>
<form class="panel form" id="allow-form" novalidate>
${field({ id: "allow-email", label: "Email", type: "email", errorId: "allow-error", attrs: 'autocomplete="off" autocapitalize="none" spellcheck="false" required' })}
<label class="check"><input type="checkbox" id="allow-invite" checked> Email them an invite with the sign-up link</label>
<div class="row"><button class="btn btn-primary btn-hug" type="submit">Add email</button></div>
</form>
<p class="alert-box" role="alert" id="al-error"></p>
<p class="status" role="status" id="al-status"></p>
<ul class="list" id="allowed"></ul>
</section>
</main>
<dialog class="dialog" id="confirm" aria-labelledby="confirm-title" aria-describedby="confirm-body">
<form method="dialog">
<h2 id="confirm-title"></h2>
<p id="confirm-body"></p>
<div class="dialog-actions">
<button class="btn btn-secondary btn-hug" value="cancel" id="confirm-cancel" autofocus>Cancel</button>
<button class="btn btn-text btn-danger" value="ok" id="confirm-ok"></button>
</div>
</form>
</dialog>
${scripts()}</body>
</html>
`;
}
