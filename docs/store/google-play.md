# Google Play Console: Uvilo

Copy these into Play Console. Character limits are Google's.

## Create app

| Field | Value |
| --- | --- |
| App name (30) | Uvilo: Clinic Management |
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
Contact email: support@orbyteza.com. Website: https://clinic.orbyteza.com/.
Privacy policy: https://clinic.orbyteza.com/privacy.

## App content (Policy > App content)

**Privacy policy:** https://clinic.orbyteza.com/privacy

**App access:** All or some functionality is restricted. Add two sets of
instructions with the demo accounts from [app-store.md](app-store.md)
(doctor and patient) and the same reviewer notes.

**Ads:** No, the app does not contain ads.

**Content rating (IARC):** Category "All other app types". Answer No to
violence, sexuality, language, controlled substances, gambling. Users
interact: Yes (patients message their clinic; not public). Shares location:
No. Digital purchases: No.

**Target audience:** 18 and over only. Not designed for children.

**News app:** No.

**COVID-19 contact tracing or status:** No.

**Data safety:**

- Collects data: Yes. Shares data: No (Razorpay and our hosting providers
  process data on our behalf, which Play does not count as sharing).
- Encrypted in transit: Yes.
- Users can request deletion: Yes, with the link
  `https://clinic.orbyteza.com/delete-account`.

| Play data type | Collected | Optional | Purpose |
| --- | --- | --- | --- |
| Personal info: Name | Yes | Required | App functionality, Account management |
| Personal info: Email address | Yes | Required | App functionality, Account management |
| Personal info: Phone number | Yes | Optional | App functionality, Account management |
| Personal info: User IDs | Yes | Required | App functionality, Account management |
| Health and fitness: Health info | Yes | Required | App functionality |
| Financial info: Purchase history | Yes | Optional | App functionality |
| Messages: Other in-app messages | Yes | Optional | App functionality |

Nothing is "processed ephemerally" only. No location, contacts, photos,
files, app activity, web browsing, device IDs, crash logs or diagnostics.

**Account deletion:** In-app path: My profile > Sign-in and security >
Delete my account. Web link: `https://clinic.orbyteza.com/delete-account`.
Deploy the web app before entering the link.

**Health apps declaration:** Pick only the categories that describe clinic
software: healthcare services and management (appointments, clinic
operations) and medical records. Leave fitness, disease management,
mental health and clinical decision support unticked while AI is off. The
app is not a medical device and does not diagnose or treat.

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

Clinic subscriptions are sold on the website only; Android builds show the
current plan but offer no purchase (Play Payments policy). Patients can pay
clinic bills for in-person care via Razorpay, which Play allows for physical
services.
