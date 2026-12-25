import {test} from "node:test";
import assert from "node:assert/strict";
import {createHmac} from "node:crypto";
import {invoicePaise, razorpayHttp, safeProviderText, validRazorpaySignature} from "./payments.js";

test("webhook signatures must match the raw body exactly", () => {
  const raw = Buffer.from('{"event":"payment_link.paid"}');
  const good = createHmac("sha256", "whsec").update(raw).digest("hex");
  assert.equal(validRazorpaySignature(raw, good, "whsec"), true);
  assert.equal(validRazorpaySignature(Buffer.from('{"event":"payment_link.paid" }'), good, "whsec"), false);
  assert.equal(validRazorpaySignature(raw, good, "other"), false);
  assert.equal(validRazorpaySignature(raw, "", "whsec"), false);
  assert.equal(validRazorpaySignature(raw, "abc", "whsec"), false);
});

test("invoice balance comes from stored lines in paise", () => {
  assert.deepEqual(invoicePaise({lines: [{amount: 250.5}, {amount: "99.5"}, {amount: "x"}], amount_paid: 100}),
    {total: 35000, paid: 10000, balance: 25000});
  assert.deepEqual(invoicePaise({lines: [{amount: 100}], amount_paid: 150}), {total: 10000, paid: 15000, balance: 0});
});


test("provider text is logged without phone numbers or emails", () => {
  assert.equal(safeProviderText("contact +91 98765 43210 or a@b.co is invalid"), "contact [hidden] or [hidden] is invalid");
  assert.equal(safeProviderText("Live mode disabled for merchant"), "Live mode disabled for merchant");
  assert.equal(safeProviderText(undefined), "");
});

test("the HTTP client uses basic auth and hides provider error text", async () => {
  const seen: {url: string; init: RequestInit}[] = [];
  const ok = razorpayHttp("rzp_test_k", "s3cret", (async (url: string, init: RequestInit) => {
    seen.push({url, init});
    return new Response(JSON.stringify({id: "plink_1", short_url: "https://rzp.io/x", status: "created"}), {status: 200});
  }) as never);
  const link = await ok.createPaymentLink({amount: 100});
  assert.equal(link.id, "plink_1");
  assert.equal(seen[0].url, "https://api.razorpay.com/v1/payment_links");
  assert.equal((seen[0].init.headers as Record<string, string>).Authorization,
    "Basic " + Buffer.from("rzp_test_k:s3cret").toString("base64"));
  const bad = razorpayHttp("k", "s", (async () =>
    new Response(JSON.stringify({error: {code: "BAD_REQUEST_ERROR", description: "phone 98xxxx invalid"}}), {status: 400})) as never);
  await assert.rejects(bad.createSubscription({}), (e: any) => e.code === "failed-precondition" && !String(e.message).includes("98"));
});
