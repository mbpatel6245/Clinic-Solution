import {applicationDefault} from "firebase-admin/app";
import {getFirestore, FieldValue} from "firebase-admin/firestore";
import {HttpsError, onCall} from "firebase-functions/v2/https";
import {aiInstructions, createClinicalAiHandler, type AiInput} from "./clinical_ai.js";
import {planAllows} from "./entitlements.js";
import {billingClinicId} from "./branches.js";
import {checkPaidService, recordPaidUsage} from "./paid_services.js";
import {refundAiCredits, reserveAiCredits} from "./ai_credits.js";

const normalize = (value:unknown) => String(value ?? "").toLowerCase().replace(/[\s_-]+/g, "");
const env = process.env;
const handler = createClinicalAiHandler({
  enabled: () => env.CLINIC_AI_ENABLED === "true" && !!env.CLINIC_AI_MODEL && !!env.GCLOUD_PROJECT,
  authorize: async(uid,input) => {
    const db = getFirestore();
    const [user,clinic,platform,billing] = await db.getAll(db.doc(`users/${uid}`),db.doc(`clinics/${input.clinicId}`),db.doc("platform_settings/modules"),
      db.doc("platform_settings/billing"));
    const p = user.data() ?? {}, c = clinic.data() ?? {};
    // A branch uses its main clinic's plan.
    const subscription = await db.doc(`clinics/${billingClinicId(c,input.clinicId)}/billing/subscription`).get();
    const owner = ["platformowner","superadmin","owner"].includes(normalize(p.role));
    const member = Array.isArray(p.clinic_ids) && p.clinic_ids.includes(input.clinicId);
    const roles = p.clinic_role_lists?.[input.clinicId] ?? [p.clinic_roles?.[input.clinicId] ?? p.role];
    const clinician = Array.isArray(roles) && roles.some(r => ["doctor","physician","admin","administrator","clinicadmin","branchmanager"].includes(normalize(r)));
    const module = input.task === "lab_text" || input.task === "lab_document" ? "laboratory" : "clinical";
    const enabledModules = Array.isArray(c.enabled_modules) && c.enabled_modules.length
      ? c.enabled_modules : ["patients","appointments","clinical","billing","expenses","reports"];
    return user.exists && clinic.exists && p.status === "approved" && c.active !== false &&
      c.ai_enabled === true && (owner || (member && clinician)) &&
      enabledModules.includes(module) &&
      !(platform.data()?.disabled_modules ?? []).includes(module) &&
      planAllows(billing.data(),subscription.data(),"ai_drafts");
  },
  reserve: async(uid,input) => {
    const db = getFirestore(), clinicId = input.clinicId;
    // The owner's paid-service switch, clinic block and monthly allowance.
    const paid = await checkPaidService(db,"ai",clinicId);
    if (paid !== "ok") throw new HttpsError("failed-precondition",`paid-service-${paid}`);
    const day = new Date().toISOString().slice(0,10);
    // Server-only metadata; no prompts, results, names or patient identifiers.
    const refs = [db.doc(`clinics/${clinicId}/ai_usage/${day}`),db.doc(`clinics/${clinicId}/ai_usage/${day}_${uid}`)];
    await db.runTransaction(async tx => {
      const docs = await tx.getAll(...refs);
      if (docs.some((doc,i) => Number(doc.data()?.requests ?? 0) >= (i === 0 ? 100 : 20))) {
        throw new HttpsError("resource-exhausted", "The daily AI allowance has been reached.");
      }
      for (const ref of refs) tx.set(ref,{requests:FieldValue.increment(1),updated_at:FieldValue.serverTimestamp()},{merge:true});
    });
    // The plan's monthly AI credits, then any top-up credits.
    const credits = await reserveAiCredits(db,clinicId,input.task);
    await recordPaidUsage(db,"ai",clinicId);
    return () => refundAiCredits(db,credits);
  },
  generate: generateVertexDraft,
});

async function generateVertexDraft(input:AiInput):Promise<unknown> {
  const project = env.GCLOUD_PROJECT!, model = env.CLINIC_AI_MODEL!;
  const location = env.CLINIC_AI_LOCATION ?? "asia-south1";
  if (!/^[a-zA-Z0-9._-]+$/.test(model) || !/^[a-z0-9-]+$/.test(project) || !/^[a-z0-9-]+$/.test(location)) {
    throw new HttpsError("failed-precondition", "AI configuration requires administrator review.");
  }
  const host = location === "global" ? "aiplatform.googleapis.com" : `${location}-aiplatform.googleapis.com`;
  const {access_token:token} = await applicationDefault().getAccessToken();
  // A scanned report goes to the model as the file itself; reviewed facts
  // for decision support as JSON. Neither is logged or stored.
  const parts = input.task === "lab_document" ?
    [{inlineData:{mimeType:input.document!.mimeType,data:input.document!.data}},{text:"Extract the results from the attached report."}] :
    [{text:input.task === "decision_support" ? JSON.stringify({facts:input.facts}) : input.text}];
  // A 100-row report needs far more room than a note; a cut-off answer is refused.
  const maxOutputTokens = input.task === "lab_document" || input.task === "lab_text" ? 32_768 : 8192;
  try {
    const response = await fetch(`https://${host}/v1/projects/${project}/locations/${location}/publishers/google/models/${model}:generateContent`,{
      method:"POST",signal:AbortSignal.timeout(100_000),
      headers:{Authorization:`Bearer ${token}`,"Content-Type":"application/json"},
      body:JSON.stringify({systemInstruction:{parts:[{text:aiInstructions(input)}]},contents:[{role:"user",parts}],generationConfig:{temperature:0,maxOutputTokens,responseMimeType:"application/json"}}),
    });
    if (!response.ok) throw new Error("Provider unavailable");
    const result = await response.json() as {candidates?: {finishReason?:string;content?:{parts?:{text?:string}[]}}[]};
    const candidate = result.candidates?.[0];
    if (candidate?.finishReason !== "STOP") throw new Error("Incomplete response");
    return JSON.parse(candidate.content?.parts?.map(part => part.text ?? "").join("") ?? "");
  } catch {
    // Never echo provider responses: they can contain clinical data.
    throw new HttpsError("unavailable", "AI assistance could not complete. Please try again or use manual entry.");
  }
}

export const prepareClinicalAiDraft = onCall({region:"asia-south1",enforceAppCheck:true,timeoutSeconds:120,memory:"512MiB",maxInstances:3,concurrency:4},request => handler(request.auth?.uid,request.data));
