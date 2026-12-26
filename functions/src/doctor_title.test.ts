import {strict as assert} from "node:assert";
import {test} from "node:test";
import {doctorTitle} from "./doctor_title.js";

test("adds Dr. once and leaves other titles alone", () => {
  for (const [typed, shown] of [
    ["Asha Mehta", "Dr. Asha Mehta"], ["Dr. Asha Mehta", "Dr. Asha Mehta"], ["dr asha", "Dr. asha"],
    ["DR.Mehta", "Dr. Mehta"], ["Drashti Shah", "Dr. Drashti Shah"], ["Prof. Rao", "Prof. Rao"],
    ["डॉ. मेहता", "डॉ. मेहता"], ["ડોલી શાહ", "Dr. ડોલી શાહ"], ["MS Shah", "Dr. MS Shah"], ["", ""],
  ]) assert.equal(doctorTitle(typed), shown);
});
