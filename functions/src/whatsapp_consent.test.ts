import assert from "node:assert/strict";
import test from "node:test";
import {channelSwitches, replyIntent} from "./whatsapp_consent.js";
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
