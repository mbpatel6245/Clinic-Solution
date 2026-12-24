import {getAuth} from "firebase-admin/auth";
import {FieldValue, getFirestore, type Firestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {seatLimitError} from "./plan_usage.js";

/**
 * Roles an invitation may grant. Clinic admins write invitations from the app,
 * so a platform or patient role in one must never take effect.
 */
const STAFF_ROLES = new Set([
  "clinic_admin", "branch_manager", "doctor", "receptionist",
  "pharmacy_operator", "vaccinator", "accountant",
]);

const rolesOf = (invite: Record<string, unknown>): string[] =>
  Array.isArray(invite.roles) && invite.roles.length ? invite.roles.map(String) : [String(invite.role ?? "")];

const refuse = (reason: string, message: string) => new HttpsError("failed-precondition", message, {reason});

/**
 * Lets an invited person see and answer their clinic invitations. Accepting
 * opens that clinic, in the invited roles only, without a further approval.
 * Works while the account is still pending, so it reads invitations by the
 * signed-in email, never by a client-sent one. That email must be verified
 * before access opens: anyone can register an address they do not own.
 * Choosing a password from the invitation email verifies it.
 */
export function createInvitationHandler(
  db: Firestore,
  emailVerified: (uid: string) => Promise<boolean> = async (uid) => (await getAuth().getUser(uid)).emailVerified,
) {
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
            return {
              id: d.id, clinicId, clinicName: names[clinicId] ?? "", roles: rolesOf(v),
              status: String(v.status ?? "pending"), response: String(v.invitee_response ?? ""),
            };
          }),
      };
    }
    if (action !== "accept" && action !== "decline") throw new HttpsError("invalid-argument", "Unsupported action");
    const id = String(request.data?.inviteId ?? ""), clinicId = String(request.data?.clinicId ?? "");
    const doc = invites.docs.find((d) => d.id === id && d.ref.parent.parent!.id === clinicId);
    if (!doc) throw new HttpsError("not-found", "Invitation not found");
    const uid = request.auth.uid;
    const accept = action === "accept";
    if (accept && !(await emailVerified(uid))) throw refuse("verify-email", "Confirm your email address first");
    const clinicRef = db.doc(`clinics/${clinicId}`), userRef = db.doc(`users/${uid}`);
    // Counted before the transaction, as the owner's approval does.
    const member = ((await userRef.get()).data()?.clinic_ids ?? []).includes(clinicId);
    const seatError = accept && !member ? await seatLimitError(db, clinicId, rolesOf(doc.data())) : null;
    return db.runTransaction(async (tx) => {
      const [inviteSnap, clinicSnap, userSnap] = await tx.getAll(doc.ref, clinicRef, userRef);
      const current = inviteSnap.data(), clinic = clinicSnap.data(), user = userSnap.data();
      if (!current || ["revoked", "cancelled"].includes(String(current.status ?? ""))) {
        throw refuse("withdrawn", "This invitation was withdrawn");
      }
      if (current.status === "approved") {
        if (accept) return {status: "approved"};
        throw refuse("already-granted", "Access was already granted. Ask the clinic to remove it");
      }
      const answer = {
        invitee_response: accept ? "accepted" : "declined",
        invitee_responded_at: FieldValue.serverTimestamp(),
        invitee_uid: uid,
      };
      const audit = (name: string) => tx.set(clinicRef.collection("audit_logs").doc(), {
        action: name, actor_id: uid, invite_id: id, created_at: FieldValue.serverTimestamp(),
      });
      if (!accept) {
        tx.update(doc.ref, answer);
        audit("invitation_declined");
        return {status: "declined"};
      }
      const roles = rolesOf(current);
      if (!clinic || clinic.active === false || clinic.deleted_at) throw refuse("clinic-closed", "This clinic is not active");
      if (!roles.every((role) => STAFF_ROLES.has(role))) throw refuse("role", "This invitation has a role that cannot be granted");
      // A suspended account stays suspended until the platform owner reopens it.
      if (!user || !["pending", "approved"].includes(String(user.status ?? "approved"))) {
        throw refuse("account", "This account cannot be given access");
      }
      if (seatError) {
        tx.update(doc.ref, {...answer, approval_status: "failed", approval_error: seatError});
        audit("invitation_accepted");
        return {status: "waiting", reason: "plan-limit"};
      }
      tx.update(userRef, {
        clinic_ids: FieldValue.arrayUnion(clinicId),
        [`clinic_roles.${clinicId}`]: roles[0],
        [`clinic_role_lists.${clinicId}`]: roles,
        status: "approved",
        // Open this clinic, unless they already work in another one.
        ...((user.clinic_ids ?? []).includes(user.active_clinic_id) ? {} : {active_clinic_id: clinicId}),
        updated_at: FieldValue.serverTimestamp(),
      });
      tx.update(doc.ref, {
        ...answer,
        user_id: uid,
        status: "approved",
        approval_status: "approved",
        approved_at: FieldValue.serverTimestamp(),
        approved_by: String(current.invited_by ?? ""),
        approval_error: FieldValue.delete(),
      });
      audit("invitation_accepted");
      return {status: "approved"};
    });
  };
}

export const invitationCommand = onCall({region: "asia-south1"}, (request) =>
  createInvitationHandler(getFirestore())({auth: request.auth as never, data: request.data ?? {}}));
