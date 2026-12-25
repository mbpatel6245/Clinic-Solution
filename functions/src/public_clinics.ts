import {randomInt} from "node:crypto";
import {FieldValue, getFirestore, type DocumentData, type Firestore, type Transaction} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";

/**
 * Public clinic pages. A clinic administrator reviews and publishes a
 * projection of the clinic to `public_clinics/{clinicId}`. Only the fields
 * built here are ever public: no patient data, no staff contact details.
 */

const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]/g, "");
const ADMIN = ["admin", "administrator", "clinicadmin", "branchmanager"];
const OWNER = ["platformowner", "superadmin", "owner"];
const CLINICAL = ["doctor", "physician"];
export const MAX_SPECIALTIES = 8;

const roles = (user: DocumentData, clinicId: string): string[] =>
  (user.clinic_role_lists?.[clinicId] ?? [user.clinic_roles?.[clinicId] ?? user.role]).map(norm);
const clean = (value: unknown, max: number, label: string, required = false): string => {
  if (value !== undefined && value !== null && typeof value !== "string") {
    throw new HttpsError("invalid-argument", `${label} must be text`);
  }
  const v = String(value ?? "").replace(/[\u0000-\u001f\u007f]/g, " ").trim();
  if (required && !v) throw new HttpsError("failed-precondition", `${label} is required before publishing`);
  if (v.length > max) throw new HttpsError("invalid-argument", `${label} is too long`);
  return v;
};
const clock = (v: unknown) => typeof v === "string" && /^([01]\d|2[0-3]):[0-5]\d$/.test(v);

/** Problems that block publishing, as stable codes the app translates. */
export function publishProblems(clinic: DocumentData, code: string, doctors: number): string[] {
  const problems: string[] = [];
  if (!String(clinic.name ?? "").trim()) problems.push("name");
  if (!String(clinic.address ?? "").trim()) problems.push("address");
  if (!/^\+?[0-9]{8,15}$/.test(String(clinic.phone ?? "").replace(/[\s()-]/g, ""))) problems.push("phone");
  if (!clock(clinic.opening_time) || !clock(clinic.closing_time) || clinic.opening_time >= clinic.closing_time) problems.push("hours");
  if (!Array.isArray(clinic.working_days) || !clinic.working_days.length) problems.push("days");
  if (!/^[a-z0-9](?:[a-z0-9-]{1,38}[a-z0-9])$/.test(code)) problems.push("code");
  if (doctors === 0) problems.push("doctors");
  if (clinic.active === false) problems.push("inactive");
  return problems;
}

// No look-alikes (0/o, 1/l/i) or vowels: easy to type from a poster, and a
// random address never spells a word.
const CODE_LETTERS = "bcdfghjkmnpqrstvwxyz";
const CODE_CHARACTERS = `${CODE_LETTERS}23456789`;
/** Old addresses a clinic keeps, so posters already printed still open. */
export const MAX_PREVIOUS_CODES = 20;

export const randomPageCode = (): string => {
  const pick = (from: string) => from[randomInt(from.length)];
  return pick(CODE_LETTERS) + Array.from({length: 7}, () => pick(CODE_CHARACTERS)).join("");
};

const previousCodes = (page?: DocumentData): string[] =>
  Array.isArray(page?.previous_codes) ? page.previous_codes.map(String) : [];

/** Whether another clinic uses this address now or has printed it before. */
async function codeTaken(db: Firestore, code: string, clinicId: string, tx?: Transaction): Promise<boolean> {
  const pages = db.collection("public_clinics");
  const found = await Promise.all([
    pages.where("code", "==", code).limit(2),
    pages.where("previous_codes", "array-contains", code).limit(2),
  ].map((q) => tx ? tx.get(q) : q.get()));
  return found.some((s) => s.docs.some((d) => d.id !== clinicId));
}

/** The clinic's own address if it ever had one, otherwise a free random one. */
async function defaultCode(db: Firestore, clinicId: string, page?: DocumentData): Promise<string> {
  if (page?.code) return String(page.code);
  for (let attempt = 0; attempt < 5; attempt++) {
    const code = randomPageCode();
    if (!await codeTaken(db, code, clinicId)) return code;
  }
  throw new HttpsError("unavailable", "Could not choose a page address. Please try again.");
}

export function createPublicClinicHandler(db: Firestore) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const input = request.data ?? {};
    const clinicId = typeof input.clinicId === "string" && /^[A-Za-z0-9_-]{1,128}$/.test(input.clinicId) ?
      input.clinicId : "";
    if (!clinicId) throw new HttpsError("invalid-argument", "Invalid clinic");
    const action = String(input.action);
    if (!["address", "preview", "publish", "unpublish"].includes(action)) throw new HttpsError("invalid-argument", "Unsupported action");
    const uid = request.auth.uid;
    const clinicRef = db.doc(`clinics/${clinicId}`), publicRef = db.doc(`public_clinics/${clinicId}`);
    const [actor, clinicDoc, pageDoc] = await db.getAll(db.doc(`users/${uid}`), clinicRef, publicRef);
    const user = actor.data() ?? {}, clinic = clinicDoc.data();
    const owner = OWNER.includes(norm(user.role));
    const member = (user.clinic_ids ?? []).includes(clinicId);
    if (!clinic || (!owner && ((user.status ?? "approved") !== "approved" || !member ||
      !roles(user, clinicId).some((r) => ADMIN.includes(r))))) {
      throw new HttpsError("permission-denied", "Only clinic administrators publish the clinic page");
    }
    if (action === "address") return {status: "address", code: await defaultCode(db, clinicId, pageDoc.data())};
    if (action === "unpublish") {
      await db.runTransaction(async (tx) => {
        const current = await tx.get(publicRef);
        if (current.exists) tx.update(publicRef, {published: false, updated_at: FieldValue.serverTimestamp()});
        tx.set(clinicRef.collection("audit_logs").doc(), {action: "public_page_unpublished", actor_id: uid, created_at: FieldValue.serverTimestamp()});
      });
      return {status: "unpublished"};
    }
    const code = clean(input.code, 40, "Page address").toLowerCase() || await defaultCode(db, clinicId, pageDoc.data());
    const city = clean(input.city, 60, "City");
    const about = clean(input.about, 600, "About");
    const specialtiesInput = Array.isArray(input.specialties) ? input.specialties : [];
    if (specialtiesInput.length > MAX_SPECIALTIES) throw new HttpsError("invalid-argument", "Too many specialties");
    const specialties = [...new Set(specialtiesInput.map((s) => clean(s, 40, "Specialty")).filter(Boolean))];
    const acceptingBookings = input.acceptingBookings === true;

    const staff = await db.collection("users").where("clinic_ids", "array-contains", clinicId).get();
    const doctors = staff.docs
      .filter((d) => d.data().status === "approved" && roles(d.data(), clinicId).some((r) => CLINICAL.includes(r)) &&
        d.data().public_listing !== false)
      .map((d) => ({
        id: d.id,
        name: String(d.data().display_name ?? d.data().name ?? "").slice(0, 80),
        specialty: String(d.data().specialty ?? "").slice(0, 60),
        qualifications: String(d.data().qualifications ?? "").slice(0, 120),
      }))
      .filter((d) => d.name)
      .sort((a, b) => a.name.localeCompare(b.name))
      .slice(0, 50);
    const problems = publishProblems(clinic, code, doctors.length);
    const page = {
      clinic_id: clinicId, code, name: String(clinic.name ?? "").trim(), address: String(clinic.address ?? "").trim(),
      phone: String(clinic.phone ?? "").trim(), city, about, specialties,
      opening_time: clinic.opening_time ?? "", closing_time: clinic.closing_time ?? "",
      working_days: clinic.working_days ?? [], timezone: clinic.timezone ?? "Asia/Kolkata",
      doctors, accepting_bookings: acceptingBookings,
      search: [clinic.name, city, ...specialties, ...doctors.map((d) => `${d.name} ${d.specialty}`)].join(" ").toLowerCase(),
    };
    if (action === "preview") {
      if (!problems.includes("code") && await codeTaken(db, code, clinicId)) problems.push("codeTaken");
      return {status: "preview", problems, page};
    }
    if (problems.length) throw new HttpsError("failed-precondition", "Complete the clinic details first", {problems});
    await db.runTransaction(async (tx) => {
      const [current, taken] = await Promise.all([tx.get(publicRef), codeTaken(db, code, clinicId, tx)]);
      if (taken) throw new HttpsError("already-exists", "That page address is taken", {problems: ["codeTaken"]});
      const old = String(current.data()?.code ?? "");
      const previous = [...new Set([...previousCodes(current.data()), old])].filter((c) => c && c !== code)
        .slice(-MAX_PREVIOUS_CODES);
      tx.set(publicRef, {...page, previous_codes: previous, published: true, updated_at: FieldValue.serverTimestamp(), published_by: uid});
      tx.set(clinicRef.collection("audit_logs").doc(), {action: "public_page_published", actor_id: uid, code, created_at: FieldValue.serverTimestamp()});
    });
    return {status: "published", code};
  };
}

export const publicClinicCommand = onCall({region: "asia-south1"}, (request) =>
  createPublicClinicHandler(getFirestore())({auth: request.auth, data: request.data}));
