// ============================================================================
//  Purrperty — Edge Function: rent-reporting
// ============================================================================
//  Landlords (owners and managers) offer rent reporting to their tenants:
//    connect    { account }  → their FrontLobby account id; tenants can opt in
//    disconnect               → tenants can't opt in; nothing more is sent
//  Once a day (x-cron-secret, no user): queues each finished month paid in
//  full on time for tenants who opted in, and sends it. Only on-time months,
//  only opted-in tenants, checked in SQL and again here.
//
//  Deploy:  supabase functions deploy rent-reporting --no-verify-jwt
//           (the function checks the caller's JWT itself for connect and
//           disconnect; the cron call has none)
//  Secrets: CRON_SECRET, FRONTLOBBY_API_BASE, FRONTLOBBY_API_KEY
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { positiveOnly, type RentReport, type RentReporter, reporterFor, ReportingError } from "../_shared/rent_reporting.ts";
import { timingSafeEqual } from "../_shared/webhook.ts";

const ACCOUNT = /^[A-Za-z0-9_@.+-]{2,120}$/;

export async function handle(
  req: Request,
  deps: { caller?: SupabaseClient | null; service?: SupabaseClient; reporter?: (provider: string) => RentReporter | null } = {},
): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);
  const reporter = deps.reporter ?? reporterFor;

  const cronSecret = Deno.env.get("CRON_SECRET");
  const cron = req.headers.get("x-cron-secret");
  if (cron !== null) {
    if (!cronSecret || !timingSafeEqual(cronSecret, cron)) return fail("unauthorized", "Not allowed.", 401);
    return json(await run(deps.service ?? serviceClient(), reporter));
  }

  const caller = deps.caller === undefined ? callerClient(req) : deps.caller;
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  const body = await readJSON<{ action?: string; account?: string }>(req, 1_000);
  const [{ data: manager }, { data: org }] = await Promise.all([caller.rpc("can_manage_portfolio"), caller.rpc("current_org_id")]);
  if (manager !== true || typeof org !== "string") return fail("forbidden", "Only owners and managers can set up rent reporting.", 403);
  const db = deps.service ?? serviceClient();

  if (body?.action === "connect") {
    const account = body.account?.trim() ?? "";
    if (!ACCOUNT.test(account)) return fail("invalid", "Enter your FrontLobby account id or email.", 400);
    if (!reporter("frontlobby")) return fail("unavailable", "Rent reporting isn't available yet.", 503);
    const { error } = await db.from("partner_connections").upsert({
      organization_id: org, kind: "rent_reporting", provider: "frontlobby", status: "connected",
      external_account_id: account, last_error: null, connected_at: new Date().toISOString(),
    }, { onConflict: "organization_id,kind" });
    return error ? fail("failed", "That couldn't be saved.", 500) : json({ ok: true });
  }
  if (body?.action === "disconnect") {
    const { error } = await db.from("partner_connections").update({ status: "disconnected" })
      .eq("organization_id", org).eq("kind", "rent_reporting");
    return error ? fail("failed", "That couldn't be saved.", 500) : json({ ok: true });
  }
  return fail("invalid", "Unknown action.", 400);
}

/** Queue finished on-time months, then send what's waiting. */
export async function run(db: SupabaseClient, reporter: (provider: string) => RentReporter | null) {
  const { data: queued } = await db.rpc("queue_rent_reports");
  const { data: rows } = await db.rpc("rent_reports_to_send", { p_limit: 200 });
  let sent = 0, failed = 0, skipped = 0;
  for (const report of (rows ?? []) as RentReport[]) {
    const adapter = reporter(report.provider);
    if (!adapter || !positiveOnly(report)) { skipped++; continue; }
    try {
      const { reference } = await adapter.send(report);
      await db.rpc("mark_rent_report", { p_id: report.id, p_sent: true, p_reference: reference });
      sent++;
    } catch (e) {
      await db.rpc("mark_rent_report", {
        p_id: report.id, p_sent: false, p_error: e instanceof ReportingError ? e.message : "The provider didn't answer.",
      });
      failed++;
    }
  }
  return { queued: Number(queued ?? 0), sent, failed, skipped };
}

if (import.meta.main) Deno.serve((req) => handle(req));
