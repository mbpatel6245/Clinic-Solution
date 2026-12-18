import {FieldValue, type Firestore} from "firebase-admin/firestore";
import {NOTIFICATION_CHANNELS, phoneKey, type NotificationChannel} from "./notification_provider.js";

/**
 * Platform-wide channel switches and WhatsApp opt-outs.
 *
 * The platform owner can switch each channel off for every clinic from
 * Global notifications (platform_settings/notifications.channels). A channel
 * with no saved switch is on, so existing setups keep working.
 *
 * Meta requires businesses to honour opt-out requests. When a patient replies
 * STOP to the clinic's WhatsApp number, MSG91 forwards the reply to
 * msg91DeliveryWebhook, which records whatsapp_opt_outs/{phone}; further
 * WhatsApp reminders to that number are skipped until they reply START.
 */

export function channelSwitches(value: unknown): Record<NotificationChannel, boolean> {
  const raw = value && typeof value === "object" ? value as Record<string, unknown> : {};
  return Object.fromEntries(NOTIFICATION_CHANNELS.map((c) => [c, raw[c] !== false])) as Record<NotificationChannel, boolean>;
}

const STOP = /^\s*(stop|stop all|unsubscribe|quit|opt ?out|band karo|बंद)\s*[.!]?\s*$/i;
const START = /^\s*(start|unstop|subscribe|opt ?in)\s*[.!]?\s*$/i;

export function replyIntent(text: string): "stop" | "start" | "" {
  if (STOP.test(text)) return "stop";
  if (START.test(text)) return "start";
  return "";
}

const optOutRef = (db: Firestore, phone: string) => db.doc(`whatsapp_opt_outs/${phone}`);

export async function isWhatsappOptOut(db: Firestore, recipient: string, countryCode = "91"): Promise<boolean> {
  const phone = phoneKey(recipient, countryCode);
  if (!phone) return false;
  return (await optOutRef(db, phone).get()).exists;
}

/** Records a STOP/START reply. Returns what changed, or "" for other replies. */
export async function recordWhatsappReply(
  db: Firestore, from: string, text: string, countryCode = "91", now = new Date(),
): Promise<"stop" | "start" | ""> {
  const phone = phoneKey(from, countryCode);
  const intent = replyIntent(text);
  if (!phone || !intent) return "";
  if (intent === "stop") {
    await optOutRef(db, phone).set({phone, source: "whatsapp_reply", created_at: now, updated_at: FieldValue.serverTimestamp()});
  } else {
    await optOutRef(db, phone).delete();
  }
  return intent;
}
