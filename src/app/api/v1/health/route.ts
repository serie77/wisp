import { handle, json } from "@/lib/api";
import { q } from "@/lib/db";
import { env } from "@/lib/env";

export const dynamic = "force-dynamic";

/** Deployment self-check: which commit is running, and whether its configuration works. Never returns secrets. */
export const GET = handle(async () => {
  let database = "ok";
  try { await q("SELECT 1"); } catch (e) { database = (e as Error).message.slice(0, 200); }
  return json({
    ok: database === "ok",
    commit: process.env.VERCEL_GIT_COMMIT_SHA?.slice(0, 7) ?? null,
    host: env.selfHosted ? "self-hosted" : process.env.VERCEL ? "vercel" : "node",
    base_url: env.apiUrl,
    database: { kind: env.dbUrl.startsWith("file:") ? "file" : "remote", status: database },
    master_key_set: !!process.env.WISP_MASTER_KEY,
    rpc: process.env.SOLANA_RPC_URL ? "custom" : "public (rate-limited)",
  });
});
