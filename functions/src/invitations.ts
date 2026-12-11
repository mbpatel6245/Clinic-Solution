import {FieldValue, getFirestore, type Firestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";

/**
 * Lets an invited person see and answer their clinic invitations before an
 * administrator grants access. Works while the account is still pending, so
 * it reads invitations by the signed-in email, never by a client-sent one.
 */
export function createInvitationHandler(db: Firestore) {
  return async (request: {auth?: {uid: string; token?: {email?: string}} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const email = String(request.auth.token?.email ?? "").trim().toLowerCase();
    if (!email) throw new HttpsError("failed-precondition", "This account has no email address");
    const action = String(request.data?.action ?? "list");
    const invites = await db.collectionGroup("team_invites").where("email", "==", email).limit(20).get();
    if (action === "list") {
      const clinicIds = [...new Set(invites.docs.map((d) => d.ref.parent.parent!.id))];
      const clinics = clinicIds.length ? await db.getAll(...clinicIds.map((id) => db.doc(`clinics/${id}`))) : [];
      const names = Object.fromEntries(clinics.map((c) => [c.id, String(c.data()?.name ?? "")]));
      return {
        invitations: invites.docs
          .filter((d) => !["revoked", "cancelled"].includes(String(d.data().status ?? "")))
          .map((d) => {
            const v = d.data(), clinicId = d.ref.parent.parent!.id;
            const roles = Array.isArray(v.roles) && v.roles.length ? v.roles.map(String) : [String(v.role ?? "")];
            return {
              id: d.id, clinicId, clinicName: names[clinicId] ?? "", roles,
              status: String(v.status ?? "pending"), response: String(v.invitee_response ?? ""),
            };
          }),
      };
    }
    if (action !== "accept" && action !== "decline") throw new HttpsError("invalid-argument", "Unsupported action");
    const id = String(request.data?.inviteId ?? ""), clinicId = String(request.data?.clinicId ?? "");
    const doc = invites.docs.find((d) => d.id === id && d.ref.parent.parent!.id === clinicId);
    if (!doc) throw new HttpsError("not-found", "Invitation not found");
    await db.runTransaction(async (tx) => {
      const current = (await tx.get(doc.ref)).data() ?? {};
      if (current.status === "approved" && action === "decline") {
        throw new HttpsError("failed-precondition", "Access was already granted. Ask the clinic to remove it");
      }
      if (["revoked", "cancelled"].includes(String(current.status ?? ""))) throw new HttpsError("failed-precondition", "This invitation was withdrawn");
      tx.update(doc.ref, {
        invitee_response: action === "accept" ? "accepted" : "declined",
        invitee_responded_at: FieldValue.serverTimestamp(),
        invitee_uid: request.auth!.uid,
      });
      tx.set(db.doc(`clinics/${clinicId}`).collection("audit_logs").doc(), {
        action: `invitation_${action}ed`, actor_id: request.auth!.uid, invite_id: id, created_at: FieldValue.serverTimestamp(),
      });
    });
    return {status: action === "accept" ? "accepted" : "declined"};
  };
}

export const invitationCommand = onCall({region: "asia-south1"}, (request) =>
  createInvitationHandler(getFirestore())({auth: request.auth as never, data: request.data ?? {}}));
