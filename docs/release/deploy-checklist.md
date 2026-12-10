# Deploy checklist for the security/step1-hardening branch

Run these from a machine signed in to the `clinical-solution-5dc1d` Firebase
project, after the pull request is merged. Nothing here was deployed from the
development environment.

## 1. Security rules, indexes and functions

```
firebase deploy --only firestore:rules,firestore:indexes
npm ci --prefix functions
firebase deploy --only functions
```

New callable functions (region `asia-south1`):

| Function | What it does |
| --- | --- |
| `patientPortalCommand` | Patient messages, visit change requests, corrections and consent |
| `publicClinicCommand` | Check, publish and hide a clinic's public page |
| `invitationCommand` | Invited staff see, accept or decline their clinic invitation |
| `approveInvitedMember` (updated) | Refuses to grant access when the invitee declined |
| `accountSecurityCommand` | "Sign out on all devices" (needs a sign-in within the last 10 minutes) |

`submitPublicBooking` now also accepts a `clinicId` for published clinics.

Wait for the new composite index on `messages (topic, sent_at)` to finish
building before reception staff open patient conversations.

## 2. Firebase console settings

1. **Email action links.** Authentication → Templates → each template →
   *Customize action URL* → `https://clinic.orbyteza.com/`. Password reset,
   email verification and email-change links then open the app's own page in
   the user's language, with clear expired and invalid states.
2. **Linux desktop key** (only if the web API key is referrer-restricted):
   create a key limited to Identity Toolkit, Secure Token and Cloud Firestore
   APIs and build Linux with `--dart-define=LINUX_FIREBASE_API_KEY=<key>`.

## 3. Public pages

Public clinic pages live at `https://clinic.orbyteza.com/#/c/<page-address>`
and the directory at `/#/find`. When the Uvilo domain is ready, build the web
app with `--dart-define=PUBLIC_SITE_URL=https://<new-domain>` so QR posters
point there, and reprint posters.

See also `docs/security/step1-hardening.md` for the earlier security steps.
