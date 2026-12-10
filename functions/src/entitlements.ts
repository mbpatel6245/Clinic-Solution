import type {DocumentData} from "firebase-admin/firestore";

const ACTIVE = ["authenticated", "active", "pending"];

/**
 * Whether a clinic's plan includes a feature such as "ai_drafts".
 * Until the platform owner sets `enforce_plans: true` in
 * platform_settings/billing, existing clinics keep every feature, so turning
 * on billing never locks a running clinic out by surprise.
 */
export function planAllows(billing: DocumentData | undefined, subscription: DocumentData | undefined, feature: string): boolean {
  if (billing?.enforce_plans !== true) return true;
  if (!subscription || !ACTIVE.includes(String(subscription.status ?? ""))) return false;
  const plan = billing.plans?.[String(subscription.plan_code ?? "")];
  return plan?.features?.[feature] === true;
}
