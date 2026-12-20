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

test("clinics without a paid plan fall back to Free and its limits", async () => {
  const {effectivePlan, planLimit, seatKind, usageMonth} = await import("./entitlements.js");
  const plans = {
    free: {limits: {doctors: 1, staff: 2, clinical_records_per_month: 100}, features: {ai_drafts: false}},
    solo_monthly: {limits: {doctors: 1, staff: 5}, features: {ai_drafts: true}},
  };
  const billing = {enforce_plans: true, plans};
  assert.equal(effectivePlan(billing, undefined), plans.free);
  assert.equal(effectivePlan(billing, {status: "halted", plan_code: "solo_monthly"}), plans.free);
  assert.equal(effectivePlan(billing, {status: "active", plan_code: "solo_monthly"}), plans.solo_monthly);
  assert.equal(planLimit(billing, undefined, "clinical_records_per_month"), 100);
  assert.equal(planLimit(billing, {status: "active", plan_code: "solo_monthly"}, "clinical_records_per_month"), null);
  assert.equal(planLimit(billing, {status: "active", plan_code: "solo_monthly"}, "staff"), 5);
  assert.equal(planLimit({plans}, undefined, "staff"), null, "no limits until enforcement is on");
  assert.equal(planLimit({enforce_plans: true, plans: {}}, undefined, "staff"), 0, "no plan at all allows nothing");
  assert.equal(planLimit({enforce_plans: true, plans: {free: {...plans.free, active: false}}}, undefined, "staff"), 0);
  assert.equal(planAllows(billing, undefined, "ai_drafts"), false);
  assert.equal(seatKind(["Doctor"]), "doctors");
  assert.equal(seatKind(["receptionist"]), "staff");
  assert.equal(seatKind(["clinic_admin"]), null);
  assert.equal(seatKind(["clinic_admin", "pharmacist"]), "staff");
  assert.equal(usageMonth(new Date(Date.UTC(2026, 11, 31, 23, 0))), 202612);
  assert.equal(usageMonth(new Date(Date.UTC(2027, 0, 1))), 202701);
});

test("a completed plan applies until the end of the period it paid for", async () => {
  const {effectivePlan} = await import("./entitlements.js");
  const plans = {free: {name: "Free"}, test_monthly: {name: "Test"}};
  const billing = {plans};
  const now = Date.UTC(2026, 11, 20);
  const end = Math.floor(Date.UTC(2027, 0, 18) / 1000);
  assert.equal(effectivePlan(billing, {status: "completed", plan_code: "test_monthly", current_end: end}, now), plans.test_monthly);
  assert.equal(effectivePlan(billing, {status: "completed", plan_code: "test_monthly", current_end: end}, end * 1000 + 1), plans.free);
  assert.equal(effectivePlan(billing, {status: "completed", plan_code: "test_monthly"}, now), plans.free);
});
