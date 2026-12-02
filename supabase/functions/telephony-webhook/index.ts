// ============================================================================
//  Purrperty — Edge Function: telephony-webhook (Premium: listing numbers)
// ============================================================================
//  Twilio calls this for texts and calls to a listing's phone number. The
//  signature is checked first; then the caller becomes (or adds to) a lead,
//  and Twilio gets plain TwiML back: an auto-reply for a text, and for a
//  call, the landlord's forwarding number (never shown to the caller) or a
//  short message if there isn't one.
//
//  Deploy:  supabase functions deploy telephony-webhook --no-verify-jwt
//  Secrets: TWILIO_AUTH_TOKEN, and PUBLIC_WEBHOOK_URL (this function's public
//           URL exactly as set in Twilio, since the signature covers it)
// ============================================================================

import { serviceClient } from "../_shared/clients.ts";
import { verifyTwilio } from "../_shared/webhook.ts";

const E164 = /^\+[1-9][0-9]{6,14}$/;

const xml = (body: string, status = 200) =>
  new Response(`<?xml version="1.0" encoding="UTF-8"?><Response>${body}</Response>`,
    { status, headers: { "Content-Type": "text/xml" } });

export function escapeXML(text: string): string {
  return text.replace(/[<>&'"]/g, (c) => ({ "<": "&lt;", ">": "&gt;", "&": "&amp;", "'": "&apos;", '"': "&quot;" })[c]!);
}

export async function handle(req: Request): Promise<Response> {
  if (req.method !== "POST") return new Response("Use POST", { status: 405 });
  const token = Deno.env.get("TWILIO_AUTH_TOKEN");
  const url = Deno.env.get("PUBLIC_WEBHOOK_URL");
  if (!token || !url) return new Response("Not configured", { status: 503 });

  const form = new URLSearchParams((await req.text()).slice(0, 20_000));
  const params: Record<string, string> = {};
  for (const [k, v] of form) params[k] = v;
  if (!(await verifyTwilio(token, url, params, req.headers.get("x-twilio-signature")))) {
    return new Response("Bad signature", { status: 403 });
  }

  const to = params.To ?? "", from = params.From ?? "";
  if (!E164.test(to) || !E164.test(from)) return xml("");
  const isText = "Body" in params || "MessageSid" in params;

  const { data } = await serviceClient().rpc("record_phone_lead", {
    p_to: to, p_from: from, p_kind: isText ? "sms" : "phone", p_body: isText ? (params.Body ?? "").slice(0, 1000) : "Called",
  });
  if (!data) return xml("");
  const title = escapeXML(String(data.listing_title ?? "the home"));

  if (isText) {
    return xml(`<Message>Thanks! Your message about ${title} reached the landlord. They'll reply here soon.</Message>`);
  }
  if (typeof data.forward_to === "string" && E164.test(data.forward_to)) {
    return xml(`<Dial callerId="${escapeXML(to)}">${escapeXML(data.forward_to)}</Dial>`);
  }
  return xml(`<Say>Thanks for calling about ${title}. The landlord will call you back soon.</Say>`);
}

if (import.meta.main) Deno.serve(handle);
