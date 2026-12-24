import {createHash} from "node:crypto";
import {Timestamp, getFirestore, type Firestore} from "firebase-admin/firestore";
import {getAuth} from "firebase-admin/auth";
import {defineString} from "firebase-functions/params";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {logger} from "firebase-functions/v2";
import {enqueueEvent} from "./event_notifications.js";
import {validateEmail} from "./notification_provider.js";

/**
 * Password reset and email verification emails sent by Uvilo instead of
 * Firebase, because Google does not allow this project to change Firebase's
 * email templates or action URL. Links point at the Uvilo web app, which
 * handles them in the person's language.
 *
 * Until notifications are switched on (CLINIC_NOTIFICATIONS_ENABLED and a
 * mail provider), the callables answer `delivery: "firebase"` and the app
 * falls back to Firebase's own email.
 */

const REGION = "asia-south1";
const CLINIC_APP_URL = defineString("CLINIC_APP_URL", {default: "https://uvilo.in"});
const hash = (v: string) => createHash("sha256").update(v).digest("hex");
const str = (v: unknown, fallback = "") => typeof v === "string" && v.trim() ? v.trim() : fallback;

/** Moves a Firebase action link onto the Uvilo app, keeping only what the app needs. */
export function appActionLink(firebaseLink: string, appUrl: string): string {
  const source = new URL(firebaseLink);
  const target = new URL(appUrl);
  target.pathname = "/auth-action";
  target.hash = "";
  target.search = "";
  for (const key of ["mode", "oobCode", "lang"]) {
    const value = source.searchParams.get(key);
    if (value) target.searchParams.set(key, value);
  }
  if (!target.searchParams.get("mode") || !target.searchParams.get("oobCode")) {
    throw new Error("Firebase action link is missing mode or oobCode");
  }
  return target.toString();
}

/** Counts requests per key in fixed windows. Returns false when over limit. */
async function allow(db: Firestore, limits: {key: string; max: number}[], gapKey: string, gapMs: number, now: number) {
  const hour = Math.floor(now / 3_600_000);
  const refs = limits.map((l) => db.collection("notification_rate_limits").doc(hash(`${l.key}:${hour}`)));
  const gapRef = db.collection("notification_rate_limits").doc(hash(`gap:${gapKey}`));
  return db.runTransaction(async (tx) => {
    const snaps = await Promise.all([...refs, gapRef].map((r) => tx.get(r)));
    const gap = snaps.pop()!;
    if (now - Number(gap.data()?.last_at ?? 0) < gapMs) return false;
    if (snaps.some((s, i) => Number(s.data()?.count ?? 0) >= limits[i].max)) return false;
    const expires = Timestamp.fromMillis(now + 24 * 3_600_000);
    snaps.forEach((s, i) => tx.set(refs[i], {count: Number(s.data()?.count ?? 0) + 1, last_at: now, expires_at: expires}));
    tx.set(gapRef, {last_at: now, expires_at: expires});
    return true;
  });
}

export interface AuthEmailDeps {
  db: Firestore;
  enabled: () => boolean;
  appUrl: () => string;
  resetLink: (email: string) => Promise<string>;
  verifyLink: (email: string) => Promise<string>;
  userByEmail: (email: string) => Promise<{displayName?: string; phoneNumber?: string}>;
  enqueue: typeof enqueueEvent;
  now?: () => number;
}

export function createAuthEmailHandlers(deps: AuthEmailDeps) {
  const now = deps.now ?? Date.now;

  const passwordReset = async (request: {data?: Record<string, unknown>; ip?: string}) => {
    let email: string;
    try { email = validateEmail(str(request.data?.email)); } catch { throw new HttpsError("invalid-argument", "Enter a valid email address."); }
    if (!deps.enabled()) return {ok: true, delivery: "firebase"};
    const t = now();
    // The same answer for unknown, throttled and real addresses stops address probing.
    const allowed = await allow(deps.db, [{key: `ip:${request.ip ?? ""}`, max: 20}, {key: `email:${email}`, max: 5}], `reset:${email}`, 60_000, t);
    if (!allowed) return {ok: true, delivery: "uvilo"};
    try {
      const account = await deps.userByEmail(email);
      const link = appActionLink(await deps.resetLink(email), deps.appUrl());
      await deps.enqueue(`reset:${hash(email)}:${Math.floor(t / 60_000)}`, "password_reset", {
        email, name: account.displayName || "Member", clinic: "Uvilo",
        locale: str(request.data?.locale, "en"), variables: {action_url: link},
      });
    } catch (error) {
      if ((error as {code?: string}).code !== "auth/user-not-found") {
        logger.error("Password reset email could not be queued");
        throw new HttpsError("unavailable", "Unable to send the email right now. Please try again later.");
      }
    }
    return {ok: true, delivery: "uvilo"};
  };

  const emailVerification = async (request: {auth?: {uid: string; token?: Record<string, unknown>} | null; data?: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const email = str(request.auth.token?.email).toLowerCase();
    if (!email) throw new HttpsError("failed-precondition", "This account has no email address");
    if (request.auth.token?.email_verified === true) return {ok: true, delivery: "none"};
    if (!deps.enabled()) return {ok: true, delivery: "firebase"};
    const t = now();
    const allowed = await allow(deps.db, [{key: `verify:${request.auth.uid}`, max: 5}], `verify:${request.auth.uid}`, 60_000, t);
    if (!allowed) throw new HttpsError("resource-exhausted", "Please wait a minute before asking for another email.");
    try {
      const account = await deps.userByEmail(email);
      const link = appActionLink(await deps.verifyLink(email), deps.appUrl());
      const profile = (await deps.db.doc(`users/${request.auth.uid}`).get()).data();
      await deps.enqueue(`verify:${request.auth.uid}:${Math.floor(t / 60_000)}`, "email_verification", {
        email, name: account.displayName || str(profile?.name, "Member"), clinic: "Uvilo",
        locale: str(request.data?.locale, "en"), variables: {action_url: link},
      });
    } catch (error) {
      logger.error("Verification email could not be queued");
      throw new HttpsError("unavailable", "Unable to send the email right now. Please try again later.");
    }
    return {ok: true, delivery: "uvilo"};
  };

  return {passwordReset, emailVerification};
}

const live = () => createAuthEmailHandlers({
  db: getFirestore(),
  enabled: () => process.env.CLINIC_NOTIFICATIONS_ENABLED === "true",
  appUrl: () => CLINIC_APP_URL.value(),
  resetLink: (email) => getAuth().generatePasswordResetLink(email),
  verifyLink: (email) => getAuth().generateEmailVerificationLink(email),
  userByEmail: (email) => getAuth().getUserByEmail(email),
  enqueue: enqueueEvent,
});

export const requestPasswordReset = onCall({region: REGION}, (request) =>
  live().passwordReset({data: request.data ?? {}, ip: request.rawRequest?.ip}));

export const requestEmailVerification = onCall({region: REGION}, (request) =>
  live().emailVerification({auth: request.auth as never, data: request.data ?? {}}));
