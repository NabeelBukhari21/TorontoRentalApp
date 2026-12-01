// ============================================================================
//  Purrperty — shared HTTP helpers for Edge Functions
// ============================================================================

export const CORS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const SECURITY: Record<string, string> = {
  // Nothing here is meant to be cached or indexed: answers carry personal data.
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
  "Referrer-Policy": "no-referrer",
};

/** A JSON answer. */
export function json(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...CORS, ...SECURITY, "Content-Type": "application/json" },
  });
}

/**
 * An error the client can show. `code` is stable and machine-readable;
 * `message` is plain language and never contains internals.
 */
export function fail(code: string, message: string, status = 400): Response {
  return json({ error: { code, message } }, status);
}

/** Preflight, for browsers calling from the public pages. */
export function preflight(req: Request): Response | null {
  return req.method === "OPTIONS" ? new Response("ok", { headers: CORS }) : null;
}

/** Reads a JSON body, capped so a huge payload can't exhaust the worker. */
export async function readJSON<T>(req: Request, maxBytes = 256_000): Promise<T | null> {
  const length = Number(req.headers.get("content-length") ?? "0");
  if (length > maxBytes) return null;
  const text = await req.text();
  if (text.length > maxBytes) return null;
  try {
    return JSON.parse(text) as T;
  } catch {
    return null;
  }
}
