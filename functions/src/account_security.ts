import {getAuth} from "firebase-admin/auth";
import {HttpsError, onCall} from "firebase-functions/v2/https";

/**
 * Account actions a signed-in person takes on their own sign-in only.
 * "signOutEverywhere" ends every saved session (phones, desktops, browsers):
 * each device must sign in again once its current hour-long token expires.
 */
export function createAccountSecurityHandler(
  revoke: (uid: string) => Promise<void>,
  now: () => number = Date.now,
) {
  return async (request: {auth?: {uid: string; token?: {auth_time?: number}} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const action = String(request.data?.action ?? "");
    if (action !== "signOutEverywhere") throw new HttpsError("invalid-argument", "Unsupported action");
    // A stolen long-lived session must not be able to lock the owner out:
    // ask for a sign-in within the last 10 minutes first.
    const authTime = Number(request.auth.token?.auth_time ?? 0);
    if (!authTime || now() / 1000 - authTime > 600) {
      throw new HttpsError("failed-precondition", "recent-sign-in-required");
    }
    await revoke(request.auth.uid);
    return {status: "signedOut"};
  };
}

export const accountSecurityCommand = onCall({region: "asia-south1"}, (request) =>
  createAccountSecurityHandler((uid) => getAuth().revokeRefreshTokens(uid))({
    auth: request.auth as never, data: request.data ?? {},
  }));
