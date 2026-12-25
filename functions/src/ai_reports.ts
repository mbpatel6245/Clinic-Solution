import {getFirestore, FieldValue, type Firestore} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";

/**
 * "Report this AI draft": Google Play's AI-generated content policy asks
 * that people can flag offensive or wrong AI output without leaving the app.
 * Reports go to ai_output_reports (server only; the rules deny every client)
 * for the platform owner to review. They hold the task, a reason and an
 * optional short note, never the draft, the report or patient details.
 */

export const AI_REPORT_TASKS = ["lab_text", "lab_document", "decision_support"] as const;
export const AI_REPORT_REASONS = ["incorrect", "offensive", "unsafe", "other"] as const;
const MAX_NOTE = 500;

export type AiReport = {clinicId: string; task: string; reason: string; note: string};

/** Validates the caller's input; throws invalid-argument on anything else. */
export function parseAiReport(data: unknown): AiReport {
  const d = (data ?? {}) as Record<string, unknown>;
  const clinicId = typeof d.clinicId === "string" ? d.clinicId.trim() : "";
  const task = String(d.task ?? "");
  const reason = String(d.reason ?? "");
  const note = typeof d.note === "string" ? d.note.replace(/\s+/g, " ").trim() : "";
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(clinicId) ||
      !(AI_REPORT_TASKS as readonly string[]).includes(task) ||
      !(AI_REPORT_REASONS as readonly string[]).includes(reason) ||
      note.length > MAX_NOTE) {
    throw new HttpsError("invalid-argument", "Invalid report.");
  }
  return {clinicId, task, reason, note};
}

type Request = {auth?: {uid?: string} | null; data: unknown};

export function createAiReportHandler(db: Firestore) {
  return async (request: Request) => {
    const uid = request.auth?.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Sign in first.");
    const report = parseAiReport(request.data);
    const user = (await db.doc(`users/${uid}`).get()).data() ?? {};
    const member = Array.isArray(user.clinic_ids) && user.clinic_ids.includes(report.clinicId);
    const owner = ["platform_owner", "platformowner", "superadmin", "owner"].includes(String(user.role ?? "").toLowerCase());
    if (user.status !== "approved" || !(member || owner)) {
      throw new HttpsError("permission-denied", "Not a member of this clinic.");
    }
    // At most 20 reports a day from one person keeps the inbox usable.
    const day = new Date().toISOString().slice(0, 10);
    const counter = db.doc(`ai_output_report_limits/${day}_${uid}`);
    await db.runTransaction(async (tx) => {
      const seen = Number((await tx.get(counter)).data()?.count ?? 0);
      if (seen >= 20) throw new HttpsError("resource-exhausted", "Too many reports today.");
      tx.set(counter, {count: FieldValue.increment(1)}, {merge: true});
      tx.create(db.collection("ai_output_reports").doc(), {
        clinic_id: report.clinicId,
        task: report.task,
        reason: report.reason,
        note: report.note,
        reported_by: uid,
        status: "open",
        created_at: FieldValue.serverTimestamp(),
      });
    });
    return {ok: true};
  };
}

export const reportAiOutput = onCall({region: "asia-south1"}, (request) =>
  createAiReportHandler(getFirestore())({auth: request.auth, data: request.data}));
