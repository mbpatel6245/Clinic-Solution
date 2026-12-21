import {test} from "node:test";
import assert from "node:assert/strict";
import type {Firestore} from "firebase-admin/firestore";
import {
  DEFAULT_PACKS, allowanceFor, chargeFor, creditSettings, grantAiCredits, planCodeFor, refundAiCredits, reserveAiCredits,
} from "./ai_credits.js";
import {createPaymentHandler, createRazorpayEventHandler, type RazorpayApi} from "./payments.js";

/** A small in-memory Firestore: merge sets, increments, transactions, batches and equality queries. */
function memoryDb(seed: Record<string, Record<string, any>>) {
  const docs: Record<string, Record<string, any>> = structuredClone(seed);
  const apply = (target: Record<string, any>, data: Record<string, any>) => {
    for (const [k, v] of Object.entries(data)) {
      const kind = v?.constructor?.name;
      if (kind === "NumericIncrementTransform") target[k] = Number(target[k] ?? 0) + v.operand;
      else if (kind === "ServerTimestampTransform") target[k] = "now";
      else if (v && typeof v === "object" && !Array.isArray(v)) target[k] = apply({...(target[k] ?? {})}, v);
      else target[k] = v;
    }
    return target;
  };
  const write = (path: string, data: Record<string, any>, merge: boolean) => {
    docs[path] = apply(merge ? {...(docs[path] ?? {})} : {}, data);
  };
  let auto = 0;
  const doc = (path: string): any => ({
    path, id: path.split("/").pop(),
    collection: (name: string) => collection(`${path}/${name}`),
    get: async () => ({exists: path in docs, id: path.split("/").pop(), data: () => docs[path]}),
    set: async (data: any, opts?: {merge?: boolean}) => write(path, data, !!opts?.merge),
    update: async (data: any) => write(path, data, true),
  });
  const collection = (path: string): any => ({
    doc: (id?: string) => doc(`${path}/${id ?? `auto${++auto}`}`),
    add: async (data: any) => write(`${path}/auto${++auto}`, data, false),
    where: (field: string, _op: string, value: unknown) => ({
      get: async () => {
        const rows = Object.keys(docs).filter((p) => p.startsWith(`${path}/`) && !p.slice(path.length + 1).includes("/") &&
          docs[p][field] === value);
        return {docs: rows.map((p) => ({id: p.split("/").pop(), ref: doc(p), data: () => docs[p]}))};
      },
    }),
  });
  const getAll = async (...refs: any[]) => Promise.all(refs.map((r) => r.get()));
  const tx = {
    get: (ref: any) => ref.get(), getAll,
    set: (ref: any, data: any, opts?: any) => write(ref.path, data, !!opts?.merge),
    update: (ref: any, data: any) => write(ref.path, data, true),
    create: (ref: any, data: any) => write(ref.path, data, false),
  };
  const db = {
    doc, collection, getAll,
    runTransaction: async (fn: (t: typeof tx) => Promise<unknown>) => fn(tx),
    batch: () => {
      const ops: (() => void)[] = [];
      return {
        set: (ref: any, data: any, opts?: any) => ops.push(() => write(ref.path, data, !!opts?.merge)),
        commit: async () => ops.forEach((op) => op()),
      };
    },
  };
  return {db: db as unknown as Firestore, docs};
}

const NOW = new Date(Date.UTC(2026, 11, 21));
const BILLING = {plans: {free: {name: "Free"}, solo_monthly: {name: "Solo"}, clinic_yearly: {name: "Clinic"}}};

test("defaults: Free 20, Solo 200, Clinic 600 a month; tasks cost 1 to 5", () => {
  const s = creditSettings(undefined);
  assert.equal(s.enabled, true);
  assert.equal(allowanceFor(s, "free"), 20);
  assert.equal(allowanceFor(s, "solo_monthly"), 200);
  assert.equal(allowanceFor(s, "solo_yearly"), 200);
  assert.equal(allowanceFor(s, "clinic_yearly"), 600);
  assert.equal(allowanceFor(s, "network"), 0);
  assert.deepEqual(s.costs, {translation: 1, decision_support: 1, consultation_summary: 2, lab_text: 2, lab_document: 5});
  assert.deepEqual(s.packs, DEFAULT_PACKS);
});

test("owner settings are checked and override the defaults", () => {
  const s = creditSettings({
    enabled: false,
    allowances: {solo: 300, solo_yearly: 350, "Bad Key": 5, clinic: -1, free: 2.5},
    costs: {lab_document: 8, translation: 0, decision_support: 1000},
    packs: [{id: "p1", credits: 50, amount_paise: 9900}, {id: "p1", credits: 5, amount_paise: 500},
      {id: "cheap", credits: 10, amount_paise: 50}, {id: "bad id", credits: 1, amount_paise: 100}],
  });
  assert.equal(s.enabled, false);
  assert.equal(allowanceFor(s, "solo_monthly"), 300);
  assert.equal(allowanceFor(s, "solo_yearly"), 350);
  assert.equal(allowanceFor(s, "clinic_monthly"), 600);
  assert.equal(allowanceFor(s, "free"), 20);
  assert.equal(s.costs.lab_document, 8);
  assert.equal(s.costs.translation, 1);
  assert.equal(s.costs.decision_support, 100);
  assert.deepEqual(s.packs, [{id: "p1", credits: 50, amount_paise: 9900}]);
  assert.deepEqual(creditSettings({packs: []}).packs, [], "the owner can offer no packs");
});

test("the plan in effect decides the allowance; anything else is Free", () => {
  const nowMs = NOW.getTime();
  assert.equal(planCodeFor(BILLING, {status: "active", plan_code: "solo_monthly"}, nowMs), "solo_monthly");
  assert.equal(planCodeFor(BILLING, {status: "cancelled", plan_code: "solo_monthly"}, nowMs), "free");
  assert.equal(planCodeFor(BILLING, {status: "active", plan_code: "gone"}, nowMs), "free");
  assert.equal(planCodeFor(undefined, undefined, nowMs), "free");
});

test("the allowance is spent first, then top-up credits", () => {
  assert.deepEqual(chargeFor(2, 20, 0, 0), {fromAllowance: 2, fromTopup: 0});
  assert.deepEqual(chargeFor(5, 20, 17, 10), {fromAllowance: 3, fromTopup: 2});
  assert.deepEqual(chargeFor(5, 20, 20, 5), {fromAllowance: 0, fromTopup: 5});
  assert.equal(chargeFor(5, 20, 17, 1), null);
  assert.equal(chargeFor(1, 0, 0, 0), null);
});

test("reserving charges the main clinic, runs out, and refunds a failed task", async () => {
  const {db, docs} = memoryDb({
    "platform_settings/billing": BILLING,
    "clinics/main": {name: "Main"},
    "clinics/branch": {name: "Branch", parent_clinic_id: "main"},
    "clinics/main/ai_credits/202612": {from_allowance: 17, used: 17},
    "clinics/main/ai_credits/wallet": {balance: 4},
  });
  const r = await reserveAiCredits(db, "branch", "lab_document", NOW);
  assert.deepEqual(r, {fromAllowance: 3, fromTopup: 2, clinicId: "main", month: 202612, task: "lab_document", cost: 5});
  assert.equal(docs["clinics/main/ai_credits/202612"].used, 22);
  assert.equal(docs["clinics/main/ai_credits/202612"].allowance, 20);
  assert.equal(docs["clinics/main/ai_credits/202612"].plan_code, "free");
  assert.equal(docs["clinics/main/ai_credits/202612"].tasks.lab_document, 1);
  assert.equal(docs["clinics/main/ai_credits/wallet"].balance, 2);
  await assert.rejects(reserveAiCredits(db, "main", "lab_document", NOW), (e: any) =>
    e.code === "resource-exhausted" && e.message === "ai-credits-exhausted");
  await refundAiCredits(db, r);
  assert.equal(docs["clinics/main/ai_credits/202612"].used, 17);
  assert.equal(docs["clinics/main/ai_credits/202612"].from_allowance, 17);
  assert.equal(docs["clinics/main/ai_credits/202612"].tasks.lab_document, 0);
  assert.equal(docs["clinics/main/ai_credits/wallet"].balance, 4);
});

test("a paid plan gets its allowance, and switching credits off stops counting", async () => {
  const {db, docs} = memoryDb({
    "platform_settings/billing": BILLING,
    "clinics/c1": {name: "C1"},
    "clinics/c1/billing/subscription": {status: "active", plan_code: "clinic_yearly"},
    "clinics/c1/ai_credits/202612": {from_allowance: 599},
  });
  assert.deepEqual(await reserveAiCredits(db, "c1", "translation", NOW),
    {fromAllowance: 1, fromTopup: 0, clinicId: "c1", month: 202612, task: "translation", cost: 1});
  await assert.rejects(reserveAiCredits(db, "c1", "translation", NOW));
  docs["platform_settings/ai_credits"] = {enabled: false};
  assert.equal(await reserveAiCredits(db, "c1", "translation", NOW), null);
});

test("the owner grants credits to the main clinic and can only take back unused ones", async () => {
  const {db, docs} = memoryDb({
    "clinics/main": {name: "Main"}, "clinics/branch": {parent_clinic_id: "main"},
    "clinics/main/ai_credits/wallet": {balance: 10},
  });
  assert.equal(await grantAiCredits(db, "branch", 50, "owner"), 60);
  assert.equal(docs["clinics/main/ai_credits/wallet"].granted, 50);
  assert.equal(await grantAiCredits(db, "main", -100, "owner"), 0);
  await assert.rejects(grantAiCredits(db, "main", 0, "owner"));
  await assert.rejects(grantAiCredits(db, "main", 1.5, "owner"));
  await assert.rejects(grantAiCredits(db, "missing", 5, "owner"), (e: any) => e.code === "not-found");
});

function fakeApi(created: Record<string, any>[]): RazorpayApi {
  return {
    createPaymentLink: async (body: Record<string, any>) => {
      created.push(body);
      return {id: `plink_${created.length}`, short_url: `https://rzp.io/${created.length}`, status: "created"};
    },
  } as unknown as RazorpayApi;
}

test("an admin buys a pack: one link per pack, credits once the webhook says paid", async () => {
  const {db, docs} = memoryDb({
    "users/admin": {status: "approved", clinic_ids: ["branch"], clinic_roles: {branch: "admin"}, role: "admin"},
    "users/doc": {status: "approved", clinic_ids: ["main"], clinic_roles: {main: "doctor"}, role: "doctor"},
    "clinics/main": {name: "Main"},
    "clinics/branch": {name: "Branch", parent_clinic_id: "main"},
  });
  const created: Record<string, any>[] = [];
  const run = createPaymentHandler(db, () => fakeApi(created), () => NOW);
  const first = await run({auth: {uid: "admin"}, data: {action: "aiCreditsLink", clinicId: "branch", packId: "pack_300"}}) as any;
  assert.equal(first.clinicId, "main");
  assert.equal(first.credits, 300);
  assert.equal(created[0].amount, 39900);
  assert.deepEqual(created[0].notes, {clinic_id: "main", pack_id: "pack_300", kind: "ai_credits"});
  const again = await run({auth: {uid: "admin"}, data: {action: "aiCreditsLink", clinicId: "branch", packId: "pack_300"}}) as any;
  assert.equal(again.reused, true);
  assert.equal(created.length, 1);
  await assert.rejects(run({auth: {uid: "admin"}, data: {action: "aiCreditsLink", clinicId: "branch", packId: "nope"}}),
    (e: any) => e.message === "pack-unavailable");
  await assert.rejects(run({auth: {uid: "doc"}, data: {action: "aiCreditsLink", clinicId: "main", packId: "pack_300"}}));

  const events = createRazorpayEventHandler(db);
  const paid = (amount: number) => ({event: "payment_link.paid", payload: {
    payment_link: {entity: {id: first.linkId, notes: {clinic_id: "main"}}},
    payment: {entity: {id: "pay_1", amount}},
  }});
  await events("evt_1", paid(39900));
  assert.equal(docs["clinics/main/ai_credits/wallet"].balance, 300);
  assert.equal(docs["clinics/main/ai_credits/wallet"].purchased, 300);
  assert.equal(docs[`clinics/main/payment_links/${first.linkId}`].status, "paid");
  await events("evt_2", paid(39900));
  assert.equal(docs["clinics/main/ai_credits/wallet"].balance, 300, "a second event for a paid link adds nothing");

  const odd = await run({auth: {uid: "admin"}, data: {action: "aiCreditsLink", clinicId: "branch", packId: "pack_100"}}) as any;
  await events("evt_3", {event: "payment_link.paid", payload: {
    payment_link: {entity: {id: odd.linkId, notes: {clinic_id: "main"}}}, payment: {entity: {id: "pay_2", amount: 100}}}});
  assert.equal(docs["clinics/main/ai_credits/wallet"].balance, 300, "a wrong amount adds nothing");
  assert.equal(docs[`clinics/main/payment_links/${odd.linkId}`].review, "amount-mismatch");
});
