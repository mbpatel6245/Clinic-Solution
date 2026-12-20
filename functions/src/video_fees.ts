import type {Firestore} from "firebase-admin/firestore";

/**
 * Video consult fees, paid by the patient through Razorpay and split with
 * Razorpay Route: the clinic's share goes to its Route linked account, Uvilo
 * keeps the commission.
 *
 * - platform_settings/video_fees  {route_enabled, commission_percent}  (owner)
 * - clinics/{id}/billing/video_fees  {fee_paise, route_account_id}  (server)
 *
 * A fee is charged only when Route is on, the clinic has a fee and a linked
 * account. Otherwise video visits stay free, as before.
 */

export const MIN_FEE_PAISE = 100_00;
export const MAX_FEE_PAISE = 3_000_00;
export const DEFAULT_COMMISSION_PERCENT = 5;
export const MAX_COMMISSION_PERCENT = 30;
/** Payouts wait this long after the visit so a clinic can still refund. */
export const PAYOUT_HOLD_MS = 24 * 60 * 60 * 1000;

export type FeeTerms = {
  fee_paise: number;
  commission_percent: number;
  commission_paise: number;
  payout_paise: number;
  route_account_id: string;
};

export const validAccountId = (v: unknown): v is string =>
  typeof v === "string" && /^acc_[A-Za-z0-9]{6,32}$/.test(v);

export function commissionPercent(raw: unknown): number {
  const n = typeof raw === "number" ? raw : Number(raw);
  if (!Number.isFinite(n)) return DEFAULT_COMMISSION_PERCENT;
  return Math.min(MAX_COMMISSION_PERCENT, Math.max(0, Math.round(n * 100) / 100));
}

/** Splits a fee; the commission rounds to the nearest paisa. */
export function splitFee(feePaise: number, percent: number) {
  const commission = Math.round(feePaise * percent / 100);
  return {commission_paise: commission, payout_paise: feePaise - commission};
}

export async function videoFeeTerms(db: Firestore, clinicId: string): Promise<FeeTerms | null> {
  const [platform, clinic] = await db.getAll(
    db.doc("platform_settings/video_fees"),
    db.doc(`clinics/${clinicId}/billing/video_fees`),
  );
  const p = platform.data() ?? {}, c = clinic.data() ?? {};
  const fee = Number(c.fee_paise ?? 0);
  if (p.route_enabled !== true || !validAccountId(c.route_account_id) ||
      !Number.isSafeInteger(fee) || fee < MIN_FEE_PAISE || fee > MAX_FEE_PAISE) {
    return null;
  }
  const percent = commissionPercent(p.commission_percent);
  return {fee_paise: fee, commission_percent: percent, ...splitFee(fee, percent), route_account_id: c.route_account_id};
}
