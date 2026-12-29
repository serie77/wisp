import { handle, json } from "@/lib/api";
import { GROUPS } from "@/lib/docs";
import { env } from "@/lib/env";

/** Every route the server dispatches, machine-readable, so a client can check its own coverage. */
export const GET = handle(async () => {
  const routes = GROUPS.flatMap((g) => g.endpoints.map((e) => ({ method: e.method, path: e.path, auth: e.auth, group: g.id, title: e.title })));
  return json({ ok: true, base: env.apiUrl, ...(env.selfHosted ? { ws: `${env.apiUrl.replace(/^http/, "ws")}/ws` } : {}), count: routes.length, routes });
});
