// ============================================================================
//  Purrperty — Edge Function: rent-reminders
// ============================================================================
//  Once a day: reminds tenants about rent on the landlord's schedule (days
//  before, on the day, days after), by the landlord's channels: the portal
//  (push), email, text. Friendly and factual: never a late fee (Ontario
//  allows none), never a threat. Each reminder goes once.
//
//  Deploy:  supabase functions deploy rent-reminders --no-verify-jwt
//  Secrets: CRON_SECRET; RESEND_API_KEY + PURRPERTY_EMAIL_FROM for email;
//           TWILIO_ACCOUNT_SID + TWILIO_AUTH_TOKEN + TWILIO_FROM for texts.
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { serviceClient } from "../_shared/clients.ts";
import { fail, json } from "../_shared/http.ts";
import { timingSafeEqual } from "../_shared/webhook.ts";

export interface Due {
  lease_id: string; organization_id: string; tenant_id: string; portal_user_id: string | null; tenant_name: string;
  email: string | null; phone: string | null; rent_month: string; due_on: string; offset_days: number; owing: number;
  channels: string[]; autopay: boolean;
}

/** The words. No late fees, no threats; a way to talk if it's hard. */
export function reminderText(due: Due): { title: string; body: string } {
  const money = Number(due.owing).toLocaleString("en-CA", { style: "currency", currency: "CAD" });
  const date = new Date(due.due_on + "T12:00:00Z").toLocaleDateString("en-CA", { month: "long", day: "numeric", timeZone: "UTC" });
  const first = due.tenant_name.split(" ")[0] || "there";
  if (due.offset_days > 0) {
    return due.autopay
      ? { title: "Rent is coming up", body: `Hi ${first}, AutoPay will pay ${money} for rent on ${date}. Nothing to do.` }
      : { title: "Rent is coming up", body: `Hi ${first}, rent of ${money} is due on ${date}. You can pay in the app or by e-Transfer.` };
  }
  if (due.offset_days === 0) {
    return { title: "Rent is due today", body: `Hi ${first}, rent of ${money} is due today. You can pay in the app or by e-Transfer.` };
  }
  return { title: "Rent is still open", body: `Hi ${first}, ${money} for rent due ${date} hasn't come in yet. If something's come up, message your landlord in the app.` };
}

export async function handle(req: Request, deps: { service?: SupabaseClient; http?: typeof fetch } = {}): Promise<Response> {
  const secret = Deno.env.get("CRON_SECRET");
  if (!secret || !timingSafeEqual(secret, req.headers.get("x-cron-secret") ?? "")) return fail("unauthorized", "Not allowed.", 401);
  const db = deps.service ?? serviceClient();
  const http = deps.http ?? fetch;
  const today = new Date().toLocaleDateString("en-CA", { timeZone: "America/Toronto" });
  const { data: rows, error } = await db.rpc("due_rent_reminders", { p_today: today });
  if (error) return fail("failed", "Couldn't read reminders.", 500);

  const resend = Deno.env.get("RESEND_API_KEY"), from = Deno.env.get("PURRPERTY_EMAIL_FROM");
  const sid = Deno.env.get("TWILIO_ACCOUNT_SID"), token = Deno.env.get("TWILIO_AUTH_TOKEN"), sms = Deno.env.get("TWILIO_FROM");
  let sent = 0;
  for (const due of (rows ?? []) as Due[]) {
    const { title, body } = reminderText(due);
    let delivered = false;
    if (due.channels.includes("push") && due.portal_user_id) {
      const { error: pushError } = await db.rpc("emit_notification", {
        p_org: due.organization_id, p_recipient: due.portal_user_id, p_category: "payment", p_priority: "normal",
        p_title: title, p_body: body, p_subject_type: "lease", p_subject_id: due.lease_id,
        p_group_key: `rent:${due.lease_id}:${due.rent_month}`,
      });
      delivered ||= !pushError;
    }
    if (due.channels.includes("email") && due.email && resend && from) {
      const res = await http("https://api.resend.com/emails", {
        method: "POST", headers: { Authorization: `Bearer ${resend}`, "Content-Type": "application/json" },
        body: JSON.stringify({ from, to: [due.email], subject: title, text: body }),
      });
      delivered ||= res.ok;
    }
    if (due.channels.includes("sms") && due.phone && sid && token && sms) {
      const res = await http(`https://api.twilio.com/2010-04-01/Accounts/${encodeURIComponent(sid)}/Messages.json`, {
        method: "POST",
        headers: { Authorization: `Basic ${btoa(`${sid}:${token}`)}`, "Content-Type": "application/x-www-form-urlencoded" },
        body: new URLSearchParams({ To: due.phone, From: sms, Body: body }),
      });
      delivered ||= res.ok;
    }
    if (delivered) {
      await db.from("rent_reminder_log").insert({ lease_id: due.lease_id, rent_month: due.rent_month, offset_days: due.offset_days });
      sent++;
    }
  }
  return json({ sent });
}

if (import.meta.main) Deno.serve((req) => handle(req));
