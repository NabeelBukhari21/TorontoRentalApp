// ============================================================================
//  Purrperty — Edge Function: listing-feed
// ============================================================================
//  GET /functions/v1/listing-feed?t=<feed token>
//
//  The organization's live listings that are marked for the feed, as JSON
//  ("purrperty-listings/1"), for rental sites that read a feed. Feed
//  readers fetch by URL, so the token is in the query; only its hash is
//  stored, a new one retires the old, and the feed holds nothing that
//  isn't already on the public listing pages. Photo links last 7 days;
//  readers fetch far more often than that.
//
//  Deploy:  supabase functions deploy listing-feed --no-verify-jwt
// ============================================================================

import { serviceClient } from "../_shared/clients.ts";
import { fail } from "../_shared/http.ts";
import { signListingPhotos } from "../_shared/listing_photos.ts";

const TOKEN = /^[0-9a-f]{64}$/;

export async function handle(req: Request): Promise<Response> {
  if (req.method !== "GET") return fail("method", "Use GET.", 405);
  const token = new URL(req.url).searchParams.get("t") ?? "";
  if (!TOKEN.test(token)) return fail("not_found", "No such feed.", 404);

  const db = serviceClient();
  const { data, error } = await db.rpc("listing_feed", { p_token: token });
  if (error) return fail("unavailable", "The feed couldn't be read.", 503);
  if (!data) return fail("not_found", "No such feed.", 404);

  const listings = [];
  for (const listing of (data.listings ?? []) as Record<string, unknown>[]) {
    listings.push(await signListingPhotos(db, listing, 7 * 86_400));
  }
  return new Response(JSON.stringify({
    format: "purrperty-listings/1",
    generated_at: new Date().toISOString(),
    organization: data.organization,
    listings,
  }), {
    headers: {
      "Content-Type": "application/json",
      "Cache-Control": "public, max-age=900",
      "X-Content-Type-Options": "nosniff",
    },
  });
}

if (import.meta.main) Deno.serve(handle);
