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
//  Deliberately thin. Every page kind has a SQL function that takes the
//  token, checks it, and returns only what that page may show:
//
//      public_page_<kind>(p_token)                       → the page
//      public_action_<kind>_<action>(p_token, p_data)    → a form submission
//
//  So all access rules live in the database, run as anon, and are tested
//  there. This function only routes. Later steps register their kinds below.
//
//  Deploy:  supabase functions deploy public-pages --no-verify-jwt
//           (callers are anonymous; the token is the credential)
// ============================================================================

import { anonClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";

type Kind = "listing" | "application" | "showing" | "signing" | "inspection";

interface PageKind {
  /** Actions the page may submit, by name. Each maps to its SQL function. */
  actions: readonly string[];
}

/** Kinds with a page. Steps 6–17 add theirs. */
export const PAGES: Partial<Record<Kind, PageKind>> = {};

interface Body {
  token?: string;
  action?: string;
  data?: Record<string, unknown>;
}

const TOKEN = /^[0-9a-f]{64}$/;
const ACTION = /^[a-z_]{1,40}$/;

/** One answer for every dead link, so tokens can't be probed. */
const gone = () => fail("link_unavailable", "This link has expired or was turned off.", 404);

export async function handle(req: Request): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const body = await readJSON<Body>(req);
  if (!body || typeof body.token !== "string" || !TOKEN.test(body.token)) return gone();

  const db = anonClient();

  // Which kind of page is this? Resolving also counts the open.
  const { data: rows, error } = await db.rpc("resolve_public_link", { p_token: body.token });
  if (error) return fail("unavailable", "Something went wrong. Try again in a moment.", 503);
  const link = Array.isArray(rows) ? rows[0] : null;
  if (!link) return gone();

  const kind = link.kind as Kind;
  const page = PAGES[kind];
  if (!page) return gone();

  if (!body.action) {
    const { data, error: loadError } = await db.rpc(`public_page_${kind}`, { p_token: body.token });
    if (loadError || !data) return gone();
    return json({ kind, page: data });
  }

  if (!ACTION.test(body.action) || !page.actions.includes(body.action)) {
    return fail("action", "That can't be done from this page.", 400);
  }
  const { data, error: actionError } = await db.rpc(`public_action_${kind}_${body.action}`, {
    p_token: body.token,
    p_data: body.data ?? {},
  });
  if (actionError) {
    // SQL functions raise with a plain-language message for the person;
    // anything else stays generic.
    const message = actionError.code === "P0001" ? actionError.message : "That didn't go through. Try again.";
    return fail("rejected", message, 422);
  }
  return json({ kind, result: data ?? null });
}

if (import.meta.main) Deno.serve(handle);
