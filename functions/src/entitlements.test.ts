import {test} from "node:test";
import assert from "node:assert/strict";
import {planAllows} from "./entitlements.js";

test("plans gate features only once enforcement is switched on", () => {
  const plans = {basic: {features: {ai_drafts: false}}, pro: {features: {ai_drafts: true}}};
  assert.equal(planAllows(undefined, undefined, "ai_drafts"), true);
  assert.equal(planAllows({plans}, undefined, "ai_drafts"), true);
  const billing = {enforce_plans: true, plans};
  assert.equal(planAllows(billing, undefined, "ai_drafts"), false);
  assert.equal(planAllows(billing, {status: "active", plan_code: "basic"}, "ai_drafts"), false);
  assert.equal(planAllows(billing, {status: "active", plan_code: "pro"}, "ai_drafts"), true);
  assert.equal(planAllows(billing, {status: "pending", plan_code: "pro"}, "ai_drafts"), true);
  assert.equal(planAllows(billing, {status: "halted", plan_code: "pro"}, "ai_drafts"), false);
  assert.equal(planAllows(billing, {status: "created", plan_code: "pro"}, "ai_drafts"), false);
});
