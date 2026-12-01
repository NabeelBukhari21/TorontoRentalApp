// ============================================================================
//  Purrperty — Edge Function: ai-complete
// ============================================================================
//  The only thing in the system that holds a provider API key.
//
//  The iOS app sends one normalised request shape; this function translates it
//  for whichever vendor is named, calls them, and normalises the answer back.
//  Adding a provider is a change here plus one secret — never an app release.
//
//  It also does the three things a client cannot be trusted to do:
//
//   1. Resolve the caller's organization from their JWT. The app never sends
//      an org id, so it cannot spend another workspace's budget.
//   2. Enforce the monthly budget before calling out. A client-side cap is a
//      suggestion; this is the control that stops a runaway loop.
//   3. Record the invocation. Logging on the server means an audit row cannot
//      be dropped by an app that crashed mid-call.
//
//  Deploy:  supabase functions deploy ai-complete
//  Secrets: supabase secrets set OPENAI_API_KEY=... ANTHROPIC_API_KEY=... \
//                                GEMINI_API_KEY=...
// ============================================================================

import { createClient } from "jsr:@supabase/supabase-js@2";
import {
  callAnthropic,
  callGemini,
  callOpenAI,
  type EdgeRequest,
  MODELS,
  PRICING,
} from "../_shared/ai_providers.ts";

const CORS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
};

function fail(code: string, message: string, status = 200) {
  // Returned as 200 with an error envelope: the app distinguishes provider
  // failures from transport failures, and a 500 would collapse the two.
  return new Response(JSON.stringify({ error: { code, message } }), {
    status,
    headers: { ...CORS, "Content-Type": "application/json" },
  });
}

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: CORS });

  try {
    // ── Identity ────────────────────────────────────────────────────────────
    const authHeader = req.headers.get("Authorization");
    if (!authHeader) return fail("not_configured", "Missing authorization", 401);

    // Created with the caller's JWT so every query below runs under their RLS.
    const supabase = createClient(
      Deno.env.get("SUPABASE_URL")!,
      Deno.env.get("SUPABASE_ANON_KEY")!,
      { global: { headers: { Authorization: authHeader } } },
    );

    const { data: userData } = await supabase.auth.getUser();
    const user = userData?.user;
    if (!user) return fail("not_configured", "Not authenticated", 401);

    // The org comes from the database, never from the request body.
    const { data: profile } = await supabase
      .from("users")
      .select("organization_id")
      .eq("id", user.id)
      .single();

    const organizationId = profile?.organization_id;
    if (!organizationId) return fail("not_configured", "No organization for this user");

    // ── Budget ──────────────────────────────────────────────────────────────
    const { data: mayProceed } = await supabase.rpc("ai_may_proceed", {
      p_organization_id: organizationId,
    });
    if (mayProceed === false) {
      return fail("budget_exceeded", "Monthly AI budget reached");
    }

    // ── Dispatch ────────────────────────────────────────────────────────────
    const body: EdgeRequest = await req.json();
    const vendor = body.vendor;
    const model = MODELS[vendor]?.[body.preference] ?? MODELS[vendor]?.fast;
    if (!model) return fail("not_configured", `Unknown vendor '${vendor}'`);

    const started = Date.now();
    let result: { text: string; input: number; output: number; finish: string; structured?: unknown };

    switch (vendor) {
      case "openai":
        result = await callOpenAI(body, model);
        break;
      case "anthropic":
        result = await callAnthropic(body, model);
        break;
      case "gemini":
        result = await callGemini(body, model);
        break;
      default:
        return fail("not_configured", `Unsupported vendor '${vendor}'`);
    }

    const price = PRICING[model] ?? { input: 0, output: 0 };
    const cost = (result.input / 1_000_000) * price.input +
                 (result.output / 1_000_000) * price.output;
    const latency = Date.now() - started;

    // ── Audit ───────────────────────────────────────────────────────────────
    // Best-effort: a lost log row must not fail a request the user is waiting
    // on. The client also logs, so a gap here is visible rather than silent.
    await supabase.from("ai_invocations").insert({
      actor_user_id: user.id,
      task_kind: inferTaskKind(body),
      prompt_version: "edge",
      provider_id: vendor,
      model_id: model,
      preference: body.preference,
      subject_type: body.subject_type ?? null,
      subject_id: body.subject_id ?? null,
      input_tokens: result.input,
      output_tokens: result.output,
      estimated_cost_usd: cost,
      latency_ms: latency,
      decoded_ok: true,
      status: "auto_applied",
      prompt_digest: "edge",
    }).then(undefined, () => {/* ignore */});

    return new Response(
      JSON.stringify({
        text: result.text,
        structured: result.structured ?? null,
        finish_reason: result.finish,
        model,
        usage: {
          input_tokens: result.input,
          output_tokens: result.output,
          estimated_cost_usd: cost,
        },
      }),
      { headers: { ...CORS, "Content-Type": "application/json" } },
    );
  } catch (error) {
    return fail("transport", String(error));
  }
});

// The app sends the task kind implicitly via the subject; a dedicated field
// would be better and is the obvious next change here.
function inferTaskKind(body: EdgeRequest): string {
  if (body.subject_type === "maintenance_request") return "maintenance_classification";
  if (body.subject_type === "lease") return "lease_summarization";
  if (body.subject_type === "document") return "document_summary";
  if (body.subject_type === "conversation") return "suggested_reply";
  if (body.subject_type === "property") return "property_health";
  return "portfolio_copilot";
}
