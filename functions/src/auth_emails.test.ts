import {test} from "node:test";
import assert from "node:assert/strict";
import {appActionLink} from "./auth_emails.js";

test("Firebase action links move to the Uvilo app with only what it needs", () => {
  const link = appActionLink(
    "https://clinical-solution-5dc1d.firebaseapp.com/__/auth/action?mode=resetPassword&oobCode=ABC-123&apiKey=KEY&lang=gu&continueUrl=https%3A%2F%2Fevil.example",
    "https://clinic.orbyteza.com");
  assert.equal(link, "https://clinic.orbyteza.com/?mode=resetPassword&oobCode=ABC-123&lang=gu");
  assert.equal(new URL(link).searchParams.get("apiKey"), null);
  assert.equal(appActionLink("https://x.firebaseapp.com/__/auth/action?mode=verifyEmail&oobCode=Z", "https://new.example/app/#/x"),
    "https://new.example/?mode=verifyEmail&oobCode=Z");
  assert.throws(() => appActionLink("https://x/__/auth/action?mode=verifyEmail", "https://clinic.orbyteza.com"));
});
