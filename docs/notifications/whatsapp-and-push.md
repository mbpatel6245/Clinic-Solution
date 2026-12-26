# WhatsApp reminders and app notifications

Appointment reminders can now go out by **WhatsApp** (through MSG91) and as
**app notifications** (Firebase Cloud Messaging, free) on Android, iPhone and
the web app. SMS still waits for DLT approval; email already works.

## What changed

- **Reminder channels.** Clinic settings > Appointment reminders now offers
  SMS, WhatsApp, Email and **App notification**. Any channel other than app
  notification has an extra switch, **Also send an app notification**, which
  adds a free app reminder for patients who turned notifications on.
- **App notifications.** Patients (portal > Profile and consent) and staff
  (Preferences) get an **App notifications** card. The system permission
  prompt only appears after they tap **Turn on**, as Apple and Google ask.
  Each device's token is stored by the server (`users/{uid}/push_tokens`);
  expired tokens are removed automatically. Signing out stops that device's
  reminders. Windows, macOS and Linux builds show a note instead.
- **Offer after sign-in.** Where a device can receive notifications and has
  not been asked, a bar above the workspace offers **Turn on**. Closing it is
  remembered on that device; the card in Preferences stays.
- **Send a test.** The App notifications card sends one notification to the
  device in hand after about 8 seconds, so the app can be closed first (an open
  app shows a message at the bottom instead of a notification).
- **What sends an app notification** (`functions/src/push_events.ts`,
  `event_notifications.ts`; who gets it: `push_audience.ts`). Only people who
  turned notifications on get one, and no text names a patient, a diagnosis, a
  medicine, a result or the words of a message.

  | Event | Goes to |
  | --- | --- |
  | Visit in 1 hour (in person or video) | Patient |
  | Video visit in 15 minutes | Patient and the visit's doctor |
  | Video visit started 5 to 15 minutes ago, patient not in it | Patient |
  | Doctor or patient waiting in the video visit | The other side |
  | Visit marked missed (within 48 hours) | Patient |
  | Called in from the waiting room; visit became a video visit | Patient |
  | Booked, confirmed, moved, cancelled, completed | Patient |
  | Prescription, report, test request or care plan shared | Patient |
  | New bill, payment link made by staff, payment receipt | Patient |
  | Vaccination, follow-up or other reminder written by staff | Patient |
  | Message or answer from the clinic | Patient |
  | Message from a patient | Doctors (or the assigned one), clinic admins; reception unless it is medical |
  | Question passed to a clinician | That doctor |
  | Online booking; request to cancel or move a visit | The visit's doctor, reception, clinic admins |
  | Records, correction and billing requests | Who may decide them |
  | Online payment received | Clinic admins, accounts |
  | Team message | The team, except the sender |
  | Access request, and its answer | Clinic admins; the person who asked |
  | New clinic waiting for approval | Platform owner |

  Messages within two minutes make one notification. Tapping one opens the
  page it is about (`/home?open=<AppFeature name>`).
- **Patients.** Turning notifications on is the agreement to app
  notifications about visits. Email and SMS still need the booking's consent,
  and a "no" under Profile and consent stops app notifications.
- **WhatsApp.** Template parameters are cleaned the way Meta requires (no new
  lines or long runs of spaces), the namespace is optional (newer templates
  have none) and the template language is a setting (`en` by default).
- **STOP / START.** When a patient replies STOP (also "unsubscribe", "opt
  out", "band karo") on WhatsApp, MSG91 forwards the reply to our webhook and
  the number is added to `whatsapp_opt_outs`. Later WhatsApp reminders to that
  number are marked **Replied STOP on WhatsApp** and not sent. START undoes it.
- **Channel switches for the platform owner.** Global notifications has a
  switch per channel (email, SMS, WhatsApp, app notifications). Switching one
  off stops it for every clinic; those reminders show "Channel switched off".
- **Which channel for which action.** WhatsApp is used for appointment
  reminders only (the owner's choice, to keep Meta costs down). Every other
  action (account created, pending or approved, team member approved,
  appointment booked, confirmed, rescheduled, cancelled or completed, invoice
  created, payment received) goes by email, by SMS once DLT is approved, and
  as an app notification to the patient's or member's own account when they
  turned app notifications on. Password reset and email verification links
  stay email only. The app text for each action is the `push` entry in
  `functions/src/template_catalog.json`.
- Reminder text never includes a diagnosis, prescription or test result.

## Steps for you

### 1. Deploy (after the pull request is merged)

```powershell
cd D:\ClinicMobiTab\Clinic-Solution
git checkout main
git pull
firebase deploy --only functions
```

`CLINIC_NOTIFICATIONS_ENABLED=true` is already set in your
`functions\.env.clinical-solution-5dc1d`, so email reminders work as soon as a
clinic turns its reminder rule on. No Firestore rule or index changes.

### 2. App notifications

**Android:** nothing to set up. The next APK/AAB from `main` includes it.

**iPhone (needed before the App Store build):**
1. Sign in to <https://developer.apple.com/account> > **Certificates, IDs &
   Profiles** > **Keys** > **+**.
2. Name it `Uvilo APNs`, tick **Apple Push Notifications service (APNs)**,
   **Continue** > **Register** > **Download** the `.p8` file (it downloads
   only once). Note the **Key ID**, and your **Team ID** (top right).
3. Under **Identifiers**, open `com.orbyteza.uvilo` and make sure **Push
   Notifications** is ticked (Xcode's automatic signing usually does this).
4. Firebase console > Project settings (gear) > **Cloud Messaging** > Apple app
   configuration for `com.orbyteza.uvilo` > **APNs Authentication Key** >
   **Upload**: choose the `.p8`, enter the Key ID and Team ID.

**Web app:**
1. Firebase console > Project settings > **Cloud Messaging** > **Web
   configuration** > Web Push certificates > **Generate key pair**. Copy the
   public key.
2. GitHub > `mbpatel6245/clinic-solution` > **Settings** > **Secrets and
   variables** > **Actions** > **Variables** tab > **New repository
   variable**: name `FCM_VAPID_KEY`, value = that key.
3. The next web deploy from `main` shows the App notifications card on the
   web too. Until the variable exists the card says notifications work in the
   phone apps.

To test: sign in, open Preferences > App notifications > **Turn on**, then
**Send a test** and close the app or switch to another one.

### 3. WhatsApp through MSG91

1. **Connect a number.** MSG91 > **WhatsApp** > **Add number** (embedded
   sign-up with Meta). Sign in with Facebook, pick or create the Meta
   Business account for ORBYTEZA TECH LLP, and add a phone number that is
   **not** active in the WhatsApp or WhatsApp Business app (remove it there
   first). Verify it with the OTP. Display name: `Uvilo`.
2. **Verify the business** in Meta Business Settings > Security Centre
   (GST or incorporation certificate). Until then Meta limits you to about
   250 new people a day.
3. **Create the template.** MSG91 > WhatsApp > **Templates** > Create:
   - Name `appointment_reminder`, category **Utility**, language **English**.
   - Body (exactly three variables, in this order):
     `Hello {{1}}, here is an update from {{2}}: {{3}} Reply STOP to stop these messages.`
   - Samples: `Asha`, `Maruti Clinic`, `Reminder from Maruti Clinic: you have an appointment on 20 Dec 2026, 10:30 am. Sign in to Uvilo to see your visit details.`
   - Submit and wait for **Approved** (usually minutes to a day).
4. **Enter the details.** In the app as platform owner: **Global
   notifications** > **Configure providers** > MSG91 identifiers:
   - WhatsApp template name: `appointment_reminder`
   - WhatsApp namespace: copy it from the template details if MSG91 shows
     one, otherwise leave it empty
   - WhatsApp integrated number: the connected number with country code,
     for example `919800000000`
   - WhatsApp template language code: `en` (use the code MSG91 shows for
     the template, such as `en_US`, if different)
   Save. No redeploy is needed.
5. **Webhook for delivery status and STOP replies.** MSG91 > WhatsApp >
   **Webhook** > **Create Webhook**. MSG91 takes one event per webhook, so
   create three, each with Webhook type **Custom Webhook**, method POST,
   the default payload left as it is, and this URL:
   `https://asia-south1-clinical-solution-5dc1d.cloudfunctions.net/msg91DeliveryWebhook?secret=<your NOTIFICATION_WEBHOOK_SECRET>`
   - **On Delivered Events** (marks reminders delivered or read)
   - **On Failed Events** (marks reminders failed)
   - **On Inbound Request Received** (patient replies, for STOP/START)
   The function reads the status from MSG91's `eventName` field and treats
   only inbound messages as replies. Other events are accepted and ignored.
6. **Test.** Send yourself a WhatsApp test from Global notifications, reply
   STOP, and check that a document for your number appears in Firestore
   `whatsapp_opt_outs`. Reply START to remove it.

Costs: MSG91 charges its WhatsApp plan, and Meta charges per Utility template
message delivered (check the current India rate on MSG91's pricing page).
App notifications cost nothing.

### 4. Turn reminders on for a clinic

A clinic administrator opens **Clinic settings > Appointment reminders**,
picks the time and channel (for example WhatsApp, with **Also send an app
notification** on), ticks the four checks and presses **Activate**. Only
patients who agreed to that channel (booking consent or portal choices) get
WhatsApp/SMS/email; everyone else is listed under "Follow up".
