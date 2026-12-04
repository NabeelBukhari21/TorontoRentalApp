// ============================================================================
//  Purrperty — Edge Function: screening-webhook
// ============================================================================
//  The screening provider's updates. Nothing is read from a request until its
//  signature checks out. Events are recorded once (by the provider's event
//  id) and a status never moves backwards. When a case completes, its results
//  and report PDF are fetched from the provider and stored privately.
//
//  Certn first checks the address with GET ?challenge=…, answered with the
//  challenge as plain text.
//
//  Deploy:  supabase functions deploy screening-webhook --no-verify-jwt
//           (the provider has no Supabase session; its signature is checked)
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { serviceClient } from "../_shared/clients.ts";
import { type ScreeningProvider, screeningProvider } from "../_shared/screening.ts";

const CHALLENGE = /^[A-Za-z0-9._~-]{1,200}$/;

function text(body: string, status = 200): Response {
  return new Response(body, {
    status,
    headers: { "Content-Type": "text/plain", "X-Content-Type-Options": "nosniff", "Cache-Control": "no-store" },
  });
}

export async function handle(
  req: Request,
  deps: { service?: SupabaseClient; provider?: ScreeningProvider | null } = {},
): Promise<Response> {
  const provider = deps.provider === undefined ? screeningProvider("certn") : deps.provider;
  if (!provider) return text("not configured", 503);

  if (req.method === "GET") {
    const challenge = new URL(req.url).searchParams.get("challenge") ?? "";
    return CHALLENGE.test(challenge) ? text(challenge) : text("bad request", 400);
  }
  if (req.method !== "POST") return text("method", 405);

  const raw = await req.text();
  if (raw.length > 512_000) return text("too large", 413);
  if (!(await provider.verify(req, raw))) return text("unauthorized", 401);

  let body: unknown;
  try { body = JSON.parse(raw); } catch { return text("bad request", 400); }
  const event = provider.parse(body);
  // Signed but not about a case's status: nothing to do, and no retry.
  if (!event || !event.status) return text("ok");

  const db = deps.service ?? serviceClient();
  let results: unknown = null;
  let reportPath: string | null = null;
  if (event.status === "complete") {
    const { data: row } = await db.from("screening_requests").select("id, organization_id")
      .eq("provider", provider.id).eq("external_id", event.externalId).maybeSingle();
    if (!row) return text("ok");
    try {
      const report = await provider.results(event.externalId);
      results = report.results;
      if (report.pdf) {
        const path = `${row.organization_id}/${row.id}.pdf`;
        const { error } = await db.storage.from("screening").upload(path, report.pdf, { contentType: "application/pdf", upsert: true });
        if (!error) reportPath = path;
      }
    } catch {
      // Couldn't fetch the results yet: ask the provider to send it again.
      return text("retry", 503);
    }
  }

  const { error } = await db.rpc("record_screening_event", {
    p_provider: provider.id, p_event_id: event.eventId, p_external_id: event.externalId,
    p_status: event.status, p_results: results, p_report_path: reportPath,
  });
  return error ? text("retry", 503) : text("ok");
}

if (import.meta.main) Deno.serve((req) => handle(req));
