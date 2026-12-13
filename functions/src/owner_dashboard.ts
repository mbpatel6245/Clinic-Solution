import {AggregateField, FieldValue, Firestore, Timestamp, getFirestore} from "firebase-admin/firestore";
import {HttpsError, onCall, type CallableRequest} from "firebase-functions/v2/https";
import {effectivePlan, usageMonth} from "./entitlements.js";

/**
 * The product owner's view across every clinic: who is using Uvilo, how much,
 * on which plan, and what is waiting for the owner (sign-up approvals and
 * account deletion requests). Read-only apart from closing a deletion request.
 *
 * Only numbers leave the server: no patient names, phones or records.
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
}

export interface PlatformStats {
  generated_at: string;
  totals: {
    clinics: number; active_clinics: number; patients: number; staff: number;
    appointments_30d: number; web_requests_open: number;
    invoiced_30d: number; collected_30d: number; records_this_month: number;
    pending_signups: number; deletion_requests: number;
  };
  clinics: ClinicStats[];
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

export async function clinicStats(db: Firestore, clinicId: string, clinic: FirebaseFirestore.DocumentData,
  billing: FirebaseFirestore.DocumentData | undefined, now: Date): Promise<ClinicStats> {
  const ref = db.collection("clinics").doc(clinicId);
  const since = Timestamp.fromMillis(now.getTime() - 30 * DAY);
  const nowTs = Timestamp.fromDate(now);
  const appointments = ref.collection("appointments");
  const [patients, staff, appts, upcoming, web, money, usage, subscription, page] = await Promise.all([
    count(ref.collection("patients")),
    count(db.collection("users").where("clinic_ids", "array-contains", clinicId)),
    count(appointments.where("scheduled_at", ">=", since).where("scheduled_at", "<", nowTs)),
    count(appointments.where("scheduled_at", ">=", nowTs)),
    count(appointments.where("source", "==", "public_web").where("status", "==", "booked")),
    ref.collection("invoices").where("issued_at", ">=", since)
      .aggregate({billed: AggregateField.sum("total"), paid: AggregateField.sum("amount_paid")}).get(),
    ref.collection("usage").doc(String(usageMonth(now))).get(),
    ref.collection("billing").doc("subscription").get(),
    db.doc(`public_clinics/${clinicId}`).get(),
  ]);
  const sub = subscription.data();
  const plan = effectivePlan(billing, sub);
  const limit = billing?.enforce_plans === true ? plan?.limits?.clinical_records_per_month : undefined;
  return {
    id: clinicId,
    name: String(clinic.name ?? clinicId),
    code: String(clinic.code ?? ""),
    active: clinic.active !== false,
    patients, staff,
    appointments_30d: appts, upcoming, web_requests_open: web,
    invoiced_30d: num(money.data().billed), collected_30d: num(money.data().paid),
    records_this_month: num(usage.data()?.clinical_records),
    record_limit: typeof limit === "number" ? limit : null,
    plan: String(plan?.name ?? plan?.code ?? (sub?.plan_code || "Free")),
    plan_status: String(sub?.status ?? "none"),
    published: page.data()?.published === true,
  };
}

export async function platformStats(db: Firestore, now = new Date()): Promise<PlatformStats> {
  const [clinics, billing, pending, deletions] = await Promise.all([
    db.collection("clinics").limit(MAX_CLINICS).get(),
    db.doc("platform_settings/billing").get(),
    count(db.collection("users").where("status", "==", "pending")),
    count(db.collection("account_deletion_requests").where("status", "==", "pending")),
  ]);
  const rows = await Promise.all(clinics.docs.map((d) => clinicStats(db, d.id, d.data(), billing.data(), now)));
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
    },
    clinics: rows,
  };
}

export function createOwnerHandler(dbFactory: () => Firestore = getFirestore) {
  return async (request: CallableRequest) => {
    const db = dbFactory();
    const uid = await requireOwner(db, request);
    const action = String(request.data?.action ?? "stats");
    if (action === "stats") return platformStats(db);
    if (action === "closeDeletion") {
      const target = String(request.data?.uid ?? "");
      if (!/^[A-Za-z0-9_-]{1,128}$/.test(target)) throw new HttpsError("invalid-argument", "Unknown request");
      const ref = db.doc(`account_deletion_requests/${target}`);
      if (!(await ref.get()).exists) throw new HttpsError("not-found", "Unknown request");
      await ref.set({status: "done", done_by: uid, done_at: FieldValue.serverTimestamp()}, {merge: true});
      return {status: "done"};
    }
    throw new HttpsError("invalid-argument", "Unsupported action");
  };
}

export const ownerDashboard = onCall({region: "asia-south1", timeoutSeconds: 60, maxInstances: 2}, createOwnerHandler());
