// ============================================================================
//  Purrperty — Stripe (rent payments)
// ============================================================================
//  A small client for the calls rent needs, following docs.stripe.com:
//    • Connected accounts for landlords (POST /v1/accounts, type=express;
//      Stripe now points new platforms to its Accounts v2 API: this is the
//      one place to change) and onboarding links (POST /v1/account_links).
//    • Checkout Sessions: mode=payment for a month's rent, mode=setup to
//      save a card or a PAD mandate for AutoPay. Canadian PAD (acss_debit)
//      needs payment_method_options[acss_debit][mandate_options]
//      [payment_schedule] and [transaction_type]; setup also needs
//      [acss_debit][currency].
//    • Destination charges: payment_intent_data[transfer_data][destination]
//      sends the money to the landlord; application_fee_amount is
//      Purrperty's platform fee (0 on Premium). The tenant pays only rent.
//    • AutoPay: a PaymentIntent with customer, payment_method and, for PAD,
//      the mandate id from set-up (Stripe doesn't reuse it on its own).
//  Secret: STRIPE_SECRET_KEY (server only).
// ============================================================================

export class StripeError extends Error {
  constructor(message: string, readonly status = 502, readonly code?: string) { super(message); }
}

/** Stripe's form encoding: a[b][c]=v, arrays as a[0]=v. */
export function formEncode(params: Record<string, unknown>, prefix = ""): string {
  const parts: string[] = [];
  for (const [key, value] of Object.entries(params)) {
    if (value === undefined || value === null) continue;
    const name = prefix ? `${prefix}[${key}]` : key;
    if (Array.isArray(value)) {
      value.forEach((item, i) => {
        if (item !== null && typeof item === "object") parts.push(formEncode(item as Record<string, unknown>, `${name}[${i}]`));
        else parts.push(`${encodeURIComponent(`${name}[${i}]`)}=${encodeURIComponent(String(item))}`);
      });
    } else if (typeof value === "object") {
      const nested = formEncode(value as Record<string, unknown>, name);
      if (nested) parts.push(nested);
    } else {
      parts.push(`${encodeURIComponent(name)}=${encodeURIComponent(String(value))}`);
    }
  }
  return parts.filter(Boolean).join("&");
}

/** Dollars to cents, exactly. */
export function cents(amount: number | string): number {
  return Math.round(Number(amount) * 100);
}

export interface CheckoutRent {
  customer: string;
  amountCents: number;
  description: string;
  destination: string;
  feeCents: number;
  allowCard: boolean;
  allowPad: boolean;
  successUrl: string;
  cancelUrl: string;
  metadata: Record<string, string>;
}

export class Stripe {
  constructor(private readonly key: string, private readonly http: typeof fetch = fetch) {}

  static fromEnv(): Stripe | null {
    const key = Deno.env.get("STRIPE_SECRET_KEY");
    return key && /^sk_(test|live)_/.test(key) ? new Stripe(key) : null;
  }

  private async call<T = Record<string, unknown>>(method: string, path: string, params?: Record<string, unknown>,
                                                    idempotencyKey?: string): Promise<T> {
    const body = params && method !== "GET" ? formEncode(params) : undefined;
    const query = params && method === "GET" ? `?${formEncode(params)}` : "";
    const res = await this.http(`https://api.stripe.com/v1/${path}${query}`, {
      method,
      headers: {
        Authorization: `Bearer ${this.key}`,
        "Content-Type": "application/x-www-form-urlencoded",
        ...(idempotencyKey ? { "Idempotency-Key": idempotencyKey } : {}),
      },
      body,
    });
    const json = await res.json().catch(() => ({})) as Record<string, unknown>;
    if (!res.ok) {
      const error = json.error as { message?: string; code?: string } | undefined;
      throw new StripeError(error?.message ?? "Stripe didn't accept that.", res.status >= 500 ? 502 : 422, error?.code);
    }
    return json as T;
  }

  // ── Landlords ──

  createAccount(email: string | null, idempotencyKey: string) {
    return this.call<{ id: string }>("POST", "accounts", {
      type: "express", country: "CA", email: email ?? undefined,
      capabilities: { card_payments: { requested: true }, transfers: { requested: true } },
    }, idempotencyKey);
  }

  accountLink(account: string, refreshUrl: string, returnUrl: string) {
    return this.call<{ url: string }>("POST", "account_links",
      { account, refresh_url: refreshUrl, return_url: returnUrl, type: "account_onboarding" });
  }

  account(id: string) {
    return this.call<{ id: string; details_submitted?: boolean; charges_enabled?: boolean; payouts_enabled?: boolean }>(
      "GET", `accounts/${encodeURIComponent(id)}`);
  }

  // ── Tenants ──

  createCustomer(email: string | null, name: string, tenantID: string) {
    return this.call<{ id: string }>("POST", "customers",
      { email: email ?? undefined, name, metadata: { tenant_id: tenantID } }, `customer-${tenantID}`);
  }

  private methods(allowCard: boolean, allowPad: boolean): string[] {
    return [allowCard ? "card" : null, allowPad ? "acss_debit" : null].filter((m): m is string => m !== null);
  }

  /** One month's rent. PAD's mandate is "sporadic": this payment only. */
  checkoutPayment(rent: CheckoutRent, idempotencyKey: string) {
    return this.call<{ id: string; url: string }>("POST", "checkout/sessions", {
      mode: "payment",
      customer: rent.customer,
      payment_method_types: this.methods(rent.allowCard, rent.allowPad),
      line_items: [{ quantity: 1, price_data: { currency: "cad", unit_amount: rent.amountCents, product_data: { name: rent.description } } }],
      payment_method_options: rent.allowPad
        ? { acss_debit: { mandate_options: { payment_schedule: "sporadic", transaction_type: "personal" } } }
        : undefined,
      payment_intent_data: {
        transfer_data: { destination: rent.destination },
        application_fee_amount: rent.feeCents > 0 ? rent.feeCents : undefined,
        metadata: rent.metadata,
      },
      metadata: rent.metadata,
      success_url: rent.successUrl,
      cancel_url: rent.cancelUrl,
    }, idempotencyKey);
  }

  /** Saves a card or a PAD mandate for AutoPay, charged on each due date. */
  checkoutSetup(customer: string, allowCard: boolean, allowPad: boolean, successUrl: string, cancelUrl: string,
                metadata: Record<string, string>) {
    return this.call<{ id: string; url: string }>("POST", "checkout/sessions", {
      mode: "setup",
      customer,
      payment_method_types: this.methods(allowCard, allowPad),
      payment_method_options: allowPad ? {
        acss_debit: {
          currency: "cad",
          mandate_options: { payment_schedule: "interval", interval_description: "Rent, on its due date each month",
                             transaction_type: "personal" },
        },
      } : undefined,
      metadata,
      success_url: successUrl,
      cancel_url: cancelUrl,
    });
  }

  /** Closes an open Checkout session. null when Stripe refused (already paid, already expired, or unreachable). */
  expireSession(id: string) {
    return this.call<{ id: string; status: string }>("POST", `checkout/sessions/${encodeURIComponent(id)}/expire`).catch(() => null);
  }

  /** A Checkout session's state: open, complete or expired. */
  checkoutSession(id: string) {
    return this.call<{ id: string; status: string; payment_status?: string }>("GET", `checkout/sessions/${encodeURIComponent(id)}`);
  }

  setupIntent(id: string) {
    return this.call<{ id: string; payment_method: { id: string; type: string; card?: { brand?: string; last4?: string };
                       acss_debit?: { bank_name?: string; last4?: string } } | string | null; mandate: string | null }>(
      "GET", `setup_intents/${encodeURIComponent(id)}`, { expand: ["payment_method"] });
  }

  paymentIntent(id: string) {
    return this.call<{ id: string; status: string; payment_method_types?: string[];
                       payment_method?: { type?: string } | string | null; last_payment_error?: { message?: string } | null }>(
      "GET", `payment_intents/${encodeURIComponent(id)}`, { expand: ["payment_method"] });
  }

  /** AutoPay's monthly charge. */
  chargeSaved(args: { customer: string; paymentMethod: string; mandate: string | null; method: "card" | "acss_debit";
                      amountCents: number; destination: string; feeCents: number; metadata: Record<string, string> },
              idempotencyKey: string) {
    return this.call<{ id: string; status: string; last_payment_error?: { message?: string } | null }>("POST", "payment_intents", {
      amount: args.amountCents, currency: "cad", customer: args.customer,
      payment_method: args.paymentMethod, payment_method_types: [args.method],
      mandate: args.method === "acss_debit" ? args.mandate ?? undefined : undefined,
      off_session: args.method === "card" ? true : undefined,
      confirm: true,
      transfer_data: { destination: args.destination },
      application_fee_amount: args.feeCents > 0 ? args.feeCents : undefined,
      metadata: args.metadata,
    }, idempotencyKey);
  }
}

/** Purrperty's platform fee, never charged to the tenant. 0 on Premium. */
export function platformFeeCents(amountCents: number, premium: boolean, bps = Number(Deno.env.get("PURRPERTY_PLATFORM_FEE_BPS") ?? "0")): number {
  if (premium || !Number.isFinite(bps) || bps <= 0) return 0;
  return Math.min(Math.round(amountCents * bps / 10_000), Math.floor(amountCents / 10));
}

/** "Visa ••4242", "RBC ••6789". */
export function describeMethod(pm: { type?: string; card?: { brand?: string; last4?: string }; acss_debit?: { bank_name?: string; last4?: string } } | null): string | null {
  if (!pm) return null;
  if (pm.type === "card" && pm.card) return `${(pm.card.brand ?? "Card").replace(/^\w/, (c) => c.toUpperCase())} ••${pm.card.last4 ?? ""}`;
  if (pm.type === "acss_debit" && pm.acss_debit) return `${pm.acss_debit.bank_name ?? "Bank"} ••${pm.acss_debit.last4 ?? ""}`;
  return null;
}
