# Turning on AI assistance (Vertex AI)

AI in Uvilo only prepares drafts. A doctor checks every value and signs; nothing
is written to a record or shown to a patient by the AI itself.

What uses it:

| Feature | Where | Server task |
| --- | --- | --- |
| Fill a lab result from pasted report text | Lab result form, "Fill from report text" | `lab_text` |
| AI lab scan review (Figma 25) | Lab result form, "Scan report (AI)" — PDF, JPEG, PNG or WebP up to 4 MB | `lab_document` |
| Clinical decision support (Figma 26) | Patient workspace, "AI decision support" (doctors only) | `decision_support` |

The two lab tasks read numbers and results in words ("Positive", "<0.01"),
the printed range and the section heading, up to 100 rows. A row whose result
is not in its own report line is left out and counted on screen.

All three go through the callable `prepareClinicalAiDraft` (region
`asia-south1`). The server checks, on every call: the AI switch below, the
clinic's own "AI assistance" switch, the user's role (doctor, clinic admin,
branch manager or owner), App Check, the plan (once `enforce_plans` is on) and
the daily limit (100 calls per clinic, 20 per user).

## 1. Google Cloud (one time, about 10 minutes)

Project: `clinical-solution-5dc1d` (project number `715512178126`).

1. Enable the Vertex AI API (the console now calls it **Agent Platform API**,
   service `aiplatform.googleapis.com`). Done: it is enabled.
2. Let the functions call it. Cloud Functions (2nd gen) run as the default
   compute service account `715512178126-compute@developer.gserviceaccount.com`.
   Done: it already has the **Agent Platform User** role (`roles/aiplatform.user`).
3. Model and region. Checked 2026-12-21 in Studio: every current Gemini model
   (gemini-3.8-flash, 3.7/3.6/3.5 Flash, 3.5/3.1 Flash-Lite, gemini-helium,
   Gemini 4) is offered only in `global`, `us` and `eu`, not in Mumbai
   (`asia-south1`); `gemini-2.5-flash` is no longer listed. Decided
   2026-12-21: use **`gemini-3.8-flash`** in **`global`**. Google may process
   the text outside India; Vertex does not keep prompts. If a Mumbai model
   appears later, switch `CLINIC_AI_LOCATION` back to `asia-south1`.
4. Budget alerts already exist on the billing account ("Firebase Project
   clinical-solution-5dc1d", ₹10/month, alerts at 50/90/100%). Note the
   Firebase-generated **spend cap of ₹100/month on Cloud Run Functions**: if
   function spend passes it, every function pauses until the next month.
   Raise it in Billing → Budgets & caps before AI use grows.

## 2. App Check (needed for AI only)

`prepareClinicalAiDraft` is the one function that enforces App Check. In the
Firebase console → App Check → Apps, register each app you want AI on:

- **Web**: done 2026-12-21. reCAPTCHA Enterprise (now "Fraud Defense") key
  "Uvilo web App Check" for `uvilo.in` (subdomains included), registered for
  the web app, and saved as the GitHub variable `APP_CHECK_WEB_SITE_KEY`. The
  next web deploy picks it up.
- **Android**: Play Integrity (add the release SHA-256 of the upload key).
- **iOS / macOS**: App Attest with DeviceCheck fallback.

Windows and Linux have no App Check provider, so AI buttons stay hidden there.

## 3. Functions configuration and deploy

Add to `functions/.env` (next to the other `CLINIC_*` settings):

```
CLINIC_AI_ENABLED=true
CLINIC_AI_MODEL=gemini-3.8-flash
CLINIC_AI_LOCATION=global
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
`features.ai_drafts: true` can use it. `docs/release/billing-plans.json` sets it
for every plan, Free included. Each task also uses the clinic's monthly AI
credits (section 16 of the deploy checklist).

## Turning it off

Switch the clinic off in Clinic profile, or set `CLINIC_AI_ENABLED=false` and
redeploy `prepareClinicalAiDraft` to stop it for everyone at once.
