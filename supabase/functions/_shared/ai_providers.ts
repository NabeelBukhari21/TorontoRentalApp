// ============================================================================
//  Purrperty — AI providers, shared by ai-complete and home-guide-answer
// ============================================================================
//  Moved verbatim from ai-complete/index.ts so a second function can call
//  the same vendors without duplicating them. Holds no keys: each call
//  reads its key from the function's secrets.
// ============================================================================

// ── Model selection ─────────────────────────────────────────────────────────
//  The capability→model mapping lives here, server-side, so a model
//  deprecation is a config change rather than an app update. This is the
//  table that keeps model names out of the Swift codebase entirely.

export const MODELS: Record<string, Record<string, string>> = {
  openai: {
    fast: "gpt-4o-mini",
    reasoning: "gpt-4o",
    longContext: "gpt-4o",
  },
  anthropic: {
    fast: "claude-haiku-4-5-20251001",
    reasoning: "claude-opus-5",
    longContext: "claude-sonnet-5",
  },
  gemini: {
    fast: "gemini-2.5-flash",
    reasoning: "gemini-2.5-pro",
    longContext: "gemini-2.5-pro",
  },
};

// Rough USD per 1M tokens, for budget accounting. Approximate on purpose —
// the goal is a cap that works, not an invoice.
export const PRICING: Record<string, { input: number; output: number }> = {
  "gpt-4o-mini": { input: 0.15, output: 0.60 },
  "gpt-4o": { input: 2.50, output: 10.00 },
  "claude-haiku-4-5-20251001": { input: 1.00, output: 5.00 },
  "claude-opus-5": { input: 15.00, output: 75.00 },
  "claude-sonnet-5": { input: 3.00, output: 15.00 },
  "gemini-2.5-flash": { input: 0.30, output: 2.50 },
  "gemini-2.5-pro": { input: 1.25, output: 10.00 },
};

export interface Message {
  role: "system" | "user" | "assistant" | "tool";
  content: string;
  tool_call_id?: string;
  tool_name?: string;
}

export interface EdgeRequest {
  vendor: keyof typeof MODELS;
  preference: string;
  messages: Message[];
  response_schema?: Record<string, unknown>;
  tools?: { name: string; description: string; parameters: Record<string, unknown> }[];
  max_output_tokens: number;
  temperature: number;
  subject_type?: string;
  subject_id?: string;
}

// ── OpenAI ──────────────────────────────────────────────────────────────────

export async function callOpenAI(body: EdgeRequest, model: string) {
  const key = Deno.env.get("OPENAI_API_KEY");
  if (!key) throw new Error("OPENAI_API_KEY not set");

  const payload: Record<string, unknown> = {
    model,
    messages: body.messages.map((m) => ({
      role: m.role === "tool" ? "tool" : m.role,
      content: m.content,
      ...(m.tool_call_id ? { tool_call_id: m.tool_call_id } : {}),
    })),
    max_completion_tokens: body.max_output_tokens,
    temperature: body.temperature,
  };

  if (body.response_schema) {
    payload.response_format = {
      type: "json_schema",
      json_schema: { name: "result", strict: true, schema: body.response_schema },
    };
  }

  const response = await fetch("https://api.openai.com/v1/chat/completions", {
    method: "POST",
    headers: { Authorization: `Bearer ${key}`, "Content-Type": "application/json" },
    body: JSON.stringify(payload),
  });

  if (response.status === 429) throw new Error("rate_limited");
  const json = await response.json();
  const text = json.choices?.[0]?.message?.content ?? "";

  return {
    text,
    structured: body.response_schema ? safeParse(text) : undefined,
    finish: json.choices?.[0]?.finish_reason ?? "stop",
    input: json.usage?.prompt_tokens ?? 0,
    output: json.usage?.completion_tokens ?? 0,
  };
}

// ── Anthropic ───────────────────────────────────────────────────────────────

export async function callAnthropic(body: EdgeRequest, model: string) {
  const key = Deno.env.get("ANTHROPIC_API_KEY");
  if (!key) throw new Error("ANTHROPIC_API_KEY not set");

  // Anthropic takes the system prompt as a top-level field, not a message.
  const system = body.messages.filter((m) => m.role === "system")
    .map((m) => m.content).join("\n\n");
  const messages = body.messages.filter((m) => m.role !== "system")
    .map((m) => ({
      role: m.role === "assistant" ? "assistant" : "user",
      content: m.content,
    }));

  const response = await fetch("https://api.anthropic.com/v1/messages", {
    method: "POST",
    headers: {
      "x-api-key": key,
      "anthropic-version": "2023-06-01",
      "Content-Type": "application/json",
    },
    body: JSON.stringify({
      model,
      system: body.response_schema
        // Anthropic has no JSON-schema mode, so the contract is stated in the
        // prompt and validated on the way out.
        ? `${system}\n\nRespond with JSON only, matching this schema:\n${JSON.stringify(body.response_schema)}`
        : system,
      messages,
      max_tokens: body.max_output_tokens,
      temperature: body.temperature,
    }),
  });

  if (response.status === 429) throw new Error("rate_limited");
  const json = await response.json();
  const text = json.content?.map((c: { text?: string }) => c.text ?? "").join("") ?? "";

  return {
    text,
    structured: body.response_schema ? safeParse(text) : undefined,
    finish: json.stop_reason === "max_tokens" ? "length" : "stop",
    input: json.usage?.input_tokens ?? 0,
    output: json.usage?.output_tokens ?? 0,
  };
}

// ── Gemini ──────────────────────────────────────────────────────────────────

export async function callGemini(body: EdgeRequest, model: string) {
  const key = Deno.env.get("GEMINI_API_KEY");
  if (!key) throw new Error("GEMINI_API_KEY not set");

  const system = body.messages.filter((m) => m.role === "system")
    .map((m) => m.content).join("\n\n");
  const contents = body.messages.filter((m) => m.role !== "system").map((m) => ({
    role: m.role === "assistant" ? "model" : "user",
    parts: [{ text: m.content }],
  }));

  const generationConfig: Record<string, unknown> = {
    maxOutputTokens: body.max_output_tokens,
    temperature: body.temperature,
  };
  if (body.response_schema) {
    generationConfig.responseMimeType = "application/json";
    generationConfig.responseSchema = stripUnsupported(body.response_schema);
  }

  const response = await fetch(
    `https://generativelanguage.googleapis.com/v1beta/models/${model}:generateContent?key=${key}`,
    {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        systemInstruction: system ? { parts: [{ text: system }] } : undefined,
        contents,
        generationConfig,
      }),
    },
  );

  if (response.status === 429) throw new Error("rate_limited");
  const json = await response.json();
  const text = json.candidates?.[0]?.content?.parts
    ?.map((p: { text?: string }) => p.text ?? "").join("") ?? "";

  return {
    text,
    structured: body.response_schema ? safeParse(text) : undefined,
    finish: json.candidates?.[0]?.finishReason === "MAX_TOKENS" ? "length" : "stop",
    input: json.usageMetadata?.promptTokenCount ?? 0,
    output: json.usageMetadata?.candidatesTokenCount ?? 0,
  };
}

// Gemini rejects `additionalProperties`, which OpenAI's strict mode requires.
// One schema, two dialects — normalising here is exactly the vendor-specific
// work that must not leak into the app.
export function stripUnsupported(schema: unknown): unknown {
  if (Array.isArray(schema)) return schema.map(stripUnsupported);
  if (schema && typeof schema === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(schema)) {
      if (k === "additionalProperties") continue;
      out[k] = stripUnsupported(v);
    }
    return out;
  }
  return schema;
}

export function safeParse(text: string): unknown {
  try {
    const start = text.search(/[{[]/);
    if (start < 0) return null;
    const end = Math.max(text.lastIndexOf("}"), text.lastIndexOf("]"));
    return JSON.parse(text.slice(start, end + 1));
  } catch {
    return null;
  }
}
