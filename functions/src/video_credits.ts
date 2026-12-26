import {FieldValue, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {billingClinicId} from "./branches.js";
import {usageMonth} from "./entitlements.js";
import {chargeFor, planCodeFor, planFamily, walletCredit} from "./ai_credits.js";

/**
 * Video visits included in each plan, like AI credits: every clinic gets a
 * number of video visits a month from its plan, and packs bought through
 * Razorpay add visits that never expire. A visit counts once, when staff
 * make it a video visit.
 *
 * - platform_settings/video_credits      (owner, from the app)
 *     {enabled, allowances: {free, solo, clinic, <plan code>...}, packs: [{id, visits, amount_paise}]}
 * - clinics/{id}/video_credits/{yyyymm}  (server) this month: allowance, used, from_allowance, from_topup
 * - clinics/{id}/video_credits/wallet    (server) pack balance, purchased and granted totals
 *
 * The month's allowance goes first, then pack visits. Branches use their
 * main clinic's plan, allowance and wallet. A missing settings document
 * means the defaults below, with the allowance on.
 */

/** Monthly video visits per plan family (the part of the plan code before "_"). */
export const DEFAULT_VIDEO_ALLOWANCES: Record<string, number> = {free: 5, solo: 50, clinic: 200};

export interface VideoPack {id: string; visits: number; amount_paise: number}

export const DEFAULT_VIDEO_PACKS: VideoPack[] = [
  {id: "video_25", visits: 25, amount_paise: 49900},
  {id: "video_100", visits: 100, amount_paise: 149900},
];

export interface VideoCreditSettings {
  enabled: boolean;
  allowances: Record<string, number>;
  packs: VideoPack[];
}

const MAX_VISITS = 100_000;
const MAX_PACK_PAISE = 10_000_000; // ₹1 lakh

const whole = (value: unknown, max: number): number | null => {
  const n = Number(value);
  return Number.isSafeInteger(n) && n >= 0 ? Math.min(n, max) : null;
};

export function videoCreditSettings(raw: DocumentData | undefined): VideoCreditSettings {
  const allowances: Record<string, number> = {...DEFAULT_VIDEO_ALLOWANCES};
  if (raw?.allowances && typeof raw.allowances === "object") {
    for (const [key, value] of Object.entries(raw.allowances as Record<string, unknown>)) {
      const n = whole(value, MAX_VISITS);
      if (/^[a-z0-9_]{1,40}$/.test(key) && n !== null) allowances[key] = n;
    }
  }
  const packs: VideoPack[] = [];
  if (Array.isArray(raw?.packs)) {
    for (const p of raw!.packs as Record<string, unknown>[]) {
      const visits = whole(p?.visits, MAX_VISITS), paise = whole(p?.amount_paise, MAX_PACK_PAISE);
      const id = String(p?.id ?? "");
      if (/^[A-Za-z0-9_-]{1,40}$/.test(id) && visits && paise && paise >= 100 && !packs.some((x) => x.id === id)) {
        packs.push({id, visits, amount_paise: paise});
      }
    }
  }
  return {enabled: raw?.enabled !== false, allowances, packs: Array.isArray(raw?.packs) ? packs : DEFAULT_VIDEO_PACKS};
}

/** Monthly visits for a plan: its own code first, then its family. Unknown plans get none. */
export function videoAllowanceFor(settings: VideoCreditSettings, planCode: string): number {
  return settings.allowances[planCode] ?? settings.allowances[planFamily(planCode)] ?? 0;
}

export interface VideoReservation {clinicId: string; month: number; fromAllowance: number; fromTopup: number}

/**
 * Takes one video visit before the room is made. Throws resource-exhausted
 * with "video-visits-exhausted" when the clinic has none left. Returns null
 * when the owner has switched the allowance off (visits are then unlimited).
 */
export async function reserveVideoVisit(db: Firestore, clinicId: string, now = new Date()): Promise<VideoReservation | null> {
  const clinic = await db.doc(`clinics/${clinicId}`).get();
  const root = billingClinicId(clinic.data(), clinicId);
  const month = usageMonth(now);
  const settingsRef = db.doc("platform_settings/video_credits");
  const billingRef = db.doc("platform_settings/billing");
  const subRef = db.doc(`clinics/${root}/billing/subscription`);
  const monthRef = db.doc(`clinics/${root}/video_credits/${month}`);
  const walletRef = db.doc(`clinics/${root}/video_credits/wallet`);
  return db.runTransaction(async (tx) => {
    const [settingsDoc, billing, sub, monthDoc, wallet] = await tx.getAll(settingsRef, billingRef, subRef, monthRef, walletRef);
    const settings = videoCreditSettings(settingsDoc.data());
    if (!settings.enabled) return null;
    const planCode = planCodeFor(billing.data(), sub.data(), now.getTime());
    const allowance = videoAllowanceFor(settings, planCode);
    const used = Number(monthDoc.data()?.from_allowance ?? 0);
    const charge = chargeFor(1, allowance, used, Number(wallet.data()?.balance ?? 0));
    if (!charge) throw new HttpsError("resource-exhausted", "video-visits-exhausted");
    tx.set(monthRef, {
      month, plan_code: planCode, allowance,
      used: FieldValue.increment(1),
      from_allowance: FieldValue.increment(charge.fromAllowance),
      from_topup: FieldValue.increment(charge.fromTopup),
      updated_at: FieldValue.serverTimestamp(),
    }, {merge: true});
    if (charge.fromTopup > 0) {
      tx.set(walletRef, {balance: FieldValue.increment(-charge.fromTopup), updated_at: FieldValue.serverTimestamp()}, {merge: true});
    }
    return {...charge, clinicId: root, month};
  });
}

/** Gives back a visit whose room could not be made. Never throws. */
export async function refundVideoVisit(db: Firestore, r: VideoReservation | null): Promise<void> {
  if (!r) return;
  try {
    const batch = db.batch();
    batch.set(db.doc(`clinics/${r.clinicId}/video_credits/${r.month}`), {
      used: FieldValue.increment(-1),
      from_allowance: FieldValue.increment(-r.fromAllowance),
      from_topup: FieldValue.increment(-r.fromTopup),
      updated_at: FieldValue.serverTimestamp(),
    }, {merge: true});
    if (r.fromTopup > 0) {
      batch.set(db.doc(`clinics/${r.clinicId}/video_credits/wallet`),
        {balance: FieldValue.increment(r.fromTopup), updated_at: FieldValue.serverTimestamp()}, {merge: true});
    }
    await batch.commit();
  } catch {
    // A lost refund costs the clinic one visit; never hide the video error behind it.
  }
}

/** The owner gives a clinic free pack visits (or takes unused ones back with a negative number). */
export async function grantVideoVisits(db: Firestore, clinicId: string, visits: number, by: string): Promise<number> {
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(clinicId) || !Number.isSafeInteger(visits) || visits === 0 ||
    Math.abs(visits) > MAX_VISITS) {
    throw new HttpsError("invalid-argument", "invalid-visits");
  }
  const clinic = await db.doc(`clinics/${clinicId}`).get();
  if (!clinic.exists) throw new HttpsError("not-found", "Unknown clinic");
  const root = billingClinicId(clinic.data(), clinicId);
  const walletRef = db.doc(`clinics/${root}/video_credits/wallet`);
  const balance = await db.runTransaction(async (tx) => {
    const now = Number((await tx.get(walletRef)).data()?.balance ?? 0);
    const change = Math.max(visits, -now);
    tx.set(walletRef, walletCredit(change, "granted"), {merge: true});
    return now + change;
  });
  await db.collection(`clinics/${root}/audit_logs`).add({
    action: "video_visits_granted", actor_id: by, visits, created_at: FieldValue.serverTimestamp(),
  });
  return balance;
}
