// ============================================================================
//  Purrperty — signed photo links for public listings
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";

const PATH = /^[0-9a-f-]{36}\/[0-9a-f-]{36}\/[\w.-]{1,120}$/i;

/** Replaces each photo's storage path with a signed URL. */
export async function signListingPhotos(
  db: SupabaseClient,
  listing: Record<string, unknown>,
  seconds: number,
): Promise<Record<string, unknown>> {
  const photos = Array.isArray(listing.photos) ? listing.photos as { path?: string; caption?: string }[] : [];
  const signed: { url: string; caption: string | null }[] = [];
  for (const photo of photos.slice(0, 30)) {
    if (typeof photo?.path !== "string" || !PATH.test(photo.path)) continue;
    const { data } = await db.storage.from("listing-photos").createSignedUrl(photo.path, seconds);
    if (data?.signedUrl) signed.push({ url: data.signedUrl, caption: typeof photo.caption === "string" ? photo.caption : null });
  }
  return { ...listing, photos: signed };
}
