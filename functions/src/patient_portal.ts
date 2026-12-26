import {createHash} from "node:crypto";
import {FieldValue, Timestamp, getFirestore, type DocumentData, type DocumentReference, type Firestore, type Transaction} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {doctorTitle} from "./doctor_title.js";
import {onlineTimeTaken} from "./online_times.js";
import {localParts, overlaps} from "./operational_scheduling.js";

/**
 * Server-only writer for the patient portal: patient/clinic messages, visit
 * change requests, record corrections and consent. Clients can read these
 * collections under firestore.rules but never write them directly, so every
 * change is validated, rate limited, audited and idempotent per operation ID.
 */

const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]/g, "");
const ADMIN = ["platformowner", "superadmin", "owner", "admin", "administrator", "clinicadmin", "branchmanager"];
const CLINICAL = ["doctor", "physician", "vaccinator", "nurse"];
const RECEPTION = ["reception", "receptionist"];
export const TOPICS = ["appointment", "billing", "clinical", "general"] as const;
export const CONTACT_FIELDS = ["phone", "email", "address", "first_name", "last_name", "date_of_birth", "gender"] as const;
export const CONSENTS = ["sms", "whatsapp", "email", "share_records"] as const;
export const MESSAGE_LIMIT_PER_HOUR = 30;
const KINDS = ["checkTime", "sendMessage", "markRead", "requestChange", "withdrawRequest", "reviewRequest", "respondOffer", "requestCorrection", "requestDataCopy", "requestBillingReview", "updateConsent", "routeToClinician"];
export const BILLING_REVIEW_TYPES = ["refund", "correction", "question"] as const;

type Actor = {uid: string; name: string; patient: boolean; admin: boolean; clinical: boolean; reception: boolean; accounts: boolean};

const id = (value: unknown, label = "identifier"): string => {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) {
    throw new HttpsError("invalid-argument", `Invalid ${label}`);
  }
  return value;
};
const text = (value: unknown, min: number, max: number, label: string): string => {
  const v = typeof value === "string" ? value.trim() : "";
  if (v.length < min || v.length > max) throw new HttpsError("invalid-argument", `${label} must be ${min}-${max} characters`);
  return v;
};
export const roles = (user: DocumentData, clinicId: string): string[] =>
  (user.clinic_role_lists?.[clinicId] ?? [user.clinic_roles?.[clinicId] ?? user.role]).map(norm);
const displayName = (user: DocumentData) =>
  String(user.display_name ?? user.name ?? [user.first_name, user.last_name].filter(Boolean).join(" ") ?? "").slice(0, 160);

export function actorFor(uid: string, user: DocumentData | undefined, clinic: DocumentData | undefined, clinicId: string): Actor {
  if (!user || !clinic || clinic.active === false) throw new HttpsError("permission-denied", "Clinic access is unavailable");
  const owner = ["platformowner", "superadmin", "owner"].includes(norm(user.role));
  const ids: string[] = user.clinic_ids ?? [];
  const member = ids.includes(clinicId) || (clinicId === "default-clinic" && ids.length === 0);
  if (!owner && (user.status ?? "approved") !== "approved") throw new HttpsError("permission-denied", "Account is not approved");
  if (!owner && !member) throw new HttpsError("permission-denied", "Clinic access is unavailable");
  const r = roles(user, clinicId);
  const patient = norm(user.role) === "patient";
  const doctor = !patient && r.some((v) => ["doctor", "physician"].includes(v));
  return {
    uid, name: doctor ? doctorTitle(displayName(user)).slice(0, 160) : displayName(user), patient,
    admin: owner || (!patient && r.some((v) => ADMIN.includes(v))),
    clinical: !patient && r.some((v) => CLINICAL.includes(v)),
    reception: !patient && r.some((v) => RECEPTION.includes(v)),
    accounts: !patient && r.some((v) => ["accountant", "accounts"].includes(v)),
  };
}

/**
 * Moves a booked visit to [start] inside the transaction, after checking that
 * it is still in the future, inside clinic hours and free for its clinician.
 * All reads happen before the writes, as Firestore transactions require.
 */
async function moveVisit(
  tx: Transaction, clinicRef: DocumentReference, clinic: DocumentData,
  appointmentRef: DocumentReference, appointment: DocumentData, start: Date, at: Date,
): Promise<void> {
  if (start <= at) throw new HttpsError("failed-precondition", "The requested time has passed");
  const duration = Number(appointment.duration_minutes ?? 15);
  const zone = String(clinic.timezone ?? "Asia/Kolkata"), local = localParts(start, zone);
  if (!((clinic.working_days ?? [1, 2, 3, 4, 5, 6]) as number[]).includes(local.weekday)) {
    throw new HttpsError("failed-precondition", "Clinic is closed on that day");
  }
  const minutes = (v: unknown, d: string) => {
    const [h, m] = String(v ?? d).split(":").map(Number); return h * 60 + m;
  };
  if (local.minute < minutes(clinic.opening_time, "09:00") || local.minute + duration > minutes(clinic.closing_time, "18:00")) {
    throw new HttpsError("failed-precondition", "The visit must fit clinic hours");
  }
  // Serialize with operational bookings on the same day.
  const guardRef = clinicRef.collection("operational_day_guards").doc(local.day);
  const guard = await tx.get(guardRef);
  const nearby = await tx.get(clinicRef.collection("appointments")
    .where("scheduled_at", ">=", Timestamp.fromMillis(start.getTime() - 36 * 3600000))
    .where("scheduled_at", "<=", Timestamp.fromMillis(start.getTime() + 36 * 3600000)));
  const practitioner = appointment.practitioner_id;
  const clash = nearby.docs.some((doc) => {
    const a = doc.data();
    if (doc.id === appointmentRef.id || ["cancelled", "no_show", "completed"].includes(a.status)) return false;
    if (practitioner && a.practitioner_id && a.practitioner_id !== practitioner) return false;
    if (!practitioner && clinic.operational_v2 === false) return false;
    const s = a.scheduled_at.toMillis();
    return overlaps(start.getTime(), start.getTime() + duration * 60000, s, s + Number(a.duration_minutes ?? 15) * 60000);
  });
  if (clash) throw new HttpsError("already-exists", "That time is no longer free");
  tx.update(appointmentRef, {scheduled_at: Timestamp.fromDate(start), rescheduled_from: appointment.scheduled_at, updated_at: FieldValue.serverTimestamp()});
  tx.set(guardRef, {revision: Number(guard.data()?.revision ?? 0) + 1, updated_at: FieldValue.serverTimestamp()});
}

const staff = (a: Actor) => a.admin || a.clinical || a.reception;
/** Who may decide a request, by its scope. */
const mayReview = (a: Actor, scope: string) =>
  scope === "clinical" ? a.admin || a.clinical :
  scope === "admin" ? a.admin :
  scope === "billing" ? a.admin || a.accounts :
  staff(a);
/** Reception handles logistics only; clinical content stays with clinicians. */
const canSeeTopic = (a: Actor, topic: string) => a.patient || a.admin || a.clinical || topic !== "clinical";

export function createPatientPortalHandler(db: Firestore, now: () => Date = () => new Date()) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const uid = request.auth.uid, input = request.data ?? {};
    const clinicId = id(input.clinicId, "clinic"), operationId = id(input.operationId, "operation");
    const kind = String(input.kind);
    if (!KINDS.includes(kind)) throw new HttpsError("invalid-argument", "Unsupported operation");
    const digest = createHash("sha256").update(JSON.stringify(Object.keys(input).sort()
      .filter((k) => k !== "clinicId" && k !== "operationId").map((k) => [k, input[k]]))).digest("hex");
    const clinicRef = db.doc(`clinics/${clinicId}`), actorRef = db.doc(`users/${uid}`);
    const receiptRef = clinicRef.collection("portal_receipts").doc(`${uid}_${operationId}`);

    return db.runTransaction(async (tx) => {
      const [actorDoc, clinicDoc, receipt] = await tx.getAll(actorRef, clinicRef, receiptRef);
      const actor = actorFor(uid, actorDoc.data(), clinicDoc.data(), clinicId);
      // Accounts staff only decide billing reviews; the rest of the portal is not theirs.
      const accountsOnly = !actor.patient && !staff(actor) && actor.accounts;
      if (!actor.patient && !staff(actor) && !(accountsOnly && kind === "reviewRequest")) {
        throw new HttpsError("permission-denied", "Patient portal access is unavailable");
      }
      if (kind === "checkTime") {
        // Asked just before a signed-in patient sends a request. Changes nothing.
        const start = new Date(String(input.start)).getTime();
        if (!Number.isFinite(start)) throw new HttpsError("invalid-argument", "Choose a time");
        return {status: await onlineTimeTaken(tx, db, clinicId, start) ? "taken" : "free"};
      }
      if (receipt.exists) {
        if (receipt.data()?.digest !== digest) throw new HttpsError("already-exists", "Operation ID was used with different details");
        return receipt.data()!.result as Record<string, unknown>;
      }
      const clinic = clinicDoc.data()!;
      const at = now();
      const audit = (action: string, extra: Record<string, unknown>) =>
        tx.set(clinicRef.collection("audit_logs").doc(`portal_${uid}_${operationId}`),
          {action, actor_id: uid, operation_id: operationId, ...extra, created_at: FieldValue.serverTimestamp()});
      let result: Record<string, unknown>;

      if (kind === "sendMessage" || kind === "markRead") {
        const patientId = actor.patient ? uid : id(input.patientId, "patient");
        const conversationRef = clinicRef.collection("patient_conversations").doc(patientId);
        const conversation = (await tx.get(conversationRef)).data();
        if (kind === "markRead") {
          if (!conversation) throw new HttpsError("not-found", "Conversation not found");
          tx.update(conversationRef, actor.patient ?
            {patient_read_at: FieldValue.serverTimestamp(), unread_for_patient: 0} :
            {staff_read_at: FieldValue.serverTimestamp(), unread_for_staff: 0});
          result = {status: "read"};
        } else {
          const topic = String(input.topic ?? "general");
          if (!(TOPICS as readonly string[]).includes(topic)) throw new HttpsError("invalid-argument", "Choose a message topic");
          if (!canSeeTopic(actor, topic)) throw new HttpsError("permission-denied", "Clinical replies are for clinicians");
          const body = text(input.text, 1, 2000, "Message");
          if (!actor.patient && !conversation) throw new HttpsError("failed-precondition", "The patient has not started a conversation");
          const hour = Math.floor(at.getTime() / 3600000);
          const window = conversation?.rate_hour === hour ? Number(conversation?.rate_count ?? 0) : 0;
          if (actor.patient && window >= MESSAGE_LIMIT_PER_HOUR) throw new HttpsError("resource-exhausted", "Too many messages. Try again later");
          const messageRef = conversationRef.collection("messages").doc(operationId);
          if ((await tx.get(messageRef)).exists) throw new HttpsError("already-exists", "Message ID is already in use");
          tx.set(messageRef, {
            text: body, topic, sender_role: actor.patient ? "patient" : "staff", sender_id: uid,
            sender_name: actor.name, sent_at: FieldValue.serverTimestamp(), status: "stored",
          });
          tx.set(conversationRef, {
            patient_id: patientId,
            ...(actor.patient ? {patient_name: actor.name} : {}),
            last_message_at: FieldValue.serverTimestamp(),
            last_sender_role: actor.patient ? "patient" : "staff",
            has_clinical: topic === "clinical" || conversation?.has_clinical === true,
            has_logistics: topic !== "clinical" || conversation?.has_logistics === true,
            unread_for_staff: actor.patient ? Number(conversation?.unread_for_staff ?? 0) + 1 : 0,
            unread_for_patient: actor.patient ? 0 : Number(conversation?.unread_for_patient ?? 0) + 1,
            ...(actor.patient ? {rate_hour: hour, rate_count: window + 1} : {}),
          }, {merge: true});
          result = {status: "stored", messageId: operationId};
        }
      } else if (kind === "routeToClinician") {
        // Figma 61: front-desk staff hand a clinical question in a logistics
        // thread to the clinicians. Staff never answer it, and once routed
        // the rules hide the message from reception.
        if (actor.patient || !staff(actor)) throw new HttpsError("permission-denied", "Only clinic staff route messages");
        const patientId = id(input.patientId, "patient"), messageId = id(input.messageId, "message");
        const note = text(input.note, 3, 500, "Hand-off note");
        const conversationRef = clinicRef.collection("patient_conversations").doc(patientId);
        const messageRef = conversationRef.collection("messages").doc(messageId);
        const message = (await tx.get(messageRef)).data();
        if (!message || message.sender_role !== "patient") throw new HttpsError("not-found", "Message not found");
        if (message.topic === "clinical") throw new HttpsError("failed-precondition", "This message is already with the clinicians");
        // The doctor of the patient's next visit, when there is one.
        const visits = await Promise.all(["patient_user_id", "patient_id", "created_by"].map((field) =>
          tx.get(clinicRef.collection("appointments").where(field, "==", patientId).limit(50))));
        const next = visits.flatMap((q) => q.docs.map((d) => d.data()))
          .filter((a) => a.scheduled_at instanceof Timestamp && a.scheduled_at.toDate() >= at &&
            ["booked", "pending", "confirmed"].includes(a.status) && a.practitioner_id)
          .sort((a, b) => a.scheduled_at.toMillis() - b.scheduled_at.toMillis())[0];
        const clinician = next ? {assigned_clinician_id: String(next.practitioner_id),
          assigned_clinician_name: String(next.practitioner_name ?? "")} : {};
        tx.update(messageRef, {
          topic: "clinical", original_topic: message.topic, handoff_note: note,
          routed_by: uid, routed_by_name: actor.name, routed_at: FieldValue.serverTimestamp(), ...clinician,
        });
        tx.set(conversationRef, {has_clinical: true, needs_clinical_reply: true, ...clinician}, {merge: true});
        audit("portal_message_routed", {patient_id: patientId, message_id: messageId, assigned: !!next});
        result = {status: "routed", assignedClinicianName: next ? clinician.assigned_clinician_name || null : null,
          nextVisitAt: next ? next.scheduled_at.toDate().toISOString() : null};
      } else if (kind === "requestChange") {
        if (!actor.patient) throw new HttpsError("permission-denied", "Only patients request visit changes");
        const appointmentId = id(input.appointmentId, "appointment");
        const change = String(input.change);
        if (!["reschedule", "cancel"].includes(change)) throw new HttpsError("invalid-argument", "Choose reschedule or cancel");
        const reason = text(input.reason, 3, 500, "Reason");
        const appointmentRef = clinicRef.collection("appointments").doc(appointmentId);
        const appointment = (await tx.get(appointmentRef)).data();
        if (!appointment || (appointment.created_by !== uid && appointment.patient_id !== uid && appointment.patient_user_id !== uid)) {
          throw new HttpsError("not-found", "Appointment not found");
        }
        if (!["booked", "pending", "confirmed"].includes(appointment.status) || appointment.arrival_at ||
          appointment.scheduled_at.toDate() <= at) throw new HttpsError("failed-precondition", "This visit can no longer be changed online");
        const pending = await tx.get(clinicRef.collection("patient_requests")
          .where("appointment_id", "==", appointmentId).where("status", "==", "pending").limit(1));
        if (!pending.empty) throw new HttpsError("already-exists", "A request for this visit is already pending");
        let proposed: Timestamp | null = null;
        if (change === "reschedule") {
          const start = new Date(String(input.start));
          if (!Number.isFinite(start.getTime()) || start <= at || start.getTime() > at.getTime() + 366 * 86400000 ||
            start.getUTCSeconds() !== 0 || start.getUTCMinutes() % 5 !== 0) {
            throw new HttpsError("invalid-argument", "Choose a future time on a five-minute mark");
          }
          proposed = Timestamp.fromDate(start);
        }
        tx.set(clinicRef.collection("patient_requests").doc(operationId), {
          kind: change, scope: "logistics", patient_id: uid, patient_name: actor.name, appointment_id: appointmentId,
          original_start: appointment.scheduled_at, proposed_start: proposed, reason, status: "pending",
          created_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp(),
        });
        audit("portal_change_requested", {appointment_id: appointmentId, change});
        result = {status: "pending", requestId: operationId};
      } else if (kind === "requestCorrection") {
        if (!actor.patient) throw new HttpsError("permission-denied", "Only patients request corrections");
        const field = String(input.field);
        const contact = (CONTACT_FIELDS as readonly string[]).includes(field);
        if (!contact && field !== "clinical_record") throw new HttpsError("invalid-argument", "Choose what needs correcting");
        const proposedValue = text(input.proposedValue, 1, 1000, "Correction");
        const reason = text(input.reason ?? "", 0, 500, "Reason");
        const recordRef = typeof input.recordId === "string" ? id(input.recordId, "record") : null;
        tx.set(clinicRef.collection("patient_requests").doc(operationId), {
          kind: "correction", scope: contact ? "logistics" : "clinical", patient_id: uid, patient_name: actor.name,
          field, record_id: recordRef, proposed_value: proposedValue, reason, status: "pending",
          created_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp(),
        });
        audit("portal_correction_requested", {field});
        result = {status: "pending", requestId: operationId};
      } else if (kind === "requestDataCopy") {
        // Figma 64: a copy of the patient's own records. Clinic admin checks
        // identity and scope; nothing is exported by the request itself.
        if (!actor.patient) throw new HttpsError("permission-denied", "Only patients request their records");
        const scope = text(input.scope, 5, 500, "What you need");
        const open = await tx.get(clinicRef.collection("patient_requests")
          .where("patient_id", "==", uid).where("kind", "==", "data_copy").where("status", "==", "pending").limit(1));
        if (!open.empty) throw new HttpsError("already-exists", "A records request is already pending");
        tx.set(clinicRef.collection("patient_requests").doc(operationId), {
          kind: "data_copy", scope: "admin", patient_id: uid, patient_name: actor.name,
          proposed_value: scope, reason: text(input.reason ?? "", 0, 500, "Reason"), status: "pending",
          created_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp(),
        });
        audit("portal_data_copy_requested", {});
        result = {status: "pending", requestId: operationId};
      } else if (kind === "requestBillingReview") {
        // Figma 66/67: a question, correction or refund enquiry about one of the
        // patient's own invoices. No money moves and the invoice is not edited.
        if (!actor.patient) throw new HttpsError("permission-denied", "Only patients ask about their bills");
        const invoiceId = id(input.invoiceId, "invoice");
        const type = String(input.type);
        if (!(BILLING_REVIEW_TYPES as readonly string[]).includes(type)) throw new HttpsError("invalid-argument", "Choose what you need");
        const reason = text(input.reason, 5, 500, "Reason");
        const invoice = (await tx.get(clinicRef.collection("invoices").doc(invoiceId))).data();
        if (!invoice || invoice.patient_id !== uid) throw new HttpsError("not-found", "Invoice not found");
        const open = await tx.get(clinicRef.collection("patient_requests")
          .where("invoice_id", "==", invoiceId).where("status", "==", "pending").limit(1));
        if (!open.empty) throw new HttpsError("already-exists", "A request for this bill is already pending");
        const lines = Array.isArray(invoice.lines) ? invoice.lines as Array<Record<string, unknown>> : [];
        const total = lines.reduce((sum, line) => sum + (Number(line.amount) || 0), 0);
        tx.set(clinicRef.collection("patient_requests").doc(operationId), {
          kind: "billing_review", scope: "billing", patient_id: uid, patient_name: actor.name,
          invoice_id: invoiceId, field: type, reason, status: "pending",
          invoice_total: total, invoice_paid: Number(invoice.amount_paid) || 0,
          created_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp(),
        });
        audit("portal_billing_review_requested", {invoice_id: invoiceId, type});
        result = {status: "pending", requestId: operationId};
      } else if (kind === "withdrawRequest" || kind === "reviewRequest" || kind === "respondOffer") {
        const requestRef = clinicRef.collection("patient_requests").doc(id(input.requestId, "request"));
        const item = (await tx.get(requestRef)).data();
        if (!item) throw new HttpsError("not-found", "Request not found");
        // A clinic offer waits on the patient; only they answer or withdraw it.
        const open = kind === "respondOffer" ? item.status === "offered" :
          kind === "withdrawRequest" ? ["pending", "offered"].includes(item.status) : item.status === "pending";
        if (!open) throw new HttpsError("failed-precondition", "This request was already handled");
        if (kind === "respondOffer") {
          if (!actor.patient || item.patient_id !== uid) throw new HttpsError("not-found", "Request not found");
          const accept = input.accept === true;
          const answered = {responded_at: FieldValue.serverTimestamp(), updated_at: FieldValue.serverTimestamp()};
          if (!accept) {
            tx.update(requestRef, {status: "offer_declined", ...answered});
            audit("portal_offer_declined", {request_id: requestRef.id});
            result = {status: "offer_declined"};
          } else {
            const appointmentRef = clinicRef.collection("appointments").doc(item.appointment_id);
            const appointment = (await tx.get(appointmentRef)).data();
            if (!appointment || !["booked", "pending", "confirmed"].includes(appointment.status) || appointment.arrival_at ||
              appointment.scheduled_at.toMillis() !== item.original_start.toMillis()) {
              throw new HttpsError("failed-precondition", "The visit changed since the offer. Message the clinic");
            }
            // Rechecked now: the offered slot may have been taken since.
            await moveVisit(tx, clinicRef, clinic, appointmentRef, appointment, item.offered_start.toDate(), at);
            tx.update(requestRef, {status: "approved", ...answered});
            audit("portal_offer_accepted", {request_id: requestRef.id, appointment_id: item.appointment_id});
            result = {status: "approved"};
          }
        } else if (kind === "withdrawRequest") {
          if (!actor.patient || item.patient_id !== uid) throw new HttpsError("not-found", "Request not found");
          tx.update(requestRef, {status: "withdrawn", updated_at: FieldValue.serverTimestamp()});
          audit("portal_request_withdrawn", {request_id: requestRef.id});
          result = {status: "withdrawn"};
        } else {
          if (actor.patient || !mayReview(actor, item.scope)) {
            throw new HttpsError("permission-denied", "You cannot review this request");
          }
          const decision = String(input.decision);
          if (!["approve", "decline", "offer"].includes(decision)) throw new HttpsError("invalid-argument", "Approve, offer or decline");
          // Records and billing answers always explain the outcome to the patient.
          const explained = item.kind === "data_copy" || item.kind === "billing_review";
          const note = text(input.note ?? "", decision === "approve" && !explained ? 0 : 3, 500, "Note");
          const reviewed = {reviewed_by: uid, reviewed_at: FieldValue.serverTimestamp(), review_note: note, updated_at: FieldValue.serverTimestamp()};
          if (decision === "offer") {
            // Figma 58: offer another time. The booking stays as it is until
            // the patient accepts and the slot is checked again (59).
            if (item.kind !== "reschedule") throw new HttpsError("invalid-argument", "Only reschedule requests take an offer");
            const start = new Date(String(input.start));
            if (!Number.isFinite(start.getTime()) || start <= at || start.getTime() > at.getTime() + 366 * 86400000 ||
              start.getUTCSeconds() !== 0 || start.getUTCMinutes() % 5 !== 0) {
              throw new HttpsError("invalid-argument", "Choose a future time on a five-minute mark");
            }
            tx.update(requestRef, {status: "offered", offered_start: Timestamp.fromDate(start), ...reviewed});
          } else if (decision === "decline") {
            tx.update(requestRef, {status: "declined", ...reviewed});
          } else if (item.kind === "data_copy") {
            tx.update(requestRef, {status: "approved", ...reviewed});
          } else if (item.kind === "billing_review") {
            // Approval is a decision only: the refund or correction is made
            // through billing and recorded on the invoice separately.
            const raw = input.amount;
            const amount = raw === undefined || raw === null || raw === "" ? 0 : Number(raw);
            if (!Number.isFinite(amount) || amount < 0 || amount > Number(item.invoice_paid ?? 0)) {
              throw new HttpsError("invalid-argument", "The amount cannot exceed what was paid");
            }
            tx.update(requestRef, {status: "approved", approved_amount: Math.round(amount * 100) / 100, ...reviewed});
          } else if (item.kind === "cancel" || item.kind === "reschedule") {
            const appointmentRef = clinicRef.collection("appointments").doc(item.appointment_id);
            const appointment = (await tx.get(appointmentRef)).data();
            if (!appointment || !["booked", "pending", "confirmed"].includes(appointment.status) || appointment.arrival_at) {
              throw new HttpsError("failed-precondition", "The visit changed since the request. Decline it and reply to the patient");
            }
            if (appointment.scheduled_at.toMillis() !== item.original_start.toMillis()) {
              throw new HttpsError("failed-precondition", "The visit time changed since the request");
            }
            if (item.kind === "cancel") {
              tx.update(appointmentRef, {status: "cancelled", cancelled_reason: item.reason, updated_at: FieldValue.serverTimestamp()});
            } else {
              await moveVisit(tx, clinicRef, clinic, appointmentRef, appointment, item.proposed_start.toDate(), at);
            }
            tx.update(requestRef, {status: "approved", ...reviewed});
          } else {
            // Contact corrections apply to the clinic's patient record; clinical
            // corrections are acknowledged and amended by the clinician in the chart.
            if (item.scope === "logistics") {
              const patients = await tx.get(clinicRef.collection("patients").where("user_id", "==", item.patient_id).limit(1));
              const own = clinicRef.collection("patients").doc(item.patient_id);
              const ref = patients.empty ? own : patients.docs[0].ref;
              const current = patients.empty ? (await tx.get(own)).data() : patients.docs[0].data();
              if (!current) throw new HttpsError("failed-precondition", "Register the patient before applying corrections");
              tx.update(ref, {[item.field]: item.proposed_value, updated_at: FieldValue.serverTimestamp()});
              audit("portal_correction_applied", {request_id: requestRef.id, field: item.field, before: current[item.field] ?? null});
            }
            tx.update(requestRef, {status: "approved", ...reviewed});
          }
          if (!(item.kind === "correction" && item.scope === "logistics" && decision === "approve")) {
            audit(`portal_request_${decision === "offer" ? "offered" : `${decision}d`}`, {request_id: requestRef.id, kind: item.kind});
          }
          result = {status: decision === "approve" ? "approved" : decision === "offer" ? "offered" : "declined"};
        }
      } else {
        if (!actor.patient) throw new HttpsError("permission-denied", "Only patients change their consent");
        const raw = input.consents;
        if (!raw || typeof raw !== "object") throw new HttpsError("invalid-argument", "Consent choices are required");
        const consents: Record<string, boolean> = {};
        for (const key of CONSENTS) {
          const v = (raw as Record<string, unknown>)[key];
          if (typeof v !== "boolean") throw new HttpsError("invalid-argument", "Every consent needs a yes or no");
          consents[key] = v;
        }
        // App notifications: optional, so older apps that do not send it keep working.
        const push = (raw as Record<string, unknown>).push;
        if (push !== undefined && typeof push !== "boolean") throw new HttpsError("invalid-argument", "Every consent needs a yes or no");
        if (typeof push === "boolean") consents.push = push;
        if (Object.keys(raw).some((k) => !([...CONSENTS, "push"] as readonly string[]).includes(k))) throw new HttpsError("invalid-argument", "Unknown consent");
        tx.set(clinicRef.collection("patient_consents").doc(uid), {
          patient_id: uid, ...consents, updated_at: FieldValue.serverTimestamp(),
        });
        audit("portal_consent_updated", {consents});
        result = {status: "saved"};
      }
      tx.set(receiptRef, {digest, result, actor_id: uid, created_at: FieldValue.serverTimestamp()});
      return result;
    });
  };
}

export const patientPortalCommand = onCall({region: "asia-south1"}, (request) =>
  createPatientPortalHandler(getFirestore())({auth: request.auth, data: request.data}));
