import {FieldValue, getFirestore, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {planLimit} from "./entitlements.js";
import {actorFor} from "./patient_portal.js";

/**
 * Clinic branches (plan "locations").
 *
 * A branch is its own clinic document with `parent_clinic_id` pointing at the
 * main clinic. It has its own patients, schedule, team and public page, and it
 * shares the main clinic's plan: the subscription, the monthly record limit and
 * the doctor and staff seats are counted across the main clinic and all of its
 * branches. The plan's `limits.locations` caps the main clinic plus its active
 * branches. Only this callable creates, archives or restores a branch, so the
 * limit cannot be bypassed from the app; the rules keep `parent_clinic_id` out
 * of reach of clinic administrators.
 */

export const BRANCH_ACTIONS = ["status", "create", "archive", "restore"] as const;

const id = (value: unknown, label: string): string => {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) {
    throw new HttpsError("invalid-argument", `Invalid ${label}`);
  }
  return value;
};
const text = (value: unknown, min: number, max: number, label: string): string => {
  const v = typeof value === "string" ? value.trim().replace(/\s+/g, " ") : "";
  if (v.length < min || v.length > max) throw new HttpsError("invalid-argument", `${label} must be ${min}-${max} characters`);
  return v;
};

/** The clinic whose plan applies: the main clinic for a branch, else itself. */
export function billingClinicId(clinic: DocumentData | undefined, clinicId: string): string {
  const parent = String(clinic?.parent_clinic_id ?? "");
  return /^[A-Za-z0-9_-]{1,128}$/.test(parent) && parent !== clinicId ? parent : clinicId;
}

/** Same key as the app's clinic_name_keys, so branch names stay unique too. */
export const clinicNameKey = (name: string) =>
  Buffer.from(name.trim().toLowerCase(), "utf8").toString("base64url");

/**
 * Locations in use: the main clinic plus its active branches. `limit` is null
 * when the plan sets none (or plans are not enforced yet).
 */
export function locationStatus(limit: number | null, branches: DocumentData[]) {
  const used = 1 + branches.filter((b) => b.active !== false).length;
  return {used, limit, canAdd: limit === null || used < limit, overLimit: limit !== null && used > limit};
}

/** Settings a new branch starts with, copied from the main clinic. */
export function branchFromMain(main: DocumentData, name: string, address: string, phone: string): Record<string, unknown> {
  const copied: Record<string, unknown> = {};
  for (const key of ["currency", "timezone", "enabled_modules", "opening_time", "closing_time", "working_days",
    "operational_v2", "clinical_v3", "clinical_artifacts_v1"]) {
    if (main[key] !== undefined) copied[key] = main[key];
  }
  return {
    ...copied, name, name_normalized: name.toLowerCase(), code: "", address, phone, active: true,
    share_prescriptions_with_patients: false, share_clinical_artifacts_with_patients: false,
  };
}

export function createBranchHandler(db: Firestore) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const uid = request.auth.uid, input = request.data ?? {};
    const action = String(input.action ?? "");
    if (!(BRANCH_ACTIONS as readonly string[]).includes(action)) throw new HttpsError("invalid-argument", "Unknown action");
    const clinicId = id(input.clinicId, "clinic");
    const clinicRef = db.doc(`clinics/${clinicId}`);
    const userRef = db.doc(`users/${uid}`);

    return db.runTransaction(async (tx) => {
      const [userDoc, clinicDoc, billingDoc, subDoc] = await tx.getAll(userRef, clinicRef,
        db.doc("platform_settings/billing"), clinicRef.collection("billing").doc("subscription"));
      const user = userDoc.data(), clinic = clinicDoc.data();
      const actor = actorFor(uid, user, clinic, clinicId);
      if (actor.patient || !actor.admin) throw new HttpsError("permission-denied", "Only clinic administrators manage branches");
      if (billingClinicId(clinic, clinicId) !== clinicId) {
        throw new HttpsError("failed-precondition", "branch-of-branch: manage branches from the main clinic");
      }
      const branchesQuery = db.collection("clinics").where("parent_clinic_id", "==", clinicId);
      const branches = await tx.get(branchesQuery);
      const limit = planLimit(billingDoc.data(), subDoc.data(), "locations");
      const status = locationStatus(limit, branches.docs.map((d) => d.data()));
      const audit = (event: string, extra: Record<string, unknown>) =>
        tx.set(clinicRef.collection("audit_logs").doc(), {
          action: event, actor_id: uid, ...extra, created_at: FieldValue.serverTimestamp(),
        });
      const limitError = () => new HttpsError("failed-precondition",
        `plan-limit-locations: this plan allows ${limit} location(s), including the main clinic`, {limit, used: status.used});

      if (action === "status") return status;

      if (action === "create") {
        const operationId = id(input.operationId, "operation");
        const branchRef = db.collection("clinics").doc(`${clinicId.slice(0, 60)}_br_${operationId.slice(0, 60)}`);
        const existing = await tx.get(branchRef);
        if (existing.exists) return {branchId: branchRef.id, ...status};
        if (!status.canAdd) throw limitError();
        const name = text(input.name, 2, 80, "Branch name");
        const address = text(input.address ?? "", 0, 240, "Address");
        const phone = text(input.phone ?? "", 0, 20, "Phone");
        const keyRef = db.doc(`clinic_name_keys/${clinicNameKey(name)}`);
        const [key, sameName] = await Promise.all([tx.get(keyRef),
          tx.get(db.collection("clinics").where("name_normalized", "==", name.toLowerCase()).limit(1))]);
        if (key.exists || !sameName.empty) throw new HttpsError("already-exists", "name-taken: a clinic with this name already exists");
        tx.set(branchRef, {
          ...branchFromMain(clinic!, name, address, phone),
          parent_clinic_id: clinicId, parent_clinic_name: String(clinic?.name ?? ""),
          created_by: uid, created_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp(),
        });
        tx.set(keyRef, {clinic_id: branchRef.id, name_normalized: name.toLowerCase(), updated_at: FieldValue.serverTimestamp()});
        const owner = ["platformowner", "superadmin", "owner"].includes(String(user?.role ?? "").toLowerCase().replace(/[\s_-]/g, ""));
        if (!owner) {
          // The administrator who opens a branch runs it until they invite others.
          tx.update(userRef, {
            clinic_ids: FieldValue.arrayUnion(branchRef.id),
            [`clinic_roles.${branchRef.id}`]: "clinic_admin",
            [`clinic_role_lists.${branchRef.id}`]: ["clinic_admin"],
            updated_at: FieldValue.serverTimestamp(),
          });
        }
        audit("branch_created", {branch_id: branchRef.id, name});
        return {branchId: branchRef.id, used: status.used + 1, limit, canAdd: limit === null || status.used + 1 < limit, overLimit: false};
      }

      const branchId = id(input.branchId, "branch");
      const branch = branches.docs.find((d) => d.id === branchId);
      if (!branch) throw new HttpsError("not-found", "Branch not found");
      const active = branch.data().active !== false;
      if (action === "archive") {
        if (!active) return status;
        tx.update(branch.ref, {active: false, archived_by: uid, archived_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp()});
        audit("branch_archived", {branch_id: branchId});
        return {...locationStatus(limit, branches.docs.map((d) => d.id === branchId ? {active: false} : d.data()))};
      }
      // restore
      if (active) return status;
      if (!status.canAdd) throw limitError();
      tx.update(branch.ref, {active: true, archived_by: FieldValue.delete(), archived_at: FieldValue.delete(), updated_at: FieldValue.serverTimestamp()});
      audit("branch_restored", {branch_id: branchId});
      return {...locationStatus(limit, branches.docs.map((d) => d.id === branchId ? {active: true} : d.data()))};
    });
  };
}

export const branchCommand = onCall({region: "asia-south1"}, (request) =>
  createBranchHandler(getFirestore())({auth: request.auth, data: request.data}));
