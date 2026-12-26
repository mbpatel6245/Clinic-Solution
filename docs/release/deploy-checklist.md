# Deploy checklist

Run these from a machine signed in to the `clinical-solution-5dc1d` Firebase
project, after the pull request is merged. The sections are in the order the
features were built. One `firebase deploy --only firestore:rules,firestore:indexes`
and one `firebase deploy --only functions` from an up-to-date `main` cover the
deploy step of every section.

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
| `invitationCommand` | Invited staff see, accept or decline their clinic invitation. Accepting opens that clinic at once (section 22) |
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
   - MSG91 → Email: the sending domain is `uvilo.in` (DNS at Hostinger):
     the MSG91 CNAMEs (bounce, DKIM, links) and DMARC. The approved template is `uvilo_notification`
     (subject `Uvilo: {{subject}}`), made from
     `email-templates/msg91-clinic-notification.html`.
   - In `functions/.env.clinical-solution-5dc1d` set
     `CLINIC_NOTIFICATIONS_ENABLED=true`,
     `MSG91_EMAIL_DOMAIN=uvilo.in`,
     `MSG91_EMAIL_FROM=no-reply@uvilo.in`,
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
directory at `/find`. QR posters point at uvilo.in. Older posters keep working through the
redirects in `web/.htaccess` (see `docs/release/domain-uvilo.md`).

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

## 5. AI assistance (optional)

AI only prepares drafts that a clinician checks and signs. Full steps are in
[docs/ai/vertex-ai-setup.md](../ai/vertex-ai-setup.md):

1. Vertex AI API and the functions' role are in place; model
   `gemini-3.8-flash` in region `global` (no Gemini model runs in Mumbai).
2. Register App Check for each app (web site key goes in the GitHub variable
   `APP_CHECK_WEB_SITE_KEY`).
3. Set `CLINIC_AI_ENABLED=true`, `CLINIC_AI_MODEL=gemini-3.8-flash` and
   `CLINIC_AI_LOCATION=global` in `functions/.env`, then
   `firebase deploy --only functions:prepareClinicalAiDraft,functions:patientPortalCommand,firestore:rules`.
4. Each clinic admin turns on **AI assistance for doctors** in Clinic profile.
   No app rebuild flag is needed any more.
5. Plans: with `enforce_plans: true` only plans with `features.ai_drafts`
   can use AI.

## 6. Store listing, privacy and account deletion

1. **Legal pages.** The app has public pages for the privacy policy
   (`/privacy`), terms of service (`/terms`) and cancellation and refunds
   (`/refunds`) on `https://uvilo.in`, written for Uvilo by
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
3. In the app, open the clinic switcher and pick **All clinics**. Section 17
   describes the pages.
4. For a deletion request: open **Accounts > People who asked to be deleted**
   and press **Delete**. It removes the profile and the sign-in, and closes the
   request.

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

Moving the website from HostGator to Firebase Hosting:
`docs/release/firebase-hosting.md`.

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

## 12. WhatsApp reminders and app notifications

1. Deploy functions: `firebase deploy --only functions` (adds
   `pushTokenCommand`; updates the reminder planner, dispatcher and MSG91
   webhook). No rule or index changes.
2. App notifications: upload the APNs key for iPhone and add the
   `FCM_VAPID_KEY` repository variable for the web app. Android needs nothing.
3. WhatsApp: connect the number in MSG91, get the `appointment_reminder`
   Utility template approved, enter its details in Global notifications and
   add the webhook for delivery reports and inbound replies.

Exact steps: `docs/notifications/whatsapp-and-push.md`.

## 13. Video consults (100ms)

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

## 14. Paid video consults (Razorpay Route)

Patients pay the clinic's video consult fee in the app before joining.
Razorpay Route sends the clinic its share and Uvilo keeps the commission.
Nothing is charged through Razorpay until step 4. Until then a clinic with a
UPI ID takes the fee on that UPI ID instead (section 38).

1. Ask Razorpay to enable **Route** on the Uvilo account (Dashboard >
   Support, or reply to routepriority@razorpay.com). Review takes 5 to 7
   working days.
2. Deploy: `firebase deploy --only firestore:rules,firestore:indexes,functions:paymentCommand,functions:razorpayWebhook,functions:videoConsultCommand,functions:ownerDashboard`.
   The Razorpay webhook already sends `payment_link.paid`; nothing to add.
3. For each clinic: in Razorpay Dashboard > **Route > Linked accounts**, add
   the clinic (business name, PAN, bank account; Razorpay checks the bank).
   Leave its settlement schedule on the default: Razorpay says a linked
   account's own schedule overrides the one-day hold Uvilo puts on each
   transfer. Copy its id (`acc_...`). In Uvilo, open **All clinics > Paid
   video consults**, press **Add account** on that clinic and paste the id.
4. On the same card, set the commission (default 5%) and switch **Paid
   video consults** on. Removing a clinic's account turns fees off for that
   clinic only; the switch turns them off for everyone.
5. Clinic administrators set their fee (₹100 to ₹3,000) in **Clinic
   settings > Video consult fee**. The fee is fixed when a visit becomes a
   video visit.
6. Money flow: the patient pays on Razorpay's page; the clinic's share is
   transferred on hold until one day after the visit, then settles to its
   bank. A clinic administrator can refund from the same card before or
   after that; the refund also takes the clinic's share back.
7. Before switching on for real clinics, test once with a small fee (for
   example ₹100 on a test clinic): pay, check the transfer under Route >
   Transfers (on hold), then refund it and check the reversal. If a transfer
   ever fails (for example while Route is not yet enabled), the payment is
   still recorded; send the clinic's share by hand from Route > Payments.
8. Tax: charge 18% GST on Uvilo's commission, and check with your CA whether
   section 194-O TDS (0.1%) applies to the clinic's share.

## 15. Paid services: owner on/off, monthly limits, per-clinic stop

The **All clinics > Paid services** page controls everything that costs
Uvilo money per use: WhatsApp, SMS and email (MSG91), AI drafts (Vertex AI),
video consults (100ms) and online invoice payments (Razorpay fee). Nothing
changes until the owner changes it: every service starts on, with no limit.

1. Deploy: `firebase deploy --only firestore:rules,functions`. All
   functions, because every one that sends a message (notification queues,
   reminders, invitations, test sends) or starts a paid service
   (`prepareClinicalAiDraft`, `videoConsultCommand`, `paymentCommand`) now
   checks the owner's settings, and `ownerDashboard` reports the usage.
2. Open **All clinics > Paid services**. For each service:
   - the switch turns it on or off for every clinic (WhatsApp, SMS and email
     use the same switch as Global notifications);
   - **No monthly limit** sets how many uses one clinic may make in a
     calendar month (a branch shares its main clinic's limit);
   - **All clinics allowed** lets you untick clinics to stop the service for
     them only.
3. What a clinic sees: AI says it is switched off for now; video and online
   payments say they are paused and to contact Uvilo support; held-back
   messages are marked skipped (they are not sent later).
4. Uses are counted from the moment this is deployed, in
   `clinics/{id}/paid_usage/{yyyymm}` and `paid_usage/{yyyymm}` (server only).
   A video visit counts once when it is set up, an invoice payment link once
   when it is created. The limit is checked just before each use, so a burst
   can go a few over.
5. The "Not set up on the server yet" tag means the deploy setting is off
   (`CLINIC_NOTIFICATIONS_ENABLED`, `CLINIC_AI_ENABLED` + `CLINIC_AI_MODEL`,
   `CLINIC_VIDEO_ENABLED`, `CLINIC_PAYMENTS_ENABLED` in `functions/.env`).
   The owner switch can only turn a service off; it cannot run one that the
   server is not set up for.
6. Plan subscriptions (clinics paying Uvilo) are never blocked here.

## 16. AI credits per plan, top-up packs

Every clinic gets AI credits each month from its plan, and each AI task uses
a few of them. Defaults: **Free 20, Solo 200, Clinic 600** credits a month.
Translation and decision support cost 1, a visit summary and lab results from
text cost 2, a scanned lab report costs 5. (Translation and visit summaries have a price but no
screen yet, so the website does not mention them.) Top-up packs (100 for ₹149, 300 for
₹399, 1,000 for ₹1,199) are bought through a Razorpay payment link and never
expire. Credits are on as soon as this is deployed.

1. Deploy: `firebase deploy --only firestore:rules,functions:prepareClinicalAiDraft,functions:paymentCommand,functions:razorpayWebhook,functions:ownerDashboard`.
2. Open **All clinics > Paid services > AI credits** to change the
   monthly credits per plan, the credits per task and the packs, or to switch
   credits off. Saving writes `platform_settings/ai_credits`; with no
   document the defaults above apply.
3. Use **Give credits** on a clinic for free top-up credits (for the pilot
   clinic, say). A negative number takes unused top-up credits back.
4. If `enforce_plans` is ever turned on, set `features.ai_drafts: true` on
   the Free plan in `platform_settings/billing`, or Free clinics get no AI at
   all (their 20 credits would never be used).
5. What a clinic sees: **Billing > Plan & usage** shows credits left this
   month, top-up credits and the pack buttons (web and desktop only; store
   builds never sell in the app, like plans). When credits run out, AI says
   so and points admins to Plan & usage.
6. How it counts: the month's plan credits go first, then top-up credits.
   A task that fails gets its credits back. Plan credits reset on the 1st
   (UTC) and do not carry over. Branches use the main clinic's plan, credits
   and wallet. Data: `clinics/{id}/ai_credits/{yyyymm}` and
   `clinics/{id}/ai_credits/wallet` (server only; admins, accounts and
   doctors can read). The Paid services AI switch, clinic stop and monthly
   limit still apply on top, as does the daily safety cap.
7. Packs are paid in full on Razorpay's page and credited only by the signed
   webhook, and only for the exact pack price; a different amount is marked
   `review: amount-mismatch` on the payment link for you to check.
8. Every plan has every feature. New clinics start with every module on;
   existing clinics keep theirs. AI stays off until the clinic turns on **AI
   assistance for doctors** in Clinic profile. In **All clinics > Plans &
   income > Free > Edit**, turn every feature on before **Apply plan limits**
   is ever turned on, or Free clinics get no AI. WhatsApp, email and video have
   no limit per clinic until you set one in **All clinics > Paid services**.

## 17. Platform owner console

The owner account (All clinics) has its own menu: Overview, Clinics, Accounts,
Plans & income, Paid services, Activity log and All data. Until the functions
are deployed, these pages show an error, because the app calls new server
actions.

1. Deploy all functions: `firebase deploy --only functions`. No rules or index
   changes are needed. New: `auditPlatformSettings`, `auditOwnerOpenings`.
   Changed: `ownerDashboard`, `cleanupDeletedClinic`, `paymentCommand`,
   `prepareClinicalAiDraft` and everything that checks plan limits.
2. Sign in as the owner, choose **All clinics** and check each page opens.
3. Deleting a clinic has two steps. **Clinics > Delete** closes it
   and keeps its data under **Deleted clinics**, where it can be restored.
   **Delete for good** erases it, its branches and all their records, and asks
   for the clinic name. A clinic Razorpay still charges cannot be deleted until
   its plan is cancelled. A restored clinic must publish its public page again.
4. **Give a free plan or limits** (on a clinic) is stored as `override` in
   `clinics/{id}/billing/subscription`. The better of the paid and the given
   plan applies. Limits only bind while **Plans & income > Apply plan limits**
   is on.
5. A new plan price needs a new plan in Razorpay first; enter its id with the
   price. Clinics already paying keep the old price.
6. Every owner action, every clinic opened by an owner account and every change
   to platform settings is written to `platform_audit`, which only the server
   can write. Private notes are in `platform_clinic_notes` and reasons for
   suspending an account in `platform_suspensions`; clinics can read neither.
7. **Records left from removed clinics** (Clinics page) lists clinics that no
   longer exist but still have records, for example after a clinic was removed
   in the Firebase console. **Erase records** removes them for good.

## 18. Clinic flows: online bookings, patient visits and clinic settings

Deploy these before or together with the web app. Until then, clinic admins
cannot rename their clinic, patients do not see their own appointments, and
reception cannot complete an online booking.

1. Rules and indexes: `firebase deploy --only firestore:rules,firestore:indexes`.
   Wait until the new `appointments` index (patient, time) shows **Enabled** in
   the Firebase console; it can take a few minutes.
2. Functions: `firebase deploy --only functions`. Changed: `operationalCommand`
   (links an online booking to a patient and a doctor) and `provisionInvitation`
   (keeps the invited person's name and does not ask for a second password).
3. Check: as clinic admin, save **Clinic settings**. Book a visit from the
   public page, then at reception choose it in the queue, complete the booking and check the patient
   in. Sign in as a patient and check their appointment is listed.

## 19. Walk-in queue, empty prescriptions and admin limits

Deploy the functions before the web app: the new app sends walk-in patients to
the queue through the server, and an older server refuses that request. If
section 18 is not deployed yet, one run of each command covers both sections.

1. Functions: `firebase deploy --only functions`. Changed: `operationalCommand`
   (new `walkIn` command), `operationalPractitioners` (nurses can read the
   doctor list), `clinicalCommand` (refuses to sign an empty prescription, and
   the first doctor to open an unassigned walk-in takes it) and
   `sendTestNotification`.
2. Rules: `firebase deploy --only firestore:rules`. Clinic admins can now list
   and change staff only in the clinic they have open, and audit entries must
   carry the writer's own id and the server time.
3. Check: at reception, register a walk-in and see the token in the queue. As a
   doctor, open that visit; signing it empty must be refused. As clinic admin,
   open **Team** and change a role.

## 20. Sign-in and privacy gaps

1. Functions: `firebase deploy --only functions:approveInvitedMember`. Its error
   log no longer holds the invited person's email address. Nothing in the app
   waits for this.
2. Check on the live site: sign out and sign in again; leave a signed-in tab
   for 30 minutes, then unlock it with the password.

## 21. Clinic requests and their emails

1. Functions: `firebase deploy --only functions`. The "request received" and
   "access ready" emails have new wording (`template_catalog.json` is built
   into the functions). Nothing in the app waits for this. If you saved your
   own version of **Account awaiting approval** or **Account approved** in the
   notification templates, that version is still the one sent.
2. Check on the live site: register a test clinic with an address you can
   read. The "We received your clinic request" email arrives in a minute or
   two, and the clinic waits on top of **All clinics > Clinics**. Approve it
   there: "Your clinic access is ready" arrives.
3. Email look: after the functions are deployed, copy
   `email-templates/msg91-clinic-notification.html` into a new version of the
   MSG91 email template `uvilo_notification` and make it active. In the app,
   **Global notifications**, set the email sender name to `Uvilo`.
4. Verification and password reset links now open `/auth-action`. Links in
   emails already sent work again once the website is deployed.
5. No email? In Firestore, open `notification_outbox` and sort by
   `created_at`. `sent` means MSG91 accepted it (look in MSG91 > Email > Logs,
   and in spam); `failed` with `provider_ip_not_whitelisted` means IP security
   is on for the MSG91 auth key, and Cloud Functions have no fixed address;
   any other `failed` has the reason in `error`; no new entry means the
   `notifyAccountCreated` function is not deployed.

## 22. Invited staff get in when they accept

1. Functions: `firebase deploy --only functions`, before or right after the
   website goes live. Until then an accepted invitation still waits for the
   platform owner's **Approve** button. No rules or indexes change.
2. If you saved your own version of **New member invitation** in the
   notification templates, that version is still sent: remove "pending
   approval" from it.
3. Check on the live site: invite a test address from **Team**, choose a
   password from the email, sign in and accept. **Open clinic** opens that
   clinic with the invited role only. A new clinic sign-up still waits for you.
4. People who accepted earlier and still wait: they sign in and choose
   **Try again**, or you press **Approve** as before.

## 23. Clinic page addresses, QR poster and app download banner

1. Deploy before merging or right after:
   `firebase deploy --only firestore:indexes,functions:publicClinicCommand`.
   Until then a new clinic's page address starts empty instead of random, and
   an unknown address says "could not be loaded" instead of "not found".
2. Check: in **Clinic settings > Public page**, a clinic that never published
   shows a random address. Publish, change the address, publish again: both
   addresses open the page, and another clinic cannot take either.
3. When the app is live in a store, put its public listing address in
   `lib/core/platform/app_store_links.dart` and deploy the website. The
   download banner then shows on phones of that kind, and new posters name
   the store. Clinics must print the poster again to get the new text.

## 24. Report AI output (Google Play AI content policy)

1. Deploy: `firebase deploy --only functions:reportAiOutput`. Until then the
   "Report AI output" button beside AI drafts says the report could not be
   sent. No rules or index change: the new collections `ai_output_reports`
   and `ai_output_report_limits` are server-only, which the existing rules
   already enforce.
2. Check: open an AI draft (lab scan, pasted lab text or decision support),
   choose **Report AI output**, pick a reason and send. A document appears in
   Firestore under `ai_output_reports` with the task, reason and note only.
3. Review open reports there every week and set `status` to `reviewed`.

## 25. Message templates in all 12 languages

1. `firebase deploy --only firestore:rules,functions`. Until then the editor
   still refuses to save a template in a language other than English, Hindi or
   Gujarati, and messages in those languages go out in English.
2. Check: as platform owner, open **Platform settings > SMS & email templates**,
   choose Marathi, change a message and save it.
3. SMS in a language needs its own DLT-approved template in MSG91.

## 26. Automatic erasing of clinics that left

1. **Look first:** as platform owner, open **Clinics > Deleted clinics**. After
   this deploy every clinic there is erased for good 85 days after it was
   deleted. Restore a clinic that should stay.
2. `firebase deploy --only functions:eraseDepartedClinicsNightly,functions:ownerDashboard,functions:cleanupDeletedClinic`.
   No rules or index change.
3. Check: **Deleted clinics** shows an erase date for each clinic. **Keep
   records** stops it, for example when the law requires the records longer.
   After **Stop keeping records** it waits at least 7 more days.
4. The job runs every night at 2:00 (India). It only looks at clinics under
   Deleted clinics, never at suspended or unpaid ones, and skips a clinic
   Razorpay still charges. Each erase is in the **Activity log**. An erase
   that fails is in the function's log and is tried again the next night.
5. Copies in backups or exports made outside the app are not touched. If
   Firestore backups are on, keep them no longer than 90 days in total.

## 27. Crash reports and usage counts (Android and iPhone apps)

Nothing to deploy with the CLI. The website deploy publishes the new privacy
policy, and should be live before the app update.

1. Firebase console > **Analytics**: if it asks, turn on Google Analytics for
   this project. Keep **Google signals** and ads links off.
2. Firebase console > **Crashlytics**: open it once for the Android app
   `com.orbyteza.uvilo`. It starts listening after the first report.
3. Google Play Console > App content > **Data safety**: add the new rows from
   `docs/store/google-play.md` before a build with this change goes to a
   track. **Advertising ID** stays **No**.
4. Check: install the release build, open a few pages, and look for the page
   names under Analytics > Realtime. They must be plain names such as
   `appointments`, never a person or an address with an id.

## 28. Visits that close properly and an up-to-date clinic page

Functions only. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:clinicalCommand,functions:publicClinicCommand,functions:refreshPublicPageForMember,functions:refreshPublicPageForClinic
```

1. `clinicalCommand`: a doctor can sign a prescription after reception has
   already marked the visit finished.
2. `publicClinicCommand` and the two new `refreshPublicPage...` functions: the
   public clinic page shows the doctor's own name, and follows later changes
   to names, hours and the team.
3. An existing public page is refreshed at the next change. To refresh it at
   once, open Clinic settings > Online booking page and save it again.

## 29. Right roles on the owner's Accounts page

One function, not urgent. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:ownerDashboard
```

Accounts then shows what each person does in their clinic, and the activity
log names the clinic that was given AI credits. Until then the page shows the
role chosen at sign-up.

## 30. Cancel a bill, and the reason Razorpay refuses a request

Functions only. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:paymentCommand,functions:razorpayWebhook
```

1. **Cancel bill** in Billing works only after this deploy. Until then it says
   to try again.
2. Try **Collect online** once on a test bill. If Razorpay refuses it, open
   Google Cloud > Logs Explorer and search `Razorpay request failed`. The new
   `detail` field shows Razorpay's own reason, with phone numbers and email
   addresses hidden.

## 34. "Open Uvilo" in emails opens the app

Functions only. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:dispatchEventNotifications,functions:dispatchDueReminders
```

The button then opens the app (`/home`, or sign-in for someone signed out).
Until then it opens the public homepage.

## 31. Video rooms that close with the visit

Functions only. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:videoConsultCommand,functions:closeVideoRoom
```

1. **End video for all** now also puts out the people still in the call.
   Finishing, cancelling or missing a video visit closes its room.
2. In the 100ms dashboard, open the template, then the `host` and `guest`
   roles, and turn off **Start/Stop Room Composite Recording** under
   Permissions (done 26 December 2026). Otherwise the doctor sees
   **Start Recording**, while patients are told that calls are not recorded.

## 31a. Lab reports with any field

Functions only. No rules or index changes. Deploy right after the merge:

```sh
firebase deploy --only functions:clinicalArtifactCommand,functions:prepareClinicalAiDraft
```

1. Until `clinicalArtifactCommand` is deployed, a lab report that uses a number
   without a unit, a range beside "<0.01", a worded range, a section, a remark
   or more than 50 rows cannot be saved. Other reports save as before.
2. Until `prepareClinicalAiDraft` is deployed, AI reads numbers only, and the
   app keeps saying so. Then scan one real report that has a result in words,
   such as a urine report, and compare every row with the paper.

## 32. Staff alerts and the test notification

Functions only. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:pushTokenCommand,functions:dispatchEventNotifications,functions:notifyAppointmentChanged,functions:notifyPatientRequest
```

1. Until then **Send a test** says that the test could not be sent, and staff
   get no alert for online bookings.
2. Check: Preferences > App notifications > **Turn on** > **Send a test**, then
   leave the app. Next, book a visit from the public clinic page: reception,
   the clinic admin and the visit's doctor get a notification within a minute
   or two.

## 33. "Dr." on doctors' messages and in video visits

Functions only. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:patientPortalCommand,functions:videoConsultCommand
```

New portal messages from a doctor and the doctor's name in a video visit then
start with **Dr.** Every other screen shows it from the app itself. Messages
sent before the deploy keep the name they were sent with.

## 35. Online booking refuses a time that is taken

Functions only. No rules or index changes. Deploy after the merge:

```sh
firebase deploy --only functions:submitPublicBooking,functions:patientPortalCommand
```

Until then the booking page and the patient app accept a taken time, as before.
To check: book one time twice on a clinic's public page. With one doctor, the
second try says the time is already booked.

## 36. The clinic's own UPI QR on bills, and doctors who collect payment

Access rules and one function. No index changes. Deploy after the merge:

```sh
firebase deploy --only firestore:rules,functions:paymentCommand
```

1. Until then a Clinic Admin cannot save a UPI ID or turn on **Doctors can
   collect payment**. Everything else in Clinic settings still saves.
2. Add a UPI ID in **Clinic settings > Edit**, open an unpaid bill and scan the
   QR with a phone. Check the name and the amount before paying.
3. A clinic with a UPI ID no longer offers Razorpay for its bills. Clinics
   without one still do, unless **Services** has online invoice payments off.

See also `docs/security/step1-hardening.md` for the earlier security steps.

## 37. App notifications for visits, documents, messages and payments

All functions and the indexes. No rules changes. Deploy after the merge:

```sh
firebase deploy --only firestore:indexes,functions
```

1. This also covers section 32. The new index on visit times takes a few
   minutes to build; `pushVisitReminders` logs an error until it is ready.
2. Check with a patient and a doctor who both turned notifications on: send a
   message from the patient, share a prescription, and book a visit a little
   more than an hour ahead.

## 38. Video fees through the clinic's UPI ID, and video visits per plan

Access rules and four functions. No index changes. Deploy after the merge:

```sh
firebase deploy --only firestore:rules,functions:videoConsultCommand,functions:paymentCommand,functions:razorpayWebhook,functions:ownerDashboard
```

1. **Fees without Route.** A clinic with a video fee (Clinic settings >
   Video consult fee) and a UPI ID (Clinic settings > Edit) now charges it
   even though Razorpay Route is not enabled. The patient's **Pay to join**
   shows the clinic's UPI QR. The money goes straight to the clinic; staff who
   take bill payments press **Fee received**, then the patient can join.
   Uvilo takes no commission on these. A refund is only recorded: the clinic
   sends the money back from its UPI app. The owner can stop this with
   **Fees paid to the clinic's UPI ID** on Owner > Services.
2. When Route is enabled and a clinic has a payout account, section 14 applies
   to that clinic instead.
3. **Video visits per plan.** Each new video visit uses one of the plan's
   monthly visits: Free 5, Solo 50, Clinic 200. Packs of 25 (₹499) and 100
   (₹1,499) add visits that never expire. Clinics see them on Plan & usage.
   This starts as soon as the functions are deployed, for every clinic. To
   hold it back, turn off **Limit video visits per plan** on Owner > Services
   first (it writes `platform_settings/video_credits`).
4. Give a pilot clinic free visits with **Give visits** on the same card.
5. Test: on the test clinic set a ₹100 fee and a UPI ID, make a booked visit a
   video visit, check the QR in the patient portal, press **Fee received** in
   the front desk queue, and join.
