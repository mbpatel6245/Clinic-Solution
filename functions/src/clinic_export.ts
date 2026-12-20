import {
  DocumentReference, GeoPoint, Timestamp, getFirestore,
  type DocumentData, type Firestore,
} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {actorFor, roles} from "./patient_portal.js";

/**
 * Full clinic data export. A clinic administrator downloads everything the
 * clinic keeps under clinics/{clinicId}, page by page, and the app packs it
 * into one ZIP file on their device. Nothing is stored on the server and no
 * download link is created, so there is no copy left behind to leak.
 *
 * Left out on purpose: technical receipts and locks that only make retries
 * safe, and any field whose name looks like a secret or key.
 */

export const EXPORT_PAGE_SIZE = 200;
const SKIPPED = new Set([
  "operational_receipts", "operational_day_guards", "portal_receipts",
  "clinical_receipts", "clinical_artifact_receipts", "clinical_order_keys", "ai_usage",
]);
const SECRET_FIELD = /(secret|password|api_?key|private_?key|auth_?token|access_?token|refresh_?token)/i;
const EXPORT_ROLES = ["admin", "administrator", "clinicadmin"];

const id = (value: unknown, label: string): string => {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,160}$/.test(value)) {
    throw new HttpsError("invalid-argument", `Invalid ${label}`);
  }
  return value;
};

/** Plain JSON for any Firestore value: dates as ISO text, references as paths. */
export function jsonSafe(value: unknown): unknown {
  if (value === null || value === undefined) return null;
  if (value instanceof Timestamp) return value.toDate().toISOString();
  if (value instanceof Date) return value.toISOString();
  if (value instanceof DocumentReference) return value.path;
  if (value instanceof GeoPoint) return {latitude: value.latitude, longitude: value.longitude};
  if (value instanceof Uint8Array) return Buffer.from(value).toString("base64");
  if (Array.isArray(value)) return value.map(jsonSafe);
  if (typeof value === "object") {
    const out: Record<string, unknown> = {};
    for (const [k, v] of Object.entries(value as Record<string, unknown>)) {
      if (SECRET_FIELD.test(k)) continue;
      out[k] = jsonSafe(v);
    }
    return out;
  }
  return value;
}

/**
 * A collection path under the clinic, such as `patients` or
 * `clinical_artifacts/abc/versions`. Odd segments are collections.
 */
function collectionPath(value: unknown): string[] {
  if (typeof value !== "string") throw new HttpsError("invalid-argument", "Invalid collection");
  const parts = value.split("/");
  if (parts.length % 2 !== 1 || parts.length > 7) throw new HttpsError("invalid-argument", "Invalid collection");
  parts.forEach((p, i) => id(p, i % 2 === 0 ? "collection" : "document"));
  if (parts.some((p, i) => i % 2 === 0 && SKIPPED.has(p))) {
    throw new HttpsError("permission-denied", "This collection is not exported");
  }
  return parts;
}

export function createClinicExportHandler(db: Firestore, now: () => Date = () => new Date()) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const uid = request.auth.uid, input = request.data ?? {};
    const clinicId = id(input.clinicId, "clinic");
    const clinicRef = db.doc(`clinics/${clinicId}`);
    const [userDoc, clinicDoc] = await db.getAll(db.doc(`users/${uid}`), clinicRef);
    const user = userDoc.data();
    const actor = actorFor(uid, user, clinicDoc.data(), clinicId);
    const owner = ["platformowner", "superadmin", "owner"]
      .includes(String(user?.role ?? "").toLowerCase().replace(/[^a-z]/g, ""));
    if (actor.patient || !(owner || roles(user!, clinicId).some((r) => EXPORT_ROLES.includes(r)))) {
      throw new HttpsError("permission-denied", "Only a clinic administrator can export clinic data");
    }

    const action = String(input.action ?? "");
    if (action === "start") {
      const collections = (await clinicRef.listCollections())
        .map((c) => c.id).filter((c) => !SKIPPED.has(c)).sort();
      await clinicRef.collection("audit_logs").doc().set({
        action: "clinic_data_export", actor_id: uid, collections: collections.length,
        created_at: Timestamp.fromDate(now()),
      });
      return {
        clinic: jsonSafe(clinicDoc.data()),
        collections,
        exportedAt: now().toISOString(),
        pageSize: EXPORT_PAGE_SIZE,
      };
    }

    if (action === "page") {
      const parts = collectionPath(input.collection);
      let query = clinicRef.collection(parts.join("/")).orderBy("__name__").limit(EXPORT_PAGE_SIZE);
      if (input.after !== undefined && input.after !== null) query = query.startAfter(id(input.after, "cursor"));
      const snap = await query.get();
      const docs = await Promise.all(snap.docs.map(async (doc) => ({
        id: doc.id,
        data: jsonSafe(doc.data() as DocumentData),
        // Nested records, such as artifact versions, are fetched the same way.
        subcollections: (await doc.ref.listCollections()).map((c) => c.id).filter((c) => !SKIPPED.has(c)).sort(),
      })));
      const last = snap.docs.at(-1)?.id ?? null;
      return {docs, next: snap.size === EXPORT_PAGE_SIZE ? last : null};
    }
    throw new HttpsError("invalid-argument", "Unsupported action");
  };
}

export const clinicDataExport = onCall({region: "asia-south1", timeoutSeconds: 120, memory: "512MiB"}, (request) =>
  createClinicExportHandler(getFirestore())({auth: request.auth, data: request.data}));
