import {deliveryDiagnostic} from "./delivery_diagnostics.js";
import {initializeApp} from "firebase-admin/app";
import {getAuth} from "firebase-admin/auth";
import {
  FieldValue,
  Timestamp,
  getFirestore,
  type DocumentReference,
} from "firebase-admin/firestore";
import {logger} from "firebase-functions";
import {defineSecret, defineString, type SecretParam} from "firebase-functions/params";
import {HttpsError, onCall, onRequest} from "firebase-functions/v2/https";
import {onSchedule} from "firebase-functions/v2/scheduler";
import {
  onDocumentCreated,
  onDocumentDeleted,
  onDocumentUpdated,
} from "firebase-functions/v2/firestore";
import {
  sendWithMsg91,
  type Msg91Config,
} from "./msg91.js";
import {
  ProviderError,
  skippedStatus,
  type NotificationChannel,
  type NotificationJob,
  type NotificationProviderName,
  type SendResult,
} from "./notification_provider.js";
import {
  sendWithTwilio,
  validateTwilioWebhook,
  type TwilioConfig,
} from "./twilio.js";
import {randomBytes, timingSafeEqual} from "node:crypto";
import {getMessaging} from "firebase-admin/messaging";
import {sendPush} from "./push.js";
import {channelSwitches, deliveryState, isWhatsappOptOut, parseMsg91Webhook, recordWhatsappReply} from "./whatsapp_consent.js";
import {languageOr} from "./languages.js";
import {applyPushText, hasPushText, applyTemplate, emailButton, defaultTemplate, type MessageTemplate} from "./notification_templates.js";
import {createNotificationHandlers} from "./event_notifications.js";
import {createPushEventTriggers} from "./push_events.js";
export {prepareClinicalAiDraft} from "./clinical_ai_callable.js";
export {reportAiOutput} from "./ai_reports.js";
export {operationalCommand, operationalPractitioners} from "./operational_scheduling.js";
export {clinicalCommand} from "./clinical_lifecycle.js";
export {clinicalArtifactCommand} from "./clinical_artifacts.js";
export {submitPublicBooking} from "./public_booking.js";
export {patientPortalCommand} from "./patient_portal.js";
export {publicClinicCommand, refreshPublicPageForClinic, refreshPublicPageForMember} from "./public_clinics.js";
export {invitationCommand} from "./invitations.js";
export {accountSecurityCommand} from "./account_security.js";
export {ownerDashboard} from "./owner_dashboard.js";
import {eraseClinicData} from "./owner_admin.js";
export {auditOwnerOpenings, auditPlatformSettings, eraseDepartedClinicsNightly} from "./owner_admin.js";
export {accessRequestCommand} from "./access_requests.js";
export {clinicDataExport} from "./clinic_export.js";
export {closeVideoRoom, videoConsultCommand} from "./video_consults.js";
export {reminderRuleCommand, queueAppointmentReminders} from "./appointment_reminders.js";
export {paymentCommand, razorpayWebhook} from "./payments.js";
export {countClinicalRecord} from "./plan_usage.js";
export {branchCommand} from "./branches.js";
export {requestPasswordReset, requestEmailVerification} from "./auth_emails.js";
import {appActionLink} from "./auth_emails.js";
export {pushTokenCommand} from "./push.js";
import {seatLimitError} from "./plan_usage.js";
import {checkPaidService, recordPaidUsage, type PaidService} from "./paid_services.js";

initializeApp();
const db = getFirestore();

// Enable only after MSG91 sender, templates and credentials are configured.
const notificationsEnabled = process.env.CLINIC_NOTIFICATIONS_ENABLED === "true";
const MSG91_AUTH_KEY = notificationsEnabled ? defineSecret("MSG91_AUTH_KEY") : undefined;
const NOTIFICATION_WEBHOOK_SECRET = notificationsEnabled ? defineSecret("NOTIFICATION_WEBHOOK_SECRET") : undefined;
// Optional legacy adapters are retained, but are not bound or selected in this deployment.
const TWILIO_ACCOUNT_SID: SecretParam | undefined = undefined;
const TWILIO_AUTH_TOKEN: SecretParam | undefined = undefined;
const SENDGRID_API_KEY: SecretParam | undefined = undefined;
function configuredSecrets(...values: (SecretParam | undefined)[]): SecretParam[] {
  return values.filter((value): value is SecretParam => value !== undefined);
}
function credential(value: SecretParam | undefined): string { return value?.value() ?? ""; }
const DEFAULT_COUNTRY_CODE = defineString("MSG91_DEFAULT_COUNTRY_CODE", {default: "91"});
const SMS_TEMPLATE_ID = defineString("MSG91_SMS_TEMPLATE_ID", {default: ""});
const WHATSAPP_TEMPLATE_NAME = defineString("MSG91_WHATSAPP_TEMPLATE_NAME", {default: ""});
const WHATSAPP_NAMESPACE = defineString("MSG91_WHATSAPP_NAMESPACE", {default: ""});
const WHATSAPP_NUMBER = defineString("MSG91_WHATSAPP_INTEGRATED_NUMBER", {default: ""});
const WHATSAPP_LANGUAGE = defineString("MSG91_WHATSAPP_LANGUAGE", {default: "en"});
const EMAIL_TEMPLATE_ID = defineString("MSG91_EMAIL_TEMPLATE_ID", {default: ""});
const EMAIL_DOMAIN = defineString("MSG91_EMAIL_DOMAIN", {default: ""});
const EMAIL_FROM = defineString("MSG91_EMAIL_FROM", {default: ""});
const EMAIL_FROM_NAME = defineString("MSG91_EMAIL_FROM_NAME", {default: "Uvilo"});
const TWILIO_MESSAGING_SERVICE_SID = defineString("TWILIO_MESSAGING_SERVICE_SID", {default: ""});
const TWILIO_SMS_FROM = defineString("TWILIO_SMS_FROM", {default: ""});
const TWILIO_SMS_CONTENT_SID = defineString("TWILIO_SMS_CONTENT_SID", {default: ""});
const TWILIO_WHATSAPP_FROM = defineString("TWILIO_WHATSAPP_FROM", {default: ""});
const TWILIO_WHATSAPP_CONTENT_SID = defineString("TWILIO_WHATSAPP_CONTENT_SID", {default: ""});
const SENDGRID_FROM_EMAIL = defineString("SENDGRID_FROM_EMAIL", {default: ""});
const SENDGRID_FROM_NAME = defineString("SENDGRID_FROM_NAME", {default: "Clinic"});
const SENDGRID_TEMPLATE_ID = defineString("SENDGRID_TEMPLATE_ID", {default: ""});
const TWILIO_STATUS_CALLBACK_URL = defineString("TWILIO_STATUS_CALLBACK_URL", {default: ""});
const CLINIC_APP_URL = defineString("CLINIC_APP_URL", {default: "https://uvilo.in"});

const MAX_ATTEMPTS = 3;
const REGION = "asia-south1";

export const {
  dispatchEventNotifications, notifyAccountCreated, notifyAccountApproved,
  notifyMemberApproved, notifyAppointmentChanged, notifyInvoiceChanged,
} = createNotificationHandlers(
  async (job) => sendNotification(job, await providerSelection()),
  configuredSecrets(MSG91_AUTH_KEY),
);

export const {
  pushVisitReminders, pushVisitChanged, pushPrescriptionShared, pushDocumentShared, pushPatientMessage, pushTeamMessage,
  notifyPatientRequest, pushRequestAnswered, pushAccessRequest, pushPaymentLink, pushOnlinePayment, pushStaffReminder, pushClinicSignUp,
} = createPushEventTriggers();

interface ProviderSelection {
  primary: NotificationProviderName;
  fallback: NotificationProviderName;
  fallbackEnabled: boolean;
  defaultCountryCode: string;
  /** Platform owner's on/off switch per channel (Global notifications). */
  channels: Record<NotificationChannel, boolean>;
  msg91: Record<string, string>;
  twilio: Record<string, string>;
}

function stringMap(value: unknown): Record<string, string> {
  if (!value || typeof value !== "object") return {};
  return Object.fromEntries(
    Object.entries(value as Record<string, unknown>).map(([key, item]) => [key, asString(item)]),
  );
}

function providerName(value: unknown, fallback: NotificationProviderName): NotificationProviderName {
  return value === "twilio" || value === "msg91" ? value : fallback;
}

async function providerSelection(): Promise<ProviderSelection> {
  const snapshot = await db.doc("platform_settings/notifications").get();
  const data = snapshot.data() ?? {};
  return {
    primary: "msg91",
    fallback: providerName(data.fallback_provider, "twilio"),
    fallbackEnabled: false,
    defaultCountryCode: asString(data.default_country_code, DEFAULT_COUNTRY_CODE.value()),
    channels: channelSwitches(data.channels),
    msg91: stringMap(data.msg91),
    twilio: stringMap(data.twilio),
  };
}

function msg91Config(settings: ProviderSelection): Msg91Config {
  const values = settings.msg91;
  return {
    authKey: credential(MSG91_AUTH_KEY),
    defaultCountryCode: settings.defaultCountryCode,
    smsTemplateId: values.sms_template_id || SMS_TEMPLATE_ID.value(),
    whatsappTemplateName: values.whatsapp_template_name || WHATSAPP_TEMPLATE_NAME.value(),
    whatsappNamespace: values.whatsapp_namespace || WHATSAPP_NAMESPACE.value(),
    whatsappIntegratedNumber: values.whatsapp_integrated_number || WHATSAPP_NUMBER.value(),
    whatsappLanguage: values.whatsapp_language || WHATSAPP_LANGUAGE.value(),
    emailTemplateId: values.email_template_id || EMAIL_TEMPLATE_ID.value(),
    emailDomain: values.email_domain || EMAIL_DOMAIN.value(),
    emailFrom: values.email_from || EMAIL_FROM.value(),
    emailFromName: values.email_from_name || EMAIL_FROM_NAME.value(),
  };
}

function twilioConfig(settings: ProviderSelection): TwilioConfig {
  const values = settings.twilio;
  return {
    accountSid: credential(TWILIO_ACCOUNT_SID),
    authToken: credential(TWILIO_AUTH_TOKEN),
    sendGridApiKey: credential(SENDGRID_API_KEY),
    defaultCountryCode: settings.defaultCountryCode,
    messagingServiceSid: values.messaging_service_sid || TWILIO_MESSAGING_SERVICE_SID.value(),
    smsFrom: values.sms_from || TWILIO_SMS_FROM.value(),
    smsContentSid: values.sms_content_sid || TWILIO_SMS_CONTENT_SID.value(),
    whatsappFrom: values.whatsapp_from || TWILIO_WHATSAPP_FROM.value(),
    whatsappContentSid: values.whatsapp_content_sid || TWILIO_WHATSAPP_CONTENT_SID.value(),
    sendGridFromEmail: values.sendgrid_from_email || SENDGRID_FROM_EMAIL.value(),
    sendGridFromName: values.sendgrid_from_name || SENDGRID_FROM_NAME.value(),
    sendGridTemplateId: values.sendgrid_template_id || SENDGRID_TEMPLATE_ID.value(),
    statusCallbackUrl: values.status_callback_url || TWILIO_STATUS_CALLBACK_URL.value(),
  };
}

async function sendThroughProvider(
  provider: NotificationProviderName,
  job: NotificationJob,
  settings: ProviderSelection,
): Promise<SendResult> {
  if (job.providerTemplateIds) {
    job = {...job, templateId: job.providerTemplateIds[provider] || job.templateId || undefined};
  }
  return provider === "twilio"
    ? sendWithTwilio(job, twilioConfig(settings))
    : sendWithMsg91(job, msg91Config(settings));
}

async function sendNotification(
  job: NotificationJob,
  settings: ProviderSelection,
  providerOverride?: NotificationProviderName,
): Promise<SendResult> {
  if (!settings.channels[job.channel]) {
    return {provider: job.channel === "push" ? "fcm" : settings.primary, messageId: "", acceptedStatus: "channel_off"};
  }
  if (job.event && job.channel === "push" && hasPushText(job.event)) {
    // Appointment, billing and account events: short text from the template
    // catalogue, with the clinic's name as the title.
    job = applyPushText(job);
  }
  if (job.channel === "push") {
    // App notifications use Firebase Cloud Messaging with this project's own
    // identity: no MSG91 account or secret is involved.
    return sendPush(db, getMessaging(), job, CLINIC_APP_URL.value());
  }
  if (!notificationsEnabled) throw new ProviderError("MSG91 notifications are not configured yet", false);
  if (providerOverride && providerOverride !== "msg91") throw new ProviderError("Only MSG91 is enabled", false);
  if (job.channel === "whatsapp" && await isWhatsappOptOut(db, job.recipient, settings.defaultCountryCode)) {
    return {provider: "msg91", messageId: "", acceptedStatus: "opted_out"};
  }
  // The owner's paid-service controls: a blocked clinic or a used-up monthly
  // allowance skips the message instead of sending it.
  const paid = await checkPaidService(db, job.channel, job.clinicId);
  if (paid !== "ok") return {provider: settings.primary, messageId: "", acceptedStatus: paid};
  if (job.event && job.channel !== "whatsapp") {
    const locale = languageOr(job.templateLanguage);
    let snapshot = await db.doc(`notification_templates/${job.event}_${job.channel}_${locale}`).get();
    if (!snapshot.exists && locale !== "en") snapshot = await db.doc(`notification_templates/${job.event}_${job.channel}_en`).get();
    const template = snapshot.exists ? snapshot.data() as unknown as MessageTemplate : defaultTemplate(job.event, job.channel);
    if (template.enabled === false) return {provider: settings.primary, messageId: "", acceptedStatus: "disabled"};
    job = applyTemplate(job, template);
  }
  if (job.channel === "email") {
    const variables = job.templateVariables ?? {};
    job = {...job, templateVariables: {...variables, ...emailButton(job.event, variables, CLINIC_APP_URL.value())}};
  }
  const providers = providerOverride
    ? [providerOverride]
    : [
        settings.primary,
        ...(settings.fallbackEnabled && settings.fallback !== settings.primary
          ? [settings.fallback]
          : []),
      ];
  let lastError: unknown;
  for (const provider of providers) {
    try {
      const providerJob = !providerOverride && provider !== settings.primary
        ? {...job, templateId: undefined}
        : job;
      const sent = await sendThroughProvider(provider, providerJob, settings);
      if (!skippedStatus(sent.acceptedStatus)) await recordPaidUsage(db, job.channel as PaidService, job.clinicId);
      return sent;
    } catch (error) {
      lastError = error;
      logger.warn("Notification provider attempt failed", {
        provider,
        retryable: error instanceof ProviderError ? error.retryable : true,
      });
    }
  }
  throw lastError ?? new ProviderError("No notification provider is configured", false);
}

function asString(value: unknown, fallback = ""): string {
  return typeof value === "string" ? value.trim() : fallback;
}

function channel(value: unknown): NotificationChannel {
  if (value === "email" || value === "sms" || value === "whatsapp" || value === "push") return value;
  throw new ProviderError("Unsupported notification channel", false);
}

function jobFromData(data: Record<string, unknown>, clinicName: string): NotificationJob {
  const rawVariables = data.template_variables;
  const templateVariables =
    rawVariables && typeof rawVariables === "object"
      ? Object.fromEntries(
          Object.entries(rawVariables as Record<string, unknown>).map(([key, value]) => [
            key,
            String(value),
          ]),
        )
      : undefined;
  return {
    channel: channel(data.channel),
    recipient: asString(data.recipient),
    patientName: asString(data.patient_name, "Patient"),
    clinicName,
    message: asString(data.message),
    event: data.channel === "whatsapp" || data.channel === "push" ? undefined : ({appointment: "appointment_reminder", vaccination: "vaccination_reminder", follow_up: "follow_up_reminder", followup: "follow_up_reminder"}[asString(data.type).toLowerCase()] ?? "general_reminder"),
    templateId: asString(data.template_id) || undefined,
    templateLanguage: asString(data.template_language) || undefined,
    templateVariables,
  };
}

async function claim(
  ref: DocumentReference,
  expectedStatus: "scheduled" | "retry" | "processing",
): Promise<{job: NotificationJob; attempts: number} | null> {
  return db.runTransaction(async (transaction) => {
    const snapshot = await transaction.get(ref);
    const data = snapshot.data() as Record<string, unknown> | undefined;
    if (!data || data.status !== expectedStatus || data.consent !== true) return null;
    const attempts = Number(data.attempts ?? 0);
    if (attempts >= MAX_ATTEMPTS) {
      transaction.update(ref, {status: "failed", failure_reason: "Maximum retries reached"});
      return null;
    }
    const clinicRef = ref.parent.parent;
    if (!clinicRef) return null;
    const clinic = await transaction.get(clinicRef);
    const clinicName = asString(clinic.data()?.name, "Clinic");
    transaction.update(ref, {
      status: "processing",
      attempts: attempts + 1,
      provider: FieldValue.delete(),
      processing_started_at: FieldValue.serverTimestamp(),
      lease_expires_at: Timestamp.fromMillis(Date.now() + 5 * 60_000),
      updated_at: FieldValue.serverTimestamp(),
    });
    return {job: {...jobFromData(data, clinicName), clinicId: clinicRef.id}, attempts: attempts + 1};
  });
}

async function deliver(
  ref: DocumentReference,
  expectedStatus: "scheduled" | "retry" | "processing",
  settings: ProviderSelection,
): Promise<void> {
  const claimed = await claim(ref, expectedStatus);
  if (!claimed) return;
  try {
    const result = await sendNotification(claimed.job, settings);
    const skipped = skippedStatus(result.acceptedStatus);
    await ref.update({
      status: skipped ? "skipped" : "sent",
      ...(skipped ? {skip_reason: result.acceptedStatus} : {}),
      provider: result.provider,
      provider_message_id: result.messageId,
      provider_status: result.acceptedStatus,
      sent_at: FieldValue.serverTimestamp(),
      lease_expires_at: FieldValue.delete(),
      failure_reason: FieldValue.delete(),
      error_code: FieldValue.delete(),
      updated_at: FieldValue.serverTimestamp(),
    });
  } catch (error) {
    const providerError =
      error instanceof ProviderError
        ? error
        : new ProviderError(error instanceof Error ? error.message : "Unknown delivery error", true);
    const shouldRetry = providerError.retryable && claimed.attempts < MAX_ATTEMPTS;
    const retryMinutes = 2 ** claimed.attempts;
    await ref.update({
      status: shouldRetry ? "retry" : "failed",
      failure_reason: deliveryDiagnostic(providerError).message,
      error_code: deliveryDiagnostic(providerError).code,
      next_attempt_at: shouldRetry
        ? Timestamp.fromMillis(Date.now() + retryMinutes * 60_000)
        : FieldValue.delete(),
      lease_expires_at: FieldValue.delete(),
      updated_at: FieldValue.serverTimestamp(),
    });
    logger.error("Notification delivery failed", {
      reminderPath: ref.path,
      retryable: shouldRetry,
      statusCode: providerError.statusCode,
    });
  }
}

async function dueDocuments(): Promise<
  Array<{ref: DocumentReference; status: "scheduled" | "retry" | "processing"}>
> {
  const now = Timestamp.now();
  const [scheduled, retries, expired] = await Promise.all([
    db.collectionGroup("reminders")
      .where("status", "==", "scheduled")
      .where("consent", "==", true)
      .where("scheduled_at", "<=", now)
      .limit(100)
      .get(),
    db.collectionGroup("reminders")
      .where("status", "==", "retry")
      .where("consent", "==", true)
      .where("next_attempt_at", "<=", now)
      .limit(100)
      .get(),
    db.collectionGroup("reminders")
      .where("status", "==", "processing")
      .where("consent", "==", true)
      .where("lease_expires_at", "<=", now)
      .limit(25)
      .get(),
  ]);
  return [
    ...scheduled.docs.map((doc) => ({ref: doc.ref, status: "scheduled" as const})),
    ...retries.docs.map((doc) => ({ref: doc.ref, status: "retry" as const})),
    ...expired.docs.map((doc) => ({ref: doc.ref, status: "processing" as const})),
  ];
}

export const dispatchDueReminders = onSchedule(
  {
    schedule: "every minute",
    timeZone: "Asia/Kolkata",
    region: REGION,
    secrets: configuredSecrets(MSG91_AUTH_KEY),
    timeoutSeconds: 300,
    memory: "256MiB",
    maxInstances: 1,
  },
  async () => {
    const settings = await providerSelection();
    const due = await dueDocuments();
    for (let index = 0; index < due.length; index += 10) {
      await Promise.all(
        due
          .slice(index, index + 10)
          .map(({ref, status}) => deliver(ref, status, settings)),
      );
    }
    logger.info("Reminder dispatch completed", {processed: due.length});
  },
);

function safeEquals(left: string, right: string): boolean {
  const leftBuffer = Buffer.from(left);
  const rightBuffer = Buffer.from(right);
  return leftBuffer.length === rightBuffer.length && timingSafeEqual(leftBuffer, rightBuffer);
}

export const msg91DeliveryWebhook = onRequest(
  {region: REGION, secrets: configuredSecrets(NOTIFICATION_WEBHOOK_SECRET)},
  async (request, response) => {
    if (request.method !== "POST") {
      response.status(405).send("Method not allowed");
      return;
    }
    const supplied = asString(request.get("x-webhook-secret")) || asString(request.query.secret);
    const expectedSecret = credential(NOTIFICATION_WEBHOOK_SECRET);
    if (!supplied || !expectedSecret || !safeEquals(supplied, expectedSecret)) {
      response.status(401).send("Unauthorized");
      return;
    }
    // A patient's WhatsApp reply (MSG91 inbound webhook): honour STOP/START.
    const event = parseMsg91Webhook(request.body);
    if (event.inbound) {
      const intent = event.replyText && event.replyFrom
        ? await recordWhatsappReply(db, event.replyFrom, event.replyText, (await providerSelection()).defaultCountryCode)
        : "";
      response.status(200).json({reply: intent || "ignored"});
      return;
    }
    const messageId = event.messageId;
    const providerStatus = event.status;
    if (!messageId || !providerStatus) {
      // Other MSG91 events (e.g. a request received) carry no receipt: accept
      // them so MSG91 does not retry, but change nothing.
      response.status(200).json({ignored: true});
      return;
    }
    const matches = await db
      .collectionGroup("reminders")
      .where("provider_message_id", "==", messageId)
      .limit(10)
      .get();
    const terminalStatus = deliveryState(providerStatus);
    await Promise.all(
      matches.docs.map((doc) =>
        doc.ref.update({
          status: terminalStatus,
          provider_status: providerStatus.slice(0, 100),
          delivery_updated_at: FieldValue.serverTimestamp(),
          updated_at: FieldValue.serverTimestamp(),
        }),
      ),
    );
    response.status(200).json({updated: matches.size});
  },
);

async function canManageClinic(uid: string, clinicId: string): Promise<boolean> {
  const snapshot = await db.collection("users").doc(uid).get();
  const data = snapshot.data() ?? {};
  const globalRole = asString(data.role).toLowerCase().replace(/[\s_-]+/g, "");
  if (["owner", "productowner", "platformowner", "superadmin"].includes(globalRole)) {
    return true;
  }
  const clinicIds = Array.isArray(data.clinic_ids) ? data.clinic_ids.map(String) : [];
  if (!clinicIds.includes(clinicId)) return false;
  const roles = data.clinic_roles as Record<string, unknown> | undefined;
  const roleLists = data.clinic_role_lists as Record<string, unknown> | undefined;
  const assignedRoles = Array.isArray(roleLists?.[clinicId])
    ? (roleLists?.[clinicId] as unknown[]).map((value) => asString(value))
    : [asString(roles?.[clinicId] ?? data.role)];
  return assignedRoles.some((value) =>
    ["admin", "administrator", "clinicadmin", "branchmanager"].includes(
      value.toLowerCase().replace(/[\s_-]+/g, ""),
    ));
}

export const sendTestNotification = onCall(
  {
    region: REGION,
    secrets: configuredSecrets(MSG91_AUTH_KEY),
  },
  async (request) => {
    if (!request.auth) throw new HttpsError("unauthenticated", "Sign in first");
    const input = (request.data ?? {}) as Record<string, unknown>;
    const clinicId = asString(input.clinicId);
    if (!clinicId || !(await canManageClinic(request.auth.uid, clinicId))) {
      throw new HttpsError("permission-denied", "Clinic administrator access is required");
    }
    const clinic = await db.collection("clinics").doc(clinicId).get();
    try {
      const settings = await providerSelection();
      const override = input.provider === "msg91" || input.provider === "twilio"
        ? input.provider
        : undefined;
      const testChannel = channel(input.channel);
      const result = await sendNotification(
        {
          channel: testChannel,
          // A test app notification goes to the administrator's own devices.
          recipient: testChannel === "push" ? request.auth.uid : asString(input.recipient),
          patientName: asString(input.patientName, "Test patient"),
          clinicName: asString(clinic.data()?.name, "Clinic"),
          message: asString(input.message, "This is a test clinic notification."),
          templateId: asString(input.templateId) || undefined,
          templateLanguage: asString(input.templateLanguage) || undefined,
          clinicId,
        },
        settings,
        override,
      );
      return {ok: !skippedStatus(result.acceptedStatus), provider: result.provider, messageId: result.messageId, status: result.acceptedStatus};
    } catch (error) {
      const message = error instanceof Error ? error.message : "Notification failed";
      throw new HttpsError("failed-precondition", message);
    }
  },
);

export const twilioDeliveryWebhook = onRequest(
  {region: REGION, secrets: configuredSecrets(TWILIO_AUTH_TOKEN)},
  async (request, response) => {
    if (request.method !== "POST") {
      response.status(405).send("Method not allowed");
      return;
    }
    const settings = await providerSelection();
    const callbackUrl = twilioConfig(settings).statusCallbackUrl;
    const signature = request.get("x-twilio-signature") ?? "";
    if (
      !callbackUrl ||
      !signature ||
      !validateTwilioWebhook(
        credential(TWILIO_AUTH_TOKEN),
        signature,
        callbackUrl,
        request.body as Record<string, unknown>,
      )
    ) {
      response.status(401).send("Unauthorized");
      return;
    }
    const messageId = asString(request.body?.MessageSid);
    const providerStatus = asString(request.body?.MessageStatus).toLowerCase();
    if (!messageId || !providerStatus) {
      response.status(400).send("MessageSid and MessageStatus are required");
      return;
    }
    const matches = await db
      .collectionGroup("reminders")
      .where("provider_message_id", "==", messageId)
      .limit(10)
      .get();
    const terminalStatus = providerStatus === "delivered"
      ? "delivered"
      : providerStatus === "read"
        ? "read"
        : ["failed", "undelivered", "canceled"].includes(providerStatus)
          ? "failed"
          : "sent";
    await Promise.all(
      matches.docs.map((doc) =>
        doc.ref.update({
          status: terminalStatus,
          provider_status: providerStatus.slice(0, 100),
          provider_error_code: asString(request.body?.ErrorCode).slice(0, 50),
          delivery_updated_at: FieldValue.serverTimestamp(),
          updated_at: FieldValue.serverTimestamp(),
        }),
      ),
    );
    response.status(200).send("OK");
  },
);

export const deleteAuthUserAfterProfileDeletion = onDocumentDeleted(
  {document: "users/{userId}", region: REGION},
  async (event) => {
    try {
      await getAuth().deleteUser(event.params.userId);
    } catch (error) {
      const code = (error as {code?: string}).code;
      if (code !== "auth/user-not-found") throw error;
    }
  },
);

export const cleanupDeletedClinic = onDocumentDeleted(
  // A large clinic holds many records: allow the longest run an event gets.
  {document: "clinics/{clinicId}", region: REGION, timeoutSeconds: 540, memory: "512MiB"},
  async (event) => {
    await eraseClinicData(db, event.params.clinicId);
  },
);

async function provisionInvitation(
  invitation: {data(): Record<string, unknown>; ref: DocumentReference},
  clinicId: string,
): Promise<void> {
    const data = invitation.data() as Record<string, unknown>;
    const email = asString(data.email).toLowerCase();
    const role = asString(data.role, "doctor");
    const invitationRoles = Array.isArray(data.roles) && data.roles.length > 0
      ? data.roles.map((value) => asString(value)).filter(Boolean)
      : [role];
    if (!email || asString(data.status, "pending") !== "pending") return;
    const invitedName = asString(data.name).trim().slice(0, 120) || email.split("@")[0];

    let account;
    let isNewAccount = false;
    const temporaryPassword = `C!${randomBytes(9).toString("base64url")}9a`;
    try {
      try {
        account = await getAuth().getUserByEmail(email);
      } catch (error) {
        if ((error as {code?: string}).code !== "auth/user-not-found") throw error;
      }
      if (!account) {
        isNewAccount = true;
        account = await getAuth().createUser({
          email,
          password: temporaryPassword,
          emailVerified: false,
          displayName: invitedName,
        });
      } else {
        const existingProfile = await db.collection("users").doc(account.uid).get();
        isNewAccount = !existingProfile.exists;
      }
      if (isNewAccount) {
        await db.collection("users").doc(account.uid).set({
          name: account.displayName || invitedName,
          email,
          email_normalized: email,
          phone: "",
          role,
          clinic_ids: [],
          clinic_roles: {},
          clinic_role_lists: {},
          active_clinic_id: clinicId,
          status: "pending",
          // The email carries a link where they choose their own password, so
          // the app must not ask for a second one after they sign in.
          must_change_password: false,
          invited_account: true,
          createdAt: FieldValue.serverTimestamp(),
          updated_at: FieldValue.serverTimestamp(),
        }, {merge: true});
      }

      const clinic = await db.collection("clinics").doc(clinicId).get();
      const clinicName = asString(clinic.data()?.name, "Clinic");
      const settings = await providerSelection();
      const result = await sendNotification({
        event: "member_invitation",
        channel: "email",
        recipient: email,
        patientName: account.displayName ?? "Team member",
        clinicName,
        message: "",
        templateLanguage: asString(data.locale, "en"),
        templateVariables: {
          action_url: appActionLink(await getAuth().generatePasswordResetLink(email), CLINIC_APP_URL.value()),
          username: email,
          role,
          roles: invitationRoles.join(", "),
          approval_status: "pending",
        },
      }, settings);
      await invitation.ref.update({
        user_id: account.uid,
        notification_status: skippedStatus(result.acceptedStatus) ? "skipped" : "sent",
        notification_provider: result.provider,
        notification_message_id: result.messageId,
        notification_sent_at: FieldValue.serverTimestamp(),
        notification_error: FieldValue.delete(),
      });
      if (asString(data.phone)) {
        try {
          const sms = await sendNotification({
            event: "member_invitation", channel: "sms", recipient: asString(data.phone),
            patientName: account.displayName ?? "Team member", clinicName, message: "",
            templateLanguage: asString(data.locale, "en"),
            // An invitation phone has not been verified: never send it a password reset token.
            templateVariables: {roles: invitationRoles.join(", "), approval_status: "pending",
              action_url: CLINIC_APP_URL.value()},
          }, settings);
          await invitation.ref.update({notification_sms_status: skippedStatus(sms.acceptedStatus) ? "skipped" : "sent"});
        } catch {
          await invitation.ref.update({notification_sms_status: "failed"});
        }
      }
    } catch (error) {
      logger.error("Invited member provisioning failed", {clinicId});
      await invitation.ref.update({
        notification_status: "failed",
        notification_error: "Invitation delivery failed. Check notification providers and template settings.",
      });
    }
}

const invitationTriggerOptions = {
  document: "clinics/{clinicId}/team_invites/{inviteId}",
  region: REGION,
  secrets: configuredSecrets(MSG91_AUTH_KEY),
};

export const provisionInvitedMember = onDocumentCreated(
  invitationTriggerOptions,
  async (event) => {
    if (event.data) {
      await provisionInvitation(event.data, event.params.clinicId);
    }
  },
);

export const resendInvitedMemberEmail = onDocumentUpdated(
  invitationTriggerOptions,
  async (event) => {
    const before = event.data?.before;
    const after = event.data?.after;
    if (!before || !after) return;
    const previousRequest = before.data().resend_requested_at;
    const currentRequest = after.data().resend_requested_at;
    const previousMillis = previousRequest instanceof Timestamp
      ? previousRequest.toMillis()
      : 0;
    const currentMillis = currentRequest instanceof Timestamp
      ? currentRequest.toMillis()
      : 0;
    if (currentMillis > previousMillis) {
      await provisionInvitation(after, event.params.clinicId);
    }
  },
);

export const approveInvitedMember = onDocumentUpdated(
  invitationTriggerOptions,
  async (event) => {
    const before = event.data?.before;
    const after = event.data?.after;
    if (!before || !after || after.data().status !== "pending") return;
    const previousRequest = before.data().approval_requested_at;
    const currentRequest = after.data().approval_requested_at;
    const previousMillis = previousRequest instanceof Timestamp
      ? previousRequest.toMillis()
      : 0;
    const currentMillis = currentRequest instanceof Timestamp
      ? currentRequest.toMillis()
      : 0;
    if (currentMillis <= previousMillis) return;

    const clinicId = event.params.clinicId;
    const invitation = after.data() as Record<string, unknown>;
    const email = asString(invitation.email).toLowerCase();
    if (invitation.invitee_response === "declined") {
      // The invited person turned the invitation down: never grant access.
      await after.ref.update({approval_status: "failed", approval_error: "The invited person declined this invitation."});
      return;
    }
    try {
      await provisionInvitation(after, clinicId);
      const users = await db.collection("users")
        .where("email_normalized", "==", email)
        .limit(1)
        .get();
      if (users.empty) {
        throw new Error("The invited account could not be provisioned");
      }
      const role = asString(invitation.role, "doctor");
      const roles = Array.isArray(invitation.roles) && invitation.roles.length > 0
        ? invitation.roles.map((value) => asString(value)).filter(Boolean)
        : [role];
      const user = users.docs[0];
      const alreadyMember = (user.data().clinic_ids ?? []).includes(clinicId);
      const seatError = alreadyMember ? null : await seatLimitError(db, clinicId, roles);
      if (seatError) {
        await after.ref.update({approval_status: "failed", approval_error: seatError});
        return;
      }
      const batch = db.batch();
      batch.update(user.ref, {
        clinic_ids: FieldValue.arrayUnion(clinicId),
        [`clinic_roles.${clinicId}`]: role,
        [`clinic_role_lists.${clinicId}`]: roles,
        status: "approved",
        updated_at: FieldValue.serverTimestamp(),
      });
      batch.update(after.ref, {
        status: "approved",
        approval_status: "approved",
        approved_at: FieldValue.serverTimestamp(),
        approved_by: asString(invitation.approval_requested_by),
        approval_error: FieldValue.delete(),
      });
      await batch.commit();
    } catch (error) {
      logger.error("Invitation approval failed", {clinicId, inviteId: event.params.inviteId, code: String((error as {code?: unknown})?.code ?? "unknown")});
      await after.ref.update({
        approval_status: "failed",
        approval_error: (error instanceof Error ? error.message : "Unknown error")
          .slice(0, 500),
      });
    }
  },
);
