// ============================================================================
//  Purrperty — Edge Function: stripe-webhook
// ============================================================================
//  The only writer of rent payments. Nothing is read until Stripe's
//  signature checks out (Stripe-Signature: t=…,v1=…, HMAC-SHA256 over
//  "{t}.{body}", five minutes' tolerance). Two endpoints point here: one for
//  the platform's own events, one for connected accounts; each has its own
//  secret.
//    checkout.session.completed            rent paid (card) or processing (PAD); AutoPay saved
//    checkout.session.async_payment_*      PAD succeeded or failed, days later
//    payment_intent.*                      AutoPay's monthly charges
//    account.updated                       a landlord finished onboarding
//
//  Deploy:  supabase functions deploy stripe-webhook --no-verify-jwt
//  Secrets: STRIPE_WEBHOOK_SECRET, STRIPE_CONNECT_WEBHOOK_SECRET, STRIPE_SECRET_KEY
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { serviceClient } from "../_shared/clients.ts";
import { describeMethod, Stripe } from "../_shared/stripe.ts";
import { verifyStripe } from "../_shared/webhook.ts";

type Obj = Record<string, unknown>;
const text = (body: string, status = 200) => new Response(body, { status, headers: { "Content-Type": "text/plain" } });
const methodOf = (type: unknown) => (type === "acss_debit" ? "acss_debit" : type === "card" ? "card" : null);

export async function handle(
  req: Request,
  deps: { service?: SupabaseClient; stripe?: Stripe | null; secrets?: string[]; now?: number } = {},
): Promise<Response> {
  if (req.method !== "POST") return text("method", 405);
  const secrets = deps.secrets ?? [Deno.env.get("STRIPE_WEBHOOK_SECRET"), Deno.env.get("STRIPE_CONNECT_WEBHOOK_SECRET")]
    .filter((s): s is string => !!s);
  const raw = await req.text();
  if (raw.length > 512_000) return text("too large", 413);
  const header = req.headers.get("stripe-signature");
  let verified = false;
  for (const secret of secrets) {
    if (await verifyStripe(secret, raw, header, 300, deps.now)) { verified = true; break; }
  }
  if (!verified) return text("unauthorized", 401);

  let event: { type?: string; data?: { object?: Obj } };
  try { event = JSON.parse(raw); } catch { return text("bad request", 400); }
  const object = event.data?.object ?? {};
  const db = deps.service ?? serviceClient();
  const stripe = deps.stripe === undefined ? Stripe.fromEnv() : deps.stripe;
  const record = (session: unknown, intent: unknown, status: string, method: string | null, failure?: string | null) =>
    db.rpc("record_online_payment", {
      p_checkout_session_id: typeof session === "string" ? session : null,
      p_payment_intent_id: typeof intent === "string" ? intent : null,
      p_status: status, p_method: method, p_failure: failure ?? null,
    });

  try {
    switch (event.type) {
      case "checkout.session.completed": {
        const metadata = (object.metadata ?? {}) as Record<string, string>;
        if (object.mode === "setup" && metadata.purpose === "autopay" && stripe && typeof object.setup_intent === "string") {
          const intent = await stripe.setupIntent(object.setup_intent);
          const pm = typeof intent.payment_method === "object" ? intent.payment_method : null;
          const method = methodOf(pm?.type);
          if (!pm || !method) break;
          await db.from("autopay_enrollments").update({ active: false, cancelled_at: new Date().toISOString() })
            .eq("lease_id", metadata.lease_id).eq("active", true);
          const { error } = await db.from("autopay_enrollments").insert({
            organization_id: metadata.organization_id, lease_id: metadata.lease_id, tenant_id: metadata.tenant_id,
            method, stripe_customer_id: String(object.customer), payment_method_id: pm.id, mandate_id: intent.mandate,
            description: describeMethod(pm),
          });
          if (error) return text("retry", 500);
          break;
        }
        if (object.mode !== "payment") break;
        let method: string | null = null;
        if (stripe && typeof object.payment_intent === "string") {
          const pi = await stripe.paymentIntent(object.payment_intent);
          method = methodOf(typeof pi.payment_method === "object" ? pi.payment_method?.type : pi.payment_method_types?.[0]);
        }
        const { error } = await record(object.id, object.payment_intent, object.payment_status === "paid" ? "succeeded" : "processing", method);
        if (error) return text("retry", 500);
        break;
      }
      case "checkout.session.async_payment_succeeded":
      case "checkout.session.async_payment_failed": {
        const ok = event.type.endsWith("succeeded");
        const { error } = await record(object.id, object.payment_intent, ok ? "succeeded" : "failed", "acss_debit",
          ok ? null : "The bank debit didn't go through.");
        if (error) return text("retry", 500);
        break;
      }
      case "payment_intent.succeeded":
      case "payment_intent.processing":
      case "payment_intent.payment_failed": {
        const status = event.type === "payment_intent.succeeded" ? "succeeded" : event.type === "payment_intent.processing" ? "processing" : "failed";
        const failure = (object.last_payment_error as { message?: string } | null)?.message ?? null;
        const method = methodOf((object.payment_method_types as string[] | undefined)?.[0]);
        const { error } = await record(null, object.id, status, method, failure);
        if (error) return text("retry", 500);
        break;
      }
      case "account.updated": {
        if (typeof object.id !== "string") break;
        await db.from("payout_accounts").update({
          details_submitted: object.details_submitted === true, charges_enabled: object.charges_enabled === true,
          payouts_enabled: object.payouts_enabled === true,
        }).eq("stripe_account_id", object.id);
        break;
      }
    }
  } catch {
    return text("retry", 500);   // Stripe retries
  }
  return text("ok");
}

if (import.meta.main) Deno.serve((req) => handle(req));
