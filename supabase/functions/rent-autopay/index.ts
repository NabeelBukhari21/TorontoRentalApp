// ============================================================================
//  Purrperty — Edge Function: rent-autopay
// ============================================================================
//  Once a day: for each active AutoPay whose rent is due today and still
//  owed, charges the saved card or PAD mandate (the mandate id goes with
//  every PAD charge, as Stripe requires). The webhook records the result;
//  a card that needs the tenant (e.g. a bank check) is marked failed with a
//  note to pay in the portal. Never a fee, never more than what's owed.
//
//  Deploy:  supabase functions deploy rent-autopay --no-verify-jwt
//  Secrets: CRON_SECRET (sent as x-cron-secret), STRIPE_SECRET_KEY,
//           PURRPERTY_PLATFORM_FEE_BPS
//  Schedule: daily, early morning Toronto time.
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { serviceClient } from "../_shared/clients.ts";
import { fail, json } from "../_shared/http.ts";
import { closeOpenAttempts, torontoRentMonth } from "../_shared/rent_attempts.ts";
import { cents, platformFeeCents, Stripe, StripeError } from "../_shared/stripe.ts";
import { timingSafeEqual } from "../_shared/webhook.ts";

export async function handle(
  req: Request,
  deps: { service?: SupabaseClient; stripe?: Stripe | null; today?: Date } = {},
): Promise<Response> {
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || !timingSafeEqual(secret, req.headers.get("x-cron-secret") ?? "")) return fail("unauthorized", "Not allowed.", 401);
  const stripe = deps.stripe === undefined ? Stripe.fromEnv() : deps.stripe;
  if (!stripe) return fail("unavailable", "Stripe isn't connected.", 503);
  const db = deps.service ?? serviceClient();
  const today = deps.today ?? new Date();
  const day = Number(today.toLocaleDateString("en-CA", { day: "numeric", timeZone: "America/Toronto" }));
  const month = torontoRentMonth(today);

  const { data: enrollments } = await db.from("autopay_enrollments")
    .select("id, organization_id, lease_id, tenant_id, method, stripe_customer_id, payment_method_id, mandate_id, leases!inner(property_id, rent_due_day, status)")
    .eq("active", true).eq("leases.rent_due_day", day).in("leases.status", ["active", "expiring"]);
  let charged = 0;
  for (const e of enrollments ?? []) {
    const lease = (e as unknown as { leases: { property_id: string } }).leases;
    const { data: owing } = await db.rpc("_rent_owing", { p_lease_id: e.lease_id, p_month: month });
    if (!(Number(owing) > 0)) continue;
    const { data: accounts } = await db.from("payout_accounts").select("stripe_account_id, property_id")
      .eq("organization_id", e.organization_id).eq("charges_enabled", true);
    const payout = (accounts ?? []).find((a) => a.property_id === lease.property_id) ?? (accounts ?? []).find((a) => a.property_id === null);
    if (!payout) continue;
    // One attempt per lease and month, shared with checkout: a checkout left
    // open is closed first; a payment already on its way means skip.
    const open = await closeOpenAttempts(db, stripe, e.lease_id, month, today);
    if (open.busy) continue;
    const { data: premium } = await db.rpc("org_has_premium", { p_org: e.organization_id });
    const amountCents = cents(Number(owing));
    const feeCents = platformFeeCents(amountCents, premium === true);
    const { data: paymentID } = await db.rpc("open_rent_attempt", {
      p_lease_id: e.lease_id, p_tenant_id: e.tenant_id, p_rent_month: month, p_amount: amountCents / 100,
      p_fee: feeCents / 100, p_account: payout.stripe_account_id, p_autopay: true, p_method: e.method, p_closed: open.closed,
    });
    if (typeof paymentID !== "string") continue;
    try {
      const pi = await stripe.chargeSaved({
        customer: e.stripe_customer_id, paymentMethod: e.payment_method_id, mandate: e.mandate_id, method: e.method,
        amountCents, destination: payout.stripe_account_id, feeCents,
        metadata: { purpose: "rent", online_payment_id: paymentID, lease_id: e.lease_id, autopay: "true" },
      }, `autopay-${e.lease_id}-${month}`);
      await db.from("online_payments").update({ stripe_payment_intent_id: pi.id }).eq("id", paymentID);
      const status = pi.status === "succeeded" ? "succeeded" : pi.status === "processing" ? "processing" : "failed";
      await db.rpc("record_online_payment", {
        p_checkout_session_id: null, p_payment_intent_id: pi.id, p_status: status, p_method: e.method,
        p_failure: status === "failed" ? "AutoPay couldn't take this payment. Pay in the app, or by e-Transfer." : null,
      });
      charged++;
    } catch (err) {
      await db.from("online_payments").update({
        status: "failed", failure_reason: err instanceof StripeError ? err.message.slice(0, 300) : "AutoPay didn't go through.",
      }).eq("id", paymentID);
    }
  }
  return json({ charged });
}

if (import.meta.main) Deno.serve((req) => handle(req));
