import type {Firestore} from "firebase-admin/firestore";
import type {BatchResponse, MulticastMessage} from "firebase-admin/messaging";
import {createHash} from "node:crypto";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {getFirestore} from "firebase-admin/firestore";
import {ProviderError, type NotificationJob, type SendResult} from "./notification_provider.js";

/**
 * App push notifications through Firebase Cloud Messaging. The signed-in
 * app registers its device token under users/{uid}/push_tokens/{id}; a push
 * reminder's recipient is that user's uid. FCM uses the project's own
 * service identity, so no extra secret or paid account is needed.
 */

export interface PushMessenger {
  sendEachForMulticast(message: MulticastMessage): Promise<BatchResponse>;
}

export const PUSH_PLATFORMS = ["android", "ios", "macos", "web"] as const;
/** FCM accepts at most 500 tokens per multicast; a person has a handful. */
const MAX_TOKENS = 20;
/** Tokens unused this long are treated as gone (FCM expires them at 270 days). */
const STALE_DAYS = 270;
const GONE = new Set([
  "messaging/registration-token-not-registered",
  "messaging/invalid-registration-token",
  "messaging/invalid-argument",
  "messaging/mismatched-credential",
]);

export const tokenId = (token: string) => createHash("sha256").update(token).digest("hex").slice(0, 40);

export async function activePushTokens(db: Firestore, uid: string, now = new Date()) {
  if (!uid) return [];
  const since = now.getTime() - STALE_DAYS * 86_400_000;
  const snap = await db.collection(`users/${uid}/push_tokens`).limit(MAX_TOKENS).get();
  return snap.docs
    .filter((d) => typeof d.data().token === "string" && (d.data().updated_at?.toMillis?.() ?? now.getTime()) >= since)
    .map((d) => ({ref: d.ref, token: String(d.data().token)}));
}

export async function hasPushDevice(db: Firestore, uid: string, now = new Date()): Promise<boolean> {
  return (await activePushTokens(db, uid, now)).length > 0;
}

export async function sendPush(
  db: Firestore,
  messenger: PushMessenger,
  job: NotificationJob,
  appUrl = "https://clinic.orbyteza.com",
): Promise<SendResult> {
  const tokens = await activePushTokens(db, job.recipient);
  if (!tokens.length) throw new ProviderError("The patient has not turned on app notifications on any device", false);
  // Reminder text only: never a diagnosis, prescription or lab value.
  const response = await messenger.sendEachForMulticast({
    tokens: tokens.map((t) => t.token),
    notification: {title: job.subject || job.clinicName, body: job.message.slice(0, 500)},
    data: {kind: "reminder", event: job.event ?? "appointment_reminder", link: "/home"},
    android: {priority: "high", notification: {channelId: "reminders", tag: job.event ?? "reminder"}},
    apns: {payload: {aps: {sound: "default"}}},
    webpush: {fcmOptions: {link: `${appUrl.replace(/\/$/, "")}/home`}},
  });
  const gone = response.responses
    .map((r, i) => (!r.success && GONE.has(r.error?.code ?? "") ? tokens[i].ref : null))
    .filter((ref) => ref !== null);
  await Promise.all(gone.map((ref) => ref.delete()));
  const ok = response.responses.find((r) => r.success);
  if (ok) return {provider: "fcm", messageId: ok.messageId ?? "", acceptedStatus: "accepted"};
  const retryable = response.responses.some((r) => !GONE.has(r.error?.code ?? ""));
  throw new ProviderError(
    retryable ? "Firebase Cloud Messaging is unavailable; it will retry" : "The patient's app notification tokens have expired",
    retryable,
  );
}

/** Registers or removes this device's push token for the signed-in user. */
export function createPushTokenHandler(db: Firestore, now: () => Date = () => new Date()) {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const input = request.data ?? {};
    const token = typeof input.token === "string" ? input.token.trim() : "";
    if (!token || token.length > 4096 || /\s/.test(token)) throw new HttpsError("invalid-argument", "A device token is required");
    const ref = db.doc(`users/${request.auth.uid}/push_tokens/${tokenId(token)}`);
    if (input.action === "remove") {
      await ref.delete();
      return {status: "removed"};
    }
    if (input.action !== "register") throw new HttpsError("invalid-argument", "Unsupported action");
    const platform = String(input.platform ?? "");
    if (!(PUSH_PLATFORMS as readonly string[]).includes(platform)) throw new HttpsError("invalid-argument", "Unsupported platform");
    const existing = await db.collection(`users/${request.auth.uid}/push_tokens`).limit(MAX_TOKENS + 1).get();
    if (existing.size >= MAX_TOKENS && !existing.docs.some((d) => d.id === ref.id)) {
      // Drop the oldest device rather than refuse the new one.
      const oldest = existing.docs.sort((a, b) =>
        (a.data().updated_at?.toMillis?.() ?? 0) - (b.data().updated_at?.toMillis?.() ?? 0))[0];
      await oldest.ref.delete();
    }
    await ref.set({
      token, platform,
      locale: typeof input.locale === "string" ? input.locale.slice(0, 16) : "",
      updated_at: now(),
      ...(existing.docs.some((d) => d.id === ref.id) ? {} : {created_at: now()}),
    }, {merge: true});
    return {status: "registered"};
  };
}

export const pushTokenCommand = onCall({region: "asia-south1"}, (request) =>
  createPushTokenHandler(getFirestore())({auth: request.auth, data: request.data}));
