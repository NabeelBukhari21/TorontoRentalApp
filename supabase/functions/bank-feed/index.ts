// ============================================================================
//  Purrperty — Edge Function: bank-feed (Premium)
// ============================================================================
//  The app's only way to a bank. Staff on Premium can:
//    connect     → Flinks' page to pick a bank and sign in (in the app's web view)
//    link        → after Flinks redirects with a loginId: store it (server
//                  only), pull accounts and a year of transactions, sort them
//    sync        → pull again for one connection
//    disconnect  → remove the login at Flinks and stop syncing
//  Rules (apply_bank_rules) sort new transactions; the rest wait in the app.
//
//  Deploy:  supabase functions deploy bank-feed
//  Secrets: see _shared/flinks.ts
// ============================================================================

import type { SupabaseClient } from "jsr:@supabase/supabase-js@2";
import { callerClient, serviceClient } from "../_shared/clients.ts";
import { fail, json, preflight, readJSON } from "../_shared/http.ts";
import { type BankAccount, Flinks, flinksConfig, FlinksError } from "../_shared/flinks.ts";

const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

interface Body { action?: string; login_id?: string; institution?: string; connection_id?: string }

/** Writes what came back and sorts it by the organization's rules. */
export async function store(db: SupabaseClient, org: string, connectionID: string, accounts: BankAccount[]) {
  let added = 0;
  for (const account of accounts) {
    const { data: row, error } = await db.from("bank_accounts").upsert({
      organization_id: org, connection_id: connectionID, external_id: account.externalId, title: account.title,
      last_four: account.lastFour, category: account.category, currency: account.currency, balance: account.balance,
    }, { onConflict: "connection_id,external_id" }).select("id").single();
    if (error || !row) throw new FlinksError("The accounts couldn't be saved.");
    if (account.transactions.length === 0) continue;
    const { data: inserted } = await db.from("bank_transactions").upsert(
      account.transactions.map((t) => ({
        organization_id: org, account_id: row.id, external_id: t.externalId, posted_on: t.postedOn,
        description: t.description, debit: t.debit, credit: t.credit,
      })),
      // Never overwrite a transaction already sorted.
      { onConflict: "account_id,external_id", ignoreDuplicates: true },
    ).select("id");
    added += inserted?.length ?? 0;
  }
  const { data: sorted } = await db.rpc("apply_bank_rules", { p_org: org });
  return { added, sorted: typeof sorted === "number" ? sorted : 0 };
}

export async function handle(
  req: Request,
  deps: { caller?: SupabaseClient | null; service?: SupabaseClient; flinks?: Flinks | null } = {},
): Promise<Response> {
  const pre = preflight(req);
  if (pre) return pre;
  if (req.method !== "POST") return fail("method", "Use POST.", 405);

  const caller = deps.caller === undefined ? callerClient(req) : deps.caller;
  if (!caller) return fail("unauthorized", "Sign in first.", 401);
  const body = await readJSON<Body>(req, 2_000);

  // Staff who manage the portfolio, on Premium: the database answers, as the caller.
  const [{ data: premium }, { data: manager }, { data: org }] = await Promise.all([
    caller.rpc("current_org_has_premium"), caller.rpc("can_manage_portfolio"), caller.rpc("current_org_id"),
  ]);
  if (manager !== true || typeof org !== "string") return fail("forbidden", "Only owners and managers can connect a bank.", 403);
  if (premium !== true) return fail("premium_required", "Bank feeds are part of Premium.", 402);

  const config = flinksConfig();
  const flinks = deps.flinks === undefined ? (config ? new Flinks(config) : null) : deps.flinks;
  if (!flinks) return fail("unavailable", "Bank feeds aren't connected yet.", 503);
  // Only actions that write need the service role.
  const service = () => deps.service ?? serviceClient();

  try {
    switch (body?.action) {
      case "connect":
        return json({ url: await flinks.connectUrl(crypto.randomUUID()) });

      case "link": {
        if (!body.login_id || !UUID.test(body.login_id)) return fail("invalid", "That bank sign-in didn't finish.", 400);
        const db = service();
        const pulled = await flinks.accounts(body.login_id);
        const { data: connection, error } = await db.from("bank_connections").upsert({
          organization_id: org, provider: "flinks", login_id: body.login_id,
          institution: (pulled.institution ?? body.institution ?? "").slice(0, 120) || null,
          status: "connected", last_synced_at: new Date().toISOString(), last_error: null,
        }, { onConflict: "provider,login_id" }).select("id, organization_id").single();
        if (error || !connection || connection.organization_id !== org) {
          return fail("conflict", "That bank login belongs to another account.", 409);
        }
        return json({ connection_id: connection.id, ...(await store(db, org, connection.id, pulled.accounts)) });
      }

      case "sync":
      case "disconnect": {
        if (!body.connection_id || !UUID.test(body.connection_id)) return fail("invalid", "Which bank?", 400);
        const db = service();
        const { data: connection } = await db.from("bank_connections").select("id, login_id, status")
          .eq("id", body.connection_id).eq("organization_id", org).maybeSingle();
        if (!connection?.login_id) return fail("not_found", "That bank isn't connected.", 404);
        if (body.action === "disconnect") {
          await flinks.deleteLogin(connection.login_id);
          await db.from("bank_connections").update({ status: "disconnected", login_id: null }).eq("id", connection.id);
          return json({ ok: true });
        }
        await db.from("bank_connections").update({ status: "syncing" }).eq("id", connection.id);
        try {
          const pulled = await flinks.accounts(connection.login_id);
          const result = await store(db, org, connection.id, pulled.accounts);
          await db.from("bank_connections").update({ status: "connected", last_synced_at: new Date().toISOString(), last_error: null })
            .eq("id", connection.id);
          return json(result);
        } catch (e) {
          await db.from("bank_connections").update({ status: "error", last_error: e instanceof FlinksError ? e.message : "Sync failed." })
            .eq("id", connection.id);
          throw e;
        }
      }

      default:
        return fail("invalid", "Unknown action.", 400);
    }
  } catch (e) {
    return e instanceof FlinksError ? fail("provider", e.message, e.status) : fail("provider", "The bank didn't answer. Try again later.", 502);
  }
}

if (import.meta.main) Deno.serve((req) => handle(req));
