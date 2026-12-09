// ============================================================================
//  One rent payment attempt at a time, per lease and month.
// ============================================================================
//  Checkout and AutoPay both go through here before open_rent_attempt (SQL),
//  which holds the lock and the unique index that make it one at a time.
//  This part talks to Stripe: an earlier checkout is closed only once
//  Stripe says its session expired. If Stripe says it's complete (paid, or
//  a bank debit on its way) or can't be reached, the month is busy and no
//  new attempt starts, so a tenant is never charged twice.
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import type { Stripe } from "./stripe.ts";

/** An attempt still being opened is left alone for this long; after that it's a crashed request. */
export const OPENING_GRACE_MS = 15 * 60 * 1000;

/** The rent month (first of the month) in Toronto time, the same for checkout and AutoPay. */
export function torontoRentMonth(now: Date): string {
  return now.toLocaleDateString("en-CA", { timeZone: "America/Toronto" }).slice(0, 7) + "-01";
}

interface OpenAttempt {
  id: string; status: string; autopay: boolean; created_at: string;
  stripe_checkout_session_id: string | null; stripe_payment_intent_id: string | null;
}

/** Closes what can be closed safely. busy: a payment is under way, start nothing. */
export async function closeOpenAttempts(
  db: SupabaseClient, stripe: Stripe, leaseID: string, month: string, now = new Date(),
): Promise<{ closed: string[]; busy: boolean }> {
  const { data, error } = await db.from("online_payments")
    .select("id, status, autopay, created_at, stripe_checkout_session_id, stripe_payment_intent_id")
    .eq("lease_id", leaseID).eq("rent_month", month).in("status", ["pending", "processing"]);
  if (error) return { closed: [], busy: true };
  const closed: string[] = [];
  for (const a of (data ?? []) as OpenAttempt[]) {
    if (a.status === "processing" || a.stripe_payment_intent_id) return { closed: [], busy: true };
    if (!a.stripe_checkout_session_id) {
      // Another request is opening it right now, unless it's old enough to have crashed.
      if (now.getTime() - Date.parse(a.created_at) < OPENING_GRACE_MS) return { closed: [], busy: true };
      closed.push(a.id);
      continue;
    }
    const expired = await stripe.expireSession(a.stripe_checkout_session_id);
    if (expired?.status === "expired") { closed.push(a.id); continue; }
    // Stripe refused to expire it: find out why before deciding.
    const session = await stripe.checkoutSession(a.stripe_checkout_session_id).catch(() => null);
    if (session?.status === "expired") { closed.push(a.id); continue; }
    return { closed: [], busy: true };
  }
  return { closed, busy: false };
}
