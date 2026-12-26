import {Timestamp, getFirestore, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {onDocumentCreated, onDocumentUpdated, onDocumentWritten} from "firebase-functions/v2/firestore";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {
  appointmentTime, clockTime, enqueuePush, pushToPatient, pushToTeam, visitPatientUid, type Audience, type PushNote,
} from "./push_audience.js";

/**
 * App notifications for everything that is not an email or SMS event:
 * reminders just before a visit, documents the clinic shares, messages,
 * requests and online payments. See push_audience.ts for who gets them and
 * docs/notifications/whatsapp-and-push.md for the full list.
 */

const str = (v: unknown, fallback = "") => typeof v === "string" && v.trim() ? v.trim() : fallback;
const MINUTE = 60_000;
const OPEN_VISITS = ["booked", "pending", "confirmed"];
/** Several messages in a row make one notification. */
const MESSAGE_WINDOW = 2 * MINUTE;
const window = (now: Date, size: number) => Math.floor(now.getTime() / size);

/** What a request waits for, by its scope (see mayReview in patient_portal.ts). */
const reviewers = (scope: string): {to: Audience; open: string} =>
  scope === "clinical" ? {to: {admins: true, doctors: ""}, open: "patientInbox"} :
  scope === "admin" ? {to: {admins: true}, open: "patientInbox"} :
  scope === "billing" ? {to: {admins: true, accounts: true}, open: "billing"} :
  {to: {admins: true, reception: true}, open: "patientInbox"};

type Change = {clinicId: string; id: string; before?: DocumentData; after?: DocumentData; eventId: string};

export function createPushEvents(db: Firestore, now: () => Date = () => new Date()) {
  const clinicOf = async (clinicId: string) => (await db.doc(`clinics/${clinicId}`).get()).data();
  const note = (clinicId: string, clinic: DocumentData | undefined, key: string, message: string, open?: string): Omit<PushNote, "event"> =>
    ({key, message, clinicId, clinicName: str(clinic?.name, "Clinic"), ...(open ? {open} : {})});

  return {
    /** Runs every 5 minutes. Each reminder has a 10 minute window and its own
     * key, so a late or repeated run neither loses nor doubles one. */
    async visitReminders() {
      const at = now().getTime();
      const clinics = new Map<string, Promise<DocumentData | undefined>>();
      const between = async (from: number, to: number) => (await db.collectionGroup("appointments")
        .where("scheduled_at", ">", Timestamp.fromMillis(at + from * MINUTE))
        .where("scheduled_at", "<=", Timestamp.fromMillis(at + to * MINUTE)).get()).docs;
      const [hour, quarter, started] = await Promise.all([between(50, 60), between(5, 15), between(-15, -5)]);
      let queued = 0;
      const each = async (docs: typeof hour, stage: string,
        text: (v: DocumentData, time: string) => {patient?: string; doctor?: string}) => {
        for (const doc of docs) {
          const v = doc.data(), clinicId = doc.ref.parent.parent?.id;
          if (!clinicId || !OPEN_VISITS.includes(str(v.status, "booked")) || v.source === "walk_in") continue;
          if (!clinics.has(clinicId)) clinics.set(clinicId, clinicOf(clinicId));
          const clinic = await clinics.get(clinicId);
          if (!clinic || clinic.active === false) continue;
          const say = text(v, clockTime(v.scheduled_at, clinic.timezone));
          const key = `${stage}_${clinicId}_${doc.id}_${v.scheduled_at.toMillis()}`;
          if (say.patient) {
            await pushToPatient(db, await visitPatientUid(db, clinicId, v),
              {...note(clinicId, clinic, key, say.patient, "appointments"), event: `visit_${stage}`});
          }
          if (say.doctor && str(v.practitioner_id)) {
            await enqueuePush(db, str(v.practitioner_id),
              {...note(clinicId, clinic, key, say.doctor, "appointments"), event: `staff_visit_${stage}`});
          }
          queued++;
        }
      };
      const video = (v: DocumentData) => v.visit_mode === "video" && v.video_ready === true;
      const unpaid = (v: DocumentData) => v.video_fee_status === "due" ? " Please pay the fee before it starts." : "";
      await each(hour, "hour", (v, time) => video(v) ?
        {patient: `Your video visit is today at ${time}. You can join 15 minutes before.${unpaid(v)}`} :
        v.arrival_at ? {} : {patient: `Your visit is today at ${time}. See you soon.`});
      await each(quarter, "quarter", (v, time) => video(v) ?
        {patient: `Your video visit starts at ${time}. ${v.video_fee_status === "due" ? "Pay the fee to join." : "You can join now."}`,
          doctor: `Your video visit starts at ${time}. Open Uvilo to join.`} : {});
      await each(started, "started", (v, time) => video(v) && !v.video_consent ?
        {patient: `Your video visit started at ${time} and you have not joined yet. You can still join.`} : {});
      return queued;
    },

    /** The clinic marks a missed visit, calls the patient in, or sets up video. */
    async visitChanged({clinicId, before, after, eventId}: Change) {
      if (!before || !after) return;
      const at = after.scheduled_at instanceof Timestamp ? after.scheduled_at.toMillis() : 0;
      const millis = (v: unknown) => v instanceof Timestamp ? v.toMillis() : 0;
      let say = "", event = "", open = "appointments";
      const clinic = async () => clinicOf(clinicId);
      if (after.status === "no_show" && before.status !== "no_show") {
        // Closing old visits in bulk must not send last month's news.
        if (now().getTime() - at > 48 * 60 * MINUTE) return;
        event = "visit_missed";
      } else if (millis(after.called_at) > millis(before.called_at)) {
        event = "visit_called";
        open = "";
      } else if (after.video_ready === true && before.video_ready !== true && OPEN_VISITS.includes(str(after.status))) {
        event = "video_ready";
      } else return;
      const uid = await visitPatientUid(db, clinicId, after);
      if (!uid) return;
      const c = await clinic(), time = appointmentTime(after.scheduled_at, c?.timezone);
      say = event === "visit_missed" ? `We missed you at your visit on ${time}. Open Uvilo to book another one.` :
        event === "visit_called" ? "It is your turn now. Please come in." :
        `Your visit on ${time} is a video visit. Join it from Uvilo${after.video_fee_status === "due" ? " after paying the fee" : ""}.`;
      await pushToPatient(db, uid, {...note(clinicId, c, eventId, say, open), event});
    },

    async prescriptionShared({clinicId, before, after, eventId}: Change) {
      if (after?.shared_with_patient !== true || before?.shared_with_patient === true) return;
      await pushToPatient(db, str(after.patient_user_id), {event: "prescription_shared",
        ...note(clinicId, await clinicOf(clinicId), eventId, "Your prescription is ready. Open Uvilo to see it.", "patientRecords")});
    },

    async documentShared({clinicId, before, after, eventId}: Change) {
      if (after?.shared !== true || before?.shared === true) return;
      const what = after.kind === "labResult" ? "A report" : after.kind === "labOrder" ? "A test request" : "A care plan";
      await pushToPatient(db, str(after.patient_user_id), {event: "document_shared",
        ...note(clinicId, await clinicOf(clinicId), eventId, `${what} from your clinic is ready. Open Uvilo to see it.`, "patientRecords")});
    },

    async patientMessage({clinicId, id: patientId, before, after}: Change) {
      if (!after) return;
      const clinic = await clinicOf(clinicId), slot = window(now(), MESSAGE_WINDOW);
      if (before) {
        // Reception handed a question to the clinicians.
        if (before.routed_at || !after.routed_at) return;
        await pushToTeam(db, {doctors: str(after.assigned_clinician_id), except: str(after.routed_by)}, {event: "staff_patient_message",
          ...note(clinicId, clinic, `routed_${clinicId}_${patientId}_${slot}`, "A patient's question was passed to you. Open Uvilo to answer.", "patientInbox")});
      } else if (after.sender_role === "patient") {
        const medical = after.topic === "clinical";
        const conversation = medical ? (await db.doc(`clinics/${clinicId}/patient_conversations/${patientId}`).get()).data() : undefined;
        await pushToTeam(db, {admins: true, doctors: str(conversation?.assigned_clinician_id), ...(medical ? {} : {reception: true})},
          {event: "staff_patient_message", ...note(clinicId, clinic, `msg_${clinicId}_${patientId}_${medical}_${slot}`,
            "New message from a patient. Open Uvilo to answer.", "patientInbox")});
      } else {
        await pushToPatient(db, patientId, {event: "clinic_message",
          ...note(clinicId, clinic, `reply_${clinicId}_${patientId}_${slot}`, "You have a new message from your clinic.", "patientMessages")});
      }
    },

    async teamMessage({clinicId, after}: Change) {
      if (!after) return;
      const sender = str(after.sender_id);
      await pushToTeam(db, {everyone: true, except: sender}, {event: "staff_team_message",
        ...note(clinicId, await clinicOf(clinicId), `team_${clinicId}_${sender}_${window(now(), MESSAGE_WINDOW)}`,
          `New team message from ${str(after.sender_name, "a colleague").slice(0, 60)}.`, "staffMessages")});
    },

    async patientRequest({clinicId, before, after, eventId}: Change) {
      if (!after) return;
      const clinic = await clinicOf(clinicId), kind = str(after.kind), visit = ["cancel", "reschedule"].includes(kind);
      if (!before) {
        const {to, open} = reviewers(str(after.scope));
        let say = kind === "data_copy" ? "A patient asks for a copy of their records." :
          kind === "billing_review" ? "A patient has a question about a bill." : "A patient asks to correct their details.";
        if (visit) {
          const appointment = (await db.doc(`clinics/${clinicId}/appointments/${str(after.appointment_id, "none")}`).get()).data();
          to.doctors = str(appointment?.practitioner_id);
          say = `A patient asks to ${kind === "cancel" ? "cancel" : "move"} the visit on ${appointmentTime(after.original_start, clinic?.timezone)}.`;
        }
        await pushToTeam(db, to, {event: "staff_patient_request", ...note(clinicId, clinic, eventId, `${say} Open Uvilo to answer.`, open)});
        return;
      }
      if (before.status === after.status) return;
      if (before.status === "offered") {
        // The patient answered the time the clinic offered.
        if (after.status !== "approved" && after.status !== "offer_declined") return;
        await pushToTeam(db, {admins: true, reception: true}, {event: "staff_patient_request", ...note(clinicId, clinic, eventId,
          `A patient ${after.status === "approved" ? "accepted" : "declined"} the new visit time you offered.`, "patientInbox")});
        return;
      }
      // An approved cancel or move already sends the appointment's own news.
      const say = after.status === "offered" ? "Your clinic offers another time for your visit. Open Uvilo to answer." :
        after.status === "declined" || (after.status === "approved" && !visit) ? "Your clinic answered your request. Open Uvilo to see it." : "";
      if (say) await pushToPatient(db, str(after.patient_id), {event: "request_answered", ...note(clinicId, clinic, eventId, say, visit ? "appointments" : "patientProfile")});
    },

    async accessRequest({clinicId, before, after, eventId}: Change) {
      if (!after || before?.status === after.status) return;
      const clinic = await clinicOf(clinicId), who = str(after.requester_uid);
      if (after.status === "pending") {
        await pushToTeam(db, {admins: true, except: who}, {event: "staff_access_request",
          ...note(clinicId, clinic, eventId, "A team member asks for more access. Open Uvilo to review it.", "team")});
      } else if (["approved", "declined", "needs_info"].includes(after.status)) {
        await enqueuePush(db, who, {event: "staff_access_request",
          ...note(clinicId, clinic, eventId, "Your access request has an answer. Open Uvilo to see it.")});
      }
    },

    /** Reception or an administrator asks for an online payment. A patient who
     * pressed Pay made the link themselves and is told nothing. */
    async paymentLink({clinicId, after, eventId}: Change) {
      if (!after || !str(after.invoice_id)) return;
      const patientId = str(after.patient_id);
      if (!patientId || patientId === after.created_by) return;
      const patient = (await db.doc(`clinics/${clinicId}/patients/${patientId}`).get()).data();
      const uid = str(patient?.user_id, patientId);
      if (uid === after.created_by) return;
      await pushToPatient(db, uid, {event: "bill_ready",
        ...note(clinicId, await clinicOf(clinicId), eventId, "You have a bill to pay. Open Uvilo to see it and pay online.", "patientBilling")});
    },

    async onlinePayment({clinicId, before, after, eventId}: Change) {
      if (!before || !after || after.payment_method !== "online" || !(Number(after.amount_paid) > Number(before.amount_paid ?? 0))) return;
      const clinic = await clinicOf(clinicId);
      const amount = `${str(clinic?.currency, "INR")} ${(Number(after.amount_paid) - Number(before.amount_paid ?? 0)).toFixed(2)}`;
      await pushToTeam(db, {admins: true, accounts: true}, {event: "staff_online_payment",
        ...note(clinicId, clinic, eventId, `Online payment received: ${amount}.`, "billing")});
    },

    /** A reminder staff wrote for WhatsApp, SMS or email also reaches the
     * patient's app when it is due. The appointment rule has its own switch. */
    async staffReminder({clinicId, id, before, after}: Change) {
      if (!before || after?.status !== "processing" || before.status === "processing") return;
      if (after.channel === "push" || after.source === "rule" || !str(after.patient_id)) return;
      const patient = (await db.doc(`clinics/${clinicId}/patients/${str(after.patient_id)}`).get()).data();
      const type = str(after.type).toLowerCase();
      const say = type === "vaccination" ? "A vaccination is due." : type.startsWith("follow") ? "It is time for your follow-up visit." :
        type === "appointment" ? "Reminder about your visit." : "You have a reminder from your clinic.";
      await pushToPatient(db, str(patient?.user_id, str(after.patient_id)), {event: "clinic_reminder",
        ...note(clinicId, await clinicOf(clinicId), `reminder_${clinicId}_${id}`, `${say} Contact the clinic if you need help.`)});
    },

    /** A new clinic waits for the platform owner's approval. */
    async clinicSignUp({after, eventId}: {after?: DocumentData; eventId: string}) {
      if (after?.status !== "pending" || !str(after.requested_clinic_name)) return;
      const owners = await db.collection("users").where("role", "==", "platform_owner").get();
      await Promise.all(owners.docs.filter((o) => o.data().status === "approved").map((o) => enqueuePush(db, o.id, {
        key: eventId, event: "staff_new_clinic", clinicName: "Uvilo", clinicId: "",
        message: "A new clinic asked to join. Open Uvilo to review it.", open: "ownerAccounts"})));
    },

    /** Someone joined a video visit that the other side has not joined yet. */
    async videoWaiting(clinicId: string, appointmentId: string, visit: DocumentData, waiting: "doctor" | "patient") {
      const base = note(clinicId, await clinicOf(clinicId), `waiting_${waiting}_${clinicId}_${appointmentId}_${window(now(), 5 * MINUTE)}`,
        `Your ${waiting} is waiting in the video visit. Join now.`, "appointments");
      if (waiting === "doctor") await pushToPatient(db, await visitPatientUid(db, clinicId, visit), {...base, event: "video_waiting"});
      else await pushToTeam(db, {doctors: str(visit.practitioner_id)}, {...base, event: "staff_video_waiting"});
    },
  };
}

export function createPushEventTriggers() {
  const db = getFirestore(), run = createPushEvents(db);
  const on = (path: string, retry = true) => ({document: `clinics/{clinicId}/${path}`, region: "asia-south1", retry});
  type Written = {id: string; params: Record<string, string>; data?: {before?: {data(): DocumentData | undefined}; after?: {data(): DocumentData | undefined}}};
  const change = (e: Written): Change => ({clinicId: e.params.clinicId, id: e.params.docId, eventId: e.id,
    before: e.data?.before?.data(), after: e.data?.after?.data()});
  const created = (e: {id: string; params: Record<string, string>; data?: {data(): DocumentData}}): Change =>
    ({clinicId: e.params.clinicId, id: e.params.docId, eventId: e.id, after: e.data?.data()});

  return {
    pushVisitReminders: onSchedule({schedule: "every 5 minutes", timeZone: "Asia/Kolkata", region: "asia-south1",
      maxInstances: 1, timeoutSeconds: 240}, async () => { await run.visitReminders(); }),
    pushVisitChanged: onDocumentUpdated(on("appointments/{docId}"), (e) => run.visitChanged(change(e))),
    pushPrescriptionShared: onDocumentWritten(on("prescriptions/{docId}"), (e) => run.prescriptionShared(change(e))),
    pushDocumentShared: onDocumentWritten(on("clinical_artifact_copies/{docId}"), (e) => run.documentShared(change(e))),
    pushPatientMessage: onDocumentWritten(on("patient_conversations/{docId}/messages/{messageId}"), (e) => run.patientMessage(change(e))),
    pushTeamMessage: onDocumentCreated(on("staff_messages/{docId}"), (e) => run.teamMessage(created(e))),
    // Named before the other push functions: a function left behind under this
    // name would alert staff twice.
    notifyPatientRequest: onDocumentCreated(on("patient_requests/{docId}"), (e) => run.patientRequest(created(e))),
    pushRequestAnswered: onDocumentUpdated(on("patient_requests/{docId}"), (e) => run.patientRequest(change(e))),
    pushAccessRequest: onDocumentWritten(on("access_requests/{docId}"), (e) => run.accessRequest(change(e))),
    pushPaymentLink: onDocumentCreated(on("payment_links/{docId}"), (e) => run.paymentLink(created(e))),
    pushOnlinePayment: onDocumentUpdated(on("invoices/{docId}"), (e) => run.onlinePayment(change(e))),
    pushStaffReminder: onDocumentUpdated(on("reminders/{docId}"), (e) => run.staffReminder(change(e))),
    pushClinicSignUp: onDocumentCreated({document: "users/{docId}", region: "asia-south1", retry: true},
      (e) => run.clinicSignUp({after: e.data?.data(), eventId: e.id})),
  };
}
