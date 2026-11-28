// A software passkey for tests: makes WebAuthn registration and authentication responses the
// way a browser and authenticator would (ES256, "none" attestation).
// (node --test also runs this file; it has no tests of its own.)

import { createHash, generateKeyPairSync, randomBytes, sign, type KeyObject } from "node:crypto";

type Cbor = number | string | Uint8Array | Cbor[] | Map<Cbor, Cbor> | { [k: string]: Cbor };

function head(major: number, n: number): Buffer {
  if (n < 24) return Buffer.from([(major << 5) | n]);
  if (n < 256) return Buffer.from([(major << 5) | 24, n]);
  if (n < 65536) return Buffer.from([(major << 5) | 25, n >> 8, n & 255]);
  const b = Buffer.alloc(5);
  b[0] = (major << 5) | 26;
  b.writeUInt32BE(n, 1);
  return b;
}

export function cbor(v: Cbor): Buffer {
  if (typeof v === "number") return v >= 0 ? head(0, v) : head(1, -1 - v);
  if (typeof v === "string") return Buffer.concat([head(3, Buffer.byteLength(v)), Buffer.from(v)]);
  if (v instanceof Uint8Array) return Buffer.concat([head(2, v.length), Buffer.from(v)]);
  if (Array.isArray(v)) return Buffer.concat([head(4, v.length), ...v.map(cbor)]);
  const entries = v instanceof Map ? [...v.entries()] : Object.entries(v);
  return Buffer.concat([head(5, entries.length), ...entries.flatMap(([k, x]) => [cbor(k), cbor(x)])]);
}

const sha = (b: Uint8Array | string) => createHash("sha256").update(b).digest();
const b64 = (b: Uint8Array) => Buffer.from(b).toString("base64url");

export class SoftPasskey {
  id = randomBytes(16);
  counter = 0;
  privateKey: KeyObject;
  x: Buffer;
  y: Buffer;
  userHandle = "";
  rpId: string;
  origin: string;

  constructor(rpId = "key.zuxi.me", origin = "https://key.zuxi.me") {
    this.rpId = rpId;
    this.origin = origin;
    const { privateKey, publicKey } = generateKeyPairSync("ec", { namedCurve: "P-256" });
    this.privateKey = privateKey;
    const jwk = publicKey.export({ format: "jwk" });
    this.x = Buffer.from(jwk.x!, "base64url");
    this.y = Buffer.from(jwk.y!, "base64url");
  }

  /** A RegistrationResponseJSON for the given creation options. */
  register(options: { challenge: string; user: { id: string } }, origin = this.origin) {
    this.userHandle = options.user.id;
    const clientDataJSON = Buffer.from(JSON.stringify({ type: "webauthn.create", challenge: options.challenge, origin, crossOrigin: false }));
    const cose = cbor(new Map<Cbor, Cbor>([[1, 2], [3, -7], [-1, 1], [-2, this.x], [-3, this.y]]));
    const len = Buffer.alloc(2);
    len.writeUInt16BE(this.id.length);
    const count = Buffer.alloc(4);
    const authData = Buffer.concat([sha(this.rpId), Buffer.from([0x45]), count, Buffer.alloc(16), len, this.id, cose]);
    const attestationObject = cbor({ fmt: "none", attStmt: {}, authData });
    return {
      id: b64(this.id), rawId: b64(this.id), type: "public-key",
      response: { clientDataJSON: b64(clientDataJSON), attestationObject: b64(attestationObject), transports: ["internal"] },
      clientExtensionResults: {},
    };
  }

  /** An AuthenticationResponseJSON for the given request options. Bumps the counter unless told otherwise. */
  authenticate(options: { challenge: string }, o: { origin?: string; counter?: number } = {}) {
    this.counter = o.counter ?? this.counter + 1;
    const clientDataJSON = Buffer.from(JSON.stringify({ type: "webauthn.get", challenge: options.challenge, origin: o.origin ?? this.origin, crossOrigin: false }));
    const count = Buffer.alloc(4);
    count.writeUInt32BE(this.counter);
    const authenticatorData = Buffer.concat([sha(this.rpId), Buffer.from([0x05]), count]);
    const signature = sign("sha256", Buffer.concat([authenticatorData, sha(clientDataJSON)]), this.privateKey);
    return {
      id: b64(this.id), rawId: b64(this.id), type: "public-key",
      response: { clientDataJSON: b64(clientDataJSON), authenticatorData: b64(authenticatorData), signature: b64(signature), userHandle: this.userHandle },
      clientExtensionResults: {},
    };
  }
}
