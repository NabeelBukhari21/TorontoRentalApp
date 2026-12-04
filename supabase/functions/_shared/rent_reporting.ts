// ============================================================================
//  Purrperty — rent reporting providers
// ============================================================================
//  One interface, one adapter per company. Purrperty only ever sends months
//  a tenant paid in full by the due date, for tenants who opted in
//  themselves. `positiveOnly` checks that again here, so a bug upstream
//  can't send a late month.
//
//  FrontLobby (default) reports to Equifax, TransUnion and Landlord Credit
//  Bureau. It has no public API reference: integrations are set up with
//  FrontLobby ("custom API integrations"), which gives the base URL, the key
//  and the exact fields. The request below is a placeholder shape kept in
//  one function (`frontLobbyBody`), to match to what FrontLobby provides
//  before switching it on (supabase/README.md). FrontLobby also asks each
//  tenant to verify their identity and confirm on its own page once.
//
//  Secrets: FRONTLOBBY_API_BASE (https), FRONTLOBBY_API_KEY.
// ============================================================================

export interface RentReport {
  id: string;
  provider: string;
  landlord_account: string | null;
  provider_reference: string | null;
  tenant_name: string;
  tenant_email: string | null;
  unit_label: string;
  address_line1: string;
  address_city: string;
  address_province: string;
  address_postal_code: string;
  rent_month: string; // YYYY-MM-01
  amount: number | string;
  due_on: string; // YYYY-MM-DD
  paid_on: string; // YYYY-MM-DD
}

export interface RentReporter {
  readonly id: string;
  /** Sends one on-time month. Returns the provider's record id, if any. */
  send(report: RentReport): Promise<{ reference: string | null }>;
}

export class ReportingError extends Error {}

/** True only for a month paid in full, on or before its due date. */
export function positiveOnly(report: RentReport): boolean {
  const amount = Number(report.amount);
  const iso = /^\d{4}-\d{2}-\d{2}$/;
  return Number.isFinite(amount) && amount > 0 && iso.test(report.due_on) && iso.test(report.paid_on) &&
    report.paid_on <= report.due_on;
}

/** The request body. Match it to FrontLobby's integration spec. */
export function frontLobbyBody(report: RentReport): Record<string, unknown> {
  return {
    landlord_account: report.landlord_account,
    tenant_reference: report.provider_reference,
    tenant: { name: report.tenant_name, email: report.tenant_email },
    rental_address: {
      unit: report.unit_label, line1: report.address_line1, city: report.address_city,
      province: report.address_province, postal_code: report.address_postal_code, country: "CA",
    },
    payment: {
      period: report.rent_month.slice(0, 7), amount: Number(report.amount).toFixed(2), currency: "CAD",
      due_date: report.due_on, paid_date: report.paid_on, status: "paid_on_time",
    },
    external_id: report.id,
  };
}

export class FrontLobby implements RentReporter {
  readonly id = "frontlobby";
  constructor(private readonly base: string, private readonly key: string, private readonly http: typeof fetch = fetch) {}

  static fromEnv(): FrontLobby | null {
    const base = Deno.env.get("FRONTLOBBY_API_BASE");
    const key = Deno.env.get("FRONTLOBBY_API_KEY");
    return base?.startsWith("https://") && key ? new FrontLobby(base.replace(/\/+$/, ""), key) : null;
  }

  async send(report: RentReport): Promise<{ reference: string | null }> {
    const res = await this.http(`${this.base}/rent-payments`, {
      method: "POST",
      headers: { Authorization: `Bearer ${this.key}`, "Content-Type": "application/json", "Idempotency-Key": report.id },
      body: JSON.stringify(frontLobbyBody(report)),
    });
    const body = await res.json().catch(() => ({})) as Record<string, unknown>;
    if (!res.ok) throw new ReportingError(typeof body.message === "string" ? body.message.slice(0, 300) : `FrontLobby answered ${res.status}`);
    const reference = body.id ?? body.reference ?? body.record_id;
    return { reference: typeof reference === "string" ? reference : null };
  }
}

/** The adapter for a provider id, or null when it isn't set up. */
export function reporterFor(provider: string): RentReporter | null {
  return provider === "frontlobby" ? FrontLobby.fromEnv() : null;
}
