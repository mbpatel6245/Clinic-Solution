import assert from "node:assert/strict";
import test from "node:test";
import {Timestamp} from "firebase-admin/firestore";
import {applyPushText, applyTemplate, appointmentEvent, hasPushText, defaultTemplate, renderText, templateCatalog, validateTemplate, emailButton} from "./notification_templates.js";
import {LANGUAGES, languageOr} from "./languages.js";

test("every supported event has valid independent email and SMS defaults", () => {
  assert.equal(new Set(templateCatalog.map((item) => item.id)).size, templateCatalog.length);
  for (const item of templateCatalog) {
    for (const channel of ["email", "sms"] as const) {
      const template = defaultTemplate(item.id, channel);
      validateTemplate(template);
      const values = Object.fromEntries(item.variables.map((key) => [key, `sample-${key}`]));
      const result = applyTemplate({event: item.id, channel, recipient: "test@example.com", patientName: "Asha", clinicName: "Clinic", message: "Reminder", templateVariables: values}, template);
      assert.ok(result.message.length > 0);
      assert.equal(result.message.includes("{{"), false);
      if (channel === "email") assert.ok(result.subject);
    }
  }
});

test("owner edits change both the rendered body and provider message variables", () => {
  const template = {...defaultTemplate("account_created", "email"), subject: "Hello {{patient_name}}", body: "Welcome to {{clinic_name}}!", msg91_template_id: "msg-account", twilio_template_id: "sg-account"};
  const result = applyTemplate({channel: "email", recipient: "test@example.com", patientName: "Priya", clinicName: "Care", message: "old"}, template);
  assert.equal(result.subject, "Hello Priya");
  assert.equal(result.message, "Welcome to Care!");
  assert.equal(result.templateVariables?.message, result.message);
  assert.equal(result.templateVariables?.subject, result.subject);
  assert.deepEqual(result.providerTemplateIds, {msg91: "msg-account", twilio: "sg-account"});
});

test("missing reset link, disabled reset email and malformed variables fail closed", () => {
  const template = defaultTemplate("password_reset", "email");
  assert.throws(() => validateTemplate({...template, body: "No link"}));
  assert.throws(() => validateTemplate({...template, enabled: false}));
  assert.throws(() => validateTemplate({...template, body: "{{action_url}} {{password}}"}));
  assert.throws(() => validateTemplate({...template, body: "{{action_url}} {broken}"}));
  assert.throws(() => renderText(template.body, {patient_name: "Asha"}));
});

test("Unicode text is preserved and substitutions do not recursively expand user content", () => {
  assert.equal(renderText("नमस्ते {{patient_name}} — મુલાકાત", {patient_name: "પ્રીતિ"}), "नमस्ते પ્રીતિ — મુલાકાત");
  assert.equal(renderText("{{patient_name}}", {patient_name: "{{action_url}}", action_url: "secret"}), "{{action_url}}");
});

test("appointment events ignore irrelevant edits and select lifecycle changes", () => {
  const original = {status: "booked", scheduled_at: Timestamp.fromMillis(1000)};
  assert.equal(appointmentEvent(undefined, original), "appointment_booked");
  assert.equal(appointmentEvent(original, {...original, notes: "new note"}), undefined);
  assert.equal(appointmentEvent(original, {...original, scheduled_at: Timestamp.fromMillis(2000)}), "appointment_rescheduled");
  for (const status of ["confirmed", "cancelled", "completed"]) {
    assert.equal(appointmentEvent(original, {...original, status}), `appointment_${status}`);
  }
  assert.equal(appointmentEvent({...original, status: "cancelled"}, {...original, status: "cancelled", scheduled_at: Timestamp.fromMillis(2000)}), undefined);
});

test("every app-notification text uses only the event's own placeholders", () => {
  const withText = templateCatalog.filter((item) => item.push);
  assert.ok(withText.length >= 11);
  for (const item of withText) {
    const names = [...item.push!.body.matchAll(/\{\{\s*([a-z_]+)\s*\}\}/g)].map((m) => m[1]);
    for (const name of names) assert.ok(item.variables.includes(name), `${item.id}: ${name}`);
  }
  for (const id of ["password_reset", "email_verification", "member_invitation", "appointment_reminder"]) {
    assert.equal(hasPushText(id), false, id);
  }
});

test("event push jobs get the short text, starting with a capital letter", () => {
  const job = {event: "appointment_booked", channel: "push" as const, recipient: "uid-1",
    patientName: "Asha", clinicName: "Maruti Clinic", message: "",
    templateVariables: {appointment_at: "21 Dec 2026, 10:00 am", appointment_id: "A1"}};
  assert.equal(applyPushText(job).message, "Your appointment is booked for 21 Dec 2026, 10:00 am. Ref: A1.");
  assert.equal(applyPushText(job).subject, "");
  assert.throws(() => applyPushText({...job, templateVariables: {}}), /Missing template variable/);
});

test("the email button opens the page the message is about", () => {
  const link = "https://uvilo.in/auth-action?mode=verifyEmail&oobCode=Z";
  assert.deepEqual(emailButton("email_verification", {action_url: link}, "https://uvilo.in"), {button_url: link, button_label: "Verify email"});
  assert.equal(emailButton("password_reset", {action_url: link}, "https://uvilo.in").button_url, link);
  assert.equal(emailButton("account_approved", {}, "https://uvilo.in/").button_url, "https://uvilo.in/login");
  assert.deepEqual(emailButton(undefined, {}, "https://uvilo.in"), {button_url: "https://uvilo.in/home", button_label: "Open Uvilo"});
});

test("a template can be sent in every language of the app and no other", () => {
  const template = defaultTemplate("account_created", "sms");
  for (const locale of LANGUAGES) {
    validateTemplate({...template, locale});
    assert.equal(languageOr(locale), locale);
  }
  assert.throws(() => validateTemplate({...template, locale: "fr"}));
  assert.equal(languageOr("fr"), "en");
  assert.equal(languageOr(undefined), "en");
});
