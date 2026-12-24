# Uvilo email branding

These templates show the Uvilo logo (https://uvilo.in/icons/Icon-192.png) and support@uvilo.in only: no company logo, no phone number, and no link or image outside uvilo.in, because mixed domains make mail filters suspicious.

- `firebase-verification.html`: proposed verification design; preserve `%LINK%` and `%EMAIL%`.
- `firebase-password-reset.html`: proposed reset design; preserve `%LINK%` and `%EMAIL%`.
- `msg91-clinic-notification.html`: provider template with `{{subject}}`, `{{message}}`, `{{button_url}}` and `{{button_label}}`. The functions fill the button (`emailButton` in `functions/src/notification_templates.ts`), so deploy them before making this version active. Configure variables as escaped text; do not render recipient-controlled HTML. The message keeps its line breaks (`white-space:pre-line`) and already starts with its own greeting. Live in MSG91 as template `uvilo_notification`.

Firebase's API rejected template edits for this project with `EMAIL_TEMPLATE_UPDATE_NOT_ALLOWED`. The Firebase project display name has been updated to **Uvilo**, which is substituted for `%APP_NAME%` in its built-in emails. The HTML designs are prepared assets, not active Firebase templates. Built-in Firebase verification links and sending configuration were preserved.

To activate branded clinic emails, create MSG91, verify the sending domain, configure the sender name/address, import the notification template and copy its template ID into Product Owner notification settings. Set the auth key through Firebase Secret Manager. Configure approved SMS/DLT templates separately, then explicitly enable clinic notifications and send controlled test messages. Firebase Authentication emails and MSG91 clinic notifications are separate systems.
