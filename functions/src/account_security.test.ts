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

test("deletion requests are recorded for the caller and end their sessions", async () => {
  const writes: [string, Record<string, unknown>][] = [];
  const db = {
    doc: (path: string) => ({
      get: async () => ({data: () => (path === "users/u1" ? {email: "a@example.com", role: "patient", clinic_ids: ["c1"]} : undefined)}),
      set: async (data: Record<string, unknown>) => {
        writes.push([path, data]);
      },
    }),
  };
  const revoked: string[] = [];
  const now = 1_800_000_000_000;
  const run = createAccountSecurityHandler(async (uid) => {
    revoked.push(uid);
  }, () => now, db as never);
  await assert.rejects(run({auth: {uid: "u1", token: {auth_time: now / 1000 - 3600}}, data: {action: "requestDeletion"}}),
    {code: "failed-precondition"});
  const result = await run({auth: {uid: "u1", token: {auth_time: now / 1000 - 30}}, data: {action: "requestDeletion", reason: " moving ", uid: "u2"}});
  assert.deepEqual(result, {status: "deletionRequested"});
  assert.equal(writes[0][0], "account_deletion_requests/u1");
  assert.equal(writes[0][1].reason, "moving");
  assert.deepEqual(writes[0][1].clinic_ids, ["c1"]);
  assert.equal(writes[1][0], "users/u1");
  assert.deepEqual(revoked, ["u1"]);
});
