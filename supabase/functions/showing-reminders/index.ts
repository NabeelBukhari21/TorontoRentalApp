// ============================================================================
//  Purrperty — Edge Function: showing-reminders
// ============================================================================
//  Run on a schedule (Supabase Cron, e.g. every hour). Emails everyone with
//  a viewing in the next 24 hours, once, with the time, the place, the
//  landlord's note and a link to cancel.
//
//  Deploy:  supabase functions deploy showing-reminders --no-verify-jwt
//  Secrets: CRON_SECRET (the scheduler sends it as x-cron-secret)
//           RESEND_API_KEY, PURRPERTY_EMAIL_FROM  (optional: without them
//           nothing is emailed and nothing is marked as reminded)
//           PURRPERTY_PAGES_URL (where web/pages is hosted)
// ============================================================================

import { serviceClient } from "../_shared/clients.ts";
import { fail, json } from "../_shared/http.ts";
import { timingSafeEqual } from "../_shared/webhook.ts";

export interface DueShowing {
  booking_id: string;
  organization_id: string;
  name: string;
  email: string;
  starts_at: string;
  ends_at: string;
  title: string;
  place: string;
  visitor_note: string | null;
  organization: string;
}

/** "Thursday, December 3, 6:00 p.m. – 6:30 p.m.", in Toronto time. */
export function whenText(startsAt: string, endsAt: string): string {
  const zone = { timeZone: "America/Toronto" } as const;
  const day = new Date(startsAt).toLocaleDateString("en-CA", { ...zone, weekday: "long", month: "long", day: "numeric" });
  const time = (iso: string) => new Date(iso).toLocaleTimeString("en-CA", { ...zone, hour: "numeric", minute: "2-digit" });
  return `${day}, ${time(startsAt)} – ${time(endsAt)}`;
}

/** Plain text, no tracking, no HTML from user data. */
export function reminderText(due: DueShowing, link: string): { subject: string; text: string } {
  return {
    subject: `Reminder: your viewing of ${due.title}`,
    text:
      `Hi ${due.name},\n\n` +
      `This is a reminder of your viewing with ${due.organization}.\n\n` +
      `When: ${whenText(due.starts_at, due.ends_at)}\n` +
      `Where: ${due.place}\n` +
      (due.visitor_note ? `Note from the landlord: ${due.visitor_note}\n` : "") +
      `\nCan't make it? Cancel here so someone else can have the time:\n${link}\n`,
  };
}

export async function handle(req: Request): Promise<Response> {
  const secret = Deno.env.get("CRON_SECRET");
  const given = req.headers.get("x-cron-secret") ?? "";
  if (!secret || !timingSafeEqual(secret, given)) return fail("unauthorized", "Not allowed.", 401);

  const apiKey = Deno.env.get("RESEND_API_KEY");
  const from = Deno.env.get("PURRPERTY_EMAIL_FROM");
  const pages = Deno.env.get("PURRPERTY_PAGES_URL");
  if (!apiKey || !from || !pages) return json({ sent: 0, skipped: "email not configured" });

  const db = serviceClient();
  const { data, error } = await db.rpc("due_showing_reminders");
  if (error) return fail("unavailable", "Couldn't read reminders.", 503);

  let sent = 0;
  for (const due of (data ?? []) as DueShowing[]) {
    const { data: token } = await db.rpc("issue_public_link_server", {
      p_kind: "showing", p_subject_id: due.booking_id, p_org: due.organization_id, p_ttl: "2 days",
    });
    if (typeof token !== "string") continue;
    const { subject, text } = reminderText(due, `${pages.replace(/#.*$/, "")}#${token}`);
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to: [due.email], subject, text }),
    });
    if (response.ok) {
      await db.rpc("record_showing_reminder", { p_booking_id: due.booking_id });
      sent++;
    }
  }
  return json({ sent });
}

if (import.meta.main) Deno.serve(handle);
