import {createHash} from "node:crypto";
import {FieldValue, Timestamp, type DocumentData, type Firestore} from "firebase-admin/firestore";
import type {NotificationJob} from "./notification_provider.js";
import {hasPushDevice} from "./push.js";

/**
 * App notifications to a clinic's own team when a patient books online or
 * asks to change a visit. Only people who turned app notifications on get
 * them. The text never names the patient: it can show on a locked phone.
 */

const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]/g, "");
const DOCTORS = ["doctor", "physician"];
const FRONT_DESK = ["reception", "receptionist", "owner", "admin", "administrator", "clinicadmin", "branchmanager"];

function rolesIn(user: DocumentData, clinicId: string): string[] {
  const list = user.clinic_role_lists?.[clinicId];
  return (Array.isArray(list) ? list : [user.clinic_roles?.[clinicId] ?? user.role]).map(norm);
}

export function isPatient(user: DocumentData | undefined, clinicId: string): boolean {
  return !!user && rolesIn(user, clinicId).every((r) => r === "patient");
}

/** Reception and clinic admins for every visit; a doctor for their own
 * visits and for those without a doctor yet. */
export function getsStaffAlert(uid: string, user: DocumentData, clinicId: string, practitionerId: string): boolean {
  if (user.status !== "approved") return false;
  const roles = rolesIn(user, clinicId);
  return roles.some((r) => FRONT_DESK.includes(r)) ||
    (roles.some((r) => DOCTORS.includes(r)) && (!practitionerId || practitionerId === uid));
}

export function appointmentTime(at: unknown, timezone: unknown): string {
  const date = at instanceof Timestamp ? at.toDate() : new Date(0);
  try {
    return new Intl.DateTimeFormat("en-IN", {dateStyle: "medium", timeStyle: "short",
      timeZone: typeof timezone === "string" && timezone ? timezone : "Asia/Kolkata"}).format(date);
  } catch {
    return date.toISOString();
  }
}

/** Queues one alert per team member; a repeated event creates no second one. */
export async function enqueueStaffAlert(db: Firestore, alert: {
  eventId: string; event: `staff_${string}`; clinicId: string; clinicName: string; practitionerId: string; message: string;
}): Promise<void> {
  const users = await db.collection("users").where("clinic_ids", "array-contains", alert.clinicId).get();
  const team = users.docs.filter((u) => getsStaffAlert(u.id, u.data(), alert.clinicId, alert.practitionerId));
  await Promise.all(team.map(async (member) => {
    if (!(await hasPushDevice(db, member.id))) return;
    const job: NotificationJob = {event: alert.event, channel: "push", recipient: member.id, patientName: "",
      clinicName: alert.clinicName, message: alert.message, clinicId: alert.clinicId};
    const key = createHash("sha256").update(`${alert.eventId}_${member.id}`).digest("hex");
    try {
      await db.collection("notification_outbox").doc(`${key}_push`).create({
        job, status: "queued", attempts: 0, next_attempt_at: Timestamp.now(), created_at: FieldValue.serverTimestamp(),
      });
    } catch (error) {
      if ((error as {code?: number}).code !== 6) throw error;
    }
  }));
}
