// ============================================================================
//  Purrperty — Edge Function: insurance-reminders
// ============================================================================
//  Once a day: reminds tenants whose proof of insurance lapses in 30 days,
//  in 7 days, or has just lapsed (in the portal and by email), and tells
//  staff when one has lapsed. Each reminder goes once; renewing replaces
//  the old policy, so no one is reminded about one they've renewed.
//
//  Deploy:  supabase functions deploy insurance-reminders --no-verify-jwt
//  Secrets: CRON_SECRET; RESEND_API_KEY + PURRPERTY_EMAIL_FROM for email.
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { serviceClient } from "../_shared/clients.ts";
import { fail, json } from "../_shared/http.ts";
import { timingSafeEqual } from "../_shared/webhook.ts";

export interface DueInsurance {
  policy_id: string; kind: "expires_in_30" | "expires_in_7" | "expired"; organization_id: string; lease_id: string;
  tenant_id: string; tenant_name: string; tenant_email: string | null; portal_user_id: string | null;
  expires_on: string; insurer: string;
}

/** The words: plain, with what to do next. */
export function insuranceText(due: DueInsurance): { title: string; body: string } {
  const date = new Date(due.expires_on + "T12:00:00Z").toLocaleDateString("en-CA", { month: "long", day: "numeric", timeZone: "UTC" });
  const first = due.tenant_name.split(" ")[0] || "there";
  switch (due.kind) {
    case "expires_in_30":
      return { title: "Tenant insurance renews soon", body: `Hi ${first}, your ${due.insurer} policy ends on ${date}. When you renew, add the new proof in the app.` };
    case "expires_in_7":
      return { title: "Tenant insurance ends in a week", body: `Hi ${first}, your ${due.insurer} policy ends on ${date}. Add your renewed proof in the app so your landlord has it.` };
    default:
      return { title: "Tenant insurance has ended", body: `Hi ${first}, your ${due.insurer} policy ended on ${date}. Add your current proof in the app.` };
  }
}

export async function handle(req: Request, deps: { service?: SupabaseClient; http?: typeof fetch; today?: string } = {}): Promise<Response> {
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || !timingSafeEqual(secret, req.headers.get("x-cron-secret") ?? "")) return fail("unauthorized", "Not allowed.", 401);
  const db = deps.service ?? serviceClient();
  const http = deps.http ?? fetch;
  const today = deps.today ?? new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const { data: rows, error } = await db.rpc("due_insurance_reminders", { p_today: today });
  if (error) return fail("failed", "Couldn't read reminders.", 500);

  const resend = Deno.env.get("RESEND_API_KEY"), from = Deno.env.get("PURRPERTY_EMAIL_FROM");
  let sent = 0;
  for (const due of (rows ?? []) as DueInsurance[]) {
    const { title, body } = insuranceText(due);
    let delivered = false;
    if (due.portal_user_id) {
      const { error: pushError } = await db.rpc("emit_notification", {
        p_org: due.organization_id, p_recipient: due.portal_user_id, p_category: "lease", p_priority: "normal",
        p_title: title, p_body: body, p_subject_type: "lease", p_subject_id: due.lease_id,
        p_group_key: `insurance:${due.policy_id}`,
      });
      delivered ||= !pushError;
    }
    if (due.tenant_email && resend && from) {
      const res = await http("https://api.resend.com/emails", {
        method: "POST", headers: { Authorization: `Bearer ${resend}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from, to: [due.tenant_email], subject: title, text: body }),
      });
      delivered ||= res.ok;
    }
    if (due.kind === "expired") {
      const { error: staffError } = await db.rpc("emit_to_staff", {
        p_org: due.organization_id, p_category: "lease", p_priority: "normal",
        p_title: "Tenant insurance has ended", p_body: `${due.tenant_name}'s ${due.insurer} policy ended on ${due.expires_on}.`,
        p_subject_type: "lease", p_subject_id: due.lease_id, p_deep_link: "rentos://properties/insurance",
      });
      delivered ||= !staffError;
    }
    if (delivered) {
      await db.from("insurance_reminder_log").insert({ policy_id: due.policy_id, kind: due.kind });
      sent++;
    }
  }
  return json({ sent });
}

if (import.meta.main) Deno.serve((req) => handle(req));
