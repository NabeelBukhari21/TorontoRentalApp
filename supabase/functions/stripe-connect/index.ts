// ============================================================================
//  Purrperty — Edge Function: stripe-connect
// ============================================================================
//  Owners and managers connect where rent is paid out: the company's Stripe
//  account, or (Premium) one per property. Onboarding happens on Stripe's
//  own pages; Purrperty never sees bank details.
//    onboard  { property_id? } → a one-time Stripe onboarding link
//    refresh                    → re-reads each account's status
//
//  Deploy:  supabase functions deploy stripe-connect
//  Secrets: STRIPE_SECRET_KEY, PURRPERTY_PAGES_URL
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { Stripe, StripeError } from "../_shared/stripe.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function handle(
  req: Request,
  deps: { caller?: SupabaseClient | null; service?: SupabaseClient; stripe?: Stripe | null; pagesUrl?: string } = {},
): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);
  const caller = deps.caller === undefined ? callerClient(req) : deps.caller;
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  const body = await readJSON<{ action?: string; property_id?: string }>(req, 1_000);

  const [{ data: manager }, { data: org }, { data: premium }] = await Promise.all([
    caller.rpc("can_manage_portfolio"), caller.rpc("current_org_id"), caller.rpc("current_org_has_premium"),
  ]);
  if (manager !== true || typeof org !== "string") return fail("forbidden", "Only owners and managers can set up payouts.", 403);
  const propertyID = body?.property_id ?? null;
  if (propertyID !== null && !UUID.test(propertyID)) return fail("invalid", "Which property?", 400);
  if (propertyID !== null && premium !== true) return fail("premium_required", "A payout account per property is part of Premium.", 402);

  const stripe = deps.stripe === undefined ? Stripe.fromEnv() : deps.stripe;
  const pages = deps.pagesUrl ?? Deno.env.get("PURRPERTY_PAGES_URL");
  if (!stripe || !pages?.startsWith("https://")) return fail("unavailable", "Online payments aren't connected yet.", 503);
  const db = deps.service ?? serviceClient();

  try {
    if (body?.action === "refresh") {
      const { data: rows } = await db.from("payout_accounts").select("id, stripe_account_id").eq("organization_id", org);
      for (const row of rows ?? []) {
        const account = await stripe.account(row.stripe_account_id);
        await db.from("payout_accounts").update({
          details_submitted: account.details_submitted === true, charges_enabled: account.charges_enabled === true,
          payouts_enabled: account.payouts_enabled === true,
        }).eq("id", row.id);
      }
      return json({ ok: true });
    }
    if (body?.action !== "onboard") return fail("invalid", "Unknown action.", 400);

    if (propertyID) {
      const { data: property } = await caller.from("properties").select("id").eq("id", propertyID).maybeSingle();
      if (!property) return fail("not_found", "That property isn't yours.", 404);
    }
    let query = db.from("payout_accounts").select("id, stripe_account_id").eq("organization_id", org);
    query = propertyID ? query.eq("property_id", propertyID) : query.is("property_id", null);
    let { data: row } = await query.maybeSingle();
    if (!row) {
      const { data: user } = await caller.auth.getUser();
      const account = await stripe.createAccount(user?.user?.email ?? null, `acct-${org}-${propertyID ?? "default"}`);
      const { data: inserted, error } = await db.from("payout_accounts")
        .insert({ organization_id: org, property_id: propertyID, stripe_account_id: account.id })
        .select("id, stripe_account_id").single();
      if (error || !inserted) return fail("failed", "The payout account couldn't be saved.", 500);
      row = inserted;
    }
    const base = pages.replace(/\/+$/, "");
    const link = await stripe.accountLink(row.stripe_account_id, `${base}/?stripe=refresh`, `${base}/?stripe=done`);
    return json({ url: link.url });
  } catch (e) {
    return fail("provider", e instanceof StripeError ? e.message : "Stripe didn't answer. Try again later.", 502);
  }
}

if (import.meta.main) Deno.serve((req) => handle(req));
