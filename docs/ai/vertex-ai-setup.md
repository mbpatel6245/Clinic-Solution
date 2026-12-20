# Turning on AI assistance (Vertex AI)

AI in Uvilo only prepares drafts. A doctor checks every value and signs; nothing
is written to a record or shown to a patient by the AI itself.

What uses it:

| Feature | Where | Server task |
| --- | --- | --- |
| Fill a lab result from pasted report text | Lab result form, "Fill from report text" | `lab_text` |
| AI lab scan review (Figma 25) | Lab result form, "Scan report (AI)" — PDF, JPEG, PNG or WebP up to 4 MB | `lab_document` |
| Clinical decision support (Figma 26) | Patient workspace, "AI decision support" (doctors only) | `decision_support` |

All three go through the callable `prepareClinicalAiDraft` (region
`asia-south1`). The server checks, on every call: the AI switch below, the
clinic's own "AI assistance" switch, the user's role (doctor, clinic admin,
branch manager or owner), App Check, the plan (once `enforce_plans` is on) and
the daily limit (100 calls per clinic, 20 per user).

## 1. Google Cloud (one time, about 10 minutes)

Project: `clinical-solution-5dc1d` (project number `715512178126`).

1. Enable the Vertex AI API:
   console.cloud.google.com → APIs & Services → Library → "Vertex AI API" →
   Enable. Or: `gcloud services enable aiplatform.googleapis.com --project clinical-solution-5dc1d`
2. Let the functions call it. Cloud Functions (2nd gen) run as the default
   compute service account. Give it the "Vertex AI User" role:
   ```
   gcloud projects add-iam-policy-binding clinical-solution-5dc1d \
     --member=serviceAccount:715512178126-compute@developer.gserviceaccount.com \
     --role=roles/aiplatform.user
   ```
3. Pick the model. In Vertex AI → Model Garden open the current
   **Gemini Flash** model and copy its model id (for example
   `gemini-2.5-flash`; use the newest Flash listed). Check it answers in Mumbai:
   ```
   curl -s -X POST \
     -H "Authorization: Bearer $(gcloud auth print-access-token)" \
     -H "Content-Type: application/json" \
     https://asia-south1-aiplatform.googleapis.com/v1/projects/clinical-solution-5dc1d/locations/asia-south1/publishers/google/models/MODEL_ID:generateContent \
     -d '{"contents":[{"role":"user","parts":[{"text":"Reply OK"}]}]}'
   ```
   A reply containing "OK" means the model works in `asia-south1` (data stays
   in India). If you get 404 "not found", the model is not offered in Mumbai:
   try an older Flash id, or use location `global` — but `global` may process
   data outside India, so decide that knowingly.
4. Set a budget alert: Billing → Budgets & alerts → e.g. ₹2,000/month with
   alerts at 50%, 90% and 100%. Flash costs a fraction of a rupee per call.

## 2. App Check (needed for AI only)

`prepareClinicalAiDraft` is the one function that enforces App Check. In the
Firebase console → App Check → Apps, register each app you want AI on:

- **Web**: create a reCAPTCHA Enterprise key for `uvilo.in` (and the current
  domain), register it here, then add the GitHub repository variable
  `APP_CHECK_WEB_SITE_KEY` (Settings → Secrets and variables → Actions →
  Variables). The web deploy passes it to the build.
- **Android**: Play Integrity (add the release SHA-256 of the upload key).
- **iOS / macOS**: App Attest with DeviceCheck fallback.

Windows and Linux have no App Check provider, so AI buttons stay hidden there.

## 3. Functions configuration and deploy

Add to `functions/.env` (next to the other `CLINIC_*` settings):

```
CLINIC_AI_ENABLED=true
CLINIC_AI_MODEL=<model id from step 1.3>
CLINIC_AI_LOCATION=asia-south1
```

Then deploy the changed functions and rules:

```
firebase deploy --only functions:prepareClinicalAiDraft,functions:patientPortalCommand,firestore:rules
```

(`patientPortalCommand` carries the new "route to doctor" hand-off; the rules
let a clinic admin turn AI on for their clinic.)

## 4. Turn it on per clinic

A clinic admin opens **Clinic profile** and switches on **AI assistance for
doctors**. Clinics that never switch it on never send anything to Google.

Plans: AI works for every clinic until `enforce_plans: true` is set in
`platform_settings/billing`; after that only plans with
`features.ai_drafts: true` (Solo and Clinic, not Free) can use it.

## Turning it off

Switch the clinic off in Clinic profile, or set `CLINIC_AI_ENABLED=false` and
redeploy `prepareClinicalAiDraft` to stop it for everyone at once.
