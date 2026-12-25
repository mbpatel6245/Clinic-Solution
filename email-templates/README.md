# Uvilo email branding

These templates show the Uvilo logo (https://uvilo.in/icons/Icon-192.png) and support@uvilo.in only: no company logo, no phone number, and no link or image outside uvilo.in, because mixed domains make mail filters suspicious.

- `firebase-verification.html`: proposed verification design; preserve `%LINK%` and `%EMAIL%`.
- `firebase-password-reset.html`: proposed reset design; preserve `%LINK%` and `%EMAIL%`.
- `msg91-clinic-notification.html`: provider template with `{{subject}}`, `{{message}}`, `{{button_url}}` and `{{button_label}}`. The functions fill the button (`emailButton` in `functions/src/notification_templates.ts`), so deploy them before making this version active. Configure variables as escaped text; do not render recipient-controlled HTML. The message keeps its line breaks (`white-space:pre-line`) and already starts with its own greeting. Live in MSG91 as template `uvilo_notification`.

Password reset and verification emails are sent by Uvilo's own functions through `uvilo_notification`, so Firebase's templates are only the fallback while notifications are off. Google does not let this project change those (`EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`), so the two `firebase-*.html` designs are not in use. The Firebase project display name is **Uvilo**.

To change the clinic email design, edit `msg91-clinic-notification.html`, copy it into a new version of the MSG91 template and make that version active. SMS needs its own DLT-approved templates. See [MESSAGING_CONFIGURATION.md](../MESSAGING_CONFIGURATION.md).
