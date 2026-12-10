# Security hardening, step 1

This change closes the most exposed gaps on the live site without changing
how staff, doctors or patients work.

## What changed

| Area | Before | After |
| --- | --- | --- |
| Public booking (`/appointment`) | Signed-out visitors wrote straight into `clinics/default-clinic/appointments`. Any field and any status could be sent, with no limit. | Visitors call the `submitPublicBooking` function. It accepts 8 known fields with length limits, checks the phone, email and time (now to 90 days ahead), forces status `booked`, and limits each IP to 10 requests an hour and each phone to 3 a day, 1 a minute. Firestore rules no longer allow signed-out appointment writes. |
| App Check | Only the AI function checked it, and the app never sent a token. | Android, iOS and macOS send App Check tokens. Web sends them once a reCAPTCHA Enterprise key is supplied. The booking function enforces App Check when `CLINIC_APP_CHECK_ENFORCED=true`. |
| File storage | No Storage rules in the repository. | `storage.rules` denies every read and write until an upload feature adds scoped rules. |
| Local device data | Role, name and active clinic were saved under shared keys, so the next person on a shared device briefly saw the previous user's workspace. UID, email, phone and photo were stored in plain text. | Workspace hints are saved per account. The profile is kept in memory only, and old plain-text copies are deleted on the next sign-in or sign-out. |

## Deploy order

Deploy the function before the rules, or public booking stops working in
between.

1. `cd functions && npm ci && npm test`
2. `firebase deploy --only functions:submitPublicBooking --project clinical-solution-5dc1d`
3. `firebase deploy --only firestore:rules,storage --project clinical-solution-5dc1d`
4. Merge to `main`; the existing workflow builds and publishes the web app.
5. Open `https://clinic.orbyteza.com/appointment` signed out and make a test
   booking. It should appear in the `default-clinic` appointment list.

Add a Firestore TTL policy on `public_booking_limits` (field `expires_at`) in
the Google Cloud console so old counters are removed automatically.

## Turning on App Check

1. Firebase console → App Check → register each app:
   - Android: Play Integrity (add the release SHA-256 fingerprint).
   - iOS and macOS: App Attest, with DeviceCheck as fallback.
   - Web: reCAPTCHA Enterprise. Create a site key for `clinic.orbyteza.com`.
2. Add the web key to the web build:
   `flutter build web --release --dart-define=APP_CHECK_WEB_SITE_KEY=<key>`
   (add it to `.github/workflows/deploy-web.yml` as a repository variable).
3. Watch App Check metrics for a few days until nearly all requests are
   verified.
4. Set `CLINIC_APP_CHECK_ENFORCED=true` in `functions/.env.clinical-solution-5dc1d`
   and redeploy `submitPublicBooking`.

Windows and Linux have no production App Check provider, so desktop apps do
not send tokens. They only use signed-in functions, which stay protected by
Firebase Auth and server-side membership checks. Do not enforce App Check on
those functions or on Firestore until desktop has an alternative.

## Not in this change

- **Two-step sign-in (MFA)** needs Firebase Authentication upgraded to Identity
  Platform, which is billed per active user. It is planned once that is
  approved.
- **MSG91 webhook secret in the URL** is kept as a fallback, because MSG91's
  report webhook screen may not support custom headers. Use the
  `x-webhook-secret` header where it does, and rotate the secret if the URL is
  ever shared.
