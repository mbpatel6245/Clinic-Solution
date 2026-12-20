import assert from "node:assert/strict";
import test from "node:test";
import {channelSwitches, deliveryState, parseMsg91Webhook, replyIntent} from "./whatsapp_consent.js";
import {skippedStatus, whatsappParameter} from "./notification_provider.js";

test("channels stay on unless the platform owner switched them off", () => {
  assert.deepEqual(channelSwitches(undefined), {email: true, sms: true, whatsapp: true, push: true});
  assert.deepEqual(channelSwitches({sms: false, push: "no"}), {email: true, sms: false, whatsapp: true, push: true});
});

test("STOP and START replies are recognised; ordinary replies are not", () => {
  for (const text of ["STOP", " stop ", "Unsubscribe", "opt out", "Stop."]) assert.equal(replyIntent(text), "stop", text);
  for (const text of ["START", "start", "Opt in"]) assert.equal(replyIntent(text), "start", text);
  for (const text of ["cancel my appointment", "please stop by at 5", "ok", ""]) assert.equal(replyIntent(text), "", text);
});

test("skipped statuses are never reported as sent", () => {
  for (const s of ["disabled", "channel_off", "opted_out"]) assert.equal(skippedStatus(s), true);
  assert.equal(skippedStatus("accepted"), false);
});

test("WhatsApp parameters are flattened and capped", () => {
  assert.equal(whatsappParameter("a\n\nb\t c     d"), "a b c d");
  assert.equal(whatsappParameter("x".repeat(2000)).length, 900);
});

test("MSG91 custom-webhook delivery reports read the status from eventName", () => {
  const delivered = parseMsg91Webhook({
    requestId: "req-1", eventName: "delivered", direction: "outbound",
    customerNumber: "919800000000", content: "Hello Asha, here is an update", status: "{{status}}",
  });
  assert.equal(delivered.inbound, false);
  assert.equal(delivered.messageId, "req-1");
  assert.equal(delivered.status, "delivered");
  assert.equal(delivered.replyText, "", "outbound template text is not a patient reply");
  assert.equal(deliveryState(delivered.status), "delivered");
  assert.equal(deliveryState("failed"), "failed");
  assert.equal(deliveryState("undelivered"), "failed");
  assert.equal(deliveryState("read"), "read");
  assert.equal(deliveryState("sent"), "sent");
});

test("MSG91 inbound replies are passed on for STOP/START", () => {
  const reply = parseMsg91Webhook({direction: "inbound", customerNumber: "919800000000", text: "STOP", uuid: "u-1"});
  assert.equal(reply.inbound, true);
  assert.equal(reply.replyText, "STOP");
  assert.equal(reply.replyFrom, "919800000000");
});

test("the older flat delivery report still works", () => {
  const legacy = parseMsg91Webhook({request_id: "r-9", status: "Failed"});
  assert.equal(legacy.messageId, "r-9");
  assert.equal(deliveryState(legacy.status), "failed");
});
