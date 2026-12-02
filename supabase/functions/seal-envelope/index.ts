// ============================================================================
//  Purrperty — Edge Function: seal-envelope
// ============================================================================
//  The app calls this after the last signature it collects. (The public
//  signing page seals by itself.) The caller must be able to see the
//  envelope under their own RLS: staff of the organization or one of its
//  signers. Sealing itself runs with the service role and is idempotent.
//
//  Deploy:  supabase functions deploy seal-envelope
// ============================================================================

import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { sealEnvelope } from "../_shared/seal.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

export async function handle(req: Request): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const caller = callerClient(req);
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  const body = await readJSON<{ envelope_id?: string }>(req, 2_000);
  const id = body?.envelope_id;
  if (typeof id !== "string" || !UUID.test(id)) return fail("invalid", "Which envelope?", 400);

  // Visible to the caller? RLS answers.
  const { data: visible } = await caller.from("signature_envelopes").select("id").eq("id", id).maybeSingle();
  if (!visible) return fail("not_found", "That envelope isn't yours.", 404);

  const result = await sealEnvelope(serviceClient(), id);
  return result.ok ? json(result) : fail(result.status, result.message ?? "It couldn't be sealed.", 409);
}

if (import.meta.main) Deno.serve(handle);
