import {getAuth} from "firebase-admin/auth";
import {FieldValue, Timestamp, getFirestore, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {HttpsError} from "firebase-functions/v2/https";
import {onDocumentUpdated, onDocumentWrittenWithAuthContext} from "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import * as logger from "firebase-functions/logger";
import {billingClinicId, clinicNameKey} from "./branches.js";
import {effectivePlan, effectivePlanCode, planInEffect, planLimit, usageMonth} from "./entitlements.js";
import {clinicGroup} from "./plan_usage.js";

/**
 * What the product owner can do to clinics, accounts and plans.
 *
 * Every action here is called through `ownerDashboard`, which checks the
 * owner first, and every change is written to `platform_audit` (server only,
 * read back by the "activity" action). Private notes live in
 * `platform_clinic_notes`, which no clinic can read.
 *
 * Deleting a clinic has two steps: "trashClinic" hides and locks it with all
 * its data kept, so it can be restored, and "purgeClinic" removes it for good
 * after the owner types its name. The privacy policy promises that a clinic
 * that left is gone within 90 days, so `eraseDepartedClinics` removes it
 * after ERASE_AFTER_DAYS unless the owner chose to keep its records.
 */

export interface OwnerAuthApi {
  revoke(uid: string): Promise<void>;
  setDisabled(uid: string, disabled: boolean): Promise<void>;
  lookup(uids: string[]): Promise<Record<string, {lastSignIn: string | null; emailVerified: boolean}>>;
}

const ignoreMissing = async (work: Promise<unknown>) => {
  try {
    await work;
  } catch (error) {
    // A profile can outlive its sign-in; the profile change still counts.
    if ((error as {code?: string}).code !== "auth/user-not-found") throw error;
  }
};

export const liveOwnerAuth: OwnerAuthApi = {
  revoke: (uid) => ignoreMissing(getAuth().revokeRefreshTokens(uid)),
  setDisabled: (uid, disabled) => ignoreMissing(getAuth().updateUser(uid, {disabled})),
  lookup: async (uids) => {
    const out: Record<string, {lastSignIn: string | null; emailVerified: boolean}> = {};
    for (let i = 0; i < uids.length; i += 100) {
      const found = await getAuth().getUsers(uids.slice(i, i + 100).map((uid) => ({uid})));
      for (const u of found.users) {
        const at = u.metadata.lastSignInTime;
        out[u.uid] = {lastSignIn: at ? new Date(at).toISOString() : null, emailVerified: u.emailVerified};
      }
    }
    return out;
  },
};

export interface OwnerContext {
  db: Firestore; uid: string; auth: OwnerAuthApi; input: Record<string, unknown>; now: Date;
}

const OWNER_ROLES = ["owner", "productowner", "platformowner", "superadmin"];
const LIVE_SUBSCRIPTION = ["authenticated", "active", "pending"];
export const LIMIT_KEYS = ["doctors", "staff", "locations", "clinical_records_per_month"] as const;
export const FEATURE_KEYS = ["ai_drafts", "automation", "advanced_reports", "multi_location"] as const;
const MAX_LIMIT = 1_000_000;
const MAX_ACCOUNTS = 2000;
const PAGE = 200;

const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]+/g, "");
const isOwnerRole = (role: unknown) => OWNER_ROLES.includes(norm(role));
const iso = (v: unknown) => (v instanceof Timestamp ? v.toDate().toISOString() : null);
const bad = (message: string) => new HttpsError("invalid-argument", message);

const id = (value: unknown, label: string): string => {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) throw bad(`invalid-${label}`);
  return value;
};
const text = (value: unknown, max: number): string => {
  const v = typeof value === "string" ? value.trim() : "";
  if (v.length > max) throw bad("text-too-long");
  return v;
};

export async function platformAudit(db: Firestore, uid: string, action: string,
  target: {type: string; id: string; name?: string}, details: Record<string, unknown> = {}): Promise<void> {
  await db.collection("platform_audit").add({
    action, actor_id: uid, target_type: target.type, target_id: target.id, target_name: target.name ?? "",
    details, created_at: FieldValue.serverTimestamp(),
  });
}

/** What someone does in one clinic; `role` alone is only their first sign-up role. */
function clinicRoles(u: DocumentData, clinicId: string): string[] {
  const list = u.clinic_role_lists?.[clinicId] ?? [u.clinic_roles?.[clinicId] ?? u.role];
  return (Array.isArray(list) ? list : [list]).map(String);
}

async function clinicOf(c: OwnerContext) {
  const clinicId = id(c.input.clinicId, "clinic");
  const ref = c.db.doc(`clinics/${clinicId}`);
  const doc = await ref.get(), data = doc.data();
  if (!data) throw new HttpsError("not-found", "unknown-clinic");
  return {clinicId, ref, data, createTime: doc.createTime, target: {type: "clinic", id: clinicId, name: String(data.name ?? "")}};
}

/** Limits as sent by the app: a whole number, or null for "no limit". Missing keys are left out. */
export function readLimits(raw: unknown): Record<string, number | null> {
  const out: Record<string, number | null> = {};
  if (raw === undefined || raw === null) return out;
  if (typeof raw !== "object") throw bad("invalid-limits");
  for (const [key, value] of Object.entries(raw as Record<string, unknown>)) {
    if (!(LIMIT_KEYS as readonly string[]).includes(key)) throw bad("invalid-limits");
    if (value === null) {
      out[key] = null;
    } else if (typeof value === "number" && Number.isSafeInteger(value) && value >= 0 && value <= MAX_LIMIT) {
      out[key] = value;
    } else {
      throw bad("invalid-limits");
    }
  }
  return out;
}

/** Lifts this month's record block from every clinic that is no longer over its limit. */
export async function refreshRecordBlocks(db: Firestore, now: Date, only?: string): Promise<void> {
  const month = usageMonth(now);
  const billing = (await db.doc("platform_settings/billing").get()).data();
  const blocked = await db.collection("clinics").where("record_quota_blocked_month", "==", month).get();
  const roots = new Map<string, FirebaseFirestore.DocumentReference[]>();
  for (const doc of blocked.docs) {
    const root = String(doc.data().parent_clinic_id || doc.id);
    if (only && root !== only) continue;
    roots.set(root, [...(roots.get(root) ?? []), doc.ref]);
  }
  for (const [root, refs] of roots) {
    const [sub, usage] = await db.getAll(db.doc(`clinics/${root}/billing/subscription`), db.doc(`clinics/${root}/usage/${month}`));
    const limit = planLimit(billing, sub.data(), "clinical_records_per_month");
    if (limit === null || Number(usage.data()?.clinical_records ?? 0) < limit) {
      await Promise.all(refs.map((ref) => ref.update({record_quota_blocked_month: FieldValue.delete()})));
    }
  }
}

// ---- clinics ---------------------------------------------------------------

async function clinicDetail(c: OwnerContext) {
  const {clinicId, ref, data, createTime} = await clinicOf(c);
  const [billing, sub, note] = await c.db.getAll(c.db.doc("platform_settings/billing"),
    // A branch runs on its main clinic's plan.
    c.db.doc(`clinics/${billingClinicId(data, clinicId)}/billing/subscription`), c.db.doc(`platform_clinic_notes/${clinicId}`));
  const [members, branches, payments, logs] = await Promise.all([
    c.db.collection("users").where("clinic_ids", "array-contains", clinicId).limit(300).get(),
    c.db.collection("clinics").where("parent_clinic_id", "==", clinicId).get(),
    ref.collection("billing_payments").orderBy("received_at", "desc").limit(12).get(),
    ref.collection("audit_logs").orderBy("created_at", "desc").limit(15).get(),
  ]);
  const s = sub.data();
  const planName = (code: unknown) => String(billing.data()?.plans?.[String(code)]?.name ?? code ?? "");
  const plan = effectivePlan(billing.data(), s, c.now.getTime());
  const rolesOf = (u: DocumentData) => clinicRoles(u, clinicId);
  // Staff only: patients who chose this clinic stay out of the owner's view.
  const staff = members.docs.map((d): DocumentData => ({...d.data(), uid: d.id})).filter((u) => norm(u.role) !== "patient");
  return {
    id: clinicId, name: String(data.name ?? ""), code: String(data.code ?? ""),
    phone: String(data.phone ?? ""), address: String(data.address ?? ""),
    active: data.active !== false, deleted: !!data.deleted_at,
    suspend_reason: String(data.suspend_reason ?? ""),
    created_at: iso(data.created_at) ?? iso(createTime), parent_clinic_id: String(data.parent_clinic_id ?? ""),
    branches: branches.docs.map((d) => ({id: d.id, name: String(d.data().name ?? d.id), active: d.data().active !== false})),
    team: staff.map((u) => ({
      uid: u.uid, name: String(u.name ?? ""), email: String(u.email ?? ""), phone: String(u.phone ?? ""),
      roles: rolesOf(u), status: String(u.status ?? "approved"),
    })),
    plan: {code: effectivePlanCode(billing.data(), s, c.now.getTime()) ?? "", name: String(plan?.name ?? ""), limits: plan?.limits ?? {}},
    subscription: s?.subscription_id ? {
      status: String(s.status ?? ""), plan_name: String(s.plan_name ?? ""), amount_paise: Number(s.amount_paise ?? 0),
      interval: String(s.interval ?? "monthly"), current_end: Number(s.current_end ?? 0) || null,
      cancel_at_cycle_end: s.cancel_at_cycle_end === true,
    } : null,
    override: s?.override ? {
      plan_code: String(s.override.plan_code ?? ""), until: Number(s.override.until ?? 0) || null,
      limits: s.override.limits ?? {}, note: String(s.override.note ?? ""),
    } : null,
    payments: payments.docs.map((d) => ({
      id: d.id, plan_name: planName(d.data().plan_code), amount_paise: Number(d.data().amount_paise ?? 0),
      received_at: iso(d.data().received_at),
    })),
    // The action and time only: log details can name patients.
    activity: logs.docs.map((d) => ({action: String(d.data().action ?? ""), at: iso(d.data().created_at)})),
    note: String(note.data()?.note ?? ""),
  };
}

async function setClinicActive(c: OwnerContext) {
  const {clinicId, data, target} = await clinicOf(c);
  if (typeof c.input.active !== "boolean") throw bad("invalid-status");
  if (data.deleted_at) throw new HttpsError("failed-precondition", "clinic-deleted");
  const active = c.input.active, reason = text(c.input.reason, 300);
  const parent = String(data.parent_clinic_id ?? "");
  if (active && parent && (await c.db.doc(`clinics/${parent}`).get()).data()?.active === false) {
    throw new HttpsError("failed-precondition", "main-clinic-suspended");
  }
  const branches = await c.db.collection("clinics").where("parent_clinic_id", "==", clinicId).get();
  const batch = c.db.batch();
  const stamp = {updated_at: FieldValue.serverTimestamp()};
  batch.update(c.db.doc(`clinics/${clinicId}`), active ?
    {active: true, suspend_reason: FieldValue.delete(), suspended_at: FieldValue.delete(), suspended_with_main: FieldValue.delete(), ...stamp} :
    {active: false, suspend_reason: reason, suspended_at: FieldValue.serverTimestamp(), ...stamp});
  for (const b of branches.docs) {
    const v = b.data();
    // Branches follow the main clinic, but one that was already archived stays archived.
    if (!active && v.active !== false) batch.update(b.ref, {active: false, suspended_with_main: true, ...stamp});
    if (active && v.suspended_with_main === true && !v.deleted_at) {
      batch.update(b.ref, {active: true, suspended_with_main: FieldValue.delete(), ...stamp});
    }
  }
  await batch.commit();
  await platformAudit(c.db, c.uid, active ? "clinic_reactivated" : "clinic_suspended", target, reason ? {reason} : {});
  return {status: "saved"};
}

async function trashClinic(c: OwnerContext) {
  const {clinicId, ref, data, target} = await clinicOf(c);
  if (data.deleted_at) return {status: "deleted"};
  const sub = (await ref.collection("billing").doc("subscription").get()).data();
  if (sub && LIVE_SUBSCRIPTION.includes(String(sub.status)) && sub.cancel_at_cycle_end !== true) {
    // Razorpay would keep charging a clinic that no longer exists here.
    throw new HttpsError("failed-precondition", "subscription-active");
  }
  const group = (await clinicGroup(c.db, clinicId));
  const docs = await c.db.getAll(...group.map((g) => c.db.doc(`clinics/${g}`)));
  const batch = c.db.batch();
  for (const d of docs) {
    if (d.data()?.deleted_at) continue;
    batch.update(d.ref, {
      active: false, active_before_delete: d.data()?.active !== false,
      deleted_at: FieldValue.serverTimestamp(), deleted_by: c.uid,
      keep_deleted: FieldValue.delete(), erase_after: FieldValue.delete(),
      ...(d.id === clinicId ? {} : {deleted_with_main: true}), updated_at: FieldValue.serverTimestamp(),
    });
    // The public booking page goes away at once; the clinic publishes it again after a restore.
    batch.delete(c.db.doc(`public_clinics/${d.id}`));
  }
  await batch.commit();
  await platformAudit(c.db, c.uid, "clinic_deleted", target);
  return {status: "deleted"};
}

async function restoreClinic(c: OwnerContext) {
  const {clinicId, data, target} = await clinicOf(c);
  if (!data.deleted_at) return {status: "restored"};
  const parent = String(data.parent_clinic_id ?? "");
  if (parent && (await c.db.doc(`clinics/${parent}`).get()).data()?.deleted_at) {
    throw new HttpsError("failed-precondition", "main-clinic-deleted");
  }
  const group = await clinicGroup(c.db, clinicId);
  const docs = await c.db.getAll(...group.map((g) => c.db.doc(`clinics/${g}`)));
  const batch = c.db.batch();
  for (const d of docs) {
    const v = d.data();
    if (!v?.deleted_at || (d.id !== clinicId && v.deleted_with_main !== true)) continue;
    batch.update(d.ref, {
      active: v.active_before_delete !== false, active_before_delete: FieldValue.delete(),
      deleted_at: FieldValue.delete(), deleted_by: FieldValue.delete(), deleted_with_main: FieldValue.delete(),
      keep_deleted: FieldValue.delete(), erase_after: FieldValue.delete(),
      updated_at: FieldValue.serverTimestamp(),
    });
  }
  await batch.commit();
  await platformAudit(c.db, c.uid, "clinic_restored", target);
  return {status: "restored"};
}

/** Removes a clinic in the trash for good. cleanupDeletedClinic then erases its records and memberships. */
async function purgeClinic(c: OwnerContext) {
  const {clinicId, data, target} = await clinicOf(c);
  if (!data.deleted_at) throw new HttpsError("failed-precondition", "not-in-trash");
  if (text(c.input.confirmName, 200).toLowerCase() !== String(data.name ?? "").trim().toLowerCase()) {
    throw bad("name-mismatch");
  }
  const group = await clinicGroup(c.db, clinicId);
  const docs = await c.db.getAll(...group.map((g) => c.db.doc(`clinics/${g}`)));
  if (docs.some((d) => d.exists && !d.data()?.deleted_at)) throw new HttpsError("failed-precondition", "branch-not-in-trash");
  await removeClinics(c.db, docs);
  await platformAudit(c.db, c.uid, "clinic_purged", target, {clinics: docs.length});
  return {status: "purged"};
}

/**
 * Deletes the clinic documents together, or none of them if one changed since
 * it was read (a restore at that moment wins). `clinic_erasures` remembers
 * whose records still have to go until they are erased.
 */
async function removeClinics(db: Firestore, docs: FirebaseFirestore.DocumentSnapshot[]): Promise<void> {
  const batch = db.batch();
  for (const d of docs) {
    if (!d.exists) continue;
    const keyRef = db.doc(`clinic_name_keys/${clinicNameKey(String(d.data()?.name ?? "") || "-")}`);
    if ((await keyRef.get()).data()?.clinic_id === d.id) batch.delete(keyRef);
    batch.delete(db.doc(`public_clinics/${d.id}`));
    batch.delete(db.doc(`platform_clinic_notes/${d.id}`));
    batch.set(db.doc(`clinic_erasures/${d.id}`), {started_at: FieldValue.serverTimestamp()});
    batch.delete(d.ref, {lastUpdateTime: d.updateTime});
  }
  await batch.commit();
}

/** Five days before the promised 90, so a failed night can be tried again. */
export const ERASE_AFTER_DAYS = 85;
/** Time to change one's mind after "keep the records" is switched off. */
const ERASE_NOTICE_DAYS = 7;
const MAX_ERASED_PER_RUN = 10;
const daysAfter = (at: number, days: number) => at + days * 86_400_000;

/** When a deleted clinic is erased by itself, or null when it is not. */
export function eraseDate(data: DocumentData): Date | null {
  if (!(data.deleted_at instanceof Timestamp) || data.keep_deleted === true) return null;
  const due = daysAfter(data.deleted_at.toMillis(), ERASE_AFTER_DAYS);
  return new Date(data.erase_after instanceof Timestamp ? Math.max(due, data.erase_after.toMillis()) : due);
}

/** Keeps a deleted clinic's records past the 90 days, for example because the law requires it. */
async function keepDeletedClinic(c: OwnerContext) {
  const {ref, data, target} = await clinicOf(c);
  if (typeof c.input.keep !== "boolean") throw bad("invalid-status");
  if (!data.deleted_at) throw new HttpsError("failed-precondition", "not-in-trash");
  if (data.deleted_with_main === true) throw new HttpsError("failed-precondition", "main-clinic-deleted");
  const keep = c.input.keep;
  if (keep === (data.keep_deleted === true)) return {status: "saved"};
  await ref.update({
    keep_deleted: keep ? true : FieldValue.delete(),
    erase_after: keep ? FieldValue.delete() : Timestamp.fromMillis(daysAfter(c.now.getTime(), ERASE_NOTICE_DAYS)),
    updated_at: FieldValue.serverTimestamp(),
  });
  await platformAudit(c.db, c.uid, keep ? "clinic_records_kept" : "clinic_records_released", target);
  return {status: "saved"};
}

/** Removes the clinics whose time is up and finishes erases that were cut short. */
export async function eraseDepartedClinics(db: Firestore, now = new Date()): Promise<{erased: number; failed: number}> {
  const counts = {erased: 0, failed: 0};
  const attempt = async (clinicId: string, work: () => Promise<boolean>) => {
    try {
      if (await work()) counts.erased++;
    } catch (error) {
      counts.failed++;
      logger.error("Departed clinic not erased, trying again tomorrow", {clinicId, error: String(error)});
    }
  };
  const cutoff = Timestamp.fromMillis(daysAfter(now.getTime(), -ERASE_AFTER_DAYS));
  const old = await db.collection("clinics").where("deleted_at", "<=", cutoff).get();
  for (const doc of old.docs) {
    if (counts.erased >= MAX_ERASED_PER_RUN) break;
    // Branches deleted with their main clinic go with it.
    if (doc.data().deleted_with_main === true) continue;
    await attempt(doc.id, async () => {
      // Read again: it may have been restored since the list was made.
      const group = await db.getAll(...(await clinicGroup(db, doc.id)).map((id) => db.doc(`clinics/${id}`)));
      const due = group.every((d) => {
        const at = d.exists ? eraseDate(d.data()!) : null;
        return at !== null && at <= now;
      });
      if (!due) return false;
      const sub = (await db.doc(`clinics/${doc.id}/billing/subscription`).get()).data();
      if (sub && LIVE_SUBSCRIPTION.includes(String(sub.status)) && sub.cancel_at_cycle_end !== true) {
        throw new Error("Razorpay still charges this clinic");
      }
      await removeClinics(db, group);
      await platformAudit(db, "system", "clinic_auto_purged",
        {type: "clinic", id: doc.id, name: String(group[0].data()?.name ?? "")}, {clinics: group.length});
      return true;
    });
  }
  for (const mark of (await db.collection("clinic_erasures").get()).docs) {
    await attempt(mark.id, async () => {
      if ((await db.doc(`clinics/${mark.id}`).get()).exists) return false;
      await eraseClinicData(db, mark.id);
      return false;
    });
  }
  return counts;
}

export const eraseDepartedClinicsNightly = onSchedule(
  {schedule: "every day 02:00", timeZone: "Asia/Kolkata", region: "asia-south1", maxInstances: 1, timeoutSeconds: 1800, memory: "512MiB"},
  async () => {
    logger.info("Departed clinics checked", await eraseDepartedClinics(getFirestore()));
  },
);

/**
 * Erases what is stored under a clinic and takes it off every account.
 * Safe to run again: an erase that was cut short continues where it stopped.
 */
export async function eraseClinicData(db: Firestore, clinicId: string): Promise<void> {
  const users = await db.collection("users").where("clinic_ids", "array-contains", clinicId).get();
  await Promise.all(users.docs.map((user) => user.ref.update({
    clinic_ids: FieldValue.arrayRemove(clinicId),
    [`clinic_roles.${clinicId}`]: FieldValue.delete(),
    [`clinic_role_lists.${clinicId}`]: FieldValue.delete(),
    updated_at: FieldValue.serverTimestamp(),
  })));
  // What is kept outside the clinic: unsent messages and reports of AI drafts.
  const outside = await Promise.all([
    db.collection("notification_outbox").where("job.clinicId", "==", clinicId).get(),
    db.collection("ai_output_reports").where("clinic_id", "==", clinicId).get(),
  ]);
  await Promise.all(outside.flatMap((found) => found.docs.map((d) => d.ref.delete())));
  await db.recursiveDelete(db.doc(`clinics/${clinicId}`));
  await db.doc(`clinic_erasures/${clinicId}`).delete();
}

/**
 * Clinics that are gone but still have records, for example because the clinic
 * was removed in the Firebase console, which leaves everything under it.
 */
export async function leftoverClinics(db: Firestore, known: Set<string>): Promise<Array<{id: string; name: string}>> {
  // listDocuments also returns documents that exist only as a parent of others.
  const refs = (await db.collection("clinics").listDocuments()).filter((ref) => !known.has(ref.id));
  if (refs.length === 0) return [];
  const gone = (await db.getAll(...refs)).filter((doc) => !doc.exists);
  return Promise.all(gone.map(async ({id: clinicId}) => {
    const [log, key] = await Promise.all([
      db.collection("platform_audit").where("target_id", "==", clinicId).limit(1).get(),
      db.collection("clinic_name_keys").where("clinic_id", "==", clinicId).limit(1).get(),
    ]);
    return {id: clinicId, name: String(log.docs[0]?.data().target_name || key.docs[0]?.data().name || clinicId)};
  }));
}

async function eraseLeftovers(c: OwnerContext) {
  const clinicId = id(c.input.clinicId, "clinic");
  if ((await c.db.doc(`clinics/${clinicId}`).get()).exists) throw new HttpsError("failed-precondition", "clinic-exists");
  const found = (await leftoverClinics(c.db, new Set())).find((l) => l.id === clinicId);
  if (!found) return {status: "purged"};
  if (text(c.input.confirmName, 200).toLowerCase() !== found.name.trim().toLowerCase()) throw bad("name-mismatch");
  await eraseClinicData(c.db, clinicId);
  const keys = await c.db.collection("clinic_name_keys").where("clinic_id", "==", clinicId).get();
  await Promise.all([...keys.docs.map((k) => k.ref.delete()), c.db.doc(`public_clinics/${clinicId}`).delete()]);
  await platformAudit(c.db, c.uid, "clinic_leftovers_erased", {type: "clinic", id: clinicId, name: found.name});
  return {status: "purged"};
}

/** Gives a clinic a plan without payment (a trial, a pilot, a custom deal) and/or its own limits. */
async function setPlanOverride(c: OwnerContext) {
  const {clinicId, ref, data, target} = await clinicOf(c);
  if (data.parent_clinic_id) throw new HttpsError("failed-precondition", "branch-uses-main-plan");
  const subRef = ref.collection("billing").doc("subscription");
  const planCode = c.input.planCode ? id(c.input.planCode, "plan") : "";
  const limits = readLimits(c.input.limits);
  if (!planCode && Object.keys(limits).length === 0) {
    await subRef.set({override: FieldValue.delete()}, {merge: true});
    await refreshRecordBlocks(c.db, c.now, clinicId);
    await platformAudit(c.db, c.uid, "plan_grant_removed", target);
    return {status: "saved"};
  }
  if (planCode && !(await c.db.doc("platform_settings/billing").get()).data()?.plans?.[planCode]) {
    throw new HttpsError("not-found", "plan-unavailable");
  }
  let until: number | null = null;
  if (c.input.until !== undefined && c.input.until !== null) {
    until = Number(c.input.until);
    if (!Number.isSafeInteger(until) || until * 1000 <= c.now.getTime()) throw bad("invalid-until");
  }
  const override = {plan_code: planCode, limits, until, note: text(c.input.note, 300), set_by: c.uid, set_at: Timestamp.fromDate(c.now)};
  // mergeFields replaces the whole grant, so a limit taken off does not linger.
  await subRef.set({override}, {mergeFields: ["override"]});
  await refreshRecordBlocks(c.db, c.now, clinicId);
  await platformAudit(c.db, c.uid, "plan_granted", target, {plan_code: planCode, until, limits});
  return {status: "saved"};
}

async function saveClinicNote(c: OwnerContext) {
  const {clinicId, target} = await clinicOf(c);
  await c.db.doc(`platform_clinic_notes/${clinicId}`).set(
    {note: text(c.input.note, 4000), updated_by: c.uid, updated_at: FieldValue.serverTimestamp()});
  await platformAudit(c.db, c.uid, "clinic_note_saved", target);
  return {status: "saved"};
}

/** The All data page asks for this before it shows records of every clinic. */
async function openAllData(c: OwnerContext) {
  await platformAudit(c.db, c.uid, "all_data_opened", {type: "platform", id: ""});
  return {status: "open"};
}

/**
 * Logs each time an owner account opens a clinic, which shows its patients.
 * It watches the account's active clinic, so no app version can skip it.
 */
export async function logOwnerOpening(db: Firestore, uid: string, before: DocumentData | undefined, after: DocumentData | undefined) {
  const clinicId = String(after?.active_clinic_id ?? "");
  if (!isOwnerRole(after?.role) || clinicId === String(before?.active_clinic_id ?? "") ||
    !/^[A-Za-z0-9_-]{1,128}$/.test(clinicId) || clinicId === "__all__") return false;
  const clinic = (await db.doc(`clinics/${clinicId}`).get()).data();
  await platformAudit(db, uid, "clinic_opened", {type: "clinic", id: clinicId, name: String(clinic?.name ?? "")});
  return true;
}

export const auditOwnerOpenings = onDocumentUpdated({document: "users/{userId}", region: "asia-south1"}, async (event) => {
  await logOwnerOpening(getFirestore(), event.params.userId, event.data?.before.data(), event.data?.after.data());
});

// ---- plans -----------------------------------------------------------------

async function savePlan(c: OwnerContext) {
  const code = id(c.input.code, "plan");
  const ref = c.db.doc("platform_settings/billing");
  const name = text(c.input.name, 60);
  if (!name) throw bad("invalid-name");
  const amount = Number(c.input.amountPaise);
  if (!Number.isSafeInteger(amount) || amount < 0 || amount > 100_000_000) throw bad("invalid-amount");
  const razorpayId = text(c.input.razorpayPlanId, 60);
  if (razorpayId && !/^plan_[A-Za-z0-9]{1,50}$/.test(razorpayId)) throw bad("invalid-razorpay-plan");
  const limits = Object.fromEntries(Object.entries(readLimits(c.input.limits)).filter(([, v]) => v !== null));
  const features: Record<string, boolean> = {};
  for (const key of FEATURE_KEYS) {
    const value = (c.input.features as Record<string, unknown> | undefined)?.[key];
    if (typeof value === "boolean") features[key] = value;
  }
  await c.db.runTransaction(async (tx) => {
    const plan = (await tx.get(ref)).data()?.plans?.[code];
    if (!plan) throw new HttpsError("not-found", "plan-unavailable");
    // Razorpay charges what its own plan says. A new price needs a new
    // Razorpay plan, or the app would show one price and charge another.
    if (amount !== Number(plan.amount_paise ?? 0) && amount > 0 && (!razorpayId || razorpayId === String(plan.razorpay_plan_id ?? ""))) {
      throw new HttpsError("failed-precondition", "price-needs-new-razorpay-plan");
    }
    // Free stays free: every clinic without a paid plan is on it.
    if (code === "free" && amount !== 0) throw bad("invalid-amount");
    tx.update(ref, {[`plans.${code}`]: {
      ...plan, name, amount_paise: amount, active: c.input.active !== false, limits,
      features: {...(plan.features ?? {}), ...features},
      ...(razorpayId ? {razorpay_plan_id: razorpayId} : {}),
    }});
  });
  await refreshRecordBlocks(c.db, c.now);
  await platformAudit(c.db, c.uid, "plan_saved", {type: "plan", id: code, name}, {amount_paise: amount, limits, active: c.input.active !== false});
  return {status: "saved"};
}

async function setEnforcePlans(c: OwnerContext) {
  if (typeof c.input.on !== "boolean") throw bad("invalid-status");
  await c.db.doc("platform_settings/billing").set({enforce_plans: c.input.on}, {merge: true});
  await refreshRecordBlocks(c.db, c.now);
  await platformAudit(c.db, c.uid, c.input.on ? "plan_limits_on" : "plan_limits_off", {type: "setting", id: "billing"});
  return {status: "saved"};
}

// ---- accounts --------------------------------------------------------------

async function accounts(c: OwnerContext) {
  const query = text(c.input.query, 100).toLowerCase();
  const status = text(c.input.status, 20), role = text(c.input.role, 40);
  const snap = await c.db.collection("users").limit(MAX_ACCOUNTS).get();
  const rows = snap.docs.map((d) => {
    const u = d.data();
    const clinicIds: string[] = Array.isArray(u.clinic_ids) ? u.clinic_ids.map(String) : [];
    return {
      uid: d.id, name: String(u.name ?? ""), email: String(u.email ?? ""), phone: String(u.phone ?? ""),
      role: String(u.role ?? ""), status: String(u.status ?? "approved"), clinic_ids: clinicIds,
      roles: isOwnerRole(u.role) || !clinicIds.length ? [String(u.role ?? "")] : [...new Set(clinicIds.flatMap((clinic) => clinicRoles(u, clinic)))],
      requested_clinic: String(u.requested_clinic_name ?? ""), created_at: iso(u.createdAt),
      deletion_requested: !!u.deletion_requested_at,
    };
  }).filter((u) => {
    if (status && u.status !== status) return false;
    // Patients only when asked for: this page is about the people who run clinics.
    if (role ? norm(u.role) !== norm(role) : norm(u.role) === "patient") return false;
    return !query || [u.name, u.email, u.phone, u.uid].some((v) => v.toLowerCase().includes(query));
  });
  const rank = (s: string) => (s === "pending" ? 0 : s === "suspended" ? 1 : 2);
  rows.sort((a, b) => rank(a.status) - rank(b.status) || (a.name || a.email).localeCompare(b.name || b.email));
  const page = rows.slice(0, PAGE);
  const signIns = await c.auth.lookup(page.map((u) => u.uid));
  return {
    total: rows.length, incomplete: snap.size === MAX_ACCOUNTS,
    accounts: page.map((u) => ({...u, last_sign_in: signIns[u.uid]?.lastSignIn ?? null, email_verified: signIns[u.uid]?.emailVerified ?? null})),
  };
}

async function accountOf(c: OwnerContext) {
  const uid = id(c.input.uid, "account");
  const ref = c.db.doc(`users/${uid}`);
  const data = (await ref.get()).data();
  if (!data) throw new HttpsError("not-found", "unknown-account");
  if (uid === c.uid || isOwnerRole(data.role)) throw new HttpsError("failed-precondition", "owner-account");
  return {uid, ref, data, target: {type: "account", id: uid, name: String(data.email || data.name || "")}};
}

async function setAccountSuspended(c: OwnerContext) {
  const {uid, ref, data, target} = await accountOf(c);
  if (typeof c.input.suspended !== "boolean") throw bad("invalid-status");
  const suspended = c.input.suspended, reason = text(c.input.reason, 300);
  const status = String(data.status ?? "approved");
  if (suspended === (status === "suspended")) return {status: "saved"};
  // Kept apart from the profile, which its owner may edit.
  const heldRef = c.db.doc(`platform_suspensions/${uid}`);
  const batch = c.db.batch();
  if (suspended) {
    batch.set(heldRef, {status_before: status, reason, by: c.uid, at: FieldValue.serverTimestamp()});
    batch.update(ref, {status: "suspended", updated_at: FieldValue.serverTimestamp()});
  } else {
    // A sign-up that was never approved goes back to waiting, not straight in.
    const before = (await heldRef.get()).data()?.status_before;
    batch.update(ref, {status: before === "pending" ? "pending" : "approved", updated_at: FieldValue.serverTimestamp()});
    batch.delete(heldRef);
  }
  await batch.commit();
  await c.auth.setDisabled(uid, suspended);
  if (suspended) await c.auth.revoke(uid);
  await platformAudit(c.db, c.uid, suspended ? "account_suspended" : "account_restored", target, reason ? {reason} : {});
  return {status: "saved"};
}

async function signOutAccount(c: OwnerContext) {
  const {uid, target} = await accountOf(c);
  await c.auth.revoke(uid);
  await platformAudit(c.db, c.uid, "account_signed_out", target);
  return {status: "saved"};
}

/** Deletes the profile; deleteAuthUserAfterProfileDeletion then deletes the sign-in. Clinic records stay. */
async function deleteAccount(c: OwnerContext) {
  const {uid, ref, target} = await accountOf(c);
  await c.auth.revoke(uid);
  await c.db.recursiveDelete(ref);
  await c.db.doc(`platform_suspensions/${uid}`).delete();
  const request = c.db.doc(`account_deletion_requests/${uid}`);
  if ((await request.get()).exists) {
    await request.set({status: "done", done_by: c.uid, done_at: FieldValue.serverTimestamp()}, {merge: true});
  }
  await platformAudit(c.db, c.uid, "account_deleted", target);
  return {status: "deleted"};
}

// ---- announcements and activity ---------------------------------------------

async function setAnnouncement(c: OwnerContext) {
  const ref = c.db.doc("platform_settings/announcement");
  const message = text(c.input.message, 400);
  if (!message) {
    await ref.set({active: false, updated_by: c.uid, updated_at: FieldValue.serverTimestamp()}, {merge: true});
    await platformAudit(c.db, c.uid, "announcement_removed", {type: "setting", id: "announcement"});
    return {status: "saved"};
  }
  const until = c.input.until === undefined || c.input.until === null ? null : Number(c.input.until);
  if (until !== null && (!Number.isSafeInteger(until) || until * 1000 <= c.now.getTime())) throw bad("invalid-until");
  await ref.set({
    active: true, message, important: c.input.important === true, include_patients: c.input.includePatients === true,
    until, id: String(c.now.getTime()), updated_by: c.uid, updated_at: FieldValue.serverTimestamp(),
  });
  await platformAudit(c.db, c.uid, "announcement_published", {type: "setting", id: "announcement"}, {message});
  return {status: "saved"};
}

async function activity(c: OwnerContext) {
  let query = c.db.collection("platform_audit").orderBy("created_at", "desc").limit(50);
  if (c.input.before) {
    const before = new Date(String(c.input.before));
    if (Number.isNaN(before.getTime())) throw bad("invalid-date");
    query = query.startAfter(Timestamp.fromDate(before));
  }
  const snap = await query.get();
  return {
    items: snap.docs.map((d) => {
      const v = d.data();
      return {
        id: d.id, action: String(v.action ?? ""), target_type: String(v.target_type ?? ""), target_id: String(v.target_id ?? ""),
        target_name: String(v.target_name ?? ""), details: v.details ?? {}, at: iso(v.created_at),
      };
    }),
    more: snap.size === 50,
  };
}

/** Which plan a subscription earns from, per month. Yearly plans count a twelfth. */
export function monthlyPaise(subscription: DocumentData | undefined, nowMs = Date.now()): number {
  if (!subscription || !planInEffect(subscription, nowMs) || subscription.status === "completed") return 0;
  const amount = Number(subscription.amount_paise ?? 0);
  if (!Number.isFinite(amount)) return 0;
  return Math.round(subscription.interval === "yearly" ? amount / 12 : amount);
}

export const ownerActions: Record<string, (c: OwnerContext) => Promise<Record<string, unknown>>> = {
  clinicDetail, setClinicActive, trashClinic, restoreClinic, purgeClinic, keepDeletedClinic, eraseLeftovers,
  setPlanOverride, saveClinicNote, openAllData,
  savePlan, setEnforcePlans, accounts, setAccountSuspended, signOutAccount, deleteAccount, setAnnouncement, activity,
};

/** The settings keys that differ, for the activity log. */
export function changedKeys(before: DocumentData | undefined, after: DocumentData | undefined): string[] {
  const keys = new Set([...Object.keys(before ?? {}), ...Object.keys(after ?? {})]);
  return [...keys].filter((k) => !["updated_at", "updated_by"].includes(k) &&
    JSON.stringify(before?.[k]) !== JSON.stringify(after?.[k])).sort();
}

/** Settings pages write straight to Firestore, so their changes are logged here. Server writes log themselves. */
export const auditPlatformSettings = onDocumentWrittenWithAuthContext(
  {document: "platform_settings/{settingId}", region: "asia-south1"},
  async (event) => {
    if (event.authType === "service_account" || event.authType === "system") return;
    const keys = changedKeys(event.data?.before.data(), event.data?.after.data());
    if (keys.length === 0) return;
    await platformAudit(getFirestore(), event.authId ?? "", "settings_changed",
      {type: "setting", id: event.params.settingId}, {changed: keys});
  },
);
