// ============================================================================
//  Purrperty — Edge Function: screening-request
// ============================================================================
//  Staff ask for screening of one person on a complete application. The
//  request is made under the caller's own session (request_screening checks
//  they're staff of that organization and that the checks are lawful); then
//  this function opens the case with the provider, which emails the
//  applicant to consent, and pay when they're paying.
//
//  Deploy:  supabase functions deploy screening-request
//  Secrets: see _shared/screening.ts
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { type Check, NotConfigured, type ScreeningProvider, screeningProvider, splitName } from "../_shared/screening.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const CHECKS: readonly Check[] = ["credit", "criminal", "tenant_records"];

interface Body { person_id?: string; checks?: string[]; payer?: string }

export async function handle(
  req: Request,
  deps: { caller?: SupabaseClient | null; service?: SupabaseClient; provider?: (id: string) => ScreeningProvider | null } = {},
): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const caller = deps.caller === undefined ? callerClient(req) : deps.caller;
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  const body = await readJSON<Body>(req, 2_000);
  const checks = (body?.checks ?? []).filter((c): c is Check => (CHECKS as readonly string[]).includes(c));
  if (!body?.person_id || !UUID.test(body.person_id) || checks.length === 0) {
    return fail("invalid", "Choose who to screen and at least one check.", 400);
  }
  const payer = body.payer === "landlord" ? "landlord" : "applicant";

  // Staff of this organization, a complete application, lawful checks:
  // the database decides, as the caller.
  const { data: requestID, error } = await caller.rpc("request_screening", {
    p_person_id: body.person_id, p_checks: checks, p_payer: payer,
  });
  if (error || typeof requestID !== "string") {
    return fail("rejected", error?.code === "P0001" || error?.code === "42501" ? error.message : "That couldn't be requested.", 422);
  }

  const db = deps.service ?? serviceClient();
  const { data: row } = await db.from("screening_requests")
    .select("id, provider, checks, payer, application_people(name, email)")
    .eq("id", requestID).single();
  const person = (row as { application_people?: { name: string; email: string } } | null)?.application_people;
  const provider = row ? (deps.provider ?? screeningProvider)(row.provider) : null;
  if (!row || !person || !provider) {
    await db.rpc("record_screening_invite", { p_request_id: requestID, p_external_id: null, p_invite_url: null,
                                               p_failure: "This screening company isn't supported." });
    return fail("unavailable", "Screening isn't connected yet.", 503);
  }

  try {
    const name = splitName(person.name);
    const opened = await provider.openCase({
      reference: requestID, email: person.email, firstName: name.first, lastName: name.last,
      checks: row.checks as Check[], applicantPays: row.payer === "applicant",
    });
    await db.rpc("record_screening_invite", { p_request_id: requestID, p_external_id: opened.externalId, p_invite_url: opened.inviteUrl });
    return json({ id: requestID, status: "invited", invite_url: opened.inviteUrl });
  } catch (e) {
    const message = e instanceof NotConfigured ? e.message : "The screening company didn't accept it. Try again later.";
    await db.rpc("record_screening_invite", { p_request_id: requestID, p_external_id: null, p_invite_url: null, p_failure: message });
    return fail(e instanceof NotConfigured ? "unavailable" : "provider", message, e instanceof NotConfigured ? 503 : 502);
  }
}

if (import.meta.main) Deno.serve((req) => handle(req));
