import assert from "node:assert/strict";
import {test} from "node:test";
import {effectivePlan, effectivePlanCode, planLimit} from "./entitlements.js";
import {changedKeys, monthlyPaise, readLimits} from "./owner_admin.js";

const billing = {enforce_plans: true, plans: {
  free: {amount_paise: 0, limits: {doctors: 1}},
  solo: {amount_paise: 100, interval: "monthly", limits: {doctors: 1, staff: 5}},
  big: {amount_paise: 2400, interval: "yearly", limits: {doctors: 5}},
}};

test("the better of the paid and the granted plan applies", () => {
  const paid = {status: "active", plan_code: "solo"};
  assert.equal(effectivePlanCode(billing, {override: {plan_code: "solo"}}), "solo");
  assert.equal(effectivePlanCode(billing, {...paid, override: {plan_code: "free"}}), "solo");
  assert.equal(effectivePlanCode(billing, {...paid, override: {plan_code: "big"}}), "big");
  assert.equal(effectivePlanCode(billing, {override: {plan_code: "gone"}}), "free");
});

test("a grant ends on its date", () => {
  const sub = {override: {plan_code: "big", until: 1000, limits: {staff: 2}}};
  assert.equal(effectivePlanCode(billing, sub, 999_000), "big");
  assert.equal(effectivePlanCode(billing, sub, 1_000_000), "free");
  assert.equal(planLimit(billing, {override: {limits: {doctors: 9}}}, "doctors"), 9);
  assert.equal(planLimit(billing, {override: {limits: {doctors: null}}}, "doctors"), null);
  assert.equal(effectivePlan({plans: {}}, undefined), null);
});

test("income counts a yearly plan by the month and nothing unpaid", () => {
  assert.equal(monthlyPaise({status: "active", amount_paise: 1200, interval: "yearly"}), 100);
  assert.equal(monthlyPaise({status: "cancelled", amount_paise: 1200}), 0);
  assert.equal(monthlyPaise({override: {plan_code: "big"}}), 0);
});

test("limits accept whole numbers and null only", () => {
  assert.deepEqual(readLimits({doctors: 3, staff: null}), {doctors: 3, staff: null});
  for (const raw of [{doctors: 1.5}, {doctors: "3"}, {other: 1}, 5]) assert.throws(() => readLimits(raw));
});

test("settings changes name the keys that differ", () => {
  assert.deepEqual(changedKeys({a: 1, b: {x: 1}, updated_at: 1}, {a: 1, b: {x: 2}, c: 3, updated_at: 2}), ["b", "c"]);
});
