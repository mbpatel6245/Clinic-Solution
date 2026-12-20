import {FieldValue, Timestamp, getFirestore, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {actorFor} from "./patient_portal.js";
import {hasPushDevice} from "./push.js";
import {isWhatsappOptOut} from "./whatsapp_consent.js";

/**
 * Figma 70 "Reminder review and delivery status": one appointment reminder
 * rule per clinic. It starts as a draft and only an administrator can turn
 * it on, after ticking the activation checklist. While active, a scheduled
 * job queues reminders into clinics/{id}/reminders for confirmed bookings
 * whose patient agreed to that channel; the existing dispatcher sends them.
 * Bookings without consent or a destination are recorded as skipped with a
 * reason, so staff can follow up. Reminder text never carries clinical data.
 *
 * "push" sends an app notification to the patient's signed-in Uvilo app.
 * With push_too, a rule on another channel also sends an app notification
 * to patients who turned them on, at no extra cost.
 */

export const RULE_HOURS = [2, 6, 24, 48] as const;
export const RULE_CHANNELS = ["sms", "whatsapp", "email", "push"] as const;
export const CHECKLIST = ["channel", "timing", "cost", "checks"] as const;
const ACTIVE_VISITS = ["booked", "confirmed", "scheduled"];
/** How often the planner runs; reminders are queued this far ahead. */
export const PLAN_STEP_MINUTES = 15;
/** Too close to the visit to be useful. */
const TOO_LATE_MINUTES = 30;

const ruleRef = (db: Firestore, clinicId: string) => db.doc(`clinics/${clinicId}/reminder_rules/appointment`);

const clinicId = (value: unknown): string => {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) throw new HttpsError("invalid-argument", "Invalid clinic");
  return value;
};

export function createReminderRuleHandler(db: Firestore, now: () => Date = () => new Date()) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const uid = request.auth.uid, input = request.data ?? {};
    const id = clinicId(input.clinicId);
    const action = String(input.action ?? "");
    const clinicRef = db.doc(`clinics/${id}`);
    return db.runTransaction(async (tx) => {
      const [user, clinic, rule] = await tx.getAll(db.doc(`users/${uid}`), clinicRef, ruleRef(db, id));
      const actor = actorFor(uid, user.data(), clinic.data(), id);
      if (!actor.admin) throw new HttpsError("permission-denied", "Only clinic administrators change reminder rules");
      const current = rule.data() ?? {status: "draft", version: 0};
      const version = Number(current.version ?? 0);
      if (input.version !== undefined && Number(input.version) !== version) {
        throw new HttpsError("aborted", "The rule changed. Reload it before saving");
      }
      const at = now();
      let next: Record<string, unknown>;
      if (action === "save" || action === "activate") {
        const hours = Number(input.hoursBefore);
        const channel = String(input.channel ?? "");
        if (!(RULE_HOURS as readonly number[]).includes(hours)) throw new HttpsError("invalid-argument", "Choose a supported reminder time");
        if (!(RULE_CHANNELS as readonly string[]).includes(channel)) throw new HttpsError("invalid-argument", "Choose a supported channel");
        const raw = (input.checklist ?? {}) as Record<string, unknown>;
        const checklist = Object.fromEntries(CHECKLIST.map((k) => [k, raw[k] === true]));
        if (action === "activate" && !CHECKLIST.every((k) => checklist[k])) {
          throw new HttpsError("failed-precondition", "Complete every activation check first");
        }
        next = {
          hours_before: hours, channel, checklist,
          push_too: channel !== "push" && input.pushToo === true,
          status: action === "activate" ? "active" : current.status === "active" ? "paused" : String(current.status ?? "draft"),
          ...(action === "activate" ? {activated_at: at, activated_by: uid} : {}),
        };
      } else if (action === "pause") {
        if (current.status !== "active") throw new HttpsError("failed-precondition", "The rule is not active");
        next = {status: "paused", paused_at: at, paused_by: uid};
      } else {
        throw new HttpsError("invalid-argument", "Unsupported action");
      }
      tx.set(ruleRef(db, id), {...next, clinic_id: id, version: version + 1, updated_by: uid, updated_at: at}, {merge: true});
      tx.set(clinicRef.collection("audit_logs").doc(), {
        action: `reminder_rule_${action}`, actor_id: uid, rule: next, created_at: FieldValue.serverTimestamp(),
      });
      return {status: next.status, version: version + 1};
    });
  };
}

/** The patient's agreement for this channel, from the booking or the portal. */
function consentFor(channel: string, visit: DocumentData, portal: DocumentData | undefined): boolean {
  if (portal && typeof portal[channel] === "boolean") return portal[channel] === true;
  // Turning notifications on in the app (the system permission prompt) is
  // the patient's agreement to app notifications.
  if (channel === "push") return true;
  return visit.notification_consent === true;
}

function destinationFor(channel: string, visit: DocumentData, portalUid = ""): string {
  if (channel === "push") return portalUid;
  if (channel === "email") {
    const email = String(visit.email ?? "").trim();
    return /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email) ? email : "";
  }
  const phone = String(visit.phone ?? "").replace(/[^\d+]/g, "");
  return phone.replace(/\D/g, "").length >= 10 ? phone : "";
}

export function reminderMessage(clinicName: string, start: Date, timezone: string, locale = "en-IN"): string {
  let when: string;
  try {
    when = new Intl.DateTimeFormat(locale, {timeZone: timezone, dateStyle: "medium", timeStyle: "short"}).format(start);
  } catch {
    when = start.toISOString();
  }
  // No diagnosis, prescription, lab value or doctor's notes, by design.
  return `Reminder from ${clinicName}: you have an appointment on ${when}. Sign in to Uvilo to see your visit details.`;
}

/**
 * Queues reminders for one clinic's active rule and cancels queued ones
 * whose visit was cancelled or moved. Safe to run repeatedly: reminder IDs
 * are derived from the visit and its start time.
 */
export async function planClinicReminders(db: Firestore, id: string, at: Date = new Date()) {
  const clinicRef = db.doc(`clinics/${id}`);
  const [clinicDoc, ruleDoc] = await Promise.all([clinicRef.get(), ruleRef(db, id).get()]);
  const clinic = clinicDoc.data(), rule = ruleDoc.data();
  const counts = {queued: 0, skipped: 0, cancelled: 0};
  if (!clinic || clinic.active === false || rule?.status !== "active") return counts;
  const hours = Number(rule.hours_before), channel = String(rule.channel);
  const reminders = clinicRef.collection("reminders");

  // Visits that changed since their reminder was queued.
  const queued = await reminders.where("source", "==", "rule").where("status", "==", "scheduled").get();
  for (const doc of queued.docs) {
    const r = doc.data();
    const visit = (await clinicRef.collection("appointments").doc(String(r.appointment_id)).get()).data();
    const start = visit?.scheduled_at?.toMillis?.();
    if (!visit || !ACTIVE_VISITS.includes(String(visit.status ?? "booked")) || start !== r.appointment_start?.toMillis?.()) {
      await doc.ref.update({status: "cancelled", skip_reason: "appointment_changed", updated_at: FieldValue.serverTimestamp()});
      counts.cancelled++;
    }
  }

  const from = at.getTime() + TOO_LATE_MINUTES * 60_000;
  const to = at.getTime() + (hours * 60 + PLAN_STEP_MINUTES) * 60_000;
  const visits = await clinicRef.collection("appointments")
    .where("scheduled_at", ">", Timestamp.fromMillis(from))
    .where("scheduled_at", "<=", Timestamp.fromMillis(to))
    .get();
  for (const doc of visits.docs) {
    const visit = doc.data();
    if (!ACTIVE_VISITS.includes(String(visit.status ?? "booked"))) continue;
    const start: Date = visit.scheduled_at.toDate();
    const ref = reminders.doc(`rule_${doc.id}_${start.getTime()}`);
    if ((await ref.get()).exists) continue;
    let portal: DocumentData | undefined;
    const patient = visit.patient_id ? (await clinicRef.collection("patients").doc(String(visit.patient_id)).get()).data() : undefined;
    const portalUid = String(patient?.user_id ?? "");
    if (portalUid) portal = (await clinicRef.collection("patient_consents").doc(portalUid).get()).data();
    const consent = consentFor(channel, visit, portal);
    let recipient = destinationFor(channel, visit, portalUid);
    if (channel === "push" && recipient && !(await hasPushDevice(db, recipient, at))) recipient = "";
    const optedOut = channel === "whatsapp" && !!recipient && await isWhatsappOptOut(db, recipient);
    const reason = !consent ? "consent_missing" : !recipient ? "destination_missing" : optedOut ? "opted_out" : "";
    const sendAt = Math.max(at.getTime(), start.getTime() - hours * 3_600_000);
    const message = reminderMessage(String(clinic.name ?? "your clinic"), start, String(clinic.timezone ?? "Asia/Kolkata"));
    const base = {
      source: "rule", type: "appointment", appointment_id: doc.id, appointment_start: Timestamp.fromDate(start),
      patient_id: String(visit.patient_id ?? ""), patient_name: String(visit.patient_name ?? "Patient").slice(0, 160),
      message, scheduled_at: Timestamp.fromMillis(sendAt),
      created_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp(),
    };
    const create = (target: typeof ref, data: Record<string, unknown>) => target.create({...base, ...data})
      .catch((e: {code?: number}) => {
        if (e?.code !== 6) throw e; // ALREADY_EXISTS: another run queued it.
      });
    await create(ref, {
      channel, recipient, consent,
      status: reason ? "skipped" : "scheduled",
      ...(reason ? {skip_reason: reason} : {}),
    });
    if (reason) counts.skipped++; else counts.queued++;
    // The extra app notification is only queued for patients who can get it.
    if (rule.push_too === true && channel !== "push" && portalUid && portal?.push !== false &&
        await hasPushDevice(db, portalUid, at)) {
      await create(reminders.doc(`${ref.id}_push`), {channel: "push", recipient: portalUid, consent: true, status: "scheduled"});
      counts.queued++;
    }
  }
  return counts;
}

export const reminderRuleCommand = onCall({region: "asia-south1"}, (request) =>
  createReminderRuleHandler(getFirestore())({auth: request.auth, data: request.data}));

export const queueAppointmentReminders = onSchedule(
  {schedule: `every ${PLAN_STEP_MINUTES} minutes`, timeZone: "Asia/Kolkata", region: "asia-south1", maxInstances: 1, timeoutSeconds: 300},
  async () => {
    const db = getFirestore();
    const rules = await db.collectionGroup("reminder_rules").where("status", "==", "active").get();
    for (const rule of rules.docs) {
      const id = rule.ref.parent.parent?.id;
      if (!id) continue;
      try {
        const counts = await planClinicReminders(db, id);
        logger.info("Appointment reminders planned", {clinicId: id, ...counts});
      } catch (error) {
        logger.error("Appointment reminder planning failed", {clinicId: id, error: String(error)});
      }
    }
  },
);
