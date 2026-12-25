# App Store Connect: Uvilo

Copy these into App Store Connect. Character limits are Apple's.

## App information

| Field | Value |
| --- | --- |
| Name (30) | Uvilo: Smart Clinic Manager |
| Subtitle (30) | Appointments, records, billing |
| Bundle ID | com.orbyteza.uvilo |
| SKU | uvilo-ios-1 |
| Primary category | Medical |
| Secondary category | Business |
| Content rights | Does not contain third-party content |
| Privacy policy URL | https://uvilo.in/privacy |
| Support URL | https://uvilo.in/contact |
| Marketing URL | https://uvilo.in/ |
| Copyright | 2026 ORBYTEZA TECH LLP |
| Availability | India (add other countries later) |
| Price | Free |

## Version page

**Promotional text (170)**

Run your clinic from one app: appointments, front desk, consultations,
prescriptions, bills and a patient app, in English and 11 Indian languages.

**Description (4000)**

Uvilo is clinic management software for doctors, front-desk teams and their
patients in India.

FOR DOCTORS
• My day: today's patients, who is waiting and who is next
• Consultation workspace with history, allergies and current medicines
• Prescriptions you can review, print or share as a PDF
• Lab orders and results, visit notes and follow-ups
• Complete patient records with a timeline of every visit

FOR THE FRONT DESK
• Register walk-ins and book appointments in seconds
• A live arrivals queue with check-in and doctor hand-off
• Calendar for every doctor in the clinic
• Bills and payment records, with a payment link patients can open

FOR PATIENTS
• Book and follow your appointments
• Join video consultations with your doctor
• Get appointment reminders as app notifications
• See your bills and pay online
• Message the clinic and ask for changes to your records

BUILT FOR INDIAN CLINICS
• English, Hindi, Gujarati, Marathi, Bengali, Tamil, Telugu, Kannada,
  Malayalam, Punjabi, Odia and Assamese
• Keeps working on a weak connection and catches up when you are back online
• Roles for owners, doctors, front desk and accounts, so each person sees
  only what their job needs
• Written for India's Digital Personal Data Protection Act. No ads and no
  tracking.

Uvilo is a record-keeping and workflow tool for clinics. It does not give
medical advice or diagnoses. Clinics set up their Uvilo account at
uvilo.in; patients are invited by their clinic.

**Keywords (100)**

clinic,doctor,EMR,EHR,prescription,appointment,patient,hospital,OPD,queue,billing,practice

**What's new (first version)**

First release of Uvilo on the App Store.

## Screenshots

- iPhone 6.9" display: `screenshots/iphone-6.9/01…07.png`
- iPad 13" display: `screenshots/ipad-13/01…07.png`

## App Review information

Sign-in required: **Yes**. Create these before submitting (see README step 2):

| | Username | Password |
| --- | --- | --- |
| Doctor (clinic admin) | review.doctor@orbyteza.com | (set your own) |
| Patient | review.patient@orbyteza.com | (set your own) |

Contact: the person who will answer App Review within a day, with phone
number and email.

**Notes for the reviewer** (paste, then fill in the passwords):

> Uvilo is clinic management software for clinics in India. Clinics sign up
> on our website and are approved by us, so the app itself has no open
> sign-up for clinic staff. Please use the two demo accounts above; both are
> in "Uvilo Review Clinic", which holds only fictional sample patients.
>
> Doctor account: open My day, then a patient to see the consultation
> workspace, prescriptions and records. Reception shows the arrivals queue.
>
> Patient account: shows the patient's appointments, bills and messages.
>
> Payments: clinics buy Uvilo subscriptions and AI credits on our website.
> The app does not sell or link to them. Patients can pay their clinic's
> bills for in-person consultations (guideline 3.1.5(a)) and the fee for a
> live one-to-one video consultation with their doctor (3.1.3(d),
> person-to-person services) through Razorpay.
>
> AI: optional drafts that a doctor reviews; it is off unless the clinic
> turns it on. Before the first draft the app asks each person for
> permission to send the report or records to Google Vertex AI (5.1.2(i)).
> The demo clinic has AI turned off.
>
> Video consultations: the camera and microphone are requested only when a
> call starts. Calls are not recorded.
>
> Account deletion: My profile > Sign-in and security > Delete my account.
>
> The app does not give medical advice or diagnoses. It records what the
> clinic's own doctors write.

## App Privacy ("nutrition label")

Tracking: **No**. Data collected, all **linked to the user**, **not used for
tracking**, purpose **App Functionality** only:

| Apple category | Data type | Why |
| --- | --- | --- |
| Contact Info | Name, Email Address, Phone Number, Physical Address | Accounts, appointment messages, patient registration |
| Health & Fitness | Health | Clinical records the clinic writes |
| Financial Info | — (none: card and UPI details stay with Razorpay) | |
| Purchases | Purchase History | Bills, plan and video consultation payments |
| User Content | Other User Content, Customer Support | Portal messages, support requests, AI output reports |
| Identifiers | User ID, Device ID | Sign-in, notification token |

Also collected, **not linked to the user**, purpose **Analytics**, from
Firebase Crashlytics and Google Analytics (`lib/core/platform/app_insights.dart`):
Diagnostics (Crash Data), Usage Data (Product Interaction) and Location
(Coarse Location, the city worked out from the internet address).

Not collected: precise location, contacts, browsing, search, advertising data. Live video and audio in a consultation and a lab report
sent for an AI draft are processed in real time and not kept, so Apple does
not count them as collected. This matches `ios/Runner/PrivacyInfo.xcprivacy`.

## Age rating questionnaire

Answer **None** to everything except **Medical or Treatment Information:
Frequent** (the app keeps medical records). No user-generated public content,
no unrestricted web access, no gambling, no contests. The app is for adults;
children's records are managed by the clinic with a parent.

## Export compliance

Already answered in the build (`ITSAppUsesNonExemptEncryption = false`): the
app uses only standard HTTPS and on-device data protection, and its primary
purpose is not information security. App Store Connect will not ask again.

## Sign in with Apple

Not needed: the app has only email (and later phone OTP) sign-in, no Google
or other third-party sign-in (guideline 4.8).
