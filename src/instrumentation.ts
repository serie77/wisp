/**
 * Server boot: start the treasury loop once per process. Only on our own long-running server
 * (server.mjs); serverless functions are frozen between requests, so a timer loop can't run there.
 */
export async function register() {
  if (process.env.NEXT_RUNTIME !== "nodejs" || process.env.WISP_SERVER !== "1") return;
  const g = globalThis as unknown as { __wispTreasuryTimer?: NodeJS.Timeout };
  if (g.__wispTreasuryTimer) return;
  const { runTreasuryCycle, ensureTreasuryAgent, treasuryEnabled } = await import("./lib/treasury");
  const { env } = await import("./lib/env");
  if (!treasuryEnabled()) { console.log("[treasury] disabled (set WISP_TREASURY_SECRET)"); return; }
  await ensureTreasuryAgent().catch((e) => console.error("[treasury] agent", e));
  const tick = async () => { try { const s = await runTreasuryCycle(); console.log(`[treasury] ${s}`); } catch (e) { console.error("[treasury]", e); } };
  g.__wispTreasuryTimer = setInterval(tick, env.buybackIntervalMin * 60_000);
  setTimeout(tick, 15_000);
  console.log(`[treasury] loop every ${env.buybackIntervalMin} min; token ${env.tokenMint || "not set"}`);
}
