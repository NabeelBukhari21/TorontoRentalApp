// ============================================================================
//  Purrperty — Edge Function: signature-reminders
// ============================================================================
//  Run on a schedule (Supabase Cron, e.g. every hour). Emails each signer
//  whose turn it is and who hasn't answered within the envelope's reminder
//  interval, with a fresh link to the signing page. At most 5 reminders.
//
//  Deploy:  supabase functions deploy signature-reminders --no-verify-jwt
//  Secrets: CRON_SECRET (the scheduler sends it as x-cron-secret)
//           RESEND_API_KEY, PURRPERTY_EMAIL_FROM  (optional: without them
//           nothing is emailed and nothing is marked as reminded)
//           PURRPERTY_PAGES_URL (where web/pages is hosted)
// ============================================================================

import { serviceClient } from "../_shared/clients.ts";
import { fail, json } from "../_shared/http.ts";
import { timingSafeEqual } from "../_shared/webhook.ts";

interface Due {
  signer_id: string;
  envelope_id: string;
  organization_id: string;
  name: string;
  email: string;
  title: string;
  organization: string;
}

/** Plain text, no tracking, no HTML from user data. */
export function reminderText(due: Due, link: string): { subject: string; text: string } {
  return {
    subject: `Reminder: ${due.title} is waiting for your signature`,
    text:
      `Hi ${due.name},\n\n` +
      `${due.organization} sent you "${due.title}" to sign, and it's still waiting for you.\n\n` +
      `Read and sign it here:\n${link}\n\n` +
      `If you weren't expecting this, you can ignore it or reply to let them know.\n`,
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
  const { data, error } = await db.rpc("due_signature_reminders");
  if (error) return fail("unavailable", "Couldn't read reminders.", 503);

  let sent = 0;
  for (const due of (data ?? []) as Due[]) {
    const { data: token } = await db.rpc("issue_public_link_server", {
      p_kind: "signing", p_subject_id: due.signer_id, p_org: due.organization_id,
    });
    if (typeof token !== "string") continue;
    const link = `${pages.replace(/#.*$/, "")}#${token}`;
    const { subject, text } = reminderText(due, link);
    const response = await fetch("https://api.resend.com/emails", {
      method: "POST",
      headers: { Authorization: `Bearer ${apiKey}`, "Content-Type": "application/json" },
      body: JSON.stringify({ from, to: [due.email], subject, text }),
    });
    if (response.ok) {
      await db.rpc("record_signature_reminder", { p_signer_id: due.signer_id });
      sent++;
    }
  }
  return json({ sent });
}

if (import.meta.main) Deno.serve(handle);
