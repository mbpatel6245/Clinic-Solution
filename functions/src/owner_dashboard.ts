import {FieldValue, Firestore, Timestamp, getFirestore} from "firebase-admin/firestore";
import {grantAiCredits} from "./ai_credits.js";
import {grantVideoVisits} from "./video_credits.js";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {effectivePlan, planGrant, usageMonth} from "./entitlements.js";
import {leftoverClinics, liveOwnerAuth, monthlyPaise, ownerActions, platformAudit, type OwnerAuthApi, eraseDate} from "./owner_admin.js";
import {validAccountId} from "./video_fees.js";
import {type PaidService, usageCounts} from "./paid_services.js";

/**
 * The product owner's view across every clinic: who is using Uvilo, how much,
 * on which plan, and what is waiting for the owner (sign-up approvals and
 * account deletion requests). The actions on clinics, accounts and plans are
 * in owner_admin.ts.
 *
 * The statistics are numbers only: no patient names, phones or records.
 */

const OWNER_ROLES = ["owner", "productowner", "platformowner", "superadmin"];
const DAY = 86_400_000;
const MAX_CLINICS = 500;

export interface ClinicStats {
  id: string; name: string; code: string; active: boolean;
  patients: number; staff: number;
  appointments_30d: number; upcoming: number; web_requests_open: number;
  invoiced_30d: number; collected_30d: number;
  records_this_month: number; record_limit: number | null;
  plan: string; plan_status: string; published: boolean;
  /** Video consult fees: the clinic's fee, its Route linked account, and Uvilo's commission in 30 days (paise). */
  video_fee_paise: number; route_account_id: string; video_commission_30d: number;
  /** Paid-service uses this calendar month (a main clinic's count includes its branches). */
  paid_usage: Record<PaidService, number>;
  /** AI credits used this month, the month's plan allowance (null before the first AI use) and unused top-up credits. */
  ai_credits_used: number; ai_credits_allowance: number | null; ai_topup_balance: number;
  /** Plan income per month (a yearly plan counts a twelfth) and plan payments received in 30 days, in paise. */
  mrr_paise: number; plan_paid_30d_paise: number;
  created_at: string | null; parent_clinic_id: string;
  /** When a plan the owner granted ends (seconds), 0 for no end, null without one. */
  grant_until: number | null;
}

export interface PlatformStats {
  generated_at: string;
  totals: {
    clinics: number; active_clinics: number; patients: number; staff: number;
    appointments_30d: number; web_requests_open: number;
    invoiced_30d: number; collected_30d: number; records_this_month: number;
    pending_signups: number; deletion_requests: number; video_commission_30d: number;
    mrr_paise: number; plan_paid_30d_paise: number; paying_clinics: number;
  };
  clinics: ClinicStats[];
  /** Deleted clinics that can still be restored. */
  trash: Array<{id: string; name: string; deleted_at: string | null; with_main: boolean; erase_at: string | null; kept: boolean}>;
  /** Clinics that no longer exist but still have records stored. */
  leftovers: Array<{id: string; name: string}>;
  /** Paid-service uses this month across the platform, including account emails. */
  paid_usage: Record<PaidService, number>;
  /** Whether each paid service is set up on the server (deploy settings), apart from the owner's switch. */
  paid_configured: Record<PaidService, boolean>;
}

const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]+/g, "");
const num = (v: unknown) => (typeof v === "number" && Number.isFinite(v) ? v : 0);

export async function requireOwner(db: Firestore, request: Pick<CallableRequest, "auth">): Promise<string> {
  const uid = request.auth?.uid;
  if (!uid) throw new HttpsError("unauthenticated", "Sign in first");
  const user = (await db.doc(`users/${uid}`).get()).data();
  if (!user || !OWNER_ROLES.includes(norm(user.role)) || norm(user.status || "approved") !== "approved") {
    throw new HttpsError("permission-denied", "Only the product owner can see this");
  }
  return uid;
}

async function count(query: FirebaseFirestore.Query): Promise<number> {
  return (await query.count().get()).data().count;
}

/**
 * Adds up fields over a query. Firestore's own sum() may need a composite
 * index, and one missing index would fail the whole page for the owner.
 */
async function sums(query: FirebaseFirestore.Query, ...fields: string[]): Promise<Record<string, number>> {
  const docs = (await query.select(...fields).get()).docs;
  return Object.fromEntries(fields.map((f) => [f, docs.reduce((total, d) => total + num(d.get(f)), 0)]));
}

export async function clinicStats(db: Firestore, clinicId: string, clinic: FirebaseFirestore.DocumentData,
  billing: FirebaseFirestore.DocumentData | undefined, now: Date, createTime?: Timestamp): Promise<ClinicStats> {
  const ref = db.collection("clinics").doc(clinicId);
  const since = Timestamp.fromMillis(now.getTime() - 30 * DAY);
  const nowTs = Timestamp.fromDate(now);
  const appointments = ref.collection("appointments");
  const [patients, staff, appts, upcoming, web, money, usage, subscription, page, videoFees, commission, paid, credits, wallet, planPaid] = await Promise.all([
    count(ref.collection("patients")),
    count(db.collection("users").where("clinic_ids", "array-contains", clinicId)),
    count(appointments.where("scheduled_at", ">=", since).where("scheduled_at", "<", nowTs)),
    count(appointments.where("scheduled_at", ">=", nowTs)),
    count(appointments.where("source", "==", "public_web").where("status", "==", "booked")),
    sums(ref.collection("invoices").where("issued_at", ">=", since), "total", "amount_paid"),
    ref.collection("usage").doc(String(usageMonth(now))).get(),
    ref.collection("billing").doc("subscription").get(),
    db.doc(`public_clinics/${clinicId}`).get(),
    ref.collection("billing").doc("video_fees").get(),
    sums(ref.collection("video_payments").where("status", "==", "paid").where("paid_at", ">=", since), "commission_paise"),
    ref.collection("paid_usage").doc(String(usageMonth(now))).get(),
    ref.collection("ai_credits").doc(String(usageMonth(now))).get(),
    ref.collection("ai_credits").doc("wallet").get(),
    sums(ref.collection("billing_payments").where("received_at", ">=", since), "amount_paise"),
  ]);

  const sub = subscription.data();
  const grant = planGrant(sub, now.getTime());
  const plan = effectivePlan(billing, sub);
  const limit = billing?.enforce_plans === true ? plan?.limits?.clinical_records_per_month : undefined;
  return {
    id: clinicId,
    name: String(clinic.name ?? clinicId),
    code: String(clinic.code ?? ""),
    active: clinic.active !== false,
    patients, staff,
    appointments_30d: appts, upcoming, web_requests_open: web,
    invoiced_30d: money.total, collected_30d: money.amount_paid,
    records_this_month: num(usage.data()?.clinical_records),
    record_limit: typeof limit === "number" ? limit : null,
    plan: String(plan?.name ?? plan?.code ?? (sub?.plan_code || "Free")),
    plan_status: String(sub?.status ?? "none"),
    published: page.data()?.published === true,
    video_fee_paise: num(videoFees.data()?.fee_paise),
    route_account_id: String(videoFees.data()?.route_account_id ?? ""),
    video_commission_30d: commission.commission_paise,
    paid_usage: usageCounts(paid.data()),
    ai_credits_used: num(credits.data()?.used),
    ai_credits_allowance: credits.exists ? num(credits.data()?.allowance) : null,
    ai_topup_balance: num(wallet.data()?.balance),
    mrr_paise: monthlyPaise(sub, now.getTime()), plan_paid_30d_paise: planPaid.amount_paise,
    created_at: (clinic.created_at instanceof Timestamp ? clinic.created_at : createTime)?.toDate().toISOString() ?? null,
    parent_clinic_id: String(clinic.parent_clinic_id ?? ""),
    grant_until: grant?.plan_code ? num(grant.until) : null,
  };
}

export async function platformStats(db: Firestore, now = new Date()): Promise<PlatformStats> {
  const [clinics, billing, pending, deletions, paid] = await Promise.all([
    db.collection("clinics").limit(MAX_CLINICS).get(),
    db.doc("platform_settings/billing").get(),
    count(db.collection("users").where("status", "==", "pending")),
    count(db.collection("account_deletion_requests").where("status", "==", "pending")),
    db.doc(`paid_usage/${usageMonth(now)}`).get(),
  ]);
  const trashed = clinics.docs.filter((d) => d.data().deleted_at);
  const rows = await Promise.all(clinics.docs.filter((d) => !d.data().deleted_at).map((d) => clinicStats(db, d.id, d.data(), billing.data(), now, d.createTime)));
  rows.sort((a, b) => b.appointments_30d - a.appointments_30d || a.name.localeCompare(b.name));
  const sum = (key: keyof ClinicStats) => rows.reduce((t, r) => t + num(r[key]), 0);
  return {
    generated_at: now.toISOString(),
    totals: {
      clinics: rows.length, active_clinics: rows.filter((r) => r.active).length,
      patients: sum("patients"), staff: sum("staff"),
      appointments_30d: sum("appointments_30d"), web_requests_open: sum("web_requests_open"),
      invoiced_30d: sum("invoiced_30d"), collected_30d: sum("collected_30d"),
      records_this_month: sum("records_this_month"),
      pending_signups: pending, deletion_requests: deletions,
      video_commission_30d: sum("video_commission_30d"),
      mrr_paise: sum("mrr_paise"), plan_paid_30d_paise: sum("plan_paid_30d_paise"),
      paying_clinics: rows.filter((r) => r.mrr_paise > 0).length,
    },
    clinics: rows,
    trash: trashed.map((d) => ({
      id: d.id, name: String(d.data().name ?? d.id), with_main: d.data().deleted_with_main === true,
      deleted_at: d.data().deleted_at instanceof Timestamp ? d.data().deleted_at.toDate().toISOString() : null,
      erase_at: eraseDate(d.data())?.toISOString() ?? null, kept: d.data().keep_deleted === true,
    })).sort((a, b) => String(b.deleted_at).localeCompare(String(a.deleted_at))),
    leftovers: await leftoverClinics(db, new Set(clinics.docs.map((d) => d.id))),
    paid_usage: usageCounts(paid.data()),
    paid_configured: paidConfigured(),
  };
}

/** Deploy-time settings (functions/.env): a service can only run when these are on. */
export function paidConfigured(env: NodeJS.ProcessEnv = process.env): Record<PaidService, boolean> {
  const messages = env.CLINIC_NOTIFICATIONS_ENABLED === "true";
  return {
    whatsapp: messages, sms: messages, email: messages,
    ai: env.CLINIC_AI_ENABLED === "true" && !!env.CLINIC_AI_MODEL,
    video: env.CLINIC_VIDEO_ENABLED === "true",
    invoice_payments: env.CLINIC_PAYMENTS_ENABLED === "true",
  };
}

export function createOwnerHandler(dbFactory: () => Firestore = getFirestore, auth: OwnerAuthApi = liveOwnerAuth) {
  return async (request: CallableRequest) => {
    const db = dbFactory();
    const uid = await requireOwner(db, request);
    const action = String(request.data?.action ?? "stats");
    if (action === "stats") return platformStats(db);
    if (Object.hasOwn(ownerActions, action)) {
      return ownerActions[action]({db, uid, auth, input: request.data ?? {}, now: new Date()});
    }
    if (action === "closeDeletion") {
      const target = String(request.data?.uid ?? "");
      if (!/^[A-Za-z0-9_-]{1,128}$/.test(target)) throw new HttpsError("invalid-argument", "Unknown request");
      const ref = db.doc(`account_deletion_requests/${target}`);
      if (!(await ref.get()).exists) throw new HttpsError("not-found", "Unknown request");
      await ref.set({status: "done", done_by: uid, done_at: FieldValue.serverTimestamp()}, {merge: true});
      await platformAudit(db, uid, "deletion_request_closed", {type: "account", id: target});
      return {status: "done"};
    }
    if (action === "setPayoutAccount") {
      // The Razorpay Route linked account (acc_...) that receives a clinic's
      // share of video consult fees. Created by the owner in Razorpay after
      // the clinic's bank and KYC checks; empty removes it.
      const clinicId = String(request.data?.clinicId ?? "");
      const account = String(request.data?.accountId ?? "").trim();
      if (!/^[A-Za-z0-9_-]{1,128}$/.test(clinicId) || (account !== "" && !validAccountId(account))) {
        throw new HttpsError("invalid-argument", "invalid-account");
      }
      const clinicRef = db.doc(`clinics/${clinicId}`);
      if (!(await clinicRef.get()).exists) throw new HttpsError("not-found", "Unknown clinic");
      await clinicRef.collection("billing").doc("video_fees").set(
        {route_account_id: account, account_set_by: uid, account_set_at: FieldValue.serverTimestamp()}, {merge: true});
      await clinicRef.collection("audit_logs").add({
        action: "payout_account_set", actor_id: uid, route_account_id: account, created_at: FieldValue.serverTimestamp(),
      });
      await platformAudit(db, uid, "payout_account_set", {type: "clinic", id: clinicId});
      return {status: "saved"};
    }
    if (action === "grantAiCredits") {
      // Free top-up credits for a clinic (a pilot, a goodwill gesture), or a
      // negative number to take unused ones back.
      const balance = await grantAiCredits(db, String(request.data?.clinicId ?? ""), Number(request.data?.credits), uid);
      const clinicId = String(request.data?.clinicId);
      const clinic = (await db.doc(`clinics/${clinicId}`).get()).data();
      await platformAudit(db, uid, "ai_credits_granted", {type: "clinic", id: clinicId, name: String(clinic?.name ?? "")}, {credits: Number(request.data?.credits)});
      return {status: "saved", balance};
    }
    if (action === "grantVideoVisits") {
      // Free pack visits for a clinic, or a negative number to take unused ones back.
      const balance = await grantVideoVisits(db, String(request.data?.clinicId ?? ""), Number(request.data?.visits), uid);
      const clinicId = String(request.data?.clinicId);
      const clinic = (await db.doc(`clinics/${clinicId}`).get()).data();
      await platformAudit(db, uid, "video_visits_granted", {type: "clinic", id: clinicId, name: String(clinic?.name ?? "")}, {visits: Number(request.data?.visits)});
      return {status: "saved", balance};
    }
    throw new HttpsError("invalid-argument", "Unsupported action");
  };
}

export const ownerDashboard = onCall({region: "asia-south1", timeoutSeconds: 540, maxInstances: 2}, createOwnerHandler());
