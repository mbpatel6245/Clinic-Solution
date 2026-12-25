# Google Play Console: Uvilo

Copy these into Play Console. Character limits are Google's.

## Create app

| Field | Value |
| --- | --- |
| App name (30) | Uvilo: Smart Clinic Manager |
| Default language | English (India) – en-IN |
| App or game | App |
| Free or paid | Free |
| Package | com.orbyteza.uvilo |

## Main store listing

**Short description (80)**

Clinic appointments, records, prescriptions and billing, with a patient app.

**Full description (4000)**

Use the description in [app-store.md](app-store.md) unchanged.

| Asset | File |
| --- | --- |
| App icon 512 x 512 | `assets/play-store-icon-512.png` |
| Feature graphic 1024 x 500 | `assets/play-feature-graphic-1024x500.png` |
| Phone screenshots | `screenshots/android-phone/` |
| 7-inch tablet screenshots | `screenshots/android-tablet-7/` |
| 10-inch tablet screenshots | `screenshots/android-tablet-10/` |

Category: **Medical**. Tags: Medical, Productivity, Business.
Contact email: support@uvilo.in. Website: https://uvilo.in/.
Privacy policy: https://uvilo.in/privacy.

## App content (Policy > App content)

**Privacy policy:** https://uvilo.in/privacy

**App access:** All or some functionality is restricted. Add two sets of
instructions with the demo accounts from [app-store.md](app-store.md)
(doctor and patient) and the same reviewer notes.

**Ads:** No, the app does not contain ads.

**Content rating (IARC):** Category "All other app types". Answer No to
violence, sexuality, language, controlled substances, gambling. Users
interact: Yes (patients message their clinic and join video consultations
with their doctor; nothing is public). Shares location: No. Digital
purchases: No (clinic bills and paid video consultations are real-world
services; plans and AI credits are not sold in the app).

**Target audience:** 18 and over only. Not designed for children.

**News app:** No.

**COVID-19 contact tracing or status:** No.

**Data safety:**

- Collects data: Yes. Shares data: No (Razorpay and our hosting providers
  process data on our behalf, which Play does not count as sharing).
- Encrypted in transit: Yes.
- Users can request deletion: Yes, with the link
  `https://uvilo.in/delete-account`.

| Play data type | Collected | Optional | Ephemeral | Purpose |
| --- | --- | --- | --- | --- |
| Personal info: Name | Yes | Required | No | App functionality, Account management |
| Personal info: Email address | Yes | Required | No | App functionality, Account management |
| Personal info: Phone number | Yes | Optional | No | App functionality, Account management |
| Personal info: Address | Yes | Optional | No | App functionality |
| Personal info: User IDs | Yes | Required | No | App functionality, Account management |
| Personal info: Other info (age, gender, date of birth) | Yes | Optional | No | App functionality |
| Health and fitness: Health info | Yes | Required | No | App functionality |
| Financial info: Purchase history | Yes | Optional | No | App functionality |
| Messages: Other in-app messages | Yes | Optional | No | App functionality |
| Photos and videos: Photos | Yes | Optional | Yes | App functionality (a lab report photo sent for an AI draft, not kept) |
| Photos and videos: Videos | Yes | Optional | Yes | App functionality (live video consultation, not recorded) |
| Audio: Voice or sound recordings | Yes | Optional | Yes | App functionality (live video consultation, not recorded) |
| Files and docs | Yes | Optional | Yes | App functionality (a lab report PDF sent for an AI draft, not kept) |
| Device or other IDs | Yes | Required | No | App functionality (notification token), Analytics (Firebase installation number) |
| Location: Approximate location | Yes | Required | No | Analytics (the city Google Analytics works out from the internet address; the app never asks for location) |
| App activity: App interactions | Yes | Required | No | Analytics (names of pages opened) |
| App info and performance: Crash logs | Yes | Required | No | Analytics (Crashlytics) |
| App info and performance: Diagnostics | Yes | Required | No | Analytics (device model, system and app version) |

The last four rows, and Analytics under Device or other IDs, apply from the
first build that has Crashlytics and Google Analytics
(`lib/core/platform/app_insights.dart`). Update Play Console before that
build goes to a track.

Not collected: precise location, contacts, calendar, web browsing,
advertising ID (**Advertising ID** declaration: **No**; the permission is
removed in `AndroidManifest.xml` and CI fails if it returns). The app has no
ads. The release build's permissions are listed in
[android-permissions.txt](android-permissions.txt) and checked in CI.

**Account deletion:** In-app path: My profile > Sign-in and security >
Delete my account. Web link: `https://uvilo.in/delete-account`.
Deploy the web app before entering the link.

**Health apps declaration:** Healthcare services and management
(appointments, clinic operations, records) and Medication and treatment
management (prescriptions). Add **Clinical decision support** too: the AI
decision-support page ships in the app, even though each clinic turns AI on
itself and a doctor reviews every draft. The app is not a medical device and
does not diagnose or treat.

**Generative AI:** Yes, optional AI drafts (lab report reading, decision
support prompts) through Google Vertex AI. In-app reporting: **Report AI
output** beside every draft. Store listing: the app icon and
feature graphic are labelled as made with AI, because Figma's AI created the
Uvilo logo. The screenshots are real app screens and are not labelled.

**Foreground service and permissions declarations:** if Play Console asks
about a foreground service or camera/microphone, the reason is live video
consultations between a patient and their doctor.

**Financial features:** None of the listed financial products.

**Government apps:** No.

**Health Connect:** Not used.

## Release

1. Run the **Android store bundle** workflow (Actions tab) with version
   1.0.0, download `app-release.aab`.
2. Testing > Internal testing: create a release, upload the bundle, accept
   Play App Signing. Add yourself as a tester and install from the opt-in
   link to check sign-in on a real phone.
3. Production (or Closed testing first, which new personal accounts must run
   with 12 testers for 14 days; organisation accounts can skip it): promote
   the same bundle, countries India, release notes "First release".
4. Send for review. First reviews usually take a few days.

## Payments note for review

Clinic subscriptions and AI credit packs are sold on the website only;
Android builds show the current plan and credits but offer no purchase (Play
Payments policy). Patients can pay their clinic's bills for in-person care
and the fee for a live video consultation with their doctor through
Razorpay; both are real-world services that Play allows outside Play
Billing.
