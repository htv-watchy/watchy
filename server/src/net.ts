import { BlockList, isIP } from "node:net";

/**
 * Works out the client IP. X-Forwarded-For is used only when the direct peer is inside
 * TRUST_PROXY (our own reverse proxy); then the rightmost address that isn't a trusted proxy wins.
 */
export function createClientIp(trustProxy: string[]) {
  const list = new BlockList();
  for (const entry of trustProxy) {
    const [addr, bits] = entry.split("/");
    const type = isIP(addr ?? "");
    if (!type) throw new Error(`TRUST_PROXY: not an IP or CIDR: ${entry}`);
    const family = type === 6 ? "ipv6" : "ipv4";
    if (bits === undefined) list.addAddress(addr!, family);
    else list.addSubnet(addr!, Number(bits), family);
  }
  const trusted = (ip: string) => {
    const plain = ip.startsWith("::ffff:") && isIP(ip.slice(7)) === 4 ? ip.slice(7) : ip;
    const type = isIP(plain);
    return type !== 0 && list.check(plain, type === 6 ? "ipv6" : "ipv4");
  };
  return (peer: string | undefined, forwardedFor: string | undefined): string => {
    const direct = peer || "unknown";
    if (!trustProxy.length || !forwardedFor || !trusted(direct)) return direct;
    const hops = forwardedFor.split(",").map((s) => s.trim()).filter(Boolean);
    for (let i = hops.length - 1; i >= 0; i--) if (!trusted(hops[i]!)) return hops[i]!;
    return hops[0] ?? direct;
  };
}
