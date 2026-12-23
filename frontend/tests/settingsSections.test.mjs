import test from "node:test";
import assert from "node:assert/strict";
import { settingsSection } from "../src/lib/settingsSections.js";

test("settings links open the right page on phones", () => {
  assert.equal(settingsSection(""), null);
  assert.equal(settingsSection("#claude"), "claude");
  assert.equal(settingsSection("#claude-instructions"), "claude");
  assert.equal(settingsSection("#terms"), "semesters");
  assert.equal(settingsSection("#semester-export"), "semesters");
  assert.equal(settingsSection("#people"), "people");
  assert.equal(settingsSection("#nothing-like-this"), null);
});
