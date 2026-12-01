import { verifyHmac, verifyStripe, timingSafeEqual, _test } from "../functions/_shared/webhook.ts";
import { handle } from "../functions/public-pages/index.ts";

function assert(ok: boolean, what: string) { if (!ok) throw new Error("FAILED: " + what); }

Deno.test("hmac", async () => {
  const sig = await _test.hmacSha256Hex("secret", "body");
  assert(await verifyHmac("secret", "body", sig), "good signature");
  assert(!(await verifyHmac("secret", "body2", sig)), "tampered body");
  assert(!(await verifyHmac("other", "body", sig)), "wrong secret");
  assert(!(await verifyHmac("secret", "body", null)), "missing header");
  assert(timingSafeEqual("abc", "abc") && !timingSafeEqual("abc", "abd") && !timingSafeEqual("a", "ab"), "compare");
});

Deno.test("stripe", async () => {
  const t = 1_700_000_000;
  const v1 = await _test.hmacSha256Hex("whsec", `${t}.{"a":1}`);
  assert(await verifyStripe("whsec", '{"a":1}', `t=${t},v1=${v1}`, 300, t + 10), "fresh");
  assert(!(await verifyStripe("whsec", '{"a":1}', `t=${t},v1=${v1}`, 300, t + 1000)), "replayed");
  assert(!(await verifyStripe("whsec", '{"a":2}', `t=${t},v1=${v1}`, 300, t)), "tampered");
  assert(await verifyStripe("whsec", '{"a":1}', `t=${t},v1=bad,v1=${v1}`, 300, t), "second v1");
  assert(!(await verifyStripe("whsec", '{"a":1}', null)), "missing");
});

Deno.test("public-pages rejects before touching the database", async () => {
  // No SUPABASE_URL set: any database call would throw, so these prove the
  // checks happen first.
  const opt = await handle(new Request("http://x", { method: "OPTIONS" }));
  assert(opt.status === 200, "preflight");
  const get = await handle(new Request("http://x", { method: "GET" }));
  assert(get.status === 405, "GET refused");
  for (const body of ['{"token":"nope"}', "not json", '{"token":"' + "A".repeat(64) + '"}', "{}"]) {
    const r = await handle(new Request("http://x", { method: "POST", body }));
    assert(r.status === 404, "bad token → 404 for " + body);
    const j = await r.json();
    assert(j.error.code === "link_unavailable", "same answer for every dead link");
  }
  const big = await handle(new Request("http://x", { method: "POST", body: "x".repeat(300_000) }));
  assert(big.status === 404, "oversized body");
});
