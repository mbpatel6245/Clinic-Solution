import assert from "node:assert/strict";
import test from "node:test";
import {parseAiReport} from "./ai_reports.js";

test("AI output reports accept only known tasks and reasons", () => {
  assert.deepEqual(
    parseAiReport({clinicId: "c1", task: "lab_document", reason: "incorrect", note: "  wrong\n units "}),
    {clinicId: "c1", task: "lab_document", reason: "incorrect", note: "wrong units"},
  );
  for (const bad of [
    {clinicId: "", task: "lab_text", reason: "other"},
    {clinicId: "c1", task: "chat", reason: "other"},
    {clinicId: "c1", task: "lab_text", reason: "spam"},
    {clinicId: "c1", task: "lab_text", reason: "other", note: "x".repeat(501)},
    {clinicId: "c/1", task: "lab_text", reason: "other"},
  ]) {
    assert.throws(() => parseAiReport(bad), /Invalid report/);
  }
});
