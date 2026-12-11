import {getAuth} from "firebase-admin/auth";
import {FieldValue, getFirestore, type Firestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";

/**
 * Account actions a signed-in person takes on their own sign-in only.
 * "signOutEverywhere" ends every saved session (phones, desktops, browsers):
 * each device must sign in again once its current hour-long token expires.
 */
export function createAccountSecurityHandler(
  revoke: (uid: string) => Promise<void>,
  now: () => number = Date.now,
  db?: Firestore,
) {
  return async (request: {auth?: {uid: string; token?: {auth_time?: number}} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const action = String(request.data?.action ?? "");
    if (action !== "signOutEverywhere" && action !== "requestDeletion") {
      throw new HttpsError("invalid-argument", "Unsupported action");
    }
    // A stolen long-lived session must not be able to lock the owner out:
    // ask for a sign-in within the last 10 minutes first.
    const authTime = Number(request.auth.token?.auth_time ?? 0);
    if (!authTime || now() / 1000 - authTime > 600) {
      throw new HttpsError("failed-precondition", "recent-sign-in-required");
    }
    const uid = request.auth.uid;
    if (action === "requestDeletion") {
      if (!db) throw new HttpsError("internal", "Unavailable");
      const reason = typeof request.data?.reason === "string" ? request.data.reason.trim().slice(0, 500) : "";
      const user = (await db.doc(`users/${uid}`).get()).data() ?? {};
      // Kept for the platform owner, who deletes the sign-in and personal
      // profile; clinical records the clinic must keep by law stay with it.
      await db.doc(`account_deletion_requests/${uid}`).set({
        uid, email: String(user.email ?? ""), role: String(user.role ?? ""),
        clinic_ids: Array.isArray(user.clinic_ids) ? user.clinic_ids : [],
        reason, status: "pending", requested_at: FieldValue.serverTimestamp(),
      }, {merge: true});
      await db.doc(`users/${uid}`).set({deletion_requested_at: FieldValue.serverTimestamp()}, {merge: true});
      await revoke(uid);
      return {status: "deletionRequested"};
    }
    await revoke(uid);
    return {status: "signedOut"};
  };
}

export const accountSecurityCommand = onCall({region: "asia-south1"}, (request) =>
  createAccountSecurityHandler((uid) => getAuth().revokeRefreshTokens(uid), Date.now, getFirestore())({
    auth: request.auth as never, data: request.data ?? {},
  }));
