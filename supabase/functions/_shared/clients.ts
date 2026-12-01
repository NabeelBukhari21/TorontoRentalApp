// ============================================================================
//  Purrperty — Supabase clients for Edge Functions
// ============================================================================
//  Three kinds of caller, three clients:
//
//  • callerClient(req) — runs as the signed-in user, under their RLS. Use it
//    for anything a user asks for; the database decides what they may see.
//  • anonClient()      — runs as anon. Public pages use it to resolve a
//    share token through security-definer functions granted to anon.
//  • serviceClient()   — bypasses RLS. Only for server-trusted writes:
//    webhooks from providers, and rows the client must never write
//    (partner connections, confirmed payments). Never expose its results
//    unfiltered.
// ============================================================================

import { createClient, type SupabaseClient } from "jsr:@supabase/supabase-js@2";

function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`Missing environment variable ${name}`);
  return value;
}

export function callerClient(req: Request): SupabaseClient | null {
  const auth = req.headers.get("Authorization");
  if (!auth) return null;
  return createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    global: { headers: { Authorization: auth } },
    auth: { persistSession: false },
  });
}

export function anonClient(): SupabaseClient {
  return createClient(env("SUPABASE_URL"), env("SUPABASE_ANON_KEY"), {
    auth: { persistSession: false },
  });
}

export function serviceClient(): SupabaseClient {
  return createClient(env("SUPABASE_URL"), env("SUPABASE_SERVICE_ROLE_KEY"), {
    auth: { persistSession: false },
  });
}

/** The signed-in staff member and their organization, or null. */
export async function requireStaff(
  req: Request,
): Promise<{ client: SupabaseClient; userId: string; organizationId: string } | null> {
  const client = callerClient(req);
  if (!client) return null;
  const { data: userData } = await client.auth.getUser();
  const user = userData?.user;
  if (!user) return null;
  // The organization comes from the database, never from the request.
  const { data: staff } = await client.rpc("is_staff");
  if (staff !== true) return null;
  const { data: profile } = await client
    .from("users")
    .select("organization_id")
    .eq("id", user.id)
    .single();
  const organizationId = profile?.organization_id as string | undefined;
  if (!organizationId) return null;
  return { client, userId: user.id, organizationId };
}
