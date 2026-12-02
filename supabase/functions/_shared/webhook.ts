// ============================================================================
//  Purrperty — webhook signature checks
// ============================================================================
//  Every provider webhook is verified before anything is read from it. An
//  unverified webhook is just a stranger's POST: it must never record a
//  payment, a screening result or a signature.
// ============================================================================

const encoder = new TextEncoder();

async function hmacSha256Hex(secret: string, message: string): Promise<string> {
  const key = await crypto.subtle.importKey(
    "raw", encoder.encode(secret), { name: "HMAC", hash: "SHA-256" }, false, ["sign"],
  );
  const signature = await crypto.subtle.sign("HMAC", key, encoder.encode(message));
  return [...new Uint8Array(signature)].map((b) => b.toString(16).padStart(2, "0")).join("");
}

/** Compares without leaking where the first difference is. */
export function timingSafeEqual(a: string, b: string): boolean {
  if (a.length !== b.length) return false;
  let diff = 0;
  for (let i = 0; i < a.length; i++) diff |= a.charCodeAt(i) ^ b.charCodeAt(i);
  return diff === 0;
}

/** Plain HMAC-SHA256 over the raw body, hex-encoded (most providers). */
export async function verifyHmac(secret: string, rawBody: string, signatureHex: string | null): Promise<boolean> {
  if (!signatureHex) return false;
  const expected = await hmacSha256Hex(secret, rawBody);
  return timingSafeEqual(expected, signatureHex.trim().toLowerCase());
}

/**
 * Stripe's scheme: header `t=<unix>,v1=<hex>[,v1=…]`, signed over
 * `${t}.${body}`. Rejects anything older than `toleranceSeconds`, so a
 * captured webhook can't be replayed later.
 */
export async function verifyStripe(
  secret: string,
  rawBody: string,
  header: string | null,
  toleranceSeconds = 300,
  now: number = Date.now() / 1000,
): Promise<boolean> {
  if (!header) return false;
  const parts = header.split(",").map((p) => p.trim().split("=", 2) as [string, string]);
  const timestamp = Number(parts.find(([k]) => k === "t")?.[1]);
  const signatures = parts.filter(([k]) => k === "v1").map(([, v]) => v);
  if (!Number.isFinite(timestamp) || signatures.length === 0) return false;
  if (Math.abs(now - timestamp) > toleranceSeconds) return false;
  const expected = await hmacSha256Hex(secret, `${timestamp}.${rawBody}`);
  return signatures.some((s) => timingSafeEqual(expected, s));
}

/** Exposed for tests. */
export const _test = { hmacSha256Hex };

/**
 * Twilio's scheme: base64(HMAC-SHA1(auth token, url + each form param name
 * and value, sorted by name)), in the X-Twilio-Signature header.
 */
export async function verifyTwilio(
  authToken: string,
  url: string,
  params: Record<string, string>,
  signature: string | null,
): Promise<boolean> {
  if (!signature) return false;
  const data = url + Object.keys(params).sort().map((k) => k + params[k]).join("");
  const key = await crypto.subtle.importKey(
    "raw", encoder.encode(authToken), { name: "HMAC", hash: "SHA-1" }, false, ["sign"],
  );
  const mac = new Uint8Array(await crypto.subtle.sign("HMAC", key, encoder.encode(data)));
  const expected = btoa(String.fromCharCode(...mac));
  return timingSafeEqual(expected, signature.trim());
}
