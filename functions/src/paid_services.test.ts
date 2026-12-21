import {test} from "node:test";
import assert from "node:assert/strict";
import type {Firestore} from "firebase-admin/firestore";
import {checkPaidService, decide, recordPaidUsage, serviceRule, usageCounts} from "./paid_services.js";
import {paidConfigured} from "./owner_dashboard.js";

test("a missing setting keeps every paid service on with no limit", () => {
  assert.deepEqual(serviceRule(undefined, "ai"), {enabled: true, monthlyLimit: 0, blocked: []});
  assert.deepEqual(serviceRule({services: {ai: {enabled: false}}}, "video"), {enabled: true, monthlyLimit: 0, blocked: []});
  assert.deepEqual(serviceRule({services: {sms: {enabled: false, monthly_limit: 50, blocked_clinics: ["c1"]}}}, "sms"),
    {enabled: false, monthlyLimit: 50, blocked: ["c1"]});
  assert.equal(serviceRule({services: {ai: {monthly_limit: -3}}}, "ai").monthlyLimit, 0);
  assert.equal(serviceRule({services: {ai: {monthly_limit: 2.5}}}, "ai").monthlyLimit, 0);
  assert.equal(serviceRule({services: {ai: {monthly_limit: 9e9}}}, "ai").monthlyLimit, 1_000_000);
});

test("the owner's switch, clinic block and monthly limit decide each use", () => {
  const rule = {enabled: true, monthlyLimit: 3, blocked: ["blocked"]};
  assert.equal(decide(rule, "c1", 0), "ok");
  assert.equal(decide(rule, "c1", 2), "ok");
  assert.equal(decide(rule, "c1", 3), "limit_reached");
  assert.equal(decide(rule, "blocked", 0), "clinic_blocked");
  assert.equal(decide({...rule, enabled: false}, "c1", 0), "service_off");
  assert.equal(decide({...rule, enabled: false}, undefined, 0), "service_off");
  assert.equal(decide(rule, undefined, 99), "ok", "account emails have no clinic allowance");
});

function fakeDb(docs: Record<string, Record<string, unknown>>) {
  const writes: {path: string; data: Record<string, unknown>}[] = [];
  const doc = (path: string) => ({
    path,
    get: async () => ({exists: path in docs, data: () => docs[path]}),
    set: async (data: Record<string, unknown>) => { writes.push({path, data}); },
  });
  const db = {doc, getAll: async (...refs: {path: string}[]) =>
    Promise.all(refs.map((r) => doc(r.path).get()))};
  return {db: db as unknown as Firestore, writes};
}

test("branches use their main clinic's block and allowance", async () => {
  const now = new Date(Date.UTC(2026, 11, 21));
  const {db, writes} = fakeDb({
    "platform_settings/paid_services": {services: {whatsapp: {monthly_limit: 10, blocked_clinics: ["other"]},
      ai: {enabled: false}}},
    "clinics/main": {name: "Main"},
    "clinics/branch": {name: "Branch", parent_clinic_id: "main"},
    "clinics/other": {name: "Other"},
    "clinics/main/paid_usage/202612": {whatsapp: 10},
  });
  assert.equal(await checkPaidService(db, "whatsapp", "branch", now), "limit_reached");
  assert.equal(await checkPaidService(db, "whatsapp", "main", now), "limit_reached");
  assert.equal(await checkPaidService(db, "whatsapp", "other", now), "clinic_blocked");
  assert.equal(await checkPaidService(db, "email", "main", now), "ok");
  assert.equal(await checkPaidService(db, "ai", "main", now), "service_off");
  await recordPaidUsage(db, "sms", "branch", 1, now);
  assert.deepEqual(writes.map((w) => w.path), ["paid_usage/202612", "clinics/main/paid_usage/202612"]);
  assert.equal(writes[0].data.month, 202612);
});

test("usage counts and deploy settings are reported for every service", () => {
  assert.deepEqual(usageCounts({ai: 4, sms: "x"}), {whatsapp: 0, sms: 0, email: 0, ai: 4, video: 0, invoice_payments: 0});
  assert.deepEqual(paidConfigured({CLINIC_NOTIFICATIONS_ENABLED: "true", CLINIC_AI_ENABLED: "true"}),
    {whatsapp: true, sms: true, email: true, ai: false, video: false, invoice_payments: false});
});
