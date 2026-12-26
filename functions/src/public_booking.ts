import {createHash} from "node:crypto";
import {FieldValue, Timestamp, getFirestore, type Firestore} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {languageOr} from "./languages.js";
import {onlineTimeTaken} from "./online_times.js";

/**
 * Legacy single-clinic install. Only older app builds send bookings without a
 * clinic; current builds send patients to clinic search first.
 */
export const PUBLIC_BOOKING_CLINIC = "default-clinic";
const MAX_DAYS_AHEAD = 90;
export const PUBLIC_BOOKING_LIMITS = {perIpPerHour: 10, perPhonePerDay: 3, phoneCooldownMs: 60_000};

export interface PublicBookingRequest {
  patient_name: string;
  phone: string;
  email: string;
  notification_consent: boolean;
  locale: string;
  scheduled_at_ms: number;
  reason: string;
  notes: string;
  /** Published clinic to book with; empty means the default clinic. */
  clinic_id: string;
  /** Doctor the patient prefers, from the clinic's public page; empty means any. */
  doctor_id: string;
}

function text(value: unknown, field: string, max: number, required = false): string {
  if (value !== undefined && value !== null && typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${field} must be text`);
  }
  // Strip control characters so stored values cannot carry hidden markup or line tricks.
  const cleaned = (value ?? "").toString().replace(/[\u0000-\u001f\u007f]/g, " ").trim();
  if (required && !cleaned) throw new HttpsError("invalid-argument", `${field} is required`);
  if (cleaned.length > max) throw new HttpsError("invalid-argument", `${field} is too long`);
  return cleaned;
}

function documentId(value: unknown, error: string): string {
  if (value === undefined || value === null || value === "") return "";
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) {
    throw new HttpsError("invalid-argument", error);
  }
  return value;
}

/** The chosen doctor, if any, as listed on the clinic's published page. */
export function publicDoctor(page: Record<string, unknown> | undefined, doctorId: string):
    {id: string; name: string} | null {
  if (!doctorId) return null;
  const doctors = Array.isArray(page?.doctors) ? page.doctors as Record<string, unknown>[] : [];
  const match = doctors.find((d) => d && d.id === doctorId);
  if (!match) throw new HttpsError("invalid-argument", "Choose a doctor from this clinic");
  return {id: doctorId, name: String(match.name ?? "").slice(0, 80)};
}

/** Validates and normalises an anonymous booking. Pure, so it is unit tested without Firebase. */
export function validatePublicBooking(input: unknown, now: number): PublicBookingRequest {
  if (!input || typeof input !== "object" || Array.isArray(input)) {
    throw new HttpsError("invalid-argument", "Booking details are required");
  }
  const data = input as Record<string, unknown>;
  const allowed = new Set(["patientName", "phone", "email", "notificationConsent", "locale", "scheduledAt", "reason", "notes", "clinicId", "doctorId"]);
  const unknown = Object.keys(data).filter((key) => !allowed.has(key));
  if (unknown.length) throw new HttpsError("invalid-argument", "Unexpected booking fields");

  const patientName = text(data.patientName, "Name", 80, true);
  const phone = text(data.phone, "Phone", 20, true).replace(/[\s()-]/g, "");
  if (!/^\+?[0-9]{8,15}$/.test(phone)) throw new HttpsError("invalid-argument", "Enter a valid phone number");
  const email = text(data.email, "Email", 120).toLowerCase();
  if (email && !/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    throw new HttpsError("invalid-argument", "Enter a valid email address");
  }
  const consent = data.notificationConsent === true;
  const clinicId = documentId(data.clinicId, "Unknown clinic");
  const doctorId = documentId(data.doctorId, "Unknown doctor");
  if (doctorId && !clinicId) throw new HttpsError("invalid-argument", "Choose a clinic first");
  const locale = text(data.locale, "Language", 5) || "en";
  const scheduled = typeof data.scheduledAt === "string" ? Date.parse(data.scheduledAt) : NaN;
  if (!Number.isFinite(scheduled)) throw new HttpsError("invalid-argument", "Choose an appointment time");
  if (scheduled < now - 5 * 60_000) throw new HttpsError("invalid-argument", "Choose a future time");
  if (scheduled > now + MAX_DAYS_AHEAD * 86_400_000) {
    throw new HttpsError("invalid-argument", `Bookings open up to ${MAX_DAYS_AHEAD} days ahead`);
  }
  return {
    patient_name: patientName,
    phone,
    email,
    notification_consent: consent,
    locale: languageOr(locale),
    scheduled_at_ms: scheduled,
    reason: text(data.reason, "Reason", 300),
    notes: text(data.notes, "Notes", 500),
    clinic_id: clinicId,
    doctor_id: doctorId,
  };
}

const hash = (value: string) => createHash("sha256").update(value).digest("hex");

/** Checks the limits and the time, then stores the request, all in one transaction. */
export async function storePublicBooking(
  db: Firestore, booking: PublicBookingRequest, ip: string, now: number, appCheckVerified: boolean,
): Promise<{outcome: "booked" | "taken" | "throttled"; appointmentId: string}> {
  const hour = Math.floor(now / 3_600_000);
  const day = Math.floor(now / 86_400_000);
  const limits = db.collection("public_booking_limits");
  const ipRef = limits.doc(hash(`ip:${ip}:${hour}`));
  const phoneRef = limits.doc(hash(`phone:${booking.phone}:${day}`));
  const targetClinic = booking.clinic_id || PUBLIC_BOOKING_CLINIC;
  const publicPage = booking.clinic_id ? db.doc(`public_clinics/${booking.clinic_id}`) : null;
  const appointment = db.collection(`clinics/${targetClinic}/appointments`).doc();

  const outcome = await db.runTransaction(async (transaction) => {
    const [ipDoc, phone, page] = await Promise.all([transaction.get(ipRef), transaction.get(phoneRef),
      publicPage ? transaction.get(publicPage) : Promise.resolve(null)]);
    // Only clinics that published a page and accept bookings take requests.
    if (page && (page.data()?.published !== true || page.data()?.accepting_bookings !== true)) {
      throw new HttpsError("failed-precondition", "This clinic is not taking online bookings");
    }
    const ipCount = Number(ipDoc.data()?.count ?? 0);
    const phoneCount = Number(phone.data()?.count ?? 0);
    if (
      ipCount >= PUBLIC_BOOKING_LIMITS.perIpPerHour ||
      phoneCount >= PUBLIC_BOOKING_LIMITS.perPhonePerDay ||
      now - Number(phone.data()?.last_at ?? 0) < PUBLIC_BOOKING_LIMITS.phoneCooldownMs
    ) return "throttled";
    const expires = Timestamp.fromMillis(now + 2 * 86_400_000);
    const doctor = page ? publicDoctor(page.data(), booking.doctor_id) : null;
    const taken = await onlineTimeTaken(transaction, db, targetClinic, booking.scheduled_at_ms, doctor?.id);
    transaction.set(ipRef, {count: ipCount + 1, last_at: now, expires_at: expires});
    // The phone limit is untouched, so the patient can pick another time at once.
    if (taken) return "taken";
    transaction.set(phoneRef, {count: phoneCount + 1, last_at: now, expires_at: expires});
    const {scheduled_at_ms: scheduledAt, clinic_id: _clinic, doctor_id: _doctor, ...fields} = booking;
    transaction.create(appointment, {
      ...fields,
      ...(doctor ? {practitioner_id: doctor.id, practitioner_name: doctor.name, preferred_by_patient: true} : {}),
      patient_id: "",
      patient_name_search: fields.patient_name.toLowerCase(),
      scheduled_at: Timestamp.fromMillis(scheduledAt),
      status: "booked",
      created_by: "",
      source: "public_web",
      app_check_verified: appCheckVerified,
      created_at: FieldValue.serverTimestamp(),
      updated_at: FieldValue.serverTimestamp(),
    });
    return "booked";
  });
  return {outcome, appointmentId: appointment.id};
}

/**
 * Anonymous appointment requests. Replaces the direct Firestore write that the
 * security rules used to allow for signed-out visitors, so every request is
 * validated, rate limited per IP and phone, and (when enabled) App Check verified.
 */
export const submitPublicBooking = onCall(
  {
    region: "asia-south1",
    enforceAppCheck: process.env.CLINIC_APP_CHECK_ENFORCED === "true",
    maxInstances: 5,
    timeoutSeconds: 20,
  },
  async (request) => {
    const now = Date.now();
    const booking = validatePublicBooking(request.data, now);
    const db = getFirestore();
    const modules = await db.doc("platform_settings/modules").get();
    const disabled = (modules.data()?.disabled_modules ?? []) as unknown[];
    if (disabled.includes("appointments") && disabled.includes("reception")) {
      throw new HttpsError("failed-precondition", "Online booking is not available");
    }
    const {outcome, appointmentId} = await storePublicBooking(
      db, booking, request.rawRequest.ip ?? "unknown", now, request.app !== undefined);
    if (outcome === "throttled") {
      logger.warn("Public booking throttled");
      throw new HttpsError("resource-exhausted", "Too many booking requests. Please try again later.");
    }
    if (outcome === "taken") throw new HttpsError("already-exists", "That time is already booked");
    return {ok: true, appointmentId};
  },
);
