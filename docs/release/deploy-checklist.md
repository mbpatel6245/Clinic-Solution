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
| `patientPortalCommand` | Patient messages, visit change requests (including clinic offers of another time), corrections and consent. Redeploy after the Figma screens PR. |
| `publicClinicCommand` | Check, publish and hide a clinic's public page |
| `invitationCommand` | Invited staff see, accept or decline their clinic invitation |
| `approveInvitedMember` (updated) | Refuses to grant access when the invitee declined |
| `accountSecurityCommand` | "Sign out on all devices" and "Delete my account" requests (both need a sign-in within the last 10 minutes) |
| `paymentCommand` | Razorpay payment links for invoices; start or cancel the clinic plan |
| `razorpayWebhook` (HTTP) | Records verified Razorpay payments and plan changes |

`submitPublicBooking` now also accepts a `clinicId` for published clinics.

Wait for the new composite index on `messages (topic, sent_at)` to finish
building before reception staff open patient conversations.

## 2. Firebase console settings

1. **Account emails (password reset, email verification).** Google does not
   let this project change Firebase's email templates or action URL (the
   console answers `EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`), so Uvilo sends these
   emails itself through the new functions `requestPasswordReset` and
   `requestEmailVerification`. Links open `https://uvilo.in/`
   (`CLINIC_APP_URL`) and the app's own page in the person's language.
   Until mail is switched on, the app falls back to Firebase's email, so
   nothing breaks. To switch it on:
   - MSG91 → Email: the sending domain is `clinic.orbyteza.com` (DNS at
     Hostinger). SPF, DKIM and CNAME are verified; it also needs the MX
     record `mx1.mailer91.com` (priority 5) next to `mx2.mailer91.com`
     (priority 10). The approved template is `uvilo_notification`
     (subject `Uvilo: {{subject}}`), made from
     `email-templates/msg91-clinic-notification.html`.
   - In `functions/.env.clinical-solution-5dc1d` set
     `CLINIC_NOTIFICATIONS_ENABLED=true`,
     `MSG91_EMAIL_DOMAIN=clinic.orbyteza.com`,
     `MSG91_EMAIL_FROM=no-reply@clinic.orbyteza.com`,
     `MSG91_EMAIL_FROM_NAME=Uvilo` and
     `MSG91_EMAIL_TEMPLATE_ID=uvilo_notification`.
   - `firebase functions:secrets:set MSG91_AUTH_KEY` (from MSG91 → Settings →
     Authkey) and `firebase functions:secrets:set NOTIFICATION_WEBHOOK_SECRET`
     (any long random value; it guards the delivery-status webhook), then
     deploy functions. Both are required once notifications are on.
   - If deploy stops with `Cannot determine backend specification. Timeout
     after 10000`, the CLI ran out of time loading the code on your computer:
     set `FUNCTIONS_DISCOVERY_TIMEOUT=60` and deploy again.
   Turning notifications on also enables the other notification emails
   (appointments, invoices, approvals); SMS stays off until DLT approval
   because no SMS template ID is set.
2. **Linux desktop key** (only if the web API key is referrer-restricted):
   create a key limited to Identity Toolkit, Secure Token and Cloud Firestore
   APIs and build Linux with `--dart-define=LINUX_FIREBASE_API_KEY=<key>`.

## 3. Public pages

Public clinic pages live at `https://uvilo.in/c/<page-address>` and the
directory at `/find`. New QR posters point at uvilo.in. Posters printed with
`clinic.orbyteza.com` keep working because that address redirects to uvilo.in
(see `docs/release/domain-uvilo.md`); reprint them when convenient.

## 4. Razorpay payments

Payments stay off until you finish these steps. Use **test mode** keys first.

1. Razorpay Dashboard → Account & Settings → API Keys: create a key pair.
2. Save the secrets in Firebase:
   ```
   firebase functions:secrets:set RAZORPAY_KEY_ID
   firebase functions:secrets:set RAZORPAY_KEY_SECRET
   firebase functions:secrets:set RAZORPAY_WEBHOOK_SECRET
   ```
   (the webhook secret is any long random string you also type in step 3).
3. Razorpay Dashboard → Webhooks → Add: URL
   `https://asia-south1-clinical-solution-5dc1d.cloudfunctions.net/razorpayWebhook`,
   the same secret, and the events `payment_link.paid`,
   `payment_link.cancelled`, `payment_link.expired`, and every
   `subscription.*` event.
4. Create four plans in Razorpay (Subscriptions → Plans), matching the
   Figma pricing page (prices before GST):
   Solo ₹1,499 monthly, Solo ₹14,990 yearly, Clinic ₹3,499 monthly,
   Clinic ₹34,990 yearly. Then copy `docs/release/billing-plans.json` into
   Firestore document `platform_settings/billing` (signed in as platform
   owner) and fill each `razorpay_plan_id`. Network is "Talk to sales", so it
   has no self-serve plan. Free (₹0) needs no Razorpay plan: every clinic
   without a paid plan is on it.
   When you are ready to apply the limits, set `enforce_plans: true`. Then
   Free allows 100 visit records a month (counted in
   `clinics/<id>/usage/<yyyymm>`), 1 doctor and 2 staff; Solo 1 doctor and 5
   staff; Clinic 5 doctors and 10 staff. Clinic admins are not counted. A
   member approval over the limit fails with a "plan-limit" message, and a
   paid plan lifts the monthly record limit as soon as Razorpay confirms it.
   Deploy functions and rules together (new function `countClinicalRecord`).
5. Turn payments on: add `CLINIC_PAYMENTS_ENABLED=true` to `functions/.env`
   and deploy the functions again.

Patients pay on Razorpay's hosted page (UPI, cards, net banking), so the same
flow works on web, Android, iOS, Windows, macOS and Linux. Invoice totals and
paid amounts are changed only by the verified webhook.

## 5. AI drafts (optional)

AI only prepares drafts that a clinician ticks, reviews and signs.

1. Functions: set `CLINIC_AI_ENABLED=true`, `CLINIC_AI_MODEL=<Vertex model>`
   (and optionally `CLINIC_AI_LOCATION`) in `functions/.env`, enable the
   Vertex AI API, and deploy functions.
2. Per clinic: set `ai_enabled: true` on `clinics/<id>`.
3. App: build with `--dart-define=CLINIC_AI_ENABLED=true`. The "Fill from
   report text" button appears in lab results on web (with the App Check site
   key), Android, iOS and macOS. Windows and Linux have no App Check, so the
   button stays hidden there.
4. Plans: AI stays available to every clinic until you add
   `enforce_plans: true` to `platform_settings/billing`. After that only
   clinics whose active plan has `features.ai_drafts: true` can use it.

## 6. Store listing, privacy and account deletion

1. **Legal pages.** The app has public pages for the privacy policy
   (`/#/privacy`), terms of service (`/#/terms`) and cancellation and refunds
   (`/#/refunds`) on `https://uvilo.in`, written for Uvilo by
   ORBYTEZA TECH LLP. Have your legal adviser review the text in
   `lib/features/account/presentation/privacy_screen.dart`. The grievance
   contact is `inquiry@orbyteza.com`; build with
   `--dart-define=PRIVACY_CONTACT_EMAIL=<address>` to change it. Use these
   addresses in the Play Store and App Store listings and in Razorpay's
   website details (Razorpay asks for terms, privacy, refunds and contact).
2. **Account deletion.** People ask from Sign-in and security → Delete my
   account. Requests land in Firestore `account_deletion_requests` (readable
   by the platform owner). Within 30 days: delete the Firebase Auth user and
   the `users/<uid>` profile, keep clinical records the clinic must retain,
   and set the request's `status` to `done`. Give the store listing the same
   privacy page as the "delete account" web link.
3. **App ids.** All apps now use `com.orbyteza.uvilo` (Android package, iOS
   and macOS bundle id, Linux application id); the Windows and Linux programs
   are `uvilo.exe` and `uvilo`. The Firebase apps are registered and
   their config files are in the repo (Android
   `1:715512178126:android:d5c3e4baacad954482779f`, Apple
   `1:715512178126:ios:74604a393c11353482779f`). Add the upload key's SHA-1
   and SHA-256 to the Android app in Firebase console if not done yet.
   Existing test
   installs must be uninstalled once, because the package changed.
4. **Android upload key.** Create an upload keystore once, keep it safe, and
   add GitHub secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
   `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Testers must reinstall once
   when the signing key changes.

## 7. Owner dashboard

1. Deploy the new function: `firebase deploy --only functions:ownerDashboard`.
   The web app deploys from `main` as usual.
2. Give your own account the owner role once: in Firestore, open
   `users/<your uid>` and set `role` to `platform_owner` and `status` to
   `approved`. Sign out and in again.
3. In the app, open the clinic switcher and pick **All clinics**. The
   **Platform statistics** section shows totals, a row per clinic (plan,
   records used this month, patients, staff, bookings, web requests, billing)
   and open account deletion requests.
4. For a deletion request: delete the user in Firebase Authentication and
   their `users/<uid>` profile, then press **Mark done**.

## 8. Request workflows and appointment reminders (Figma 64-67, 65, 70)

1. Deploy rules, indexes and the changed functions together:
   `firebase deploy --only firestore:rules,firestore:indexes,functions:patientPortalCommand,functions:accessRequestCommand,functions:reminderRuleCommand,functions:queueAppointmentReminders`.
   Wait until the new `reminders` index (source, scheduled_at) shows
   **Enabled** in the console before opening the reminder page.
2. Records copy and billing requests (64, 66, 67) need nothing else. Billing
   approvals only record a decision and amount; refunds stay a separate,
   manual step in Razorpay or at the desk.
3. Access requests (65) need nothing else. An approval never changes roles:
   change the role on the Team page afterwards.
4. Appointment reminders (70) stay off until a clinic administrator opens
   **Clinic settings > Appointment reminders**, ticks every check and turns
   the rule on. Sending still needs notifications set up (section 2.1); with
   notifications off, queued reminders end as "skipped".

## 9. Branches and plan locations

1. Deploy the rules and the changed functions together:
   `firebase deploy --only firestore:rules,functions:branchCommand,functions:paymentCommand,functions:razorpayWebhook,functions:countClinicalRecord,functions:prepareClinicalAiDraft,functions:approveInvitedMember`.
   No new index is needed.
2. Each plan's `limits.locations` in `platform_settings/billing` caps the main
   clinic plus its active branches (Free 1, Solo 1, Clinic 2). Like the other
   limits, it applies only once `enforce_plans` is `true`; before that, any
   number of branches can be added.
3. A clinic administrator adds a branch in **Clinic settings > Branches and
   locations**. A branch is its own clinic (address, hours, patients, team,
   public page) that uses the main clinic's plan: records and doctor and staff
   seats are counted across all locations, and the branch has no plan page.
4. Archiving a branch keeps its records but closes it to its team and to
   bookings, and frees the location. If a plan lapses below the branches in
   use, existing branches keep working but none can be added or restored.

## 10. Domain move to uvilo.in

Follow `docs/release/domain-uvilo.md`: DNS at Hostinger, the domain in
HostGator cPanel, Firebase authorized domains, `CLINIC_APP_URL`, Razorpay
website details, and the uvilo.fit redirect.

## 11. Referral letters, waiting-room token screen and clinic data export

1. Deploy the rules and the new function together:
   `firebase deploy --only firestore:rules,functions:clinicDataExport`.
   No new index is needed.
2. Referral letters: doctors open a patient, then the **Referrals** tab.
   Letters print on the prescription letterhead (Clinic settings >
   Prescription print). A saved letter cannot be edited; its author can
   withdraw it and write a new one.
3. Token screen: on **Front desk**, press **Token screen** on the computer
   or TV in the waiting room (press F11 in a browser for full screen).
   Token numbers follow check-in order each day. Staff press **Call token**
   on a checked-in patient to show it under "Now serving". Names are hidden
   unless staff switch on first names (first name and last initial only).
4. Clinic data export: a clinic administrator opens **Import & export** and
   uses **Export all clinic data**. The ZIP is built on that device; the
   server keeps no copy, and every export is written to the audit log.
   Branch managers cannot export.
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
| `patientPortalCommand` | Patient messages, visit change requests (including clinic offers of another time), corrections and consent. Redeploy after the Figma screens PR. |
| `publicClinicCommand` | Check, publish and hide a clinic's public page |
| `invitationCommand` | Invited staff see, accept or decline their clinic invitation |
| `approveInvitedMember` (updated) | Refuses to grant access when the invitee declined |
| `accountSecurityCommand` | "Sign out on all devices" and "Delete my account" requests (both need a sign-in within the last 10 minutes) |
| `paymentCommand` | Razorpay payment links for invoices; start or cancel the clinic plan |
| `razorpayWebhook` (HTTP) | Records verified Razorpay payments and plan changes |

`submitPublicBooking` now also accepts a `clinicId` for published clinics.

Wait for the new composite index on `messages (topic, sent_at)` to finish
building before reception staff open patient conversations.

## 2. Firebase console settings

1. **Account emails (password reset, email verification).** Google does not
   let this project change Firebase's email templates or action URL (the
   console answers `EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`), so Uvilo sends these
   emails itself through the new functions `requestPasswordReset` and
   `requestEmailVerification`. Links open `https://uvilo.in/`
   (`CLINIC_APP_URL`) and the app's own page in the person's language.
   Until mail is switched on, the app falls back to Firebase's email, so
   nothing breaks. To switch it on:
   - MSG91 → Email: the sending domain is `clinic.orbyteza.com` (DNS at
     Hostinger). SPF, DKIM and CNAME are verified; it also needs the MX
     record `mx1.mailer91.com` (priority 5) next to `mx2.mailer91.com`
     (priority 10). The approved template is `uvilo_notification`
     (subject `Uvilo: {{subject}}`), made from
     `email-templates/msg91-clinic-notification.html`.
   - In `functions/.env.clinical-solution-5dc1d` set
     `CLINIC_NOTIFICATIONS_ENABLED=true`,
     `MSG91_EMAIL_DOMAIN=clinic.orbyteza.com`,
     `MSG91_EMAIL_FROM=no-reply@clinic.orbyteza.com`,
     `MSG91_EMAIL_FROM_NAME=Uvilo` and
     `MSG91_EMAIL_TEMPLATE_ID=uvilo_notification`.
   - `firebase functions:secrets:set MSG91_AUTH_KEY` (from MSG91 → Settings →
     Authkey) and `firebase functions:secrets:set NOTIFICATION_WEBHOOK_SECRET`
     (any long random value; it guards the delivery-status webhook), then
     deploy functions. Both are required once notifications are on.
   - If deploy stops with `Cannot determine backend specification. Timeout
     after 10000`, the CLI ran out of time loading the code on your computer:
     set `FUNCTIONS_DISCOVERY_TIMEOUT=60` and deploy again.
   Turning notifications on also enables the other notification emails
   (appointments, invoices, approvals); SMS stays off until DLT approval
   because no SMS template ID is set.
2. **Linux desktop key** (only if the web API key is referrer-restricted):
   create a key limited to Identity Toolkit, Secure Token and Cloud Firestore
   APIs and build Linux with `--dart-define=LINUX_FIREBASE_API_KEY=<key>`.

## 3. Public pages

Public clinic pages live at `https://uvilo.in/c/<page-address>` and the
directory at `/find`. New QR posters point at uvilo.in. Posters printed with
`clinic.orbyteza.com` keep working because that address redirects to uvilo.in
(see `docs/release/domain-uvilo.md`); reprint them when convenient.

## 4. Razorpay payments

Payments stay off until you finish these steps. Use **test mode** keys first.

1. Razorpay Dashboard → Account & Settings → API Keys: create a key pair.
2. Save the secrets in Firebase:
   ```
   firebase functions:secrets:set RAZORPAY_KEY_ID
   firebase functions:secrets:set RAZORPAY_KEY_SECRET
   firebase functions:secrets:set RAZORPAY_WEBHOOK_SECRET
   ```
   (the webhook secret is any long random string you also type in step 3).
3. Razorpay Dashboard → Webhooks → Add: URL
   `https://asia-south1-clinical-solution-5dc1d.cloudfunctions.net/razorpayWebhook`,
   the same secret, and the events `payment_link.paid`,
   `payment_link.cancelled`, `payment_link.expired`, and every
   `subscription.*` event.
4. Create four plans in Razorpay (Subscriptions → Plans), matching the
   Figma pricing page (prices before GST):
   Solo ₹1,499 monthly, Solo ₹14,990 yearly, Clinic ₹3,499 monthly,
   Clinic ₹34,990 yearly. Then copy `docs/release/billing-plans.json` into
   Firestore document `platform_settings/billing` (signed in as platform
   owner) and fill each `razorpay_plan_id`. Network is "Talk to sales", so it
   has no self-serve plan. Free (₹0) needs no Razorpay plan: every clinic
   without a paid plan is on it.
   When you are ready to apply the limits, set `enforce_plans: true`. Then
   Free allows 100 visit records a month (counted in
   `clinics/<id>/usage/<yyyymm>`), 1 doctor and 2 staff; Solo 1 doctor and 5
   staff; Clinic 5 doctors and 10 staff. Clinic admins are not counted. A
   member approval over the limit fails with a "plan-limit" message, and a
   paid plan lifts the monthly record limit as soon as Razorpay confirms it.
   Deploy functions and rules together (new function `countClinicalRecord`).
5. Turn payments on: add `CLINIC_PAYMENTS_ENABLED=true` to `functions/.env`
   and deploy the functions again.

Patients pay on Razorpay's hosted page (UPI, cards, net banking), so the same
flow works on web, Android, iOS, Windows, macOS and Linux. Invoice totals and
paid amounts are changed only by the verified webhook.

## 5. AI drafts (optional)

AI only prepares drafts that a clinician ticks, reviews and signs.

1. Functions: set `CLINIC_AI_ENABLED=true`, `CLINIC_AI_MODEL=<Vertex model>`
   (and optionally `CLINIC_AI_LOCATION`) in `functions/.env`, enable the
   Vertex AI API, and deploy functions.
2. Per clinic: set `ai_enabled: true` on `clinics/<id>`.
3. App: build with `--dart-define=CLINIC_AI_ENABLED=true`. The "Fill from
   report text" button appears in lab results on web (with the App Check site
   key), Android, iOS and macOS. Windows and Linux have no App Check, so the
   button stays hidden there.
4. Plans: AI stays available to every clinic until you add
   `enforce_plans: true` to `platform_settings/billing`. After that only
   clinics whose active plan has `features.ai_drafts: true` can use it.

## 6. Store listing, privacy and account deletion

1. **Legal pages.** The app has public pages for the privacy policy
   (`/#/privacy`), terms of service (`/#/terms`) and cancellation and refunds
   (`/#/refunds`) on `https://uvilo.in`, written for Uvilo by
   ORBYTEZA TECH LLP. Have your legal adviser review the text in
   `lib/features/account/presentation/privacy_screen.dart`. The grievance
   contact is `inquiry@orbyteza.com`; build with
   `--dart-define=PRIVACY_CONTACT_EMAIL=<address>` to change it. Use these
   addresses in the Play Store and App Store listings and in Razorpay's
   website details (Razorpay asks for terms, privacy, refunds and contact).
2. **Account deletion.** People ask from Sign-in and security → Delete my
   account. Requests land in Firestore `account_deletion_requests` (readable
   by the platform owner). Within 30 days: delete the Firebase Auth user and
   the `users/<uid>` profile, keep clinical records the clinic must retain,
   and set the request's `status` to `done`. Give the store listing the same
   privacy page as the "delete account" web link.
3. **App ids.** All apps now use `com.orbyteza.uvilo` (Android package, iOS
   and macOS bundle id, Linux application id); the Windows and Linux programs
   are `uvilo.exe` and `uvilo`. The Firebase apps are registered and
   their config files are in the repo (Android
   `1:715512178126:android:d5c3e4baacad954482779f`, Apple
   `1:715512178126:ios:74604a393c11353482779f`). Add the upload key's SHA-1
   and SHA-256 to the Android app in Firebase console if not done yet.
   Existing test
   installs must be uninstalled once, because the package changed.
4. **Android upload key.** Create an upload keystore once, keep it safe, and
   add GitHub secrets `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`,
   `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD`. Testers must reinstall once
   when the signing key changes.

## 7. Owner dashboard

1. Deploy the new function: `firebase deploy --only functions:ownerDashboard`.
   The web app deploys from `main` as usual.
2. Give your own account the owner role once: in Firestore, open
   `users/<your uid>` and set `role` to `platform_owner` and `status` to
   `approved`. Sign out and in again.
3. In the app, open the clinic switcher and pick **All clinics**. The
   **Platform statistics** section shows totals, a row per clinic (plan,
   records used this month, patients, staff, bookings, web requests, billing)
   and open account deletion requests.
4. For a deletion request: delete the user in Firebase Authentication and
   their `users/<uid>` profile, then press **Mark done**.

## 8. Request workflows and appointment reminders (Figma 64-67, 65, 70)

1. Deploy rules, indexes and the changed functions together:
   `firebase deploy --only firestore:rules,firestore:indexes,functions:patientPortalCommand,functions:accessRequestCommand,functions:reminderRuleCommand,functions:queueAppointmentReminders`.
   Wait until the new `reminders` index (source, scheduled_at) shows
   **Enabled** in the console before opening the reminder page.
2. Records copy and billing requests (64, 66, 67) need nothing else. Billing
   approvals only record a decision and amount; refunds stay a separate,
   manual step in Razorpay or at the desk.
3. Access requests (65) need nothing else. An approval never changes roles:
   change the role on the Team page afterwards.
4. Appointment reminders (70) stay off until a clinic administrator opens
   **Clinic settings > Appointment reminders**, ticks every check and turns
   the rule on. Sending still needs notifications set up (section 2.1); with
   notifications off, queued reminders end as "skipped".

## 9. Branches and plan locations

1. Deploy the rules and the changed functions together:
   `firebase deploy --only firestore:rules,functions:branchCommand,functions:paymentCommand,functions:razorpayWebhook,functions:countClinicalRecord,functions:prepareClinicalAiDraft,functions:approveInvitedMember`.
   No new index is needed.
2. Each plan's `limits.locations` in `platform_settings/billing` caps the main
   clinic plus its active branches (Free 1, Solo 1, Clinic 2). Like the other
   limits, it applies only once `enforce_plans` is `true`; before that, any
   number of branches can be added.
3. A clinic administrator adds a branch in **Clinic settings > Branches and
   locations**. A branch is its own clinic (address, hours, patients, team,
   public page) that uses the main clinic's plan: records and doctor and staff
   seats are counted across all locations, and the branch has no plan page.
4. Archiving a branch keeps its records but closes it to its team and to
   bookings, and frees the location. If a plan lapses below the branches in
   use, existing branches keep working but none can be added or restored.

## 10. Domain move to uvilo.in

Follow `docs/release/domain-uvilo.md`: DNS at Hostinger, the domain in
HostGator cPanel, Firebase authorized domains, `CLINIC_APP_URL`, Razorpay
website details, and the uvilo.fit redirect.

## 11. Referral letters, waiting-room token screen and clinic data export

1. Deploy the rules and the new function together:
   `firebase deploy --only firestore:rules,functions:clinicDataExport`.
   No new index is needed.
2. Referral letters: doctors open a patient, then the **Referrals** tab.
   Letters print on the prescription letterhead (Clinic settings >
   Prescription print). A saved letter cannot be edited; its author can
   withdraw it and write a new one.
3. Token screen: on **Front desk**, press **Token screen** on the computer
   or TV in the waiting room (press F11 in a browser for full screen).
   Token numbers follow check-in order each day. Staff press **Call token**
   on a checked-in patient to show it under "Now serving". Names are hidden
   unless staff switch on first names (first name and last initial only).
4. Clinic data export: a clinic administrator opens **Import & export** and
   uses **Export all clinic data**. The ZIP is built on that device; the
   server keeps no copy, and every export is written to the audit log.
   Branch managers cannot export.

## 12. Video consults (100ms)

Video is off until every step below is done. Until then nobody sees a video
button and the server refuses video calls.

1. Create a 100ms account at https://dashboard.100ms.live (India region).
   Create a **Video conferencing** template with exactly two roles:
   `host` (the doctor) and `guest` (the patient). Both can publish audio and
   video. Turn recording **off**. Note the template id and the subdomain
   (the part before `.app.100ms.live`).
2. In 100ms **Developer**, copy the app access key and app secret, then:
   `firebase functions:secrets:set HMS_ACCESS_KEY` and
   `firebase functions:secrets:set HMS_SECRET`.
   Do this before any `firebase deploy --only functions`, because the video
   function needs both secrets to exist.
3. Add to `functions/.env`:
   `CLINIC_VIDEO_ENABLED=true`, `HMS_TEMPLATE_ID=<template id>`,
   `HMS_SUBDOMAIN=<subdomain>`.
4. Deploy: `firebase deploy --only firestore:rules,functions:videoConsultCommand`.
5. In GitHub, **Settings > Secrets and variables > Actions > Variables**, add
   `CLINIC_VIDEO_ENABLED` = `true`. The next web deploy and app builds then
   show the video buttons. Local builds need
   `--dart-define=CLINIC_VIDEO_ENABLED=true`.
6. Stores: Play Console data safety and App Store privacy must now list
   camera and microphone (used only during a video visit, not collected or
   stored).
7. Use: front desk opens a booked visit and presses **Make video visit**.
   The patient sees **Join video visit** in their portal and agrees to a
   short consent each time. The doctor joins from My day or the front desk.
   Joining opens 15 minutes before the visit and closes 1 hour after it.
   On Android and iPhone the call runs inside the app; on web and desktop it
   opens the 100ms meeting page in a new tab. Calls are never recorded.
8. Cost: 100ms gives 10,000 free minutes a month, then about $0.004 per
   person per minute (a 15 minute visit with 2 people is about 30 minutes).

See also `docs/security/step1-hardening.md` for the earlier security steps.
 for the earlier security steps.
