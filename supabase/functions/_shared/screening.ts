// ============================================================================
//  Purrperty — screening providers
// ============================================================================
//  One interface, one adapter per company. The app never talks to a
//  provider: screening-request opens a case, screening-webhook takes the
//  provider's signed updates. Swapping provider means a new adapter here
//  and its secrets; nothing in the app changes.
//
//  Certn (default). Its webhook follows Certn's published reference:
//    • header X-Signature = hex HMAC-SHA256 of the raw body, keyed with the
//      secret from the webhook's configuration;
//    • a GET with ?challenge=… when the webhook is set up, answered with the
//      challenge as text/plain;
//    • events CASE_STATUS_CHANGED, CHECK_STATUS_CHANGED, CASE_REPORT_READY,
//      each with a unique event_id (retries repeat it) and case_status.
//  Opening a case and reading its results use Certn's /api/public/cases/
//  routes. Their exact request and response fields aren't in Certn's public
//  pages, so they're read defensively here and the check names come from
//  CERTN_CHECK_TYPES. Confirm both against the API reference that comes
//  with the Certn account before switching it on (supabase/README.md).
//
//  Secrets: CERTN_API_BASE, CERTN_API_KEY, CERTN_WEBHOOK_SECRET,
//  CERTN_CHECK_TYPES (JSON: {"credit":"…","criminal":"…","tenant_records":"…"}).
// ============================================================================

import { verifyHmac } from "./webhook.ts";

export type Check = "credit" | "criminal" | "tenant_records";
export type Status = "invited" | "in_progress" | "action_needed" | "complete" | "cancelled" | "failed";
export type Outcome = "clear" | "records_found" | "review" | "not_available";

export interface CaseRequest {
  /** Our screening_requests.id, sent as the provider's reference. */
  reference: string;
  email: string;
  firstName: string;
  lastName: string;
  checks: Check[];
  applicantPays: boolean;
}

export interface Result {
  check: Check;
  outcome: Outcome;
  /** Credit score, when the report has one. */
  score?: number;
  summary?: string;
}

export interface WebhookEvent {
  eventId: string;
  externalId: string;
  /** Null when the event doesn't change our status (e.g. a single check). */
  status: Status | null;
}

export interface ScreeningProvider {
  readonly id: string;
  /** Opens a case; the provider emails the applicant to consent (and pay). */
  openCase(request: CaseRequest): Promise<{ externalId: string; inviteUrl: string | null }>;
  /** True only for a request the provider really signed. */
  verify(req: Request, rawBody: string): Promise<boolean>;
  parse(body: unknown): WebhookEvent | null;
  /** Results and the report PDF of a finished case. */
  results(externalId: string): Promise<{ results: Result[]; pdf: Uint8Array | null }>;
}

export class NotConfigured extends Error {}

// ── Certn ───────────────────────────────────────────────────────────────────

const CERTN_STATUS: Record<string, Status> = {
  IN_PROGRESS: "in_progress",
  CLIENT_ACTION_REQUIRED: "action_needed",
  APPLICANT_ACTION_REQUIRED: "action_needed",
  COMPLETE: "complete",
  CANCELLED: "cancelled",
};

export function certnOutcome(raw: unknown): Outcome {
  const value = String(raw ?? "").toUpperCase();
  if (["CLEAR", "PASS", "NONE", "NO_RECORDS"].includes(value)) return "clear";
  if (["RECORDS_FOUND", "CONSIDER", "HIT", "FOUND"].includes(value)) return "records_found";
  if (["NOT_AVAILABLE", "UNAVAILABLE", "NOT_APPLICABLE"].includes(value)) return "not_available";
  return "review";
}

export class Certn implements ScreeningProvider {
  readonly id = "certn";

  constructor(
    private readonly config: {
      base?: string; key?: string; webhookSecret?: string; checkTypes?: Partial<Record<Check, string>>;
    },
    private readonly http: typeof fetch = fetch,
  ) {}

  static fromEnv(): Certn {
    let checkTypes: Partial<Record<Check, string>> = {};
    try { checkTypes = JSON.parse(Deno.env.get("CERTN_CHECK_TYPES") ?? "{}"); } catch { checkTypes = {}; }
    return new Certn({
      base: Deno.env.get("CERTN_API_BASE"), key: Deno.env.get("CERTN_API_KEY"),
      webhookSecret: Deno.env.get("CERTN_WEBHOOK_SECRET"), checkTypes,
    });
  }

  private api(path: string): string {
    const base = this.config.base;
    if (!base || !this.config.key || !/^https:\/\//.test(base)) throw new NotConfigured("Screening isn't connected yet.");
    return base.replace(/\/+$/, "") + path;
  }

  async openCase(request: CaseRequest) {
    const types = request.checks.map((c) => this.config.checkTypes?.[c]);
    if (types.some((t) => !t)) throw new NotConfigured("Those checks aren't set up with the screening company yet.");
    const res = await this.http(this.api("/api/public/cases/"), {
      method: "POST",
      headers: { "Authorization": `Bearer ${this.config.key}`, "Content-Type": "application/json" },
      body: JSON.stringify({
        email_address: request.email,
        first_name: request.firstName,
        last_name: request.lastName,
        check_types: types,
        reference: request.reference,
        applicant_pays: request.applicantPays,
      }),
    });
    if (!res.ok) throw new Error(`Certn answered ${res.status}`);
    const body = await res.json() as Record<string, unknown>;
    const externalId = String(body.id ?? body.case_id ?? "");
    if (!externalId) throw new Error("Certn didn't return a case id");
    const invite = body.invite_url ?? body.invite_link ?? body.applicant_url ?? null;
    return { externalId, inviteUrl: typeof invite === "string" && invite.startsWith("https://") ? invite : null };
  }

  async verify(req: Request, rawBody: string): Promise<boolean> {
    const secret = this.config.webhookSecret;
    if (!secret) return false;
    return await verifyHmac(secret, rawBody, req.headers.get("x-signature"));
  }

  parse(body: unknown): WebhookEvent | null {
    if (!body || typeof body !== "object") return null;
    const event = body as Record<string, unknown>;
    const eventId = typeof event.event_id === "string" ? event.event_id : null;
    const caseId = event.object_type === "CASE" || event.object_type === undefined ? event.object_id : null;
    if (!eventId || (typeof caseId !== "string" && typeof caseId !== "number")) return null;
    const status = CERTN_STATUS[String(event.case_status ?? "").toUpperCase()] ?? null;
    return {
      eventId: eventId.slice(0, 200),
      externalId: String(caseId),
      // A report being ready means complete, whatever case_status says.
      status: event.event_type === "CASE_REPORT_READY" ? "complete" : status,
    };
  }

  async results(externalId: string) {
    const headers = { "Authorization": `Bearer ${this.config.key}` };
    const id = encodeURIComponent(externalId);
    const res = await this.http(this.api(`/api/public/cases/${id}/`), { headers });
    if (!res.ok) throw new Error(`Certn answered ${res.status}`);
    const body = await res.json() as { checks?: Array<Record<string, unknown>> };
    const byType = Object.fromEntries(Object.entries(this.config.checkTypes ?? {}).map(([k, v]) => [v, k as Check]));
    const results: Result[] = (body.checks ?? []).flatMap((check) => {
      const ours = byType[String(check.type ?? "")];
      if (!ours) return [];
      const score = Number(check.score ?? (check.result as Record<string, unknown> | undefined)?.score);
      return [{
        check: ours,
        outcome: certnOutcome(check.outcome ?? check.result_status ?? check.status_result ?? check.result),
        ...(Number.isFinite(score) && score > 0 ? { score } : {}),
        ...(typeof check.summary === "string" ? { summary: check.summary.slice(0, 300) } : {}),
      }];
    });
    let pdf: Uint8Array | null = null;
    const report = await this.http(this.api(`/api/public/cases/${id}/report/`), { headers });
    if (report.ok && (report.headers.get("content-type") ?? "").includes("pdf")) {
      pdf = new Uint8Array(await report.arrayBuffer());
    }
    return { results, pdf };
  }
}

/** The provider named on a request. Unknown names aren't trusted. */
export function screeningProvider(id: string): ScreeningProvider | null {
  return id === "certn" ? Certn.fromEnv() : null;
}

/** "Ana María López" → first "Ana María", last "López". */
export function splitName(name: string): { first: string; last: string } {
  const words = name.trim().split(/\s+/);
  if (words.length < 2) return { first: words[0] ?? "", last: words[0] ?? "" };
  return { first: words.slice(0, -1).join(" "), last: words[words.length - 1] };
}

// ── Document checks (Premium) ───────────────────────────────────────────────
//  Spots edited pay stubs and bank statements. The provider is chosen at
//  sign-up; until one is connected, nothing is sent anywhere.

export type DocumentVerdict = "looks_ok" | "possible_edit" | "unreadable";

export interface DocumentChecker {
  readonly id: string;
  check(file: Uint8Array, contentType: string): Promise<{ verdict: DocumentVerdict; note: string | null }>;
}

/** None connected by default; a provider's adapter is added here. */
export function documentChecker(_id: string | undefined): DocumentChecker | null {
  return null;
}
