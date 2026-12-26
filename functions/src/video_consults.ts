import {createHmac, randomUUID} from "node:crypto";
import {FieldValue, Timestamp, getFirestore, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {defineSecret, defineString} from "firebase-functions/params";
import {onDocumentUpdated} from "firebase-functions/v2/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {upiFeeLink, videoFeeTerms} from "./video_fees.js";
import {refundVideoVisit, reserveVideoVisit} from "./video_credits.js";
import {checkPaidService, recordPaidUsage} from "./paid_services.js";
import {actorFor} from "./patient_portal.js";
import {createPushEvents} from "./push_events.js";
import {logger} from "firebase-functions";

/**
 * Video consults on 100ms. Staff turn a booked visit into a video visit;
 * the doctor and the patient then join the same private room.
 *
 * - One 100ms room per appointment, made by the server. Room ids and room
 *   codes live in clinics/{id}/video_rooms, which no client can read.
 * - A person gets a join credential only after the server checks who they
 *   are for this visit: the visit's doctor (or any clinician when the visit
 *   has none) joins as "host", the patient who booked as "guest".
 * - The patient records consent before joining, as the Telemedicine
 *   Practice Guidelines ask. Every join is written to the audit log.
 * - Joining opens 15 minutes before the visit and closes an hour after its
 *   planned end. Ending the call puts everyone out and closes the room.
 *   Finishing or cancelling the visit also closes it (closeVideoRoom), so the
 *   meeting link cannot be used again later.
 */

export const VIDEO_ROLES = {host: "host", guest: "guest"} as const;
const OPEN = ["booked", "pending", "confirmed"];
const EARLY_MS = 15 * 60_000, LATE_MS = 60 * 60_000;
const TOKEN_SECONDS = 3 * 60 * 60;

export interface VideoApi {
  /** Creates a room and returns its id. */
  createRoom(name: string, description: string): Promise<string>;
  /** Room codes by role, for the web and desktop meeting page. */
  roomCodes(roomId: string): Promise<Record<string, string>>;
  /** Stops new joins. People already in the call can finish it. */
  disableRoom(roomId: string): Promise<void>;
  /** Puts everyone out of the call. */
  endCall(roomId: string): Promise<void>;
  /** A short-lived join token for one person and role. */
  authToken(roomId: string, userId: string, role: string): string;
  /** The meeting page address for a room code. */
  meetingUrl(code: string): string;
}

const id = (value: unknown, label: string): string => {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) {
    throw new HttpsError("invalid-argument", `Invalid ${label}`);
  }
  return value;
};

const b64url = (value: Buffer | string) => Buffer.from(value).toString("base64url");

/** HS256 JWT, the format 100ms uses for both token kinds. */
export function signJwt(claims: Record<string, unknown>, secret: string): string {
  const head = b64url(JSON.stringify({alg: "HS256", typ: "JWT"}));
  const body = b64url(JSON.stringify(claims));
  const sig = createHmac("sha256", secret).update(`${head}.${body}`).digest("base64url");
  return `${head}.${body}.${sig}`;
}

export function hmsApi(accessKey: string, secret: string, templateId: string, subdomain: string,
  fetcher: typeof fetch = fetch, now: () => Date = () => new Date()): VideoApi {
  const claims = (extra: Record<string, unknown>, seconds: number) => {
    const iat = Math.floor(now().getTime() / 1000);
    return {access_key: accessKey, version: 2, jti: randomUUID(), iat, nbf: iat, exp: iat + seconds, ...extra};
  };
  const call = async (path: string, body?: unknown) => {
    const response = await fetcher(`https://api.100ms.live/v2/${path}`, {
      method: "POST",
      headers: {
        "Authorization": `Bearer ${signJwt(claims({type: "management"}, 600), secret)}`,
        "Content-Type": "application/json",
      },
      body: body === undefined ? undefined : JSON.stringify(body),
    });
    if (!response.ok) throw new HttpsError("unavailable", `video-provider-${response.status}`);
    return response.json() as Promise<Record<string, unknown>>;
  };
  return {
    async createRoom(name, description) {
      const room = await call("rooms", {name, description, template_id: templateId});
      return id(room.id, "room");
    },
    async roomCodes(roomId) {
      const result = await call(`room-codes/room/${roomId}`);
      const codes: Record<string, string> = {};
      for (const row of (result.data as Array<Record<string, unknown>> | undefined) ?? []) {
        if (row.enabled !== false && typeof row.role === "string" && typeof row.code === "string") codes[row.role] = row.code;
      }
      return codes;
    },
    async disableRoom(roomId) {
      await call(`rooms/${roomId}`, {enabled: false});
    },
    async endCall(roomId) {
      try {
        await call(`active-rooms/${roomId}/end-room`, {reason: "The visit has ended", lock: true});
      } catch (error) {
        // Nobody in the room: there is no call to end.
        if (!(error instanceof HttpsError) || !/^video-provider-4(00|04)$/.test(error.message)) throw error;
      }
    },
    authToken(roomId, userId, role) {
      return signJwt(claims({type: "app", room_id: roomId, user_id: userId, role}, TOKEN_SECONDS), secret);
    },
    meetingUrl(code) {
      return `https://${subdomain}.app.100ms.live/meeting/${code}`;
    },
  };
}

const isPatientOf = (uid: string, a: DocumentData) =>
  a.created_by === uid || a.patient_id === uid || a.patient_user_id === uid;

export function createVideoHandler(db: Firestore, api: () => VideoApi, now: () => Date = () => new Date(),
  /** Tells the other side that someone is waiting. Never stops a join. */
  waiting: (clinicId: string, appointmentId: string, visit: DocumentData, who: "doctor" | "patient") => Promise<void> = async () => {}) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const uid = request.auth.uid, input = request.data ?? {};
    const clinicId = id(input.clinicId, "clinic"), appointmentId = id(input.appointmentId, "appointment");
    const action = String(input.action ?? "");
    const clinicRef = db.doc(`clinics/${clinicId}`);
    const appointmentRef = clinicRef.collection("appointments").doc(appointmentId);
    const roomRef = clinicRef.collection("video_rooms").doc(appointmentId);
    const [userDoc, clinicDoc, appointmentDoc, roomDoc] =
      await db.getAll(db.doc(`users/${uid}`), clinicRef, appointmentRef, roomRef);
    const actor = actorFor(uid, userDoc.data(), clinicDoc.data(), clinicId);
    const a = appointmentDoc.data();
    if (!a) throw new HttpsError("not-found", "Appointment not found");
    const staff = !actor.patient && (actor.admin || actor.clinical || actor.reception);
    const at = now();
    const start = (a.scheduled_at as Timestamp).toDate().getTime();
    const end = start + Number(a.duration_minutes ?? 15) * 60_000;
    const audit = (event: string, extra: Record<string, unknown> = {}) =>
      clinicRef.collection("audit_logs").doc().set({
        action: event, actor_id: uid, appointment_id: appointmentId, ...extra,
        created_at: FieldValue.serverTimestamp(),
      });

    if (action === "enable") {
      if (!staff) throw new HttpsError("permission-denied", "Only clinic staff can set up a video visit");
      if (!OPEN.includes(String(a.status)) || end + LATE_MS < at.getTime()) {
        throw new HttpsError("failed-precondition", "This visit can no longer be a video visit");
      }
      if (roomDoc.exists && roomDoc.data()?.enabled !== false) return {status: "ready"};
      // The owner's paid-service controls: each new video visit counts once.
      const paid = await checkPaidService(db, "video", clinicId, at);
      if (paid !== "ok") throw new HttpsError("failed-precondition", `paid-service-${paid}`);
      // One of the plan's video visits (or a pack visit); none left stops here.
      const credit = await reserveVideoVisit(db, clinicId, at);
      const video = api();
      let roomId: string, codes: Record<string, string>;
      try {
        roomId = await video.createRoom(`uvilo-${clinicId}-${appointmentId}`.slice(0, 80).toLowerCase(),
          "Uvilo video consult");
        codes = await video.roomCodes(roomId);
      } catch (error) {
        await refundVideoVisit(db, credit);
        throw error;
      }
      // The fee is fixed when the visit becomes a video visit, so a later
      // price change never alters what this patient was told.
      const fee = await videoFeeTerms(db, clinicId, clinicDoc.data());
      await roomRef.set({
        room_id: roomId, codes, enabled: true, created_by: uid, created_at: FieldValue.serverTimestamp(),
        fee: fee ? {...fee, visit_end_ms: end} : null,
      });
      await appointmentRef.update({
        visit_mode: "video", video_ready: true,
        video_fee_paise: fee?.fee_paise ?? 0,
        video_fee_status: fee ? "due" : "none",
        video_fee_mode: fee?.mode ?? null,
        // The clinic's UPI QR for the patient; the UPI ID is already on its bills.
        video_fee_upi_link: fee?.mode === "upi" ?
          upiFeeLink(fee.upi_id, String(clinicDoc.data()?.name ?? ""), fee.fee_paise, appointmentId) : null,
        updated_at: FieldValue.serverTimestamp(),
      });
      await audit("video_visit_enabled", fee ? {fee_paise: fee.fee_paise} : {});
      await recordPaidUsage(db, "video", clinicId, 1, at);
      return {status: "ready"};
    }

    if (action === "join") {
      const room = roomDoc.data();
      if (!room || room.enabled === false || a.visit_mode !== "video") {
        throw new HttpsError("failed-precondition", "This is not an open video visit");
      }
      // Switching video off, or blocking the clinic, also stops joining
      // visits already set up; the monthly allowance only limits new ones.
      const paid = await checkPaidService(db, "video", clinicId, at);
      if (paid === "service_off" || paid === "clinic_blocked") {
        throw new HttpsError("failed-precondition", `paid-service-${paid}`);
      }
      let role: string;
      if (!actor.patient && actor.clinical &&
          (!a.practitioner_id || a.practitioner_id === uid)) {
        role = VIDEO_ROLES.host;
      } else if (actor.patient && isPatientOf(uid, a)) {
        role = VIDEO_ROLES.guest;
        if (input.consent !== true) throw new HttpsError("failed-precondition", "consent-required");
        // Paid visits: only the server-written payment record counts.
        if (Number(room.fee?.fee_paise ?? 0) > 0) {
          const paid = (await clinicRef.collection("video_payments").doc(appointmentId).get()).data();
          if (paid?.status !== "paid") throw new HttpsError("failed-precondition", "payment-required");
        }
      } else {
        throw new HttpsError("permission-denied", "Only this visit's doctor and patient can join");
      }
      if (!OPEN.includes(String(a.status))) throw new HttpsError("failed-precondition", "This visit is closed");
      if (at.getTime() < start - EARLY_MS || at.getTime() > end + LATE_MS) {
        throw new HttpsError("failed-precondition", "outside-window");
      }
      if (role === VIDEO_ROLES.guest) {
        await appointmentRef.update({
          video_consent: {given_by: uid, at: Timestamp.fromDate(at)},
          updated_at: FieldValue.serverTimestamp(),
        });
      } else if (!a.video_host_at) {
        await appointmentRef.update({video_host_at: Timestamp.fromDate(at), updated_at: FieldValue.serverTimestamp()});
      }
      if (role === VIDEO_ROLES.host ? !a.video_consent : !a.video_host_at) {
        await waiting(clinicId, appointmentId, a, role === VIDEO_ROLES.host ? "doctor" : "patient")
          .catch((error) => logger.warn("Video waiting notification failed", {error: String(error)}));
      }
      await audit("video_visit_joined", {role});
      const video = api();
      const code = (room.codes as Record<string, string> | undefined)?.[role];
      return {
        role,
        authToken: video.authToken(String(room.room_id), uid, role),
        meetingUrl: code ? video.meetingUrl(code) : null,
        name: actor.name,
      };
    }

    if (action === "end") {
      const doctor = !actor.patient && actor.clinical && (!a.practitioner_id || a.practitioner_id === uid);
      if (!(doctor || actor.admin)) throw new HttpsError("permission-denied", "Only the doctor or an administrator can end the video visit");
      const room = roomDoc.data();
      if (!room || room.enabled === false) return {status: "ended"};
      const video = api();
      await video.disableRoom(String(room.room_id));
      await video.endCall(String(room.room_id));
      await roomRef.update({enabled: false, ended_by: uid, ended_at: FieldValue.serverTimestamp()});
      await appointmentRef.update({video_ready: false, updated_at: FieldValue.serverTimestamp()});
      await audit("video_visit_ended");
      return {status: "ended"};
    }
    throw new HttpsError("invalid-argument", "Unsupported action");
  };
}

/**
 * Closes the room once a video visit is finished, cancelled or missed. A
 * finished visit only stops new joins, because the doctor may sign while still
 * talking to the patient; a cancelled or missed one ends the call too.
 */
export function createVideoRoomCloser(db: Firestore, api: () => VideoApi) {
  return async (clinicId: string, appointmentId: string, after: DocumentData | undefined) => {
    if (!after || after.video_ready !== true || OPEN.includes(String(after.status))) return false;
    const clinicRef = db.doc(`clinics/${clinicId}`);
    const roomRef = clinicRef.collection("video_rooms").doc(appointmentId);
    const room = (await roomRef.get()).data();
    if (room && room.enabled !== false) {
      const video = api();
      await video.disableRoom(String(room.room_id));
      if (after.status !== "completed") await video.endCall(String(room.room_id));
      await roomRef.update({enabled: false, ended_by: "visit-closed", ended_at: FieldValue.serverTimestamp()});
      await clinicRef.collection("audit_logs").doc().set({
        action: "video_room_closed", actor_id: "system", appointment_id: appointmentId,
        created_at: FieldValue.serverTimestamp(),
      });
    }
    await clinicRef.collection("appointments").doc(appointmentId)
      .update({video_ready: false, updated_at: FieldValue.serverTimestamp()});
    return true;
  };
}

// Off until CLINIC_VIDEO_ENABLED is true. The secrets must exist before the
// first deploy of this function (deploy-checklist section 12).
const videoEnabled = () => process.env.CLINIC_VIDEO_ENABLED === "true";
const HMS_ACCESS_KEY = defineSecret("HMS_ACCESS_KEY");
const HMS_SECRET = defineSecret("HMS_SECRET");
const HMS_TEMPLATE_ID = defineString("HMS_TEMPLATE_ID", {default: ""});
const HMS_SUBDOMAIN = defineString("HMS_SUBDOMAIN", {default: ""});

const liveVideoApi = () => {
  if (!videoEnabled()) throw new HttpsError("failed-precondition", "video-disabled");
  const template = HMS_TEMPLATE_ID.value().trim(), subdomain = HMS_SUBDOMAIN.value().trim();
  if (!template || !/^[a-z0-9-]+$/.test(subdomain)) throw new HttpsError("failed-precondition", "video-not-configured");
  return hmsApi(HMS_ACCESS_KEY.value().trim(), HMS_SECRET.value().trim(), template, subdomain);
};

export const videoConsultCommand = onCall({region: "asia-south1", secrets: [HMS_ACCESS_KEY, HMS_SECRET]}, (request) =>
  createVideoHandler(getFirestore(), liveVideoApi, () => new Date(), createPushEvents(getFirestore()).videoWaiting)({auth: request.auth, data: request.data}));

export const closeVideoRoom = onDocumentUpdated(
  {document: "clinics/{clinicId}/appointments/{appointmentId}", region: "asia-south1", secrets: [HMS_ACCESS_KEY, HMS_SECRET]},
  async (event) => {
    await createVideoRoomCloser(getFirestore(), liveVideoApi)(
      event.params.clinicId, event.params.appointmentId, event.data?.after.data());
  });
