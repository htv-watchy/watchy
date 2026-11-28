import bcrypt from "bcryptjs";

/** bcrypt cost for new hashes (the contract asks for 10 or more). */
export const BCRYPT_COST = 12;
export const MIN_PASSWORD = 10;
/** bcrypt only reads the first 72 bytes; refuse longer new passwords instead of cutting them silently. */
export const MAX_PASSWORD_BYTES = 72;
/** Longest password we even try to compare, so huge bodies can't burn CPU. */
const MAX_INPUT = 1024;

export const isBcrypt = (hash: string) => /^\$2[aby]\$\d{2}\$[./A-Za-z0-9]{53}$/.test(hash);

// bcryptjs reads $2a$ and $2b$; $2y$ (PHP) is the same algorithm.
const norm = (hash: string) => (hash.startsWith("$2y$") ? "$2b$" + hash.slice(4) : hash);

export type Passwords = ReturnType<typeof createPasswords>;

export function createPasswords(cost = BCRYPT_COST) {
  let dummy: string | undefined;
  return {
    hash: (password: string) => bcrypt.hash(password, cost),
    /**
     * Constant-time check. Unknown users and passkey-only accounts are checked against a dummy
     * hash of the same cost, so timing doesn't reveal which usernames exist.
     */
    async verify(password: string, hash: string | undefined): Promise<boolean> {
      dummy ??= bcrypt.hashSync("watchy-dummy-password", cost);
      const real = !!hash && isBcrypt(hash);
      const ok = await bcrypt.compare(password.slice(0, MAX_INPUT), real ? norm(hash!) : dummy);
      return real && ok;
    },
  };
}

/** Returns an error message for a new password, or null when it's fine. */
export function checkNewPassword(pw: unknown): string | null {
  if (typeof pw !== "string" || pw.length < MIN_PASSWORD) return `Use at least ${MIN_PASSWORD} characters.`;
  if (Buffer.byteLength(pw, "utf8") > MAX_PASSWORD_BYTES) return "That password is too long.";
  return null;
}
