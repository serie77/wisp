// TEMPORARY: reports which server dependency fails to load on this host. Remove once deploys are healthy.
export const dynamic = "force-dynamic";

export async function GET() {
  const loads: [string, () => Promise<unknown>][] = [
    ["@solana/web3.js", () => import("@solana/web3.js")],
    ["@solana/spl-token", () => import("@solana/spl-token")],
    ["lib/crypto", () => import("@/lib/crypto")],
    ["lib/solana/connection", () => import("@/lib/solana/connection")],
    ["lib/trade", () => import("@/lib/trade")],
    ["lib/treasury", () => import("@/lib/treasury")],
    ["lib/leaderboard", () => import("@/lib/leaderboard")],
    ["lib/tokeninfo", () => import("@/lib/tokeninfo")],
  ];
  const results: Record<string, string> = {};
  for (const [name, load] of loads) {
    try { await load(); results[name] = "ok"; }
    catch (e) { results[name] = String((e as Error)?.stack ?? e).split("\n").slice(0, 4).join(" | ").slice(0, 500); }
  }
  return Response.json({ node: process.version, platform: `${process.platform}/${process.arch}`, results });
}
