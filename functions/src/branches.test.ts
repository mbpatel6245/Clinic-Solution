import {test} from "node:test";
import assert from "node:assert/strict";
import {billingClinicId, branchFromMain, clinicNameKey, locationStatus} from "./branches.js";
import {planLimit} from "./entitlements.js";

test("a branch is billed through its main clinic", () => {
  assert.equal(billingClinicId({parent_clinic_id: "main1"}, "br1"), "main1");
  assert.equal(billingClinicId({}, "main1"), "main1");
  assert.equal(billingClinicId(undefined, "main1"), "main1");
  assert.equal(billingClinicId({parent_clinic_id: "br1"}, "br1"), "br1", "a clinic is never its own parent");
  assert.equal(billingClinicId({parent_clinic_id: "../x"}, "br1"), "br1", "bad ids are ignored");
});

test("locations count the main clinic plus active branches", () => {
  const plans = {
    free: {limits: {locations: 1}},
    clinic_monthly: {limits: {locations: 2}},
  };
  const billing = {enforce_plans: true, plans};
  const clinicPlan = planLimit(billing, {status: "active", plan_code: "clinic_monthly"}, "locations");
  assert.deepEqual(locationStatus(clinicPlan, []), {used: 1, limit: 2, canAdd: true, overLimit: false});
  assert.deepEqual(locationStatus(clinicPlan, [{active: true}]), {used: 2, limit: 2, canAdd: false, overLimit: false});
  assert.deepEqual(locationStatus(clinicPlan, [{active: false}, {}]), {used: 2, limit: 2, canAdd: false, overLimit: false});
  const free = planLimit(billing, undefined, "locations");
  assert.deepEqual(locationStatus(free, []), {used: 1, limit: 1, canAdd: false, overLimit: false});
  assert.deepEqual(locationStatus(free, [{active: true}]), {used: 2, limit: 1, canAdd: false, overLimit: true},
    "a lapsed Clinic plan keeps the branch but blocks new ones");
  assert.equal(locationStatus(planLimit({plans}, undefined, "locations"), [{}, {}]).canAdd, true,
    "no location limit until plans are enforced");
});

test("a new branch copies working settings, never sharing choices", () => {
  const branch = branchFromMain({
    currency: "INR", timezone: "Asia/Kolkata", enabled_modules: ["patients"], opening_time: "08:00",
    share_prescriptions_with_patients: true, code: "MAIN", phone: "1", record_quota_blocked_month: 202612,
  }, "Maruti Clinic Vesu", "Vesu, Surat", "");
  assert.equal(branch.name, "Maruti Clinic Vesu");
  assert.equal(branch.name_normalized, "maruti clinic vesu");
  assert.equal(branch.opening_time, "08:00");
  assert.deepEqual(branch.enabled_modules, ["patients"]);
  assert.equal(branch.share_prescriptions_with_patients, false);
  assert.equal(branch.code, "");
  assert.equal(branch.record_quota_blocked_month, undefined);
});

test("name keys match the app's unpadded base64url keys", () => {
  assert.equal(clinicNameKey(" Maruti Clinic "), Buffer.from("maruti clinic").toString("base64url"));
  assert.ok(!clinicNameKey("ab").includes("="));
});
