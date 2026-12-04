// ============================================================================
//  Purrperty — Edge Function: document-check (Premium)
// ============================================================================
//  Asks the document-check provider whether an uploaded pay stub or bank
//  statement looks edited. The answer is a flag for a person to look at,
//  never a decision. Only staff who can see the file, on a plan with the
//  feature (org_has_premium, the server's own rule), and only once a
//  provider is connected: until then nothing is sent anywhere.
//
//  Deploy:  supabase functions deploy document-check
//  Secrets: DOCUMENT_CHECK_PROVIDER and that provider's own.
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { type DocumentChecker, documentChecker } from "../_shared/screening.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function handle(
  req: Request,
  deps: { caller?: SupabaseClient | null; service?: SupabaseClient; checker?: DocumentChecker | null } = {},
): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const caller = deps.caller === undefined ? callerClient(req) : deps.caller;
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  const body = await readJSON<{ document_id?: string }>(req, 1_000);
  const id = body?.document_id;
  if (typeof id !== "string" || !UUID.test(id)) return fail("invalid", "Which file?", 400);

  // Visible to the caller? RLS answers (staff of the organization only).
  const { data: doc } = await caller.from("application_documents")
    .select("id, organization_id, path, content_type").eq("id", id).maybeSingle();
  if (!doc) return fail("not_found", "That file isn't yours.", 404);

  const db = deps.service ?? serviceClient();
  const { data: premium } = await db.rpc("org_has_premium", { p_org: doc.organization_id });
  if (premium !== true) return fail("premium_required", "Document checks are part of Premium.", 402);

  const checker = deps.checker === undefined ? documentChecker(Deno.env.get("DOCUMENT_CHECK_PROVIDER")) : deps.checker;
  if (!checker) return fail("unavailable", "No document-check company is connected yet.", 503);

  await db.rpc("record_document_check", { p_document_id: id, p_status: "checking" });
  const { data: file, error } = await db.storage.from("applications").download(doc.path);
  if (error || !file) {
    await db.rpc("record_document_check", { p_document_id: id, p_status: "unreadable", p_note: "The file couldn't be read." });
    return json({ status: "unreadable" });
  }
  try {
    const result = await checker.check(new Uint8Array(await file.arrayBuffer()), doc.content_type);
    await db.rpc("record_document_check", { p_document_id: id, p_status: result.verdict, p_note: result.note });
    return json({ status: result.verdict, note: result.note });
  } catch {
    await db.rpc("record_document_check", { p_document_id: id, p_status: "not_checked" });
    return fail("provider", "The check didn't go through. Try again later.", 502);
  }
}

if (import.meta.main) Deno.serve((req) => handle(req));
