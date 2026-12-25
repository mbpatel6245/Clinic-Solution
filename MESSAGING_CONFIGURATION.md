# Current messaging configuration

This document is the current state. Where `NOTIFICATION_SETUP.md` or
`NOTIFICATION_TEMPLATES.md` differ, this one wins.

| Message | Sent by | State |
| --- | --- | --- |
| Password reset, email verification | Uvilo functions (`requestPasswordReset`, `requestEmailVerification`) through MSG91 | On when notifications are on; otherwise the app falls back to Firebase's own email |
| Account, team, appointment and invoice email | Notification queue through MSG91 | On when notifications are on |
| Appointment reminders by WhatsApp | MSG91, template `appointment_reminder` | Needs the approved template and MSG91 WhatsApp balance |
| App notifications | Firebase Cloud Messaging | Android ready; web needs `FCM_VAPID_KEY`; iPhone needs the APNs key |
| SMS | MSG91 | Off until DLT approval |

- The master switch is `CLINIC_NOTIFICATIONS_ENABLED=true` in
  `functions/.env.clinical-solution-5dc1d`.
- `MSG91_AUTH_KEY` and `NOTIFICATION_WEBHOOK_SECRET` must exist in Secret
  Manager. Keep IP security **off** on that MSG91 key: Cloud Functions have no
  fixed address, and MSG91 refuses them with error 418.
- Emails come from `no-reply@uvilo.in` with the MSG91 template
  `uvilo_notification`. They show only Uvilo and `support@uvilo.in`.
- MSG91 is the only provider in use. Automatic fallback to Twilio is off.
- The platform owner can switch each channel off for every clinic, and set
  monthly limits per clinic, under **All clinics**.
- A failed message is not sent again by itself after setup is fixed.

Set-up steps: section 2 of `docs/release/deploy-checklist.md` for email,
`docs/notifications/whatsapp-and-push.md` for WhatsApp and app notifications.
If an email does not arrive, see section 21 of the checklist.

## Why MSG91

Checked 12 October 2026: MSG91 published INR 0.25 per SMS at 5,000 messages and
a free plan with 5,000 emails; Twilio listed USD 0.0832 per outbound India SMS
segment. Check again before buying:
<https://msg91.com/in/pricing/sms>, <https://msg91.com/in/pricing/email>,
<https://www.twilio.com/en-us/sms/pricing/in>.
