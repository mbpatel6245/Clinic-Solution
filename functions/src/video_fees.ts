import type {DocumentData, Firestore} from "firebase-admin/firestore";

/**
 * Video consult fees, paid by the patient through Razorpay and split with
 * Razorpay Route: the clinic's share goes to its Route linked account, Uvilo
 * keeps the commission.
 *
 * - platform_settings/video_fees  {route_enabled, commission_percent}  (owner)
 * - clinics/{id}/billing/video_fees  {fee_paise, route_account_id}  (server)
 *
 * With Route on, a clinic fee and a linked account, the patient pays on
 * Razorpay and the fee is split. Until then a clinic with a fee and a UPI ID
 * (the one on its bills) is paid straight to that UPI ID: the patient scans
 * the clinic's QR, staff press Fee received, and only then can the patient
 * join. Uvilo takes no commission on those; it earns from video through the
 * visits included in each plan (video_credits.ts). The owner can turn UPI
 * fees off with upi_enabled false. Without a fee, video visits are free.
 */

export const MIN_FEE_PAISE = 100_00;
export const MAX_FEE_PAISE = 3_000_00;
export const DEFAULT_COMMISSION_PERCENT = 5;
export const MAX_COMMISSION_PERCENT = 30;
/** Payouts wait this long after the visit so a clinic can still refund. */
export const PAYOUT_HOLD_MS = 24 * 60 * 60 * 1000;

export type FeeTerms = {
  mode: "route";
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

/** A fee paid to the clinic's own UPI ID and confirmed by its staff. */
export type UpiTerms = {mode: "upi"; fee_paise: number; upi_id: string};

/** The same shape firestore.rules and the app check for a clinic's UPI ID. */
export const validUpiId = (v: unknown): v is string =>
  typeof v === "string" && /^[A-Za-z0-9._-]{2,64}@[A-Za-z][A-Za-z0-9]{1,31}$/.test(v.trim());

/** A UPI QR address for a video visit fee, built like the app's bill QR. */
export function upiFeeLink(upiId: string, clinicName: string, feePaise: number, appointmentId: string): string {
  const fields: Record<string, string> = {
    pa: upiId.trim(),
    pn: clinicName.trim() || "Clinic",
    am: (feePaise / 100).toFixed(2),
    cu: "INR",
    tn: `Video visit ${appointmentId.slice(0, 8).toUpperCase()}`,
  };
  // Spaces must be %20: some UPI apps show the + of a form encoding.
  return "upi://pay?" + Object.entries(fields)
    .map(([k, v]) => `${k}=${k === "pa" ? v : encodeURIComponent(v)}`).join("&");
}

export async function videoFeeTerms(db: Firestore, clinicId: string,
  clinicProfile?: DocumentData): Promise<FeeTerms | UpiTerms | null> {
  const [platform, clinic] = await db.getAll(
    db.doc("platform_settings/video_fees"),
    db.doc(`clinics/${clinicId}/billing/video_fees`),
  );
  const p = platform.data() ?? {}, c = clinic.data() ?? {};
  const fee = Number(c.fee_paise ?? 0);
  if (!Number.isSafeInteger(fee) || fee < MIN_FEE_PAISE || fee > MAX_FEE_PAISE) return null;
  if (p.route_enabled === true && validAccountId(c.route_account_id)) {
    const percent = commissionPercent(p.commission_percent);
    return {mode: "route", fee_paise: fee, commission_percent: percent, ...splitFee(fee, percent),
      route_account_id: c.route_account_id};
  }
  const upi = clinicProfile?.upi_id;
  const inr = (clinicProfile?.currency ?? "INR") === "INR";
  if (p.upi_enabled !== false && inr && validUpiId(upi)) return {mode: "upi", fee_paise: fee, upi_id: upi.trim()};
  return null;
}
