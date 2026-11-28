// Outgoing email: sign-up codes, email verification, recovery and invites. Sent through
// Resend's HTTP API (https://resend.com/docs/api-reference/emails/send-email) from MAIL_FROM.
// Never log a message body: it holds a code or a link.

export type Mail = { to: string; subject: string; text: string; html: string };
export type Mailer = { enabled: boolean; send: (m: Mail) => Promise<void> };

export function createResendMailer(apiKey: string, from: string, fetchImpl: typeof fetch = fetch): Mailer {
  if (!apiKey) return { enabled: false, send: async () => { throw new Error("RESEND_API_KEY is not set"); } };
  return {
    enabled: true,
    async send(m) {
      const res = await fetchImpl("https://api.resend.com/emails", {
        method: "POST",
        headers: { authorization: `Bearer ${apiKey}`, "content-type": "application/json" },
        body: JSON.stringify({ from, to: [m.to], subject: m.subject, text: m.text, html: m.html }),
        signal: AbortSignal.timeout(10000),
      });
      // Only the status goes into the error, never the request.
      if (!res.ok) throw new Error(`Resend answered ${res.status}`);
    },
  };
}

const escHtml = (s: string) => s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;").replace(/"/g, "&quot;");

function wrap(lines: string[], code?: string): string {
  const paras = lines.map((l) => `<p style="margin:0 0 16px;font:16px/1.5 'PT Sans',Arial,sans-serif;color:#1c2430">${escHtml(l)}</p>`).join("");
  const box = code
    ? `<p style="margin:0 0 16px;font:bold 32px/1.2 'PT Sans',Arial,sans-serif;letter-spacing:6px;color:#0b1220">${escHtml(code)}</p>`
    : "";
  return `<!doctype html><html><body style="margin:0;padding:24px;background:#ffffff"><div style="max-width:480px">${box}${paras}</div></body></html>`;
}

const WHY = {
  signup: "to finish creating your Watchy account",
  verify: "to add this email to your Watchy account",
  recover: "to sign in to your Watchy account and add a new passkey",
} as const;

export function codeMail(to: string, purpose: keyof typeof WHY, code: string): Mail {
  const lines = [
    `Enter this code ${WHY[purpose]}. It works once, for 10 minutes.`,
    "If you didn't ask for it, ignore this email. Nobody can use it without the page you started on.",
  ];
  return { to, subject: `Your Watchy code: ${code}`, text: `${code}\n\n${lines.join("\n\n")}\n`, html: wrap(lines, code) };
}

export function inviteMail(to: string, link: string): Mail {
  const lines = [
    "You're invited to Watchy: live NHL, every broadcast.",
    `Create your account here, with this email address: ${link}`,
    "You'll get a code by email, then make a passkey with Face ID, Touch ID, Windows Hello or your phone.",
  ];
  return { to, subject: "You're invited to Watchy", text: lines.join("\n\n") + "\n", html: wrap(lines) };
}
