import {billingClinicId} from "./branches.js";
import {createHash, createHmac, timingSafeEqual} from "node:crypto";
import {FieldValue, Timestamp, getFirestore, type DocumentData, type Firestore} from "firebase-admin/firestore";
import {defineSecret} from "firebase-functions/params";
import {HttpsError, onCall, onRequest} from "firebase-functions/v2/https";
import {logger} from "firebase-functions/v2";
import {actorFor, roles} from "./patient_portal.js";
import {MAX_FEE_PAISE, MIN_FEE_PAISE, PAYOUT_HOLD_MS} from "./video_fees.js";
import {checkPaidService, recordPaidUsage} from "./paid_services.js";
import {creditSettings, walletCredit} from "./ai_credits.js";
import {videoCreditSettings} from "./video_credits.js";

/**
 * Razorpay payments, server side only.
 *
 * - Invoice payments use Razorpay Payment Links, so every device (web,
 *   Android, iOS, Windows, macOS, Linux) pays on Razorpay's hosted page and
 *   no card data touches the app.
 * - Clinic plans use Razorpay Subscriptions; plans live in
 *   platform_settings/billing and only the platform owner edits them.
 * - Money is recorded only from signed webhooks, never from the client.
 */

const REGION = "asia-south1";
const norm = (v: unknown) => String(v ?? "").toLowerCase().replace(/[\s_-]/g, "");
const ACCOUNTS = ["accountant", "accounts"];
const LINK_DAYS = 7;
/** A pending checkout older than this is replaced, so a stale link never charges. */
const SUBSCRIPTION_CHECKOUT_HOURS = 24;

export interface RazorpayApi {
  createPaymentLink(body: Record<string, unknown>): Promise<{id: string; short_url: string; status: string}>;
  cancelPaymentLink(id: string): Promise<void>;
  createSubscription(body: Record<string, unknown>): Promise<{id: string; short_url: string; status: string}>;
  cancelSubscription(id: string, atCycleEnd: boolean): Promise<{status: string}>;
  fetchSubscription(id: string): Promise<Record<string, any>>;
  /** Razorpay invoices of a subscription; paid ones carry the payment id. */
  subscriptionInvoices(id: string): Promise<Array<Record<string, any>>>;
  /** Razorpay Route: sends part of a captured payment to a linked account. */
  transferPayment(paymentId: string, body: Record<string, unknown>): Promise<{items?: Array<{id: string}>}>;
  refundPayment(paymentId: string, body: Record<string, unknown>): Promise<{id: string; status?: string}>;
}

/** Razorpay's explanation without anything that could identify a customer. */
export function safeProviderText(value: unknown): string {
  return String(value ?? "").replace(/\S*@\S*/g, "[hidden]").replace(/\+?\d[\d\s-]{2,}\d/g, "[hidden]").slice(0, 200);
}

export function razorpayHttp(keyId: string, keySecret: string, fetcher: typeof fetch = fetch): RazorpayApi {
  const auth = "Basic " + Buffer.from(`${keyId}:${keySecret}`).toString("base64");
  const call = async (path: string, body?: Record<string, unknown>) => {
    const response = await fetcher(`https://api.razorpay.com/v1/${path}`, {
      method: body ? "POST" : "GET",
      headers: {"Authorization": auth, ...(body ? {"Content-Type": "application/json"} : {})},
      ...(body ? {body: JSON.stringify(body)} : {}),
      signal: AbortSignal.timeout(15000),
    });
    const json = await response.json().catch(() => ({})) as Record<string, any>;
    if (!response.ok) {
      logger.warn("Razorpay request failed", {
        path: path.split(/[/?]/)[0], status: response.status, code: json?.error?.code,
        field: json?.error?.field, reason: json?.error?.reason, detail: safeProviderText(json?.error?.description),
      });
      throw new HttpsError(response.status >= 500 ? "unavailable" : "failed-precondition", "payment-provider-rejected");
    }
    return json;
  };
  return {
    createPaymentLink: async (body) => await call("payment_links", body) as never,
    cancelPaymentLink: async (id) => {
      await call(`payment_links/${encodeURIComponent(id)}/cancel`, {});
    },
    createSubscription: async (body) => await call("subscriptions", body) as never,
    cancelSubscription: async (id, atCycleEnd) =>
      await call(`subscriptions/${encodeURIComponent(id)}/cancel`, {cancel_at_cycle_end: atCycleEnd ? 1 : 0}) as never,
    fetchSubscription: async (id) => await call(`subscriptions/${encodeURIComponent(id)}`),
    subscriptionInvoices: async (id) => {
      const json = await call(`invoices?subscription_id=${encodeURIComponent(id)}&count=100`);
      return Array.isArray(json.items) ? json.items : [];
    },
    transferPayment: async (paymentId, body) =>
      await call(`payments/${encodeURIComponent(paymentId)}/transfers`, body) as never,
    refundPayment: async (paymentId, body) =>
      await call(`payments/${encodeURIComponent(paymentId)}/refund`, body) as never,
  };
}

const id = (value: unknown, label: string): string => {
  if (typeof value !== "string" || !/^[A-Za-z0-9_-]{1,128}$/.test(value)) {
    throw new HttpsError("invalid-argument", `Invalid ${label}`);
  }
  return value;
};

/** Invoice total in paise from the stored lines, never from the client. */
export function invoicePaise(invoice: DocumentData): {total: number; paid: number; balance: number} {
  const lines = Array.isArray(invoice.lines) ? invoice.lines : [];
  const rupees = (v: unknown) => {
    const n = typeof v === "number" ? v : Number(v);
    return Number.isFinite(n) ? n : 0;
  };
  const total = Math.round(lines.reduce((sum: number, line: any) => sum + rupees(line?.amount), 0) * 100);
  const paid = Math.round(rupees(invoice.amount_paid) * 100);
  return {total, paid, balance: Math.max(0, total - paid)};
}

export type BillingPlan = {
  name: string; razorpay_plan_id: string; amount_paise: number; interval: string;
  active?: boolean; total_count?: number; features?: Record<string, boolean>;
};

/**
 * keyId returns the public Razorpay key id, which the app needs to open
 * Razorpay Checkout in place (web dialog, Android/iOS SDK). It is not secret.
 */
export function createPaymentHandler(db: Firestore, api: () => RazorpayApi, now: () => Date = () => new Date(),
  keyId: () => string = () => "") {
  return async (request: {auth?: {uid: string} | null; data: Record<string, unknown>}) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const uid = request.auth.uid, input = request.data ?? {};
    const clinicId = id(input.clinicId, "clinic");
    const action = String(input.action ?? "");
    const clinicRef = db.doc(`clinics/${clinicId}`);
    const [userDoc, clinicDoc] = await db.getAll(db.doc(`users/${uid}`), clinicRef);
    const actor = actorFor(uid, userDoc.data(), clinicDoc.data(), clinicId);
    const accounts = !actor.patient && roles(userDoc.data()!, clinicId).some((r) => ACCOUNTS.includes(norm(r)));
    // The clinic's own setting, off unless an administrator turned it on.
    const collectingDoctor = !actor.patient && clinicDoc.data()?.doctors_collect_payment === true &&
      roles(userDoc.data()!, clinicId).some((r) => ["doctor", "physician"].includes(norm(r)));
    const clinicName = String(clinicDoc.data()?.name ?? "Clinic").slice(0, 80);
    const audit = (what: string, extra: Record<string, unknown>) =>
      clinicRef.collection("audit_logs").add({action: what, actor_id: uid, ...extra, created_at: FieldValue.serverTimestamp()});

    if (action === "invoiceLink") {
      const invoiceId = id(input.invoiceId, "invoice");
      const invoiceDoc = await clinicRef.collection("invoices").doc(invoiceId).get();
      const invoice = invoiceDoc.data();
      const ownInvoice = actor.patient && invoice?.patient_id === uid;
      if (!invoice || !(actor.admin || actor.reception || accounts || collectingDoctor || ownInvoice)) {
        throw new HttpsError("not-found", "Invoice not found");
      }
      const {balance, paid} = invoicePaise(invoice);
      if (invoice.status === "cancelled") throw new HttpsError("failed-precondition", "bill-cancelled");
      if (balance < 100) throw new HttpsError("failed-precondition", "nothing-to-pay");
      // Razorpay's fee on invoice payments is paid by Uvilo: the owner can
      // switch online invoice payments off, block a clinic or cap its links.
      const paidService = await checkPaidService(db, "invoice_payments", clinicId, now());
      if (paidService !== "ok") throw new HttpsError("failed-precondition", `paid-service-${paidService}`);
      const nowMs = now().getTime();
      const links = await clinicRef.collection("payment_links").where("invoice_id", "==", invoiceId).get();
      const reusable = links.docs.map((d) => d.data()).find((l) =>
        l.status === "created" && l.amount_paise === balance && l.paid_before_paise === paid &&
        Number(l.expire_by) * 1000 > nowMs + 30 * 60 * 1000);
      if (reusable) return {linkId: reusable.link_id, url: reusable.short_url, amountPaise: balance, reused: true};
      const expireBy = Math.floor(nowMs / 1000) + LINK_DAYS * 86400;
      const reference = createHash("sha256").update(`${clinicId}/${invoiceId}/${paid}/${nowMs}`).digest("hex").slice(0, 32);
      const link = await api().createPaymentLink({
        amount: balance, currency: "INR", accept_partial: false, reference_id: reference,
        description: `${clinicName} invoice`.slice(0, 200), expire_by: expireBy,
        // The clinic shares the link or QR itself: no patient details leave Firestore.
        notify: {sms: false, email: false}, reminder_enable: false,
        notes: {clinic_id: clinicId, invoice_id: invoiceId, kind: "invoice"},
      });
      await clinicRef.collection("payment_links").doc(id(link.id, "link")).set({
        link_id: link.id, invoice_id: invoiceId, patient_id: String(invoice.patient_id ?? ""),
        amount_paise: balance, paid_before_paise: paid, currency: "INR", status: link.status || "created",
        short_url: link.short_url, reference_id: reference, expire_by: expireBy,
        created_by: uid, created_at: FieldValue.serverTimestamp(),
      });
      await audit("payment_link_created", {invoice_id: invoiceId, link_id: link.id, amount_paise: balance});
      await recordPaidUsage(db, "invoice_payments", clinicId, 1, now());
      return {linkId: link.id, url: link.short_url, amountPaise: balance, reused: false};
    }

    if (action === "cancelInvoice") {
      // The bill stays on record as cancelled. Money already received cannot
      // be hidden this way: a bill with any payment is refused.
      const invoiceId = id(input.invoiceId, "invoice");
      const reason = typeof input.reason === "string" ? input.reason.trim() : "";
      if (actor.patient || !(actor.admin || actor.reception || accounts)) {
        throw new HttpsError("permission-denied", "Only billing staff can cancel a bill");
      }
      if (reason.length < 3 || reason.length > 300) throw new HttpsError("invalid-argument", "Write why the bill is cancelled");
      const invoiceRef = clinicRef.collection("invoices").doc(invoiceId);
      const openLinks = await db.runTransaction(async (tx) => {
        const [invoiceDoc, links] = await Promise.all([
          tx.get(invoiceRef), tx.get(clinicRef.collection("payment_links").where("invoice_id", "==", invoiceId)),
        ]);
        const invoice = invoiceDoc.data();
        if (!invoice) throw new HttpsError("not-found", "Invoice not found");
        if (invoice.status === "cancelled") return [];
        if (invoicePaise(invoice).paid > 0) throw new HttpsError("failed-precondition", "bill-has-payment");
        tx.update(invoiceRef, {
          status: "cancelled", cancelled_at: FieldValue.serverTimestamp(), cancelled_by: uid, cancel_reason: reason,
          // Stored sums (owner dashboard) must not count it. The lines keep the amounts.
          total: 0, balance: 0, updated_at: FieldValue.serverTimestamp(),
        });
        tx.create(clinicRef.collection("audit_logs").doc(), {
          action: "invoice_cancelled", actor_id: uid, invoice_id: invoiceId, reason, created_at: FieldValue.serverTimestamp(),
        });
        const open = links.docs.filter((d) => d.data().status === "created");
        for (const link of open) tx.update(link.ref, {status: "superseded"});
        return open.map((d) => d.id);
      });
      for (const linkId of openLinks) {
        // If this fails, a late payment is still recorded by the webhook.
        await (async () => api().cancelPaymentLink(linkId))()
          .catch(() => logger.warn("Could not cancel the payment link of a cancelled bill"));
      }
      return {status: "cancelled"};
    }

    if (action === "syncSubscription") {
      // Reads the plan's state from Razorpay itself, so Billing is right even
      // when a webhook was missed or rejected. Nothing here moves money.
      if (!actor.admin || actor.patient) throw new HttpsError("permission-denied", "Only clinic administrators manage the plan");
      const subRef = clinicRef.collection("billing").doc("subscription");
      const current = (await subRef.get()).data();
      if (!current?.subscription_id) return {status: "none"};
      const subscriptionId = String(current.subscription_id);
      const sub = await api().fetchSubscription(subscriptionId);
      const status = String(sub?.status ?? "");
      if (sub?.id !== subscriptionId || !SUB_STATES.includes(status)) return {status: String(current.status ?? "")};
      await subRef.update({
        status, last_event: "sync", last_event_at: Math.floor(now().getTime() / 1000),
        current_start: Number(sub.current_start ?? 0) || null,
        current_end: Number(sub.current_end ?? 0) || null,
        updated_at: FieldValue.serverTimestamp(),
      });
      if (["authenticated", "active"].includes(status)) {
        await clinicRef.set({record_quota_blocked_month: FieldValue.delete()}, {merge: true});
      }
      let recorded = 0;
      for (const invoice of await api().subscriptionInvoices(subscriptionId)) {
        const paymentId = String(invoice?.payment_id ?? "");
        const amount = Number(invoice?.amount_paid ?? 0);
        if (invoice?.status !== "paid" || invoice?.subscription_id !== subscriptionId ||
          !/^pay_[A-Za-z0-9]{1,60}$/.test(paymentId) || !Number.isSafeInteger(amount) || amount <= 0) continue;
        const paymentRef = clinicRef.collection("billing_payments").doc(paymentId);
        if ((await paymentRef.get()).exists) continue;
        const paidAt = Number(invoice.paid_at ?? 0);
        await paymentRef.set({
          subscription_id: subscriptionId, amount_paise: amount, method: "",
          plan_code: current.plan_code ?? "",
          received_at: paidAt > 0 ? Timestamp.fromMillis(paidAt * 1000) : FieldValue.serverTimestamp(),
        });
        recorded++;
      }
      if (status !== current.status || recorded > 0) {
        await audit("subscription_synced", {subscription_id: subscriptionId, status, payments_recorded: recorded});
      }
      return {status};
    }

    if (action === "startSubscription" || action === "cancelSubscription") {
      if (!actor.admin || actor.patient) throw new HttpsError("permission-denied", "Only clinic administrators manage the plan");
      if (billingClinicId(clinicDoc.data(), clinicId) !== clinicId) {
        throw new HttpsError("failed-precondition", "branch-uses-main-plan");
      }
      const subRef = clinicRef.collection("billing").doc("subscription");
      const current = (await subRef.get()).data();
      if (action === "cancelSubscription") {
        if (!current?.subscription_id || !["authenticated", "active", "pending"].includes(String(current.status))) {
          throw new HttpsError("failed-precondition", "no-active-plan");
        }
        await api().cancelSubscription(current.subscription_id, true);
        await subRef.update({cancel_at_cycle_end: true, cancel_requested_by: uid, cancel_requested_at: FieldValue.serverTimestamp()});
        await audit("subscription_cancel_requested", {subscription_id: current.subscription_id});
        return {status: "cancelRequested"};
      }
      const planCode = id(input.planCode, "plan");
      const plans = ((await db.doc("platform_settings/billing").get()).data()?.plans ?? {}) as Record<string, BillingPlan>;
      const plan = plans[planCode];
      if (!plan || plan.active === false || !plan.razorpay_plan_id) throw new HttpsError("not-found", "plan-unavailable");
      const status = String(current?.status ?? "");
      if (["authenticated", "active", "pending"].includes(status) && !current?.cancel_at_cycle_end) {
        throw new HttpsError("failed-precondition", "already-subscribed");
      }
      const createdMs = current?.created_at instanceof Timestamp ? current.created_at.toMillis() : 0;
      if (status === "created" && current?.plan_code === planCode &&
        now().getTime() - createdMs < SUBSCRIPTION_CHECKOUT_HOURS * 3600 * 1000) {
        return {subscriptionId: current.subscription_id, url: current.short_url, reused: true, keyId: keyId()};
      }
      const sub = await api().createSubscription({
        plan_id: plan.razorpay_plan_id, total_count: plan.total_count ?? 120, quantity: 1, customer_notify: 1,
        notes: {clinic_id: clinicId, plan_code: planCode},
      });
      await subRef.set({
        subscription_id: id(sub.id, "subscription"), plan_code: planCode, plan_name: plan.name,
        amount_paise: plan.amount_paise, interval: plan.interval, status: sub.status || "created",
        short_url: sub.short_url, cancel_at_cycle_end: false, started_by: uid,
        created_at: FieldValue.serverTimestamp(), last_event_at: 0,
        // A plan or limits the owner gave this clinic outlive a new checkout.
        ...(current?.override ? {override: current.override} : {}),
      });
      await audit("subscription_started", {subscription_id: sub.id, plan_code: planCode});
      return {subscriptionId: sub.id, url: sub.short_url, reused: false, keyId: keyId()};
    }
    if (action === "setVideoFee") {
      if (!actor.admin || actor.patient) throw new HttpsError("permission-denied", "Only clinic administrators set fees");
      const rupees = Number(input.feeRupees);
      const fee = Math.round(rupees * 100);
      if (!Number.isFinite(rupees) || (fee !== 0 && (fee < MIN_FEE_PAISE || fee > MAX_FEE_PAISE))) {
        throw new HttpsError("invalid-argument", "fee-out-of-range");
      }
      await clinicRef.collection("billing").doc("video_fees").set(
        {fee_paise: fee, updated_by: uid, updated_at: FieldValue.serverTimestamp()}, {merge: true});
      await audit("video_fee_set", {fee_paise: fee});
      return {feePaise: fee};
    }

    if (action === "aiCreditsLink") {
      // A top-up pack of AI credits, paid on Razorpay's hosted page. The
      // credits go to the main clinic's wallet when the webhook says paid.
      if (actor.patient || !(actor.admin || accounts)) throw new HttpsError("permission-denied", "Not allowed");
      const packId = id(input.packId, "pack");
      const settings = creditSettings((await db.doc("platform_settings/ai_credits").get()).data());
      const pack = settings.packs.find((p) => p.id === packId);
      if (!settings.enabled || !pack) throw new HttpsError("failed-precondition", "pack-unavailable");
      const root = billingClinicId(clinicDoc.data(), clinicId);
      const rootRef = db.doc(`clinics/${root}`);
      const nowMs = now().getTime();
      const links = await rootRef.collection("payment_links").where("pack_id", "==", pack.id).get();
      const reusable = links.docs.map((d) => d.data()).find((l) =>
        l.kind === "ai_credits" && l.status === "created" && l.amount_paise === pack.amount_paise &&
        l.credits === pack.credits && Number(l.expire_by) * 1000 > nowMs + 30 * 60 * 1000);
      if (reusable) {
        return {linkId: reusable.link_id, url: reusable.short_url, amountPaise: pack.amount_paise, credits: pack.credits, clinicId: root, reused: true};
      }
      const expireBy = Math.floor(nowMs / 1000) + 86400;
      const reference = createHash("sha256").update(`${root}/ai_credits/${pack.id}/${nowMs}`).digest("hex").slice(0, 32);
      const link = await api().createPaymentLink({
        amount: pack.amount_paise, currency: "INR", accept_partial: false, reference_id: reference,
        description: `Uvilo AI credits: ${pack.credits} for ${clinicName}`.slice(0, 200), expire_by: expireBy,
        notify: {sms: false, email: false}, reminder_enable: false,
        notes: {clinic_id: root, pack_id: pack.id, kind: "ai_credits"},
      });
      await rootRef.collection("payment_links").doc(id(link.id, "link")).set({
        link_id: link.id, kind: "ai_credits", pack_id: pack.id, credits: pack.credits,
        amount_paise: pack.amount_paise, currency: "INR", status: link.status || "created",
        short_url: link.short_url, reference_id: reference, expire_by: expireBy,
        created_by: uid, created_at: FieldValue.serverTimestamp(),
      });
      await rootRef.collection("audit_logs").add({
        action: "ai_credits_link_created", actor_id: uid, link_id: link.id, pack_id: pack.id,
        credits: pack.credits, amount_paise: pack.amount_paise, created_at: FieldValue.serverTimestamp(),
      });
      return {linkId: link.id, url: link.short_url, amountPaise: pack.amount_paise, credits: pack.credits, clinicId: root, reused: false};
    }

    if (action === "videoCreditsLink") {
      // A pack of extra video visits, paid on Razorpay's hosted page and
      // added to the main clinic's wallet when the webhook says paid.
      if (actor.patient || !(actor.admin || accounts)) throw new HttpsError("permission-denied", "Not allowed");
      const packId = id(input.packId, "pack");
      const settings = videoCreditSettings((await db.doc("platform_settings/video_credits").get()).data());
      const pack = settings.packs.find((p) => p.id === packId);
      if (!settings.enabled || !pack) throw new HttpsError("failed-precondition", "pack-unavailable");
      const root = billingClinicId(clinicDoc.data(), clinicId);
      const rootRef = db.doc(`clinics/${root}`);
      const nowMs = now().getTime();
      const links = await rootRef.collection("payment_links").where("pack_id", "==", pack.id).get();
      const reusable = links.docs.map((d) => d.data()).find((l) =>
        l.kind === "video_credits" && l.status === "created" && l.amount_paise === pack.amount_paise &&
        l.visits === pack.visits && Number(l.expire_by) * 1000 > nowMs + 30 * 60 * 1000);
      if (reusable) {
        return {linkId: reusable.link_id, url: reusable.short_url, amountPaise: pack.amount_paise, visits: pack.visits, clinicId: root, reused: true};
      }
      const expireBy = Math.floor(nowMs / 1000) + 86400;
      const reference = createHash("sha256").update(`${root}/video_credits/${pack.id}/${nowMs}`).digest("hex").slice(0, 32);
      const link = await api().createPaymentLink({
        amount: pack.amount_paise, currency: "INR", accept_partial: false, reference_id: reference,
        description: `Uvilo video visits: ${pack.visits} for ${clinicName}`.slice(0, 200), expire_by: expireBy,
        notify: {sms: false, email: false}, reminder_enable: false,
        notes: {clinic_id: root, pack_id: pack.id, kind: "video_credits"},
      });
      await rootRef.collection("payment_links").doc(id(link.id, "link")).set({
        link_id: link.id, kind: "video_credits", pack_id: pack.id, visits: pack.visits,
        amount_paise: pack.amount_paise, currency: "INR", status: link.status || "created",
        short_url: link.short_url, reference_id: reference, expire_by: expireBy,
        created_by: uid, created_at: FieldValue.serverTimestamp(),
      });
      await rootRef.collection("audit_logs").add({
        action: "video_credits_link_created", actor_id: uid, link_id: link.id, pack_id: pack.id,
        visits: pack.visits, amount_paise: pack.amount_paise, created_at: FieldValue.serverTimestamp(),
      });
      return {linkId: link.id, url: link.short_url, amountPaise: pack.amount_paise, visits: pack.visits, clinicId: root, reused: false};
    }

    if (action === "videoFeeLink") {
      const appointmentId = id(input.appointmentId, "appointment");
      const [appointmentDoc, roomDoc, paidDoc] = await db.getAll(
        clinicRef.collection("appointments").doc(appointmentId),
        clinicRef.collection("video_rooms").doc(appointmentId),
        clinicRef.collection("video_payments").doc(appointmentId),
      );
      const a = appointmentDoc.data();
      const own = actor.patient && a && (a.created_by === uid || a.patient_id === uid || a.patient_user_id === uid);
      if (!own) throw new HttpsError("not-found", "Appointment not found");
      const fee = roomDoc.data()?.fee as Record<string, any> | null | undefined;
      if (!fee || roomDoc.data()?.enabled === false || !["booked", "pending", "confirmed"].includes(String(a.status))) {
        throw new HttpsError("failed-precondition", "nothing-to-pay");
      }
      if (paidDoc.data()?.status === "paid") return {paid: true};
      // Paid to the clinic's UPI ID: the app shows its QR, staff confirm.
      if (fee.mode === "upi") throw new HttpsError("failed-precondition", "pay-by-upi");
      const nowMs = now().getTime();
      const links = await clinicRef.collection("payment_links").where("appointment_id", "==", appointmentId).get();
      const reusable = links.docs.map((d) => d.data()).find((l) =>
        l.kind === "video_fee" && l.status === "created" && l.amount_paise === fee.fee_paise &&
        Number(l.expire_by) * 1000 > nowMs + 10 * 60 * 1000);
      if (reusable) return {linkId: reusable.link_id, url: reusable.short_url, amountPaise: fee.fee_paise, reused: true};
      // Open until an hour after the visit, and always at least 30 minutes.
      const expireBy = Math.floor(Math.max(nowMs + 30 * 60_000, Number(fee.visit_end_ms) + 60 * 60_000) / 1000);
      const reference = createHash("sha256").update(`${clinicId}/video/${appointmentId}/${nowMs}`).digest("hex").slice(0, 32);
      const link = await api().createPaymentLink({
        amount: fee.fee_paise, currency: "INR", accept_partial: false, reference_id: reference,
        description: `${clinicName} video consultation`.slice(0, 200), expire_by: expireBy,
        notify: {sms: false, email: false}, reminder_enable: false,
        notes: {clinic_id: clinicId, appointment_id: appointmentId, kind: "video_fee"},
      });
      await clinicRef.collection("payment_links").doc(id(link.id, "link")).set({
        link_id: link.id, kind: "video_fee", appointment_id: appointmentId, patient_id: uid,
        amount_paise: fee.fee_paise, fee, currency: "INR", status: link.status || "created",
        short_url: link.short_url, reference_id: reference, expire_by: expireBy,
        created_by: uid, created_at: FieldValue.serverTimestamp(),
      });
      await audit("video_fee_link_created", {appointment_id: appointmentId, link_id: link.id, amount_paise: fee.fee_paise});
      return {linkId: link.id, url: link.short_url, amountPaise: fee.fee_paise, reused: false};
    }

    if (action === "videoFeeReceived") {
      // The patient paid the clinic's UPI ID: staff who take bill payments
      // confirm it, and then the patient can join. No money passes Uvilo.
      if (actor.patient || !(actor.admin || actor.reception || accounts || collectingDoctor)) {
        throw new HttpsError("permission-denied", "Only staff who take payments can confirm a fee");
      }
      const appointmentId = id(input.appointmentId, "appointment");
      const appointmentRef = clinicRef.collection("appointments").doc(appointmentId);
      const roomRef = clinicRef.collection("video_rooms").doc(appointmentId);
      const paidRef = clinicRef.collection("video_payments").doc(appointmentId);
      const done = await db.runTransaction(async (tx) => {
        const [appointmentDoc, roomDoc, paidDoc] = await tx.getAll(appointmentRef, roomRef, paidRef);
        const fee = roomDoc.data()?.fee as Record<string, any> | null | undefined;
        if (!appointmentDoc.exists || fee?.mode !== "upi") throw new HttpsError("failed-precondition", "nothing-to-confirm");
        if (paidDoc.data()?.status === "paid") return false;
        const visit = appointmentDoc.data() ?? {};
        tx.set(paidRef, {
          status: "paid", method: "upi_clinic", amount_paise: Number(fee.fee_paise),
          commission_percent: 0, commission_paise: 0, payout_paise: Number(fee.fee_paise),
          confirmed_by: uid, paid_at: FieldValue.serverTimestamp(),
          patient_name: String(visit.patient_name ?? "").slice(0, 120),
          scheduled_at: visit.scheduled_at ?? null,
        });
        tx.update(appointmentRef, {video_fee_status: "paid", updated_at: FieldValue.serverTimestamp()});
        return true;
      });
      if (done) await audit("video_fee_confirmed", {appointment_id: appointmentId});
      return {status: "paid"};
    }

    if (action === "videoFeeRefund") {
      if (actor.patient || !(actor.admin || accounts)) {
        throw new HttpsError("permission-denied", "Only administrators or accounts staff refund fees");
      }
      const appointmentId = id(input.appointmentId, "appointment");
      const paidRef = clinicRef.collection("video_payments").doc(appointmentId);
      const paid = (await paidRef.get()).data();
      if (paid?.status !== "paid") throw new HttpsError("failed-precondition", "nothing-to-refund");
      // A UPI fee went straight to the clinic, which gives it back itself;
      // this only records that. reverse_all takes a Route split's share back
      // from the clinic's linked account too.
      const refund = paid.method === "upi_clinic" ? null : await api().refundPayment(String(paid.payment_id), {
        amount: paid.amount_paise, reverse_all: 1, notes: {clinic_id: clinicId, appointment_id: appointmentId},
      });
      await paidRef.update({
        status: "refunded", refund_id: String(refund?.id ?? ""), refunded_by: uid, refunded_at: FieldValue.serverTimestamp(),
      });
      await clinicRef.collection("appointments").doc(appointmentId)
        .update({video_fee_status: "refunded", updated_at: FieldValue.serverTimestamp()}).catch(() => undefined);
      await audit("video_fee_refunded", {appointment_id: appointmentId, payment_id: String(paid.payment_id ?? ""), amount_paise: paid.amount_paise});
      return {status: "refunded"};
    }
    throw new HttpsError("invalid-argument", "Unsupported action");
  };
}

/** Razorpay signs the raw body with HMAC-SHA256 (hex) using the webhook secret. */
export function validRazorpaySignature(raw: Buffer, signature: string, secret: string): boolean {
  if (!signature || !secret) return false;
  const expected = Buffer.from(createHmac("sha256", secret).update(raw).digest("hex"));
  const given = Buffer.from(signature);
  return given.length === expected.length && timingSafeEqual(given, expected);
}

export type VideoTransfer = {
  clinicId: string; appointmentId: string; paymentId: string; account: string; amountPaise: number; holdUntil: number;
};

/** Sends the clinic's share to its linked account, held until a day after the visit. */
export async function sendVideoTransfer(db: Firestore, api: RazorpayApi, t: VideoTransfer, nowMs = Date.now()) {
  const ref = db.doc(`clinics/${t.clinicId}/video_payments/${t.appointmentId}`);
  try {
    const result = await api.transferPayment(t.paymentId, {transfers: [{
      account: t.account, amount: t.amountPaise, currency: "INR",
      notes: {clinic_id: t.clinicId, appointment_id: t.appointmentId},
      // Razorpay needs a future time; if the visit already ended, hold one more day.
      on_hold: true, on_hold_until: Math.max(t.holdUntil, Math.floor(nowMs / 1000) + 3600),
    }]});
    await ref.update({transfer_status: "created", transfer_id: String(result?.items?.[0]?.id ?? "")});
  } catch {
    logger.warn("Video fee transfer failed", {clinic: t.clinicId});
    await ref.update({transfer_status: "failed"});
  }
}

const SUB_STATES = ["created", "authenticated", "active", "pending", "halted", "paused", "cancelled", "completed", "expired"];

/**
 * Applies one verified webhook event exactly once. Returns the payment link
 * ids that should be cancelled at Razorpay (other open links for a paid
 * invoice), which the caller does after the transaction.
 */
export function createRazorpayEventHandler(db: Firestore) {
  return async (eventId: string, event: Record<string, any>): Promise<{applied: boolean; cancelLinks: string[]; transfers: VideoTransfer[]}> => {
    const type = String(event?.event ?? "");
    const created = Number(event?.created_at ?? 0);
    const receiptRef = db.collection("razorpay_events").doc(createHash("sha256").update(eventId).digest("hex"));
    const cancelLinks: string[] = [];
    const transfers: VideoTransfer[] = [];
    const applied = await db.runTransaction(async (tx) => {
      if ((await tx.get(receiptRef)).exists) return false;
      const record = () => tx.create(receiptRef, {event: type, received_at: FieldValue.serverTimestamp()});

      if (type.startsWith("payment_link.")) {
        const link = event.payload?.payment_link?.entity ?? {};
        const clinicId = String(link.notes?.clinic_id ?? "");
        if (!/^[A-Za-z0-9_-]{1,128}$/.test(clinicId) || !/^[A-Za-z0-9_]{1,64}$/.test(String(link.id ?? ""))) {
          record();
          return true;
        }
        const clinicRef = db.doc(`clinics/${clinicId}`);
        const linkRef = clinicRef.collection("payment_links").doc(String(link.id));
        const stored = (await tx.get(linkRef)).data();
        // Only links this app created count; notes alone are never trusted.
        if (!stored) {
          record();
          return true;
        }
        if (type !== "payment_link.paid") {
          if (stored.status === "created") tx.update(linkRef, {status: String(link.status ?? type.split(".")[1])});
          record();
          return true;
        }
        const payment = event.payload?.payment?.entity ?? {};
        const paymentId = String(payment.id ?? "");
        const amount = Number(payment.amount ?? link.amount_paid ?? 0);
        if (!/^[A-Za-z0-9_]{1,64}$/.test(paymentId) || !Number.isSafeInteger(amount) || amount <= 0) {
          record();
          return true;
        }
        if (stored.kind === "ai_credits") {
          // Credits only for the exact pack price, and only once per link.
          if (stored.status !== "paid") {
            const credits = Number(stored.credits);
            const exact = amount === stored.amount_paise && Number.isSafeInteger(credits) && credits > 0;
            tx.update(linkRef, {status: "paid", paid_at: FieldValue.serverTimestamp(), payment_id: paymentId,
              ...(exact ? {} : {review: "amount-mismatch", paid_amount_paise: amount})});
            if (exact) {
              tx.set(clinicRef.collection("ai_credits").doc("wallet"), walletCredit(credits, "purchased"), {merge: true});
              tx.create(clinicRef.collection("audit_logs").doc(), {
                action: "ai_credits_purchased", actor_id: "razorpay", link_id: stored.link_id, payment_id: paymentId,
                credits, amount_paise: amount, created_at: FieldValue.serverTimestamp(),
              });
            }
          }
          record();
          return true;
        }
        if (stored.kind === "video_credits") {
          // Visits only for the exact pack price, and only once per link.
          if (stored.status !== "paid") {
            const visits = Number(stored.visits);
            const exact = amount === stored.amount_paise && Number.isSafeInteger(visits) && visits > 0;
            tx.update(linkRef, {status: "paid", paid_at: FieldValue.serverTimestamp(), payment_id: paymentId,
              ...(exact ? {} : {review: "amount-mismatch", paid_amount_paise: amount})});
            if (exact) {
              tx.set(clinicRef.collection("video_credits").doc("wallet"), walletCredit(visits, "purchased"), {merge: true});
              tx.create(clinicRef.collection("audit_logs").doc(), {
                action: "video_credits_purchased", actor_id: "razorpay", link_id: stored.link_id, payment_id: paymentId,
                visits, amount_paise: amount, created_at: FieldValue.serverTimestamp(),
              });
            }
          }
          record();
          return true;
        }
        if (stored.kind === "video_fee") {
          const appointmentId = String(stored.appointment_id);
          const paidRef = clinicRef.collection("video_payments").doc(appointmentId);
          const appointmentRef = clinicRef.collection("appointments").doc(appointmentId);
          const [paidDoc, siblings, appointmentDoc] = await Promise.all([
            tx.get(paidRef),
            tx.get(clinicRef.collection("payment_links").where("appointment_id", "==", appointmentId)),
            tx.get(appointmentRef),
          ]);
          const visit = appointmentDoc.data() ?? {};
          tx.update(linkRef, {status: "paid", paid_at: FieldValue.serverTimestamp(), payment_id: paymentId});
          const fee = stored.fee ?? {};
          if (!paidDoc.exists && amount === stored.amount_paise) {
            tx.create(paidRef, {
              status: "paid", payment_id: paymentId, link_id: stored.link_id, patient_id: stored.patient_id,
              amount_paise: amount, commission_percent: fee.commission_percent,
              commission_paise: fee.commission_paise, payout_paise: fee.payout_paise,
              route_account_id: fee.route_account_id, transfer_status: "pending",
              method: String(payment.method ?? ""), paid_at: FieldValue.serverTimestamp(),
              patient_name: String(visit.patient_name ?? "").slice(0, 120),
              scheduled_at: visit.scheduled_at ?? null,
            });
            if (appointmentDoc.exists) {
              tx.update(appointmentRef, {video_fee_status: "paid", updated_at: FieldValue.serverTimestamp()});
            }
            tx.create(clinicRef.collection("audit_logs").doc(), {
              action: "video_fee_received", actor_id: "razorpay", appointment_id: appointmentId,
              payment_id: paymentId, amount_paise: amount, created_at: FieldValue.serverTimestamp(),
            });
            if (Number(fee.payout_paise) > 0) {
              transfers.push({
                clinicId, appointmentId, paymentId, account: String(fee.route_account_id),
                amountPaise: Number(fee.payout_paise),
                holdUntil: Math.floor((Number(fee.visit_end_ms) + PAYOUT_HOLD_MS) / 1000),
              });
            }
            for (const other of siblings.docs) {
              if (other.id !== linkRef.id && other.data().status === "created") {
                tx.update(other.ref, {status: "superseded"});
                cancelLinks.push(other.id);
              }
            }
          } else if (!paidDoc.exists) {
            // Amount differs from what was asked: keep it for a person to check.
            tx.create(paidRef, {status: "review", payment_id: paymentId, amount_paise: amount, paid_at: FieldValue.serverTimestamp()});
          }
          record();
          return true;
        }
        const invoiceRef = clinicRef.collection("invoices").doc(String(stored.invoice_id));
        const paymentRef = invoiceRef.collection("payments").doc(paymentId);
        const [invoiceDoc, paymentDoc, siblings] = await Promise.all([
          tx.get(invoiceRef), tx.get(paymentRef),
          tx.get(clinicRef.collection("payment_links").where("invoice_id", "==", stored.invoice_id)),
        ]);
        tx.update(linkRef, {status: "paid", paid_at: FieldValue.serverTimestamp(), payment_id: paymentId});
        if (!paymentDoc.exists && invoiceDoc.exists) {
          const {total, paid} = invoicePaise(invoiceDoc.data()!);
          const after = paid + amount;
          // Money for a cancelled bill is recorded, but the bill stays cancelled.
          const cancelled = invoiceDoc.data()!.status === "cancelled";
          const due = cancelled ? 0 : total;
          tx.create(paymentRef, {
            amount_paise: amount, provider: "razorpay", method: String(payment.method ?? ""),
            link_id: stored.link_id, verified: true, received_at: FieldValue.serverTimestamp(),
          });
          tx.update(invoiceRef, {
            amount_paid: after / 100,
            status: cancelled ? "cancelled" : after >= total ? "paid" : "partiallyPaid",
            payment_method: "online",
            ...(after > due ? {overpaid_paise: after - due} : {}),
            updated_at: FieldValue.serverTimestamp(),
          });
          tx.create(clinicRef.collection("audit_logs").doc(), {
            action: "invoice_payment_received", actor_id: "razorpay", invoice_id: stored.invoice_id,
            payment_id: paymentId, amount_paise: amount, created_at: FieldValue.serverTimestamp(),
          });
          for (const other of siblings.docs) {
            if (other.id !== linkRef.id && other.data().status === "created") {
              tx.update(other.ref, {status: "superseded"});
              cancelLinks.push(other.id);
            }
          }
        }
        record();
        return true;
      }

      if (type.startsWith("subscription.")) {
        const sub = event.payload?.subscription?.entity ?? {};
        const clinicId = String(sub.notes?.clinic_id ?? "");
        if (!/^[A-Za-z0-9_-]{1,128}$/.test(clinicId)) {
          record();
          return true;
        }
        const clinicRef = db.doc(`clinics/${clinicId}`);
        const subRef = clinicRef.collection("billing").doc("subscription");
        const stored = (await tx.get(subRef)).data();
        const branches = await tx.get(db.collection("clinics").where("parent_clinic_id", "==", clinicId));
        const status = String(sub.status ?? "");
        if (!stored || typeof sub.id !== "string" || stored.subscription_id !== sub.id) {
          record();
          return true;
        }
        // Ignore unknown states and events that arrive after a newer one.
        if (SUB_STATES.includes(status) && created >= Number(stored.last_event_at ?? 0)) {
          tx.update(subRef, {
            status, last_event: type, last_event_at: created,
            current_start: Number(sub.current_start ?? 0) || null,
            current_end: Number(sub.current_end ?? 0) || null,
            updated_at: FieldValue.serverTimestamp(),
          });
          // A paid plan lifts the Free plan's monthly record limit at once,
          // for the main clinic and its branches.
          if (["authenticated", "active"].includes(status)) {
            tx.set(clinicRef, {record_quota_blocked_month: FieldValue.delete()}, {merge: true});
            for (const b of branches.docs) tx.update(b.ref, {record_quota_blocked_month: FieldValue.delete()});
          }
        }
        const payment = event.payload?.payment?.entity;
        if (type === "subscription.charged" && payment?.id) {
          tx.set(clinicRef.collection("billing_payments").doc(String(payment.id)), {
            subscription_id: sub.id, amount_paise: Number(payment.amount ?? 0), method: String(payment.method ?? ""),
            plan_code: stored.plan_code, received_at: FieldValue.serverTimestamp(),
          });
        }
        record();
        return true;
      }
      record();
      return true;
    });
    return {applied, cancelLinks, transfers};
  };
}

// Payments stay off until this flag is true. The Razorpay secrets are always
// bound to the functions: binding them only when the flag was set at deploy
// time left them unbound in production (empty keys, Razorpay 401).
const paymentsEnabled = () => process.env.CLINIC_PAYMENTS_ENABLED === "true";
const RAZORPAY_KEY_ID = defineSecret("RAZORPAY_KEY_ID");
const RAZORPAY_KEY_SECRET = defineSecret("RAZORPAY_KEY_SECRET");
const RAZORPAY_WEBHOOK_SECRET = defineSecret("RAZORPAY_WEBHOOK_SECRET");
const keySecrets = [RAZORPAY_KEY_ID, RAZORPAY_KEY_SECRET];
const liveApi = () => {
  if (!paymentsEnabled()) throw new HttpsError("failed-precondition", "payments-disabled");
  return razorpayHttp(RAZORPAY_KEY_ID.value().trim(), RAZORPAY_KEY_SECRET.value().trim());
};

export const paymentCommand = onCall({region: REGION, secrets: keySecrets}, (request) =>
  createPaymentHandler(getFirestore(), liveApi, undefined, () => RAZORPAY_KEY_ID.value().trim())({auth: request.auth as never, data: request.data ?? {}}));

export const razorpayWebhook = onRequest(
  {region: REGION, secrets: [...keySecrets, RAZORPAY_WEBHOOK_SECRET]},
  async (request, response) => {
    if (request.method !== "POST") {
      response.status(405).send("Method not allowed");
      return;
    }
    if (!paymentsEnabled()) {
      response.status(503).send("Payments are disabled");
      return;
    }
    const raw = request.rawBody;
    if (!raw || !validRazorpaySignature(raw, String(request.get("x-razorpay-signature") ?? ""), RAZORPAY_WEBHOOK_SECRET.value().trim())) {
      response.status(401).send("Invalid signature");
      return;
    }
    let event: Record<string, any>;
    try {
      event = JSON.parse(raw.toString("utf8"));
    } catch {
      response.status(400).send("Invalid body");
      return;
    }
    const eventId = String(request.get("x-razorpay-event-id") ?? "") || createHash("sha256").update(raw).digest("hex");
    const result = await createRazorpayEventHandler(getFirestore())(eventId, event);
    for (const transfer of result.transfers) await sendVideoTransfer(getFirestore(), liveApi(), transfer);
    for (const linkId of result.cancelLinks) {
      await liveApi().cancelPaymentLink(linkId).catch(() => logger.warn("Could not cancel a superseded payment link"));
    }
    response.status(200).send("ok");
  },
);
