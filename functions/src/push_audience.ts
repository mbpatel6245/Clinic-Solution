import {createHash} from "node:crypto";
import {FieldValue, Timestamp, type DocumentData, type Firestore} from "firebase-admin/firestore";
import type {NotificationJob} from "./notification_provider.js";
import {hasPushDevice} from "./push.js";

/**
 * Who gets an app notification, and the queue it goes through.
 *
 * Only people who turned app notifications on get one. Every text can show on
 * a locked phone, so it never holds a patient's name, a diagnosis, a medicine,
 * a result or the words of a message.
 */

const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]/g, "");
const DOCTORS = ["doctor", "physician"];
const RECEPTION = ["reception", "receptionist"];
const ADMINS = ["owner", "admin", "administrator", "clinicadmin", "branchmanager"];
const ACCOUNTS = ["accountant", "accounts"];

export interface Audience {
  admins?: boolean;
  reception?: boolean;
  accounts?: boolean;
  /** One doctor's uid, or "" for every doctor of the clinic. */
  doctors?: string;
  /** The whole team. */
  everyone?: boolean;
  /** The person who caused the event. */
  except?: string;
}

function rolesIn(user: DocumentData, clinicId: string): string[] {
  const list = user.clinic_role_lists?.[clinicId];
  return (Array.isArray(list) ? list : [user.clinic_roles?.[clinicId] ?? user.role]).map(norm);
}

export function isPatient(user: DocumentData | undefined, clinicId: string): boolean {
  return !!user && rolesIn(user, clinicId).every((r) => r === "patient");
}

export function inAudience(uid: string, user: DocumentData, clinicId: string, to: Audience): boolean {
  if (user.status !== "approved" || uid === to.except || isPatient(user, clinicId)) return false;
  const has = (names: string[]) => rolesIn(user, clinicId).some((r) => names.includes(r));
  return to.everyone === true || (to.admins === true && has(ADMINS)) || (to.reception === true && has(RECEPTION)) ||
    (to.accounts === true && has(ACCOUNTS)) || (to.doctors !== undefined && has(DOCTORS) && (!to.doctors || to.doctors === uid));
}

/** The team is read with the clinic's patient accounts, so it is kept for a
 * short while instead of being read again for every message. */
const TEAM_MS = 2 * 60_000;
const teams = new Map<string, {until: number; team: Array<{id: string; data: DocumentData}>}>();
export const forgetTeams = () => teams.clear();

async function teamOf(db: Firestore, clinicId: string) {
  const known = teams.get(clinicId);
  if (known && known.until > Date.now()) return known.team;
  const users = await db.collection("users").where("clinic_ids", "array-contains", clinicId).get();
  const team = users.docs.map((d) => ({id: d.id, data: d.data()})).filter((u) => !isPatient(u.data, clinicId));
  teams.set(clinicId, {until: Date.now() + TEAM_MS, team});
  return team;
}

export interface PushNote {
  /** Names this notification once and for all: a repeated event with the same
   * key never sends a second one. */
  key: string;
  event: string;
  /** The title. */
  clinicName: string;
  message: string;
  clinicId: string;
  /** The page of the app that opens: an AppFeature name. */
  open?: string;
}

/** Queues one notification for one person who turned notifications on. */
export async function enqueuePush(db: Firestore, uid: string, note: PushNote): Promise<boolean> {
  if (!uid || !(await hasPushDevice(db, uid))) return false;
  const job: NotificationJob = {event: note.event, channel: "push", recipient: uid, patientName: "",
    clinicName: note.clinicName, message: note.message, clinicId: note.clinicId, ...(note.open ? {open: note.open} : {})};
  const key = createHash("sha256").update(`${note.key}_${uid}`).digest("hex");
  try {
    await db.collection("notification_outbox").doc(`${key}_push`).create({
      job, status: "queued", attempts: 0, next_attempt_at: Timestamp.now(), created_at: FieldValue.serverTimestamp(),
    });
    return true;
  } catch (error) {
    if ((error as {code?: number}).code !== 6) throw error;
    return false;
  }
}

export async function pushToTeam(db: Firestore, to: Audience, note: PushNote & {event: `staff_${string}`}): Promise<void> {
  const team = (await teamOf(db, note.clinicId)).filter((m) => inAudience(m.id, m.data, note.clinicId, to));
  await Promise.all(team.map((member) => enqueuePush(db, member.id, note)));
}

/** Turning app notifications on is the patient's agreement to them, unless
 * they said no to this clinic under Profile and consent. */
export async function pushToPatient(db: Firestore, uid: string, note: PushNote): Promise<void> {
  if (!uid || await saidNoToPush(db, note.clinicId, uid)) return;
  await enqueuePush(db, uid, note);
}

export async function saidNoToPush(db: Firestore, clinicId: string, uid: string): Promise<boolean> {
  return (await db.doc(`clinics/${clinicId}/patient_consents/${uid}`).get()).data()?.push === false;
}

const str = (value: unknown) => typeof value === "string" ? value.trim() : "";

/** The signed-in account of a visit's patient, or "" when there is none. */
export async function visitPatientUid(db: Firestore, clinicId: string, visit: DocumentData): Promise<string> {
  if (str(visit.patient_user_id)) return str(visit.patient_user_id);
  if (str(visit.patient_id)) {
    const patient = (await db.doc(`clinics/${clinicId}/patients/${str(visit.patient_id)}`).get()).data();
    if (str(patient?.user_id)) return str(patient?.user_id);
  }
  // The portal books under the account itself; other ids have no devices.
  return await bookedByPatient(db, clinicId, visit) ? str(visit.created_by) : str(visit.patient_id);
}

export async function bookedByPatient(db: Firestore, clinicId: string, visit: DocumentData): Promise<boolean> {
  const creator = str(visit.created_by);
  return !!creator && isPatient((await db.doc(`users/${creator}`).get()).data(), clinicId);
}

function format(at: unknown, timezone: unknown, options: Intl.DateTimeFormatOptions): string {
  const date = at instanceof Timestamp ? at.toDate() : new Date(0);
  try {
    return new Intl.DateTimeFormat("en-IN", {...options,
      timeZone: typeof timezone === "string" && timezone ? timezone : "Asia/Kolkata"}).format(date);
  } catch {
    return date.toISOString();
  }
}
export const appointmentTime = (at: unknown, timezone: unknown) => format(at, timezone, {dateStyle: "medium", timeStyle: "short"});
export const clockTime = (at: unknown, timezone: unknown) => format(at, timezone, {timeStyle: "short"});
