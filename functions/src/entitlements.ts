import type {DocumentData} from "firebase-admin/firestore";

const ACTIVE = ["authenticated", "active", "pending"];

/**
 * Whether a paid plan applies now. A subscription whose paid cycles are all
 * used up (`completed`) still applies until the end of the period it paid for.
 */
export function planInEffect(subscription: DocumentData, nowMs: number = Date.now()): boolean {
  const status = String(subscription.status ?? "");
  if (ACTIVE.includes(status)) return true;
  return status === "completed" && Number(subscription.current_end ?? 0) * 1000 > nowMs;
}

/** The plan code a clinic without a paid plan falls back to. */
export const FREE_PLAN = "free";

/** A plan or limits the platform owner gave the clinic, while it lasts. */
export function planGrant(subscription: DocumentData | undefined, nowMs: number = Date.now()): DocumentData | null {
  const grant = subscription?.override;
  if (!grant || typeof grant !== "object") return null;
  const until = Number(grant.until ?? 0);
  return until > 0 && until * 1000 <= nowMs ? null : grant;
}

const monthly = (plan: DocumentData | undefined) =>
  Number(plan?.amount_paise ?? 0) / (plan?.interval === "yearly" ? 12 : 1);

/**
 * The code of the plan that applies to a clinic: the better of its active
 * paid plan and a plan the owner granted, otherwise the Free plan when the
 * platform offers one, otherwise none.
 */
export function effectivePlanCode(billing: DocumentData | undefined, subscription: DocumentData | undefined,
  nowMs: number = Date.now()): string | null {
  const plans = billing?.plans ?? {};
  const paid = subscription && planInEffect(subscription, nowMs) ? String(subscription.plan_code ?? "") : "";
  const granted = String(planGrant(subscription, nowMs)?.plan_code ?? "");
  if (plans[granted] && (!plans[paid] || monthly(plans[granted]) >= monthly(plans[paid]))) return granted;
  if (plans[paid]) return paid;
  const free = plans[FREE_PLAN];
  return free && free.active !== false ? FREE_PLAN : null;
}

/** The plan that applies, with any limits the owner set for this clinic on top. */
export function effectivePlan(billing: DocumentData | undefined, subscription: DocumentData | undefined,
  nowMs: number = Date.now()): DocumentData | null {
  const code = effectivePlanCode(billing, subscription, nowMs);
  const plan = code ? billing!.plans[code] : null;
  const limits = planGrant(subscription, nowMs)?.limits;
  if (!limits || Object.keys(limits).length === 0) return plan;
  return {...(plan ?? {}), limits: {...(plan?.limits ?? {}), ...limits}};
}

/**
 * Whether a clinic's plan includes a feature such as "ai_drafts".
 * Until the platform owner sets `enforce_plans: true` in
 * platform_settings/billing, existing clinics keep every feature, so turning
 * on billing never locks a running clinic out by surprise.
 */
export function planAllows(billing: DocumentData | undefined, subscription: DocumentData | undefined, feature: string): boolean {
  if (billing?.enforce_plans !== true) return true;
  return effectivePlan(billing, subscription)?.features?.[feature] === true;
}

/**
 * A numeric limit such as "doctors", "staff" or "clinical_records_per_month",
 * or null when there is no limit (plans not enforced, or the plan sets none).
 * A clinic with no plan at all while plans are enforced gets 0.
 */
export function planLimit(billing: DocumentData | undefined, subscription: DocumentData | undefined, key: string): number | null {
  if (billing?.enforce_plans !== true) return null;
  const plan = effectivePlan(billing, subscription);
  if (!plan) return 0;
  const value = plan.limits?.[key];
  return typeof value === "number" && Number.isFinite(value) && value >= 0 ? value : null;
}

/** Usage month as yyyymm in UTC, the same value the security rules compute. */
export const usageMonth = (d: Date) => d.getUTCFullYear() * 100 + d.getUTCMonth() + 1;

const DOCTOR_ROLES = ["doctor", "physician"];
const ADMIN_ROLES = ["admin", "owner", "clinicadmin", "clinicowner"];
const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]/g, "");

/** Whether a member with these roles counts as a doctor or as staff. */
export function seatKind(roles: unknown[]): "doctors" | "staff" | null {
  const r = roles.map(norm);
  if (r.some((x) => DOCTOR_ROLES.includes(x))) return "doctors";
  if (r.length && r.every((x) => ADMIN_ROLES.includes(x))) return null;
  return "staff";
}
