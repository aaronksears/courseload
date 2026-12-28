import test from "node:test";
import assert from "node:assert/strict";
import { dayName, isOverdue, plannedDay } from "../src/lib/due.js";

const today = "2026-12-28";

test("days near today go by name", () => {
  assert.deepEqual(["2026-12-27", today, "2026-12-29", "2026-12-30", "2027-01-01"].map((d) => dayName(d, { today })), ["Yesterday", "Today", "Tomorrow", "Wed, Dec 30", "Fri, Jan 1"]);
  assert.equal(dayName(today, { today, inside: true }), "today");
  assert.equal(dayName(null), "");
});

test("late means unfinished after its due date, whatever you had planned", () => {
  assert.equal(isOverdue({ due_date: "2026-12-27", status: "in_progress" }, today), true);
  assert.equal(isOverdue({ due_date: "2026-12-27", status: "done" }, today), false);
  assert.equal(isOverdue({ due_date: today, status: "not_started" }, today), false);
});

test("a planned day only shows when it differs from the due date", () => {
  const a = { due_date: "2026-12-30", preferred_date: "2026-12-28" };
  assert.equal(plannedDay(a, "preferred_date"), "2026-12-28");
  assert.equal(plannedDay(a, "due_date"), null);
  assert.equal(plannedDay({ ...a, preferred_date: "2026-12-30" }, "preferred_date"), null);
});
