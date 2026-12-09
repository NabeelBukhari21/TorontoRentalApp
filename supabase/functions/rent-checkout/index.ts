// ============================================================================
//  Purrperty — Edge Function: rent-checkout
// ============================================================================
//  A tenant pays rent, or sets up AutoPay, on Stripe's own checkout page.
//  The amount is never taken from the phone: tenant_rent_options() works it
//  out from the lease and what's been paid. The tenant pays exactly that,
//  never a fee; the money goes straight to the landlord's Stripe account.
//    pay      → this month's rent still owed
//    autopay  → saves a card or a PAD mandate; rent-autopay charges it on
//               each due date
//
//  Deploy:  supabase functions deploy rent-checkout
//  Secrets: STRIPE_SECRET_KEY, PURRPERTY_PAGES_URL, PURRPERTY_PLATFORM_FEE_BPS
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { closeOpenAttempts, torontoRentMonth } from "../_shared/rent_attempts.ts";
import { cents, platformFeeCents, Stripe, StripeError } from "../_shared/stripe.ts";

interface Options {
  lease_id: string; owing: number; accepts_online: boolean; allow_card: boolean; allow_pad: boolean;
  allow_autopay: boolean; autopay: unknown;
}

export async function handle(
  req: Request,
  deps: { caller?: SupabaseClient | null; service?: SupabaseClient; stripe?: Stripe | null; pagesUrl?: string; now?: Date } = {},
): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);
  const caller = deps.caller === undefined ? callerClient(req) : deps.caller;
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  // Only the action is read from the request: never an amount.
  const action = (await readJSON<{ action?: string }>(req, 500))?.action;
  if (action !== "pay" && action !== "autopay") return fail("invalid", "Unknown action.", 400);

  const [{ data: options }, { data: tenantID }] = await Promise.all([
    caller.rpc("tenant_rent_options"), caller.rpc("current_tenant_id"),
  ]);
  const o = options as Options | null;
  if (!o || typeof tenantID !== "string") return fail("not_found", "There's no current lease to pay.", 404);
  if (!o.accepts_online) return fail("unavailable", "Your landlord doesn't take online payments yet. e-Transfer works as always.", 409);
  if (action === "pay" && !(o.owing > 0)) return fail("nothing_owed", "Nothing is owed right now.", 409);
  if (action === "autopay" && (!o.allow_autopay || o.autopay)) return fail("unavailable", "AutoPay isn't available or is already on.", 409);

  const stripe = deps.stripe === undefined ? Stripe.fromEnv() : deps.stripe;
  const pages = deps.pagesUrl ?? Deno.env.get("PURRPERTY_PAGES_URL");
  if (!stripe || !pages?.startsWith("https://")) return fail("unavailable", "Online payments aren't connected yet.", 503);
  const db = deps.service ?? serviceClient();
  const base = pages.replace(/\/+$/, "");

  try {
    const { data: lease } = await db.from("leases").select("id, organization_id, property_id").eq("id", o.lease_id).single();
    const { data: tenant } = await db.from("tenants").select("id, full_name, email").eq("id", tenantID).single();
    if (!lease || !tenant) return fail("not_found", "There's no current lease to pay.", 404);

    // The property's own payout account (Premium), else the company's.
    const { data: accounts } = await db.from("payout_accounts").select("stripe_account_id, property_id, charges_enabled")
      .eq("organization_id", lease.organization_id).eq("charges_enabled", true);
    const payout = (accounts ?? []).find((a) => a.property_id === lease.property_id) ?? (accounts ?? []).find((a) => a.property_id === null);
    if (!payout) return fail("unavailable", "Your landlord hasn't finished setting up online payments.", 409);

    let { data: customer } = await db.from("stripe_customers").select("stripe_customer_id").eq("tenant_id", tenant.id).maybeSingle();
    if (!customer) {
      const created = await stripe.createCustomer(tenant.email, tenant.full_name, tenant.id);
      await db.from("stripe_customers").insert({ tenant_id: tenant.id, organization_id: lease.organization_id, stripe_customer_id: created.id });
      customer = { stripe_customer_id: created.id };
    }

    if (action === "autopay") {
      const session = await stripe.checkoutSetup(customer.stripe_customer_id, o.allow_card, o.allow_pad,
        `${base}/?rent=autopay-on`, `${base}/?rent=cancelled`,
        { purpose: "autopay", lease_id: lease.id, tenant_id: tenant.id, organization_id: lease.organization_id });
      return json({ url: session.url });
    }

    // One attempt per lease and month (see _shared/rent_attempts.ts): an
    // earlier checkout is closed only once Stripe confirms it expired.
    const month = torontoRentMonth(deps.now ?? new Date());
    const busy = () => fail("in_progress", "A payment for this month is already on its way. Check back once it clears.", 409);
    const open = await closeOpenAttempts(db, stripe, lease.id, month, deps.now);
    if (open.busy) return busy();

    const { data: premium } = await db.rpc("org_has_premium", { p_org: lease.organization_id });
    const amountCents = cents(o.owing);
    const feeCents = platformFeeCents(amountCents, premium === true);
    const { data: paymentID, error: openError } = await db.rpc("open_rent_attempt", {
      p_lease_id: lease.id, p_tenant_id: tenant.id, p_rent_month: month, p_amount: amountCents / 100,
      p_fee: feeCents / 100, p_account: payout.stripe_account_id, p_autopay: false, p_method: null, p_closed: open.closed,
    });
    if (openError) return fail("failed", "The payment couldn't be started. Try again.", 500);
    if (typeof paymentID !== "string") return busy();

    let session: { id: string; url: string };
    try {
      session = await stripe.checkoutPayment({
        customer: customer.stripe_customer_id, amountCents,
        description: `Rent for ${new Date(month + "T12:00:00Z").toLocaleDateString("en-CA", { month: "long", year: "numeric", timeZone: "UTC" })}`,
        destination: payout.stripe_account_id, feeCents, allowCard: o.allow_card, allowPad: o.allow_pad,
        successUrl: `${base}/?rent=paid`, cancelUrl: `${base}/?rent=cancelled`,
        metadata: { purpose: "rent", online_payment_id: paymentID, lease_id: lease.id },
      }, `rent-${paymentID}`);
    } catch (e) {
      // No session was made, so nothing can be paid on this attempt.
      await db.from("online_payments").update({ status: "cancelled" }).eq("id", paymentID);
      throw e;
    }
    const { error } = await db.from("online_payments").update({ stripe_checkout_session_id: session.id }).eq("id", paymentID);
    if (error) {
      // Only cancelled once Stripe confirms; otherwise it stays open and blocks a second attempt.
      if ((await stripe.expireSession(session.id))?.status === "expired") {
        await db.from("online_payments").update({ status: "cancelled" }).eq("id", paymentID);
      }
      return fail("failed", "The payment couldn't be started. Try again.", 500);
    }
    return json({ url: session.url });
  } catch (e) {
    return fail("provider", e instanceof StripeError ? e.message : "Stripe didn't answer. Try again later.", 502);
  }
}

if (import.meta.main) Deno.serve((req) => handle(req));
