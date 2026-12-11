import assert from "node:assert/strict";
import test from "node:test";
import {validatePublicBooking} from "./public_booking.js";

const now = Date.parse("2026-12-10T10:00:00Z");
const valid = {
  patientName: "  Asha Patel ",
  phone: "+91 98765-43210",
  email: "Asha@Example.com",
  notificationConsent: true,
  locale: "gu",
  scheduledAt: "2026-12-11T05:30:00Z",
  reason: "Fever",
  notes: "",
};

test("normalises a valid public booking", () => {
  const booking = validatePublicBooking(valid, now);
  assert.equal(booking.patient_name, "Asha Patel");
  assert.equal(booking.phone, "+919876543210");
  assert.equal(booking.email, "asha@example.com");
  assert.equal(booking.locale, "gu");
  assert.equal(booking.scheduled_at_ms, Date.parse(valid.scheduledAt));
});

test("rejects unexpected fields so callers cannot set status or ownership", () => {
  assert.throws(() => validatePublicBooking({...valid, status: "completed"}, now), /Unexpected/);
  assert.throws(() => validatePublicBooking({...valid, created_by: "x"}, now), /Unexpected/);
});

test("rejects oversized, missing and malformed values", () => {
  assert.throws(() => validatePublicBooking({...valid, patientName: "x".repeat(81)}, now), /too long/);
  assert.throws(() => validatePublicBooking({...valid, patientName: ""}, now), /required/);
  assert.throws(() => validatePublicBooking({...valid, phone: "abc"}, now), /phone/);
  assert.throws(() => validatePublicBooking({...valid, email: "nope"}, now), /email/);
  assert.throws(() => validatePublicBooking({...valid, notes: 5}, now), /text/);
  assert.throws(() => validatePublicBooking(null, now), /required/);
  assert.equal(validatePublicBooking(valid, now).clinic_id, "");
  assert.equal(validatePublicBooking({...valid, clinicId: "maruti-1"}, now).clinic_id, "maruti-1");
  assert.throws(() => validatePublicBooking({...valid, clinicId: "../x"}, now), /Unknown clinic/);
});

test("only accepts times from now up to 90 days ahead", () => {
  assert.throws(() => validatePublicBooking({...valid, scheduledAt: "2026-12-01T10:00:00Z"}, now), /future/);
  assert.throws(() => validatePublicBooking({...valid, scheduledAt: "2027-06-01T10:00:00Z"}, now), /90 days/);
  assert.throws(() => validatePublicBooking({...valid, scheduledAt: "tomorrow"}, now), /time/);
});

test("falls back to English for unsupported languages and strips control characters", () => {
  const booking = validatePublicBooking({...valid, locale: "xx", reason: "a\u0007b"}, now);
  assert.equal(booking.locale, "en");
  assert.equal(booking.reason, "a b");
});
