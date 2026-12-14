import {FieldValue, getFirestore, type Firestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {actorFor, roles} from "./patient_portal.js";

/**
 * Figma 65: a staff member asks for access to a task their role does not
 * cover, and a clinic administrator reviews it. A decision is recorded and
 * audited only: this never changes anyone's roles. The administrator applies
 * an approved change in the Team page, where the usual safeguards apply
 * (last administrator, clinic assignment, re-authentication).
 */

export const ACCESS_TASKS = ["administration", "billing", "reports", "scheduling", "inventory", "other"] as const;
export const ACCESS_DECISIONS = ["approve", "decline", "more_info"] as const;
const OPEN = ["pending", "needs_info"];

const id = (value: unknown, label: string): string => {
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

export function createAccessRequestHandler(db: Firestore, now: () => Date = () => new Date()) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const uid = request.auth.uid, input = request.data ?? {};
    const clinicId = id(input.clinicId, "clinic"), operationId = id(input.operationId, "operation");
    const action = String(input.action ?? "");
    const clinicRef = db.doc(`clinics/${clinicId}`);
    const requests = clinicRef.collection("access_requests");

    return db.runTransaction(async (tx) => {
      const [userDoc, clinicDoc] = await tx.getAll(db.doc(`users/${uid}`), clinicRef);
      const user = userDoc.data();
      const actor = actorFor(uid, user, clinicDoc.data(), clinicId);
      if (actor.patient) throw new HttpsError("permission-denied", "Access requests are for clinic staff");
      const at = now();
      const audit = (event: string, extra: Record<string, unknown>) =>
        tx.set(clinicRef.collection("audit_logs").doc(`access_${uid}_${operationId}`), {
          action: event, actor_id: uid, operation_id: operationId, ...extra,
          created_at: FieldValue.serverTimestamp(),
        });

      if (action === "request") {
        const task = String(input.task ?? "");
        if (!(ACCESS_TASKS as readonly string[]).includes(task)) throw new HttpsError("invalid-argument", "Unknown task");
        const detail = text(input.detail, 10, 500, "Detail");
        const ref = requests.doc(`${uid}_${operationId}`);
        const [existing, open] = await Promise.all([
          tx.get(ref),
          tx.get(requests.where("requester_uid", "==", uid).where("status", "in", OPEN).limit(1)),
        ]);
        if (existing.exists) return {requestId: ref.id, status: existing.data()?.status};
        if (!open.empty) throw new HttpsError("already-exists", "You already have an open access request");
        tx.set(ref, {
          requester_uid: uid, requester_name: actor.name,
          requester_roles: roles(user!, clinicId), task, detail,
          status: "pending", version: 1, history: [],
          created_at: at, updated_at: at,
        });
        audit("access_requested", {request_id: ref.id, task});
        return {requestId: ref.id, status: "pending"};
      }

      const ref = requests.doc(id(input.requestId, "request"));
      const snap = await tx.get(ref);
      if (!snap.exists) throw new HttpsError("not-found", "Request not found");
      const current = snap.data()!;
      const version = Number(current.version ?? 1);
      const own = current.requester_uid === uid;
      if (!OPEN.includes(String(current.status))) throw new HttpsError("failed-precondition", "This request is already closed");
      // Another administrator may have acted since this screen loaded.
      if (input.version !== undefined && Number(input.version) !== version) {
        throw new HttpsError("aborted", "This request changed. Reload it before deciding");
      }

      if (action === "decide") {
        if (!actor.admin) throw new HttpsError("permission-denied", "Only clinic administrators decide access");
        if (own) throw new HttpsError("permission-denied", "Someone else must review your own request");
        const decision = String(input.decision ?? "");
        if (!(ACCESS_DECISIONS as readonly string[]).includes(decision)) throw new HttpsError("invalid-argument", "Unknown decision");
        const note = text(input.note, 3, 500, "Note");
        const status = decision === "approve" ? "approved" : decision === "decline" ? "declined" : "needs_info";
        // Roles are read again now, so the record shows the real "before".
        const requester = (await tx.get(db.doc(`users/${current.requester_uid}`))).data();
        const rolesNow = requester ? roles(requester, clinicId) : [];
        tx.update(ref, {
          status, version: version + 1, review_note: note,
          reviewed_by: uid, reviewed_by_name: actor.name, reviewed_at: at, updated_at: at,
          requester_roles: rolesNow,
          history: FieldValue.arrayUnion({at: at.toISOString(), by: uid, event: status, note}),
        });
        audit("access_reviewed", {
          request_id: ref.id, requester_id: current.requester_uid, decision: status,
          task: current.task, roles_before: rolesNow, reason: note,
        });
        return {requestId: ref.id, status};
      }

      if (action === "reply" || action === "withdraw") {
        if (!own) throw new HttpsError("permission-denied", "Only the requester can change this request");
        if (action === "reply") {
          if (current.status !== "needs_info") throw new HttpsError("failed-precondition", "No information was asked for");
          const reply = text(input.detail, 3, 500, "Reply");
          tx.update(ref, {
            status: "pending", version: version + 1, updated_at: at,
            history: FieldValue.arrayUnion({at: at.toISOString(), by: uid, event: "reply", note: reply}),
          });
          audit("access_request_replied", {request_id: ref.id});
          return {requestId: ref.id, status: "pending"};
        }
        tx.update(ref, {
          status: "withdrawn", version: version + 1, updated_at: at,
          history: FieldValue.arrayUnion({at: at.toISOString(), by: uid, event: "withdrawn"}),
        });
        audit("access_request_withdrawn", {request_id: ref.id});
        return {requestId: ref.id, status: "withdrawn"};
      }
      throw new HttpsError("invalid-argument", "Unsupported action");
    });
  };
}

export const accessRequestCommand = onCall({region: "asia-south1"}, (request) =>
  createAccessRequestHandler(getFirestore())({auth: request.auth, data: request.data}));
