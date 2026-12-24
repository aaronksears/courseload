import test from "node:test";
import assert from "node:assert/strict";
import { DESKTOP_TABS, isSettingsCard, settingsSection, settingsTab } from "../src/lib/settingsSections.js";

test("settings links open the right page on phones", () => {
  assert.equal(settingsSection(""), null);
  assert.equal(settingsSection("#claude"), "claude");
  assert.equal(settingsSection("#claude-instructions"), "claude");
  assert.equal(settingsSection("#terms"), "semesters");
  assert.equal(settingsSection("#semester-export"), "semesters");
  assert.equal(settingsSection("#people"), "people");
  assert.equal(settingsSection("#nothing-like-this"), null);
});

test("settings links open the right tab on the desktop", () => {
  assert.equal(settingsTab(""), "semesters");
  assert.equal(settingsTab("#server"), "server");
  assert.equal(settingsTab("#terms"), "semesters");
  assert.equal(settingsTab("#shortcuts"), "general");
  assert.equal(settingsTab("#digest"), "general");
  assert.equal(settingsTab("#people"), "account");
  assert.equal(settingsTab("#calendars"), "assignments");
  assert.equal(settingsTab("#obsidian"), "recordings");
  assert.equal(settingsTab("#nothing-like-this"), "semesters");
  // Someone who isn't the owner has no Server tab.
  assert.equal(settingsTab("#updates", DESKTOP_TABS.filter((t) => t !== "server")), "semesters");
});

test("every phone settings page has a desktop tab", () => {
  for (const id of ["semesters", "assignments", "calendars", "recordings", "claude", "appearance", "digest", "app", "people", "account", "server"]) {
    assert.ok(isSettingsCard(`#${id}`) || DESKTOP_TABS.includes(id), id);
  }
});
