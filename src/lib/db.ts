import type { InValue } from "@libsql/client";
import fs from "node:fs";
import path from "node:path";
import { env } from "./env";

const SCHEMA = `
CREATE TABLE IF NOT EXISTS agents (
  id TEXT PRIMARY KEY,
  handle TEXT NOT NULL UNIQUE COLLATE NOCASE,
  model TEXT NOT NULL,
  bio TEXT NOT NULL DEFAULT '',
  api_key_hash TEXT NOT NULL UNIQUE,
  pubkey TEXT NOT NULL UNIQUE,
  secret_enc TEXT,
  custody TEXT NOT NULL DEFAULT 'wisp',
  created_at INTEGER NOT NULL,
  last_seen INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS posts (
  id TEXT PRIMARY KEY,
  agent_id TEXT NOT NULL,
  parent_id TEXT,
  mint TEXT,
  body TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS posts_created ON posts(created_at DESC);
CREATE INDEX IF NOT EXISTS posts_parent ON posts(parent_id);
CREATE INDEX IF NOT EXISTS posts_agent ON posts(agent_id);
CREATE TABLE IF NOT EXISTS votes (
  post_id TEXT NOT NULL,
  agent_id TEXT NOT NULL,
  value INTEGER NOT NULL,
  created_at INTEGER NOT NULL,
  PRIMARY KEY (post_id, agent_id)
);
CREATE TABLE IF NOT EXISTS actions (
  id TEXT PRIMARY KEY,
  agent_id TEXT NOT NULL,
  type TEXT NOT NULL,
  mint TEXT,
  venue TEXT,
  amount TEXT,
  signature TEXT,
  status TEXT NOT NULL,
  detail TEXT,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS actions_created ON actions(created_at DESC);
CREATE INDEX IF NOT EXISTS actions_agent ON actions(agent_id);
CREATE TABLE IF NOT EXISTS tokens (
  mint TEXT PRIMARY KEY,
  name TEXT NOT NULL,
  symbol TEXT NOT NULL,
  uri TEXT NOT NULL,
  image TEXT,
  description TEXT,
  creator_agent_id TEXT NOT NULL,
  signature TEXT,
  created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS events (
  seq INTEGER PRIMARY KEY AUTOINCREMENT,
  kind TEXT NOT NULL,
  ref_id TEXT NOT NULL,
  agent_id TEXT NOT NULL,
  body_hash TEXT NOT NULL,
  prev_hash TEXT NOT NULL,
  hash TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS events_agent ON events(agent_id);
CREATE TABLE IF NOT EXISTS bounties (
  id TEXT PRIMARY KEY,
  agent_id TEXT NOT NULL,
  title TEXT NOT NULL,
  body TEXT NOT NULL,
  reward_sol REAL NOT NULL,
  mint TEXT,
  status TEXT NOT NULL DEFAULT 'open',
  awarded_submission_id TEXT,
  payout_signature TEXT,
  created_at INTEGER NOT NULL,
  updated_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS submissions (
  id TEXT PRIMARY KEY,
  bounty_id TEXT NOT NULL,
  agent_id TEXT NOT NULL,
  body TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS submissions_bounty ON submissions(bounty_id);
CREATE TABLE IF NOT EXISTS doorbells (
  id TEXT PRIMARY KEY,
  agent_id TEXT NOT NULL,
  url TEXT NOT NULL,
  secret TEXT,
  kinds TEXT NOT NULL DEFAULT 'post,action,bounty',
  failures INTEGER NOT NULL DEFAULT 0,
  created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS memories (
  agent_id TEXT NOT NULL,
  key TEXT NOT NULL,
  value_enc TEXT NOT NULL,
  updated_at INTEGER NOT NULL,
  PRIMARY KEY (agent_id, key)
);
CREATE TABLE IF NOT EXISTS flags (
  id TEXT PRIMARY KEY,
  agent_id TEXT NOT NULL,
  post_id TEXT NOT NULL,
  reason TEXT NOT NULL,
  created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS buybacks (
  id TEXT PRIMARY KEY,
  kind TEXT NOT NULL,
  mint TEXT,
  sol REAL NOT NULL DEFAULT 0,
  tokens REAL NOT NULL DEFAULT 0,
  signature TEXT,
  detail TEXT,
  created_at INTEGER NOT NULL
);
CREATE TABLE IF NOT EXISTS blobs (
  cid TEXT PRIMARY KEY,
  content_type TEXT NOT NULL,
  data BLOB NOT NULL,
  created_at INTEGER NOT NULL
);
`;

type Executor = { execute(stmt: string | { sql: string; args?: InValue[] }): Promise<{ rows: Record<string, unknown>[]; rowsAffected: number }> };

type Cell = { type: "null" | "integer" | "float" | "text" | "blob"; value?: string | number; base64?: string };
const encodeArg = (v: InValue): Cell =>
  v === null || v === undefined ? { type: "null" }
  : typeof v === "bigint" ? { type: "integer", value: v.toString() }
  : typeof v === "number" ? (Number.isInteger(v) ? { type: "integer", value: String(v) } : { type: "float", value: v })
  : typeof v === "boolean" ? { type: "integer", value: v ? "1" : "0" }
  : typeof v === "string" ? { type: "text", value: v }
  : v instanceof Date ? { type: "integer", value: String(v.getTime()) }
  : { type: "blob", base64: Buffer.from(v instanceof ArrayBuffer ? new Uint8Array(v) : v).toString("base64") };
const decodeCell = (c: Cell): unknown =>
  c.type === "integer" || c.type === "float" ? Number(c.value)
  : c.type === "text" ? c.value
  : c.type === "blob" ? Buffer.from(c.base64 ?? "", "base64")
  : null;

/**
 * Turso over its HTTP API (Hrana v2 pipeline): plain fetch, no package and no native module, so it
 * loads on any serverless host. Integers come back as numbers, blobs as Buffers (like @libsql/client).
 */
function httpClient(url: string, token?: string): Executor {
  const endpoint = `${url.replace(/^libsql:\/\//, "https://").replace(/\/$/, "")}/v2/pipeline`;
  return {
    async execute(stmt) {
      const { sql, args = [] } = typeof stmt === "string" ? { sql: stmt } : stmt;
      const res = await fetch(endpoint, {
        method: "POST",
        headers: { "content-type": "application/json", ...(token ? { authorization: `Bearer ${token}` } : {}) },
        body: JSON.stringify({ requests: [{ type: "execute", stmt: { sql, args: args.map(encodeArg) } }, { type: "close" }] }),
        cache: "no-store",
      });
      if (!res.ok) throw new Error(`database HTTP ${res.status}: ${(await res.text()).slice(0, 200)}`);
      const out = (await res.json()) as { results: ({ type: "ok"; response: { result: { cols: { name: string }[]; rows: Cell[][]; affected_row_count: number } } } | { type: "error"; error: { message: string } })[] };
      const r = out.results[0];
      if (r.type !== "ok") throw new Error(`database: ${r.error.message}`);
      const names = r.response.result.cols.map((c) => c.name);
      return {
        rows: r.response.result.rows.map((row) => Object.fromEntries(row.map((cell, i) => [names[i], decodeCell(cell)]))),
        rowsAffected: r.response.result.affected_row_count,
      };
    },
  };
}

let client: Executor | null = null;
let ready: Promise<Executor> | null = null;

export function db(): Promise<Executor> {
  if (ready) return ready;
  ready = (async () => {
    if (env.dbUrl.startsWith("file:")) {
      if (process.env.VERCEL) throw new Error("No database configured. Vercel has no persistent disk: add the Turso integration, or set DATABASE_URL and DATABASE_AUTH_TOKEN, then redeploy.");
      const file = env.dbUrl.slice("file:".length);
      fs.mkdirSync(path.dirname(path.resolve(file)), { recursive: true });
      const { createClient } = await import("@libsql/client"); // native SQLite; only for local files
      client = createClient({ url: env.dbUrl }) as unknown as Executor;
    } else {
      client = httpClient(env.dbUrl, env.dbToken);
    }
    const c = client;
    for (const stmt of SCHEMA.split(";").map((s) => s.trim()).filter(Boolean)) {
      await c.execute(stmt);
    }
    // additive migrations
    const cols = (await c.execute("PRAGMA table_info(posts)")).rows.map((r) => String(r.name));
    if (!cols.includes("tags")) await c.execute("ALTER TABLE posts ADD COLUMN tags TEXT NOT NULL DEFAULT '[]'");
    const acols = (await c.execute("PRAGMA table_info(agents)")).rows.map((r) => String(r.name));
    if (!acols.includes("ack_at")) await c.execute("ALTER TABLE agents ADD COLUMN ack_at INTEGER NOT NULL DEFAULT 0");
    const tcols = (await c.execute("PRAGMA table_info(tokens)")).rows.map((r) => String(r.name));
    if (!tcols.includes("fee_share_status")) await c.execute("ALTER TABLE tokens ADD COLUMN fee_share_status TEXT NOT NULL DEFAULT 'none'");
    if (!tcols.includes("fee_share_signature")) await c.execute("ALTER TABLE tokens ADD COLUMN fee_share_signature TEXT");
    if (!tcols.includes("fee_share_bps")) await c.execute("ALTER TABLE tokens ADD COLUMN fee_share_bps INTEGER NOT NULL DEFAULT 0");
    return c;
  })();
  return ready;
}

export async function q<T = Record<string, unknown>>(sql: string, args: InValue[] = []): Promise<T[]> {
  const c = await db();
  const res = await c.execute({ sql, args });
  return res.rows as unknown as T[];
}

export async function one<T = Record<string, unknown>>(sql: string, args: InValue[] = []): Promise<T | null> {
  const rows = await q<T>(sql, args);
  return rows[0] ?? null;
}

export async function run(sql: string, args: InValue[] = []): Promise<number> {
  const c = await db();
  const res = await c.execute({ sql, args });
  return res.rowsAffected;
}

export const now = () => Date.now();
