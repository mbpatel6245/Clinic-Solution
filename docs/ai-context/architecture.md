# Architecture and modules

Start with the root `CLAUDE.md` for the file map and rules. These documents explain how the parts work together:

- `architecture.md`: layers, modules, dependencies
- `api-and-data.md`: Firestore access, callables, webhooks, offline writes
- `state-and-navigation.md`: session, providers, routes, lifecycle
- `ui-components.md`: shared widgets and when to use them
- `code-patterns.md`: code and test patterns to copy

## Layers

```
Screens            lib/ui/views, lib/features/*/presentation
  | watch / read
App state          SessionController, FirebaseFireStore, SyncStatusService, LocaleProvider
  |
Repositories       lib/features/*/data, FirebaseFireStore
  |                                   |
ClinicStore, ClinicAuth          ScopedClinicCallable (HTTPS)
  |                                   |
Firestore + firestore.rules      Cloud Functions (functions/src)
```

Two backends implement `ClinicStore` and `ClinicAuth`, chosen at start-up in `lib/main.dart`:

| Platform | Store | Auth |
| --- | --- | --- |
| Web, Android, iOS, macOS, Windows | `FirestoreClinicStore` | `FirebaseClinicAuth` |
| Linux | `RestClinicStore`, started by `LinuxBackend` | `RestClinicAuth` |

Sign-out erases the saved Firestore data by closing Firestore and opening it again in place (`_restartStore` in `lib/main.dart`). The web plugin cannot reopen by itself, so on the web Firestore runs through `RenewableFirestore`. Do not hold a `FirebaseFirestore` or `ClinicStore` in a static across a sign-out.

Need the project id? Use `AppBackend.projectId`: `Firebase.app()` throws on Linux. `test/linux/no_firebase_plugin_test.dart` fails if a screen, feature or service imports a Firebase plugin.

Crash reports and page counts go through `AppInsights` (`lib/core/platform/app_insights.dart`): release Android and iOS builds only, error types and fixed page names only. Never send it typed text, ids, web addresses or error messages.

## Tenancy and access

- One Firebase project serves every clinic. A branch is its own `clinics/{id}` document with `parent_clinic_id`; plan, seats and usage belong to the main clinic. Server code resolves it with `billingClinicId` (`functions/src/branches.ts`).
- What a person can open = role features ∩ modules the clinic has on ∩ modules the platform has on. See `SessionController.can` and `moduleForFeature`.
- The platform owner in "All clinics" mode (`SessionController.isAllClinics`) sees owner pages, not clinic pages.
- The client check only hides pages. `firestore.rules` and the callables enforce access.

## Client modules

`lib/core` and `lib/data` sit at the bottom and should not import features or screens.

| Module (`lib/features/`) | Does | Uses other features |
| --- | --- | --- |
| `clinical` | Records, labs, care plans, signing and release | patients |
| `appointments` | Schedule, practitioner availability, offline booking queue | patients |
| `patients` | Directory, registration | none |
| `front_desk` | Reception day view | patients, video_consult, waiting_room |
| `waiting_room` | Token display | none |
| `doctor` | Doctor's day | front_desk, video_consult |
| `patient_portal` | Patient pages and clinic inbox | clinical, payments, video_consult |
| `payments`, `ai_credits` | Razorpay links, plans, usage, credit packs | each other |
| `video_consult` | 100ms calls and consult fees | owner |
| `owner` | Platform console | ai_credits, video_consult |
| `ai` | Report scan, decision support | none |
| `account`, `public_site` | Security, invitations, legal, public clinic pages | each other; account also uses clinic_settings |
| `access_requests`, `branches`, `clinic_settings`, `data_export`, `referrals`, `reminder_rule`, `announcements` | One workflow each | none |

`lib/ui/views/home/` hosts the shell and composes features. Three feature files import back from it: `decision_support_screen.dart`, `clinical_artifact_workspace.dart`, `public_clinic_screens.dart`. Avoid adding more.

**Prototype, not the live app:** `lib/features/foundation/`, `lib/core/sync/`, `lib/core/persistence/` and `offline_patient_repository.dart` are used only by each other, `tool/` and `test/foundation/`. Do not build features on them.

## Server modules shared across topics

| File (`functions/src/`) | Provides |
| --- | --- |
| `entitlements.ts` | Plan in effect, limits, feature checks (`effectivePlan`, `planLimit`, `planAllows`) |
| `plan_usage.ts` | Monthly record count, seat limits |
| `paid_services.ts` | Owner switch and monthly cap for paid services (`checkPaidService`, `recordPaidUsage`) |
| `ai_credits.ts` | Reserve and refund AI credits |
| `event_notifications.ts`, `notification_templates.ts` | Event messages and their text |
| `owner_admin.ts` | Owner actions (`ownerActions`), platform audit log |
