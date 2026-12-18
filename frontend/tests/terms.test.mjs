import test from "node:test";
import assert from "node:assert/strict";
import { inDays, nextDayOff, pickTerm, termStatus } from "../src/lib/termStatus.js";

const winter = {
  name: "Winter 2027",
  start_date: "2027-01-06", // Wednesday
  end_date: "2027-04-14",
  finals_start: "2027-04-17",
  finals_end: "2027-04-22",
  days_off: [
    { start: "2027-01-18", end: "2027-01-18", label: "MLK Day" },
    { start: "2027-03-08", end: "2027-03-12", label: "Spring break" },
  ],
  classes: 4,
  archived: false,
};
const fall = { name: "Fall 2026", start_date: "2026-08-26", end_date: "2026-12-11", days_off: [], classes: 3, archived: false };

test("weeks count Sunday to Saturday from the first day", () => {
  assert.equal(termStatus(winter, "2027-01-06").week, 1);
  assert.equal(termStatus(winter, "2027-01-09").week, 1);
  assert.equal(termStatus(winter, "2027-01-10").week, 2);
  assert.equal(termStatus(winter, "2027-01-06").weeks, 15);
});

test("phases through the term", () => {
  assert.equal(termStatus(winter, "2026-12-17").phase, "before");
  assert.equal(termStatus(winter, "2026-12-17").startsIn, 20);
  assert.equal(termStatus(winter, "2027-02-01").phase, "class");
  const brk = termStatus(winter, "2027-03-10");
  assert.equal(brk.phase, "dayoff");
  assert.equal(brk.todayOff.label, "Spring break");
  assert.equal(termStatus(winter, "2027-04-15").phase, "between");
  assert.equal(termStatus(winter, "2027-04-18").phase, "finals");
  assert.equal(termStatus(winter, "2027-04-23").phase, "after");
  assert.equal(termStatus({ name: "x" }, "2027-01-01").phase, "nodates");
});

test("next day off and the bar's segments", () => {
  assert.equal(nextDayOff(winter, "2027-01-13").label, "MLK Day");
  assert.equal(nextDayOff(winter, "2027-01-13").in, 5);
  assert.equal(nextDayOff(winter, "2027-03-10").in, 0); // in the middle of it
  assert.equal(nextDayOff(winter, "2027-03-13"), null);
  const s = termStatus(winter, "2027-02-01").segments;
  assert.deepEqual(s.map((x) => x.kind), ["off", "off", "finals"]);
  assert.equal(s[2].to, 1);
  assert.ok(s[1].from < s[1].to && s[1].to < s[2].from);
});

test("which term the dashboard shows", () => {
  const terms = [fall, winter];
  assert.equal(pickTerm(terms, "2026-10-01").name, "Fall 2026"); // in session
  assert.equal(pickTerm(terms, "2026-12-17").name, "Winter 2027"); // next to start
  assert.equal(pickTerm(terms, "2027-06-01").name, "Winter 2027"); // latest to end
  assert.equal(pickTerm(terms, "2026-10-01", "term:Winter 2027").name, "Winter 2027");
  assert.equal(pickTerm([{ ...fall, archived: true }, winter], "2026-10-01").name, "Winter 2027");
  // A term with classes but no dates beats one that's over.
  assert.equal(pickTerm([fall, { name: "Spring 2027", classes: 2 }], "2027-01-10").name, "Spring 2027");
  assert.equal(pickTerm([], "2027-01-10"), null);
});

test("inDays wording", () => {
  assert.equal(inDays(0), "today");
  assert.equal(inDays(1), "tomorrow");
  assert.equal(inDays(5), "in 5 days");
  assert.equal(inDays(35), "in 5 weeks");
});
