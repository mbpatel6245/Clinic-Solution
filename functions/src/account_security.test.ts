import {test} from "node:test";
import assert from "node:assert/strict";
import {createAccountSecurityHandler} from "./account_security.js";

test("signing out everywhere needs a recent sign-in and revokes only the caller", async () => {
  const revoked: string[] = [];
  const now = 1_800_000_000_000;
  const run = createAccountSecurityHandler(async (uid) => {
    revoked.push(uid);
  }, () => now);
  await assert.rejects(run({auth: null, data: {action: "signOutEverywhere"}}), {code: "unauthenticated"});
  await assert.rejects(run({auth: {uid: "u1", token: {auth_time: now / 1000 - 3600}}, data: {action: "signOutEverywhere"}}),
    {code: "failed-precondition"});
  await assert.rejects(run({auth: {uid: "u1", token: {auth_time: now / 1000}}, data: {action: "deleteAll"}}), {code: "invalid-argument"});
  assert.equal(revoked.length, 0);
  const result = await run({auth: {uid: "u1", token: {auth_time: now / 1000 - 60}}, data: {action: "signOutEverywhere", uid: "u2"}});
  assert.deepEqual(result, {status: "signedOut"});
  assert.deepEqual(revoked, ["u1"]);
});
