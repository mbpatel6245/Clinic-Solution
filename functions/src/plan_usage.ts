import {FieldValue, getFirestore, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {onDocumentCreated} from "firebase-functions/v2/firestore";
import {planLimit, seatKind, usageMonth} from "./entitlements.js";
import {billingClinicId} from "./branches.js";

/**
 * Plan usage, kept by the server.
 *
 * Every new visit record (a prescription, which clinical v3 also writes as
 * the encounter's projection) adds one to clinics/{id}/usage/{yyyymm}. When a
 * clinic reaches its plan's monthly limit, `record_quota_blocked_month` is
 * set on the clinic, and the security rules and the clinical callable refuse
 * new records for the rest of that month. Clinic admins cannot edit it.
 *
 * A branch shares its main clinic's plan: its records count on the main
 * clinic's usage, and the block is set on the main clinic and every branch.
 */
export async function plan(db: Firestore, clinicId: string) {
  const rootId = billingClinicId((await db.doc(`clinics/${clinicId}`).get()).data(), clinicId);
  const [billing, subscription] = await db.getAll(
    db.doc("platform_settings/billing"), db.doc(`clinics/${rootId}/billing/subscription`));
  return {billing: billing.data(), subscription: subscription.data(), rootId};
}

/** The main clinic and its branches (archived ones too). */
export async function clinicGroup(db: Firestore, rootId: string): Promise<string[]> {
  const branches = await db.collection("clinics").where("parent_clinic_id", "==", rootId).get();
  return [rootId, ...branches.docs.map((d) => d.id)];
}

export async function recordClinicalUsage(db: Firestore, clinicId: string, now = new Date()): Promise<number> {
  const month = usageMonth(now);
  const {billing, subscription, rootId} = await plan(db, clinicId);
  const usageRef = db.doc(`clinics/${rootId}/usage/${month}`);
  const count = await db.runTransaction(async (tx) => {
    const next = Number((await tx.get(usageRef)).data()?.clinical_records ?? 0) + 1;
    tx.set(usageRef, {clinical_records: next, month, updated_at: FieldValue.serverTimestamp()}, {merge: true});
    return next;
  });
  const limit = planLimit(billing, subscription, "clinical_records_per_month");
  if (limit !== null && count >= limit) {
    const group = await clinicGroup(db, rootId);
    await Promise.all(group.map((id) => db.doc(`clinics/${id}`).update({record_quota_blocked_month: month})));
  }
  return count;
}

/** True while the clinic's monthly record limit is reached. */
export const recordQuotaBlocked = (clinic: DocumentData | undefined, now = new Date()) =>
  Number(clinic?.record_quota_blocked_month ?? 0) === usageMonth(now);

/**
 * Whether one more member with these roles fits the clinic's plan. Seats are
 * shared by the main clinic and its branches: a person counts once, however
 * many of them they work at. Returns an error message when it does not fit.
 */
export async function seatLimitError(db: Firestore, clinicId: string, roles: unknown[], excludeEmail = ""): Promise<string | null> {
  const kind = seatKind(roles);
  if (!kind) return null;
  const {billing, subscription, rootId} = await plan(db, clinicId);
  const limit = planLimit(billing, subscription, kind);
  if (limit === null) return null;
  const group = (await clinicGroup(db, rootId)).slice(0, 30);
  const members = await db.collection("users").where("clinic_ids", "array-contains-any", group).get();
  const used = members.docs.filter((d) => {
    const v = d.data();
    if (excludeEmail && String(v.email_normalized ?? "") === excludeEmail) return false;
    return group.some((id) => {
      if (!(v.clinic_ids ?? []).includes(id)) return false;
      const list = v.clinic_role_lists?.[id] ?? [v.clinic_roles?.[id] ?? v.role];
      return seatKind(Array.isArray(list) ? list : [list]) === kind;
    });
  }).length;
  return used >= limit ? `plan-limit-${kind}: this plan allows ${limit} ${kind === "doctors" ? "doctor" : "staff"} account(s)` : null;
}

export const countClinicalRecord = onDocumentCreated(
  {document: "clinics/{clinicId}/prescriptions/{recordId}", region: "asia-south1", retry: false},
  async (event) => { await recordClinicalUsage(getFirestore(), event.params.clinicId); },
);
