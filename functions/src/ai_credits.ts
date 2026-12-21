import {FieldValue, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {billingClinicId} from "./branches.js";
import {FREE_PLAN, planInEffect, usageMonth} from "./entitlements.js";
import type {AiTask} from "./clinical_ai.js";

/**
 * AI credits: every clinic gets a monthly allowance from its plan, each AI
 * task costs a few credits, and top-up packs bought through Razorpay add
 * credits that never expire.
 *
 * - platform_settings/ai_credits      (owner, from the app)
 *     {enabled, allowances: {free, solo, clinic, <plan code>...}, costs: {<task>: n}, packs: [{id, credits, amount_paise}]}
 * - clinics/{id}/ai_credits/{yyyymm}  (server) this month: allowance, used, from_allowance, from_topup, tasks.<task>
 * - clinics/{id}/ai_credits/wallet    (server) top-up balance, purchased and granted totals
 *
 * The monthly allowance is spent first, then top-up credits. Branches use
 * their main clinic's plan, allowance and wallet. A missing settings
 * document means the defaults below, with credits on.
 */

export const AI_CREDIT_TASKS: readonly AiTask[] = ["translation", "decision_support", "consultation_summary", "lab_text", "lab_document"];

/** Like mydoc.fit's 1-5 credits a task: short text tasks 1, longer drafts 2, a scanned report 5. */
export const DEFAULT_COSTS: Record<AiTask, number> = {
  translation: 1, decision_support: 1, consultation_summary: 2, lab_text: 2, lab_document: 5,
};

/** Monthly credits per plan family (the part of the plan code before "_"). */
export const DEFAULT_ALLOWANCES: Record<string, number> = {free: 20, solo: 200, clinic: 600};

export interface CreditPack {id: string; credits: number; amount_paise: number}

export const DEFAULT_PACKS: CreditPack[] = [
  {id: "pack_100", credits: 100, amount_paise: 14900},
  {id: "pack_300", credits: 300, amount_paise: 39900},
  {id: "pack_1000", credits: 1000, amount_paise: 119900},
];

export interface CreditSettings {
  enabled: boolean;
  allowances: Record<string, number>;
  costs: Record<AiTask, number>;
  packs: CreditPack[];
}

const MAX_CREDITS = 1_000_000;
const MAX_COST = 100;
const MAX_PACK_PAISE = 10_000_000; // ₹1 lakh

const whole = (value: unknown, max: number): number | null => {
  const n = Number(value);
  return Number.isSafeInteger(n) && n >= 0 ? Math.min(n, max) : null;
};

export function creditSettings(raw: DocumentData | undefined): CreditSettings {
  const allowances: Record<string, number> = {...DEFAULT_ALLOWANCES};
  if (raw?.allowances && typeof raw.allowances === "object") {
    for (const [key, value] of Object.entries(raw.allowances as Record<string, unknown>)) {
      const n = whole(value, MAX_CREDITS);
      if (/^[a-z0-9_]{1,40}$/.test(key) && n !== null) allowances[key] = n;
    }
  }
  const costs = {...DEFAULT_COSTS};
  for (const task of AI_CREDIT_TASKS) {
    const n = whole(raw?.costs?.[task], MAX_COST);
    if (n !== null && n >= 1) costs[task] = n;
  }
  const packs: CreditPack[] = [];
  if (Array.isArray(raw?.packs)) {
    for (const p of raw!.packs as Record<string, unknown>[]) {
      const credits = whole(p?.credits, MAX_CREDITS), paise = whole(p?.amount_paise, MAX_PACK_PAISE);
      const id = String(p?.id ?? "");
      if (/^[A-Za-z0-9_-]{1,40}$/.test(id) && credits && paise && paise >= 100 && !packs.some((x) => x.id === id)) {
        packs.push({id, credits, amount_paise: paise});
      }
    }
  }
  return {enabled: raw?.enabled !== false, allowances, costs, packs: Array.isArray(raw?.packs) ? packs : DEFAULT_PACKS};
}

/** "solo_monthly" and "solo_yearly" both belong to "solo". */
export const planFamily = (code: string) => code.split("_")[0];

/** Monthly credits for a plan: its own code first, then its family. Unknown plans get none. */
export function allowanceFor(settings: CreditSettings, planCode: string): number {
  return settings.allowances[planCode] ?? settings.allowances[planFamily(planCode)] ?? 0;
}

/** The code of the plan that applies now; a clinic without a paid plan is on Free. */
export function planCodeFor(billing: DocumentData | undefined, subscription: DocumentData | undefined, nowMs = Date.now()): string {
  const code = String(subscription?.plan_code ?? "");
  if (subscription && planInEffect(subscription, nowMs) && billing?.plans?.[code]) return code;
  return FREE_PLAN;
}

export interface Charge {fromAllowance: number; fromTopup: number}

/** How one task is paid for: the month's allowance first, then top-up credits. Null when there are not enough. */
export function chargeFor(cost: number, allowance: number, usedAllowance: number, topup: number): Charge | null {
  const left = Math.max(0, allowance - usedAllowance);
  const fromAllowance = Math.min(cost, left);
  const fromTopup = cost - fromAllowance;
  return fromTopup <= Math.max(0, topup) ? {fromAllowance, fromTopup} : null;
}

export interface Reservation extends Charge {clinicId: string; month: number; task: AiTask; cost: number}

/**
 * Takes the task's credits before the AI call. Throws resource-exhausted
 * with "ai-credits-exhausted" when the clinic has none left. Returns null
 * when the owner has switched credits off.
 */
export async function reserveAiCredits(db: Firestore, clinicId: string, task: AiTask, now = new Date()): Promise<Reservation | null> {
  const clinic = await db.doc(`clinics/${clinicId}`).get();
  const root = billingClinicId(clinic.data(), clinicId);
  const month = usageMonth(now);
  const settingsRef = db.doc("platform_settings/ai_credits");
  const billingRef = db.doc("platform_settings/billing");
  const subRef = db.doc(`clinics/${root}/billing/subscription`);
  const monthRef = db.doc(`clinics/${root}/ai_credits/${month}`);
  const walletRef = db.doc(`clinics/${root}/ai_credits/wallet`);
  return db.runTransaction(async (tx) => {
    const [settingsDoc, billing, sub, monthDoc, wallet] = await tx.getAll(settingsRef, billingRef, subRef, monthRef, walletRef);
    const settings = creditSettings(settingsDoc.data());
    if (!settings.enabled) return null;
    const planCode = planCodeFor(billing.data(), sub.data(), now.getTime());
    const allowance = allowanceFor(settings, planCode);
    const cost = settings.costs[task];
    const used = Number(monthDoc.data()?.from_allowance ?? 0);
    const charge = chargeFor(cost, allowance, used, Number(wallet.data()?.balance ?? 0));
    if (!charge) throw new HttpsError("resource-exhausted", "ai-credits-exhausted");
    tx.set(monthRef, {
      month, plan_code: planCode, allowance,
      used: FieldValue.increment(cost),
      from_allowance: FieldValue.increment(charge.fromAllowance),
      from_topup: FieldValue.increment(charge.fromTopup),
      tasks: {[task]: FieldValue.increment(1)},
      updated_at: FieldValue.serverTimestamp(),
    }, {merge: true});
    if (charge.fromTopup > 0) {
      tx.set(walletRef, {balance: FieldValue.increment(-charge.fromTopup), updated_at: FieldValue.serverTimestamp()}, {merge: true});
    }
    return {...charge, clinicId: root, month, task, cost};
  });
}

/** Gives back the credits of a task that produced no draft. Never throws. */
export async function refundAiCredits(db: Firestore, r: Reservation | null): Promise<void> {
  if (!r) return;
  try {
    const batch = db.batch();
    batch.set(db.doc(`clinics/${r.clinicId}/ai_credits/${r.month}`), {
      used: FieldValue.increment(-r.cost),
      from_allowance: FieldValue.increment(-r.fromAllowance),
      from_topup: FieldValue.increment(-r.fromTopup),
      tasks: {[r.task]: FieldValue.increment(-1)},
      updated_at: FieldValue.serverTimestamp(),
    }, {merge: true});
    if (r.fromTopup > 0) {
      batch.set(db.doc(`clinics/${r.clinicId}/ai_credits/wallet`),
        {balance: FieldValue.increment(r.fromTopup), updated_at: FieldValue.serverTimestamp()}, {merge: true});
    }
    await batch.commit();
  } catch {
    // A lost refund costs the clinic a few credits; never hide the AI error behind it.
  }
}

/** Adds top-up credits: a paid pack (from the Razorpay webhook) or the owner's free grant. */
export function walletCredit(credits: number, kind: "purchased" | "granted") {
  return {
    balance: FieldValue.increment(credits),
    [kind]: FieldValue.increment(credits),
    updated_at: FieldValue.serverTimestamp(),
  };
}

/** The owner gives a clinic free top-up credits (or takes unused ones back with a negative number). */
export async function grantAiCredits(db: Firestore, clinicId: string, credits: number, by: string): Promise<number> {
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(clinicId) || !Number.isSafeInteger(credits) || credits === 0 ||
    Math.abs(credits) > MAX_CREDITS) {
    throw new HttpsError("invalid-argument", "invalid-credits");
  }
  const clinic = await db.doc(`clinics/${clinicId}`).get();
  if (!clinic.exists) throw new HttpsError("not-found", "Unknown clinic");
  const root = billingClinicId(clinic.data(), clinicId);
  const walletRef = db.doc(`clinics/${root}/ai_credits/wallet`);
  const balance = await db.runTransaction(async (tx) => {
    const now = Number((await tx.get(walletRef)).data()?.balance ?? 0);
    // Never below zero: only unused credits can be taken back.
    const change = Math.max(credits, -now);
    tx.set(walletRef, walletCredit(change, "granted"), {merge: true});
    return now + change;
  });
  await db.collection(`clinics/${root}/audit_logs`).add({
    action: "ai_credits_granted", actor_id: by, credits, created_at: FieldValue.serverTimestamp(),
  });
  return balance;
}
