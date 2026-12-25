# Uvilo (clinic_solution)

Clinic management app for Indian clinics by ORBYTEZA TECH LLP: appointments,
queue, patient records, prescriptions, billing and a patient portal. One Flutter
app for web, Android, iOS, macOS, Windows and Linux, with a Firebase backend.
Live at <https://uvilo.in>.

## What it does

| Area | Includes |
| --- | --- |
| Front desk | Appointments, walk-ins, queue, waiting-room token screen, QR poster and public booking page |
| Clinical | Consultations, signed prescriptions, lab results, treatment plans, vaccination, referral letters |
| Patients | Portal with visits, released records, bills, messages and consent |
| Money | Invoices, online payment links, expenses, date-range reports, stock |
| Remote | Video visits (100ms), with an optional fee paid before the call |
| AI (off until a clinic turns it on) | Lab report to draft result, decision support; a clinician reviews every draft |
| Messages | Email, WhatsApp appointment reminders and app notifications; SMS waits for DLT approval |
| Clinic admin | Team and invitations, branches, modules, plan and AI credits, import and full data export |
| Platform owner | Clinics, accounts, plans and income, paid services, activity log |

Roles: Platform Owner, Clinic Admin, Branch Manager, Doctor, Receptionist,
Pharmacy Operator, Nurse/Vaccinator, Accountant and Patient. How each of them
moves through the app is in [docs/app-flows/README.md](docs/app-flows/README.md).

The app is available in English and 11 Indian languages (Hindi, Gujarati,
Marathi, Bengali, Tamil, Telugu, Kannada, Malayalam, Punjabi, Odia, Assamese).
Texts not translated yet show in English.

## Platforms

| Platform | Backend | Without internet |
| --- | --- | --- |
| Web, Android, iOS, macOS | Firebase plugins | Opened records stay available, many entries are queued |
| Linux | Firestore and Auth over REST (no Firebase plugins) | Encrypted copy and queue |
| Windows | Firebase plugins | Needs a connection (no saved Firestore data) |

AI, video, payments and other server commands always need a connection. AI is
not offered on Windows and Linux.

## Run it

Use Flutter `3.47.0`, the version in GitHub Actions.

```sh
flutter pub get
flutter gen-l10n
flutter run
```

The Firebase project is already configured in the repository. Cloud Functions
are in `functions/` (Node 22, TypeScript). Build and test commands are in
[CLAUDE.md](CLAUDE.md).

## Documents

| Need | Read |
| --- | --- |
| Code map and rules | [CLAUDE.md](CLAUDE.md), [docs/ai-context/](docs/ai-context/architecture.md) |
| How people use the app | [docs/app-flows/README.md](docs/app-flows/README.md) |
| Website and app deployment | [DEPLOYMENT.md](DEPLOYMENT.md) |
| Functions, rules and service setup | [docs/release/deploy-checklist.md](docs/release/deploy-checklist.md) |
| Domain, email sender, redirects | [docs/release/domain-uvilo.md](docs/release/domain-uvilo.md) |
| Homepage, downloads and SEO | [WEB_HOMEPAGE.md](WEB_HOMEPAGE.md) |
| Email, SMS, WhatsApp, app notifications | [MESSAGING_CONFIGURATION.md](MESSAGING_CONFIGURATION.md) |
| AI | [docs/ai/vertex-ai-setup.md](docs/ai/vertex-ai-setup.md) |
| Security | [docs/security/standards.md](docs/security/standards.md) |
| App Store and Google Play | [docs/store/README.md](docs/store/README.md) |
| Platform owner access | [OWNER_ACCESS.md](OWNER_ACCESS.md) |

`docs/clinic-revamp/` and `ENTERPRISE_MIGRATION.md` describe finished work and
are kept as history.
