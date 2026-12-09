// ============================================================================
//  Purrperty — Edge Function: delete-account
// ============================================================================
//  App Store Guideline 5.1.1(v): anyone who can make an account can delete
//  it from inside the app.
//    preview → what will go (the app shows it before asking)
//    delete  → requires confirm: "DELETE". Runs delete_my_account_data as
//              the caller (their RLS and identity), removes a deleted
//              workspace's files from every bucket, then the sign-in itself.
//
//  The last owner or admin of a workspace takes the workspace with them.
//  A tenant's or vendor's records belong to their landlord and stay.
//
//  Deploy:  supabase functions deploy delete-account
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";

/** Every bucket keeps files under "<organization id>/…". */
export const BUCKETS = [
  "documents", "inspections", "signatures", "listing-photos", "applications",
  "screening", "receipts", "maintenance-media", "tenant-insurance",
] as const;

/** Removes everything under a folder, a page at a time. */
export async function removeFolder(db: SupabaseClient, bucket: string, prefix: string): Promise<number> {
  let removed = 0;
  for (let guard = 0; guard < 200; guard++) {
    const { data, error } = await db.storage.from(bucket).list(prefix, { limit: 100 });
    if (error || !data?.length) break;
    const files = data.filter((e) => e.id !== null).map((e) => `${prefix}/${e.name}`);
    const folders = data.filter((e) => e.id === null).map((e) => `${prefix}/${e.name}`);
    for (const folder of folders) removed += await removeFolder(db, bucket, folder);
    if (files.length) {
      const { error: rmError } = await db.storage.from(bucket).remove(files);
      if (rmError) break;
      removed += files.length;
    }
    if (!files.length) break;   // only folders were left, and they're done
  }
  return removed;
}

export async function handle(
  req: Request,
  deps: { caller?: SupabaseClient | null; service?: SupabaseClient } = {},
): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);
  const caller = deps.caller === undefined ? callerClient(req) : deps.caller;
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  const body = await readJSON<{ action?: string; confirm?: string }>(req, 500);

  if (body?.action === "preview") {
    const { data, error } = await caller.rpc("account_deletion_preview");
    if (error || !data) return fail("unauthorized", "Sign in first.", 401);
    return json(data);
  }
  if (body?.action !== "delete") return fail("invalid", "Unknown action.", 400);
  if (body.confirm !== "DELETE") return fail("invalid", "Type DELETE to confirm.", 400);

  const { data: who } = await caller.auth.getUser();
  const userID = who?.user?.id;
  if (!userID) return fail("unauthorized", "Sign in first.", 401);

  const { data: organizationID, error } = await caller.rpc("delete_my_account_data");
  if (error) return fail("failed", "Your account couldn't be deleted. Try again.", 500);

  const db = deps.service ?? serviceClient();
  if (typeof organizationID === "string") {
    for (const bucket of BUCKETS) await removeFolder(db, bucket, organizationID);
  }
  const { error: authError } = await db.auth.admin.deleteUser(userID);
  if (authError) return fail("failed", "Your data was deleted, but the sign-in couldn't be. Try again.", 500);
  return json({ deleted: true, organization_deleted: typeof organizationID === "string" });
}

if (import.meta.main) Deno.serve((req) => handle(req));
