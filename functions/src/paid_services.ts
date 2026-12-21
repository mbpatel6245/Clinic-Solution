import {FieldValue, type Firestore} from "firebase-admin/firestore";
import {billingClinicId} from "./branches.js";
import {usageMonth} from "./entitlements.js";

/**
 * The product owner's control over every service that costs money per use.
 *
 * - platform_settings/paid_services  (owner, from the app)
 *     services.<service> = {enabled, monthly_limit, blocked_clinics}
 * - clinics/{id}/paid_usage/{yyyymm}   (server) uses per service this month
 * - paid_usage/{yyyymm}                (server) totals across the platform
 *
 * Message channels also obey platform_settings/notifications.channels, which
 * the same owner page writes. A missing setting keeps the service on with no
 * limit, so nothing changes until the owner changes it.
 *
 * Branches share their main clinic's switch, block and monthly limit.
 */

export const PAID_SERVICES = ["whatsapp", "sms", "email", "ai", "video", "invoice_payments"] as const;
export type PaidService = typeof PAID_SERVICES[number];
export type PaidDecision = "ok" | "service_off" | "clinic_blocked" | "limit_reached";

export interface ServiceRule {
  enabled: boolean;
  /** Uses allowed per clinic per calendar month (UTC); 0 = no limit. */
  monthlyLimit: number;
  blocked: string[];
}

const MAX_LIMIT = 1_000_000;

export function isPaidService(value: unknown): value is PaidService {
  return typeof value === "string" && (PAID_SERVICES as readonly string[]).includes(value);
}

export function serviceRule(settings: unknown, service: PaidService): ServiceRule {
  const services = (settings as {services?: Record<string, unknown>} | undefined)?.services;
  const raw = (services && typeof services === "object" ? services[service] : undefined) as
    Record<string, unknown> | undefined;
  const limit = Number(raw?.monthly_limit ?? 0);
  return {
    enabled: raw?.enabled !== false,
    monthlyLimit: Number.isSafeInteger(limit) && limit > 0 ? Math.min(limit, MAX_LIMIT) : 0,
    blocked: Array.isArray(raw?.blocked_clinics) ? raw!.blocked_clinics.map(String) : [],
  };
}

/** Whether one more use is allowed. A use without a clinic (account emails) is never limited per clinic. */
export function decide(rule: ServiceRule, clinicId: string | undefined, usedThisMonth: number): PaidDecision {
  if (!rule.enabled) return "service_off";
  if (!clinicId) return "ok";
  if (rule.blocked.includes(clinicId)) return "clinic_blocked";
  if (rule.monthlyLimit > 0 && usedThisMonth >= rule.monthlyLimit) return "limit_reached";
  return "ok";
}

/** The clinic whose switch, block and allowance apply: a branch uses its main clinic. */
async function accountClinic(db: Firestore, clinicId: string): Promise<string> {
  const clinic = await db.doc(`clinics/${clinicId}`).get();
  return clinic.exists ? billingClinicId(clinic.data(), clinicId) : clinicId;
}

export async function checkPaidService(db: Firestore, service: PaidService, clinicId?: string,
  now = new Date()): Promise<PaidDecision> {
  const root = clinicId ? await accountClinic(db, clinicId) : undefined;
  const [settings, usage] = await db.getAll(
    db.doc("platform_settings/paid_services"),
    db.doc(root ? `clinics/${root}/paid_usage/${usageMonth(now)}` : `paid_usage/${usageMonth(now)}`),
  );
  const rule = serviceRule(settings.data(), service);
  // Checked before the use and counted after it, so a burst can go a few over.
  return decide(rule, root, root ? Number(usage.data()?.[service] ?? 0) : 0);
}

/** Counts uses for the clinic's month and the platform total. Never throws: counting must not undo a send. */
export async function recordPaidUsage(db: Firestore, service: PaidService, clinicId?: string,
  count = 1, now = new Date()): Promise<void> {
  try {
    const month = usageMonth(now);
    const values = {[service]: FieldValue.increment(count), month, updated_at: FieldValue.serverTimestamp()};
    const writes = [db.doc(`paid_usage/${month}`).set(values, {merge: true})];
    if (clinicId) {
      const root = await accountClinic(db, clinicId);
      writes.push(db.doc(`clinics/${root}/paid_usage/${month}`).set(values, {merge: true}));
    }
    await Promise.all(writes);
  } catch {
    // Usage numbers are for the owner's view; a lost count is not worth a failed message.
  }
}

/** Uses per service for one usage document, with every service present. */
export function usageCounts(data: Record<string, unknown> | undefined): Record<PaidService, number> {
  return Object.fromEntries(PAID_SERVICES.map((s) => {
    const n = Number(data?.[s] ?? 0);
    return [s, Number.isFinite(n) ? n : 0];
  })) as Record<PaidService, number>;
}
