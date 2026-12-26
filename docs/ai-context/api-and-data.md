# API and data access

## Which path to use

| Need | Path | Example |
| --- | --- | --- |
| Live read | Repository stream over `ClinicStore` | `BranchesRepository.branches()` |
| Simple clinic write allowed by the rules | Method on `FirebaseFireStore` | `saveAppointment`, `saveFinanceEntry` |
| Write needing server checks, money, limits or several documents | Callable command | `branchCommand` |
| Signed-out visitor | Dedicated HTTP client | `PublicBookingClient` to `submitPublicBooking` |
| Reaction to a data change | Firestore trigger | `event_notifications.ts`, `plan_usage.ts` |
| Outside service calling us | Signed webhook | `razorpayWebhook` |

## Callable commands

Most topics have one callable that takes an `action`.

| Callable | Client | Server (`functions/src/`) |
| --- | --- | --- |
| `clinicalCommand` | `firebase_clinical_repository.dart` | `clinical_lifecycle.ts` |
| `clinicalArtifactCommand` | `firebase_clinical_artifact_repository.dart` | `clinical_artifacts.ts` |
| `operationalCommand`, `operationalPractitioners` | `operational_repository.dart` | `operational_scheduling.ts` |
| `paymentCommand` | `payments_repository.dart`, `video_fee_repository.dart` | `payments.ts`, `video_fees.ts` |
| `patientPortalCommand` | `patient_portal_repository.dart` | `patient_portal.ts` |
| `ownerDashboard` | `owner_dashboard_repository.dart` | `owner_dashboard.ts`, `owner_admin.ts` |
| `videoConsultCommand` | `video_consult_repository.dart` | `video_consults.ts` |
| `accessRequestCommand` | `access_requests_repository.dart` | `access_requests.ts` |
| `reminderRuleCommand` | `reminder_rule_repository.dart` | `appointment_reminders.ts` |
| `publicClinicCommand` | `public_clinic_repository.dart` | `public_clinics.ts` |
| `clinicDataExport` | `clinic_export.dart` | `clinic_export.ts` |
| `invitationCommand`, `accountSecurityCommand` | `invitation_screen.dart`, `account_security_screen.dart` | `invitations.ts`, `account_security.ts` |
| `pushTokenCommand` | `push_notifications.dart` | `push.ts` |
| `prepareClinicalAiDraft` | `clinical_ai_service.dart` | `clinical_ai_callable.ts` |

**Client contract** (`lib/core/platform/scoped_clinic_callable.dart`):
- One instance is tied to one clinic and one signed-in user. It refuses another `clinicId` or a changed user.
- Failures are `ClinicCallableFailure` with `code`, `message`, `details` and `uncertain`. `uncertain: true` means the server may have done the work, so retry with the same `operationId` and never report success.

**Server contract**, in this order: signed in, known action, valid ids, actor's role in this clinic, then business rules and writes in one transaction with an `audit_logs` entry where the action matters. Refusals start with a stable reason, such as `name-taken: ...`; the repository maps that reason to a label key (`BranchFailure`).

## Adding a command

1. Server action in the topic file, inside the existing handler factory.
2. For a new callable, export it from `functions/src/index.ts`.
3. Repository method and failure mapping on the client.
4. Unit test beside the source, emulator test in `functions/tests/`, client test with a fake command.

## Reads and offline writes

- `FirebaseFireStore` scopes paths to the active clinic. `home_screen.dart` calls `useClinic` when the clinic changes.
- `_queueWrite` waits 3 seconds, then lets the form close while the write stays queued. `PendingWriteTracker` counts it and `SyncStatusService` shows it as pending. A closed form is therefore not proof that the server accepted the write.
- Windows keeps and erases its offline copy like the other apps. `integration_test/saved_data_erase_test.dart` checks it on a real Windows machine in CI.
- A change to a clinical record and its `audit_logs` entry go in one batch: use `_writeWithAudit`, or `_auditEntry` inside a transaction, in `firestore_services.dart`.
- On Linux, listeners poll (documents every 20 seconds, queries every 30) and writes wait in an encrypted per-user outbox. Do not rely on instant updates.
- Offline booking has its own encrypted queue: `BookingOutboxStore` with `BookingSync`. Only a server reply confirms a booking.

## Payments, paid services and messages

- **Razorpay:** the webhook checks the signature on the raw body, and `createRazorpayEventHandler` records each event id in `razorpay_events` so a repeat does nothing. Payment state comes from the server, not from the checkout screen.
- **Paid services** (WhatsApp, SMS, email, AI, video, invoice payments): call `checkPaidService` before use and `recordPaidUsage` after.
- **Video visits:** `enable` reserves one of the plan's video visits (`video_credits.ts`) and gives it back if the room cannot be made. A fee is a Route split or, without Route, paid to the clinic's UPI ID and confirmed by staff (`videoFeeReceived`).
- **AI:** also reserves credits first and refunds them on failure. Always App Check protected. Never log or return provider text, which can hold clinical data.
- **Event messages:** triggers add a job to `notification_outbox`; `dispatchEventNotifications` sends due jobs every minute, up to 3 attempts. Do not send directly from a trigger.
