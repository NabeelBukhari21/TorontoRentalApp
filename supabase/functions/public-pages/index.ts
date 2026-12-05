// ============================================================================
//  Purrperty — Edge Function: public-pages
// ============================================================================
//  The API behind the pages people open from a share link: applicants,
//  guest signers, inspectors. The pages themselves are static files in
//  `web/pages/` (Supabase serves function HTML as plain text on its own
//  domain, so the HTML lives elsewhere); they POST here.
//
//  The token travels in the request body, never the URL: links carry it
//  after `#`, which browsers don't send to any server, so it stays out of
//  access logs and Referer headers.
//
//  Deliberately thin. Every page kind has SQL functions that take the
//  token, check it, and return only what that page may show:
//
//      public_page_<kind>(p_token, p_data)               → the page
//      public_action_<kind>_<action>(p_token, p_data)    → a form submission
//
//  They're granted to the service role only and called from here, so the
//  visitor's IP and device in p_data (_ip, _ua) come from this function,
//  never from the visitor. All access rules still live in the database.
//
//  Deploy:  supabase functions deploy public-pages --no-verify-jwt
//           (callers are anonymous; the token is the credential)
// ============================================================================

import { anonClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { sealEnvelope } from "../_shared/seal.ts";
import { signListingPhotos } from "../_shared/listing_photos.ts";
import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";

type Kind = "listing" | "application" | "showing" | "signing" | "inspection";

interface PageKind {
  /** Actions the page may submit, by name. Each maps to its SQL function. */
  actions: readonly string[];
  /** Adds what SQL can't make, e.g. short-lived file links. */
  decorate?: (db: SupabaseClient, page: Record<string, unknown>) => Promise<Record<string, unknown>>;
  /** Runs after an action succeeds, e.g. sealing a finished envelope. */
  after?: (db: SupabaseClient, action: string, result: Record<string, unknown>) => Promise<Record<string, unknown>>;
}

/** Signed links to an envelope's files, valid for 10 minutes. */
async function signingFiles(db: SupabaseClient, page: Record<string, unknown>) {
  const out: Record<string, unknown> = { ...page };
  for (const [key, path] of [["document_url", page.document_path], ["sealed_url", page.sealed_path]] as const) {
    if (typeof path === "string") {
      const { data } = await db.storage.from("signatures").createSignedUrl(path, 600);
      out[key] = data?.signedUrl ?? null;
    }
  }
  delete out.document_path;
  delete out.sealed_path;
  return out;
}

/**
 * Applications: SQL reserves a place for a file and returns its path; this
 * makes a one-time upload URL for exactly that path (valid 2 hours), so the
 * browser sends the file straight to storage. Removing a file deletes it.
 */
export async function applicationFiles(db: SupabaseClient, action: string, result: Record<string, unknown>) {
  const bucket = db.storage.from("applications");
  if (action === "upload" && typeof result.path === "string") {
    const { data, error } = await bucket.createSignedUploadUrl(result.path);
    if (error || !data) return { ok: false };
    return { ok: true, document_id: result.document_id, upload_url: data.signedUrl };
  }
  if (action === "remove_document" && typeof result.removed_path === "string") {
    await bucket.remove([result.removed_path]);
    return { ok: true };
  }
  return result;
}

/** Kinds with a page. Later steps add theirs. */
export const PAGES: Partial<Record<Kind, PageKind>> = {
  listing: {
    actions: ["inquire", "book", "apply"],
    decorate: (db, page) => signListingPhotos(db, page, 3600),
  },
  showing: {
    actions: ["cancel"],
  },
  inspection: {
    actions: ["submit"],
  },
  application: {
    actions: ["save", "add_person", "submit", "withdraw", "upload", "confirm_upload", "remove_document"],
    after: applicationFiles,
  },
  signing: {
    actions: ["sign", "decline"],
    decorate: signingFiles,
    after: async (db, action, result) => {
      if (action === "sign" && result.all_signed === true && typeof result.envelope_id === "string") {
        const seal = await sealEnvelope(db, result.envelope_id);
        return { ...result, sealed: seal.ok };
      }
      return result;
    },
  },
};

interface Body {
  token?: string;
  action?: string;
  data?: Record<string, unknown>;
}

const TOKEN = /^[0-9a-f]{64}$/;
const ACTION = /^[a-z_]{1,40}$/;

/** One answer for every dead link, so tokens can't be probed. */
const gone = () => fail("link_unavailable", "This link has expired or was turned off.", 404);

/** The visitor as this function sees them. Overwrites anything they sent. */
function visitor(req: Request, data: Record<string, unknown> = {}): Record<string, unknown> {
  const ip = (req.headers.get("x-forwarded-for") ?? req.headers.get("cf-connecting-ip") ?? "").split(",")[0].trim();
  const { _ip: _a, _ua: _b, ...rest } = data;
  return { ...rest, _ip: ip.slice(0, 64) || null, _ua: (req.headers.get("user-agent") ?? "").slice(0, 300) || null };
}

export async function handle(req: Request): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const body = await readJSON<Body>(req);
  if (!body || typeof body.token !== "string" || !TOKEN.test(body.token)) return gone();

  // Which kind of page is this? Resolving also counts the open.
  const { data: rows, error } = await anonClient().rpc("resolve_public_link", { p_token: body.token });
  if (error) return fail("unavailable", "Something went wrong. Try again in a moment.", 503);
  const link = Array.isArray(rows) ? rows[0] : null;
  if (!link) return gone();

  const kind = link.kind as Kind;
  const page = PAGES[kind];
  if (!page) return gone();

  const db = serviceClient();

  if (!body.action) {
    const { data, error: loadError } = await db.rpc(`public_page_${kind}`, {
      p_token: body.token,
      p_data: visitor(req),
    });
    if (loadError || !data) return gone();
    return json({ kind, page: page.decorate ? await page.decorate(db, data) : data });
  }

  if (!ACTION.test(body.action) || !page.actions.includes(body.action)) {
    return fail("action", "That can't be done from this page.", 400);
  }
  const data = body.data && typeof body.data === "object" ? body.data : {};
  const { data: result, error: actionError } = await db.rpc(`public_action_${kind}_${body.action}`, {
    p_token: body.token,
    p_data: visitor(req, data),
  });
  if (actionError) {
    // SQL functions raise with a plain-language message for the person;
    // anything else stays generic.
    const message = actionError.code === "P0001" ? actionError.message : "That didn't go through. Try again.";
    return fail("rejected", message, 422);
  }
  const final = page.after && result && typeof result === "object"
    ? await page.after(db, body.action, result as Record<string, unknown>)
    : result;
  return json({ kind, result: final ?? null });
}

if (import.meta.main) Deno.serve(handle);
