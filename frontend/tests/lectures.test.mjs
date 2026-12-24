import test from "node:test";
import assert from "node:assert/strict";
import { lectureDates, lectureSchedule, meetingWeekdays } from "../src/lib/lectures.js";

const term = {
  start_date: "2027-01-06", // Wednesday
  end_date: "2027-01-20",
  days_off: [{ start: "2027-01-18", end: "2027-01-18", label: "MLK Day" }],
};
const bio = { id: "b", meeting_days: "M,W,F" };

test("meeting days in both spellings", () => {
  assert.deepEqual(meetingWeekdays("M,W,F"), [1, 3, 5]);
  assert.deepEqual(meetingWeekdays("TTh"), [2, 4]);
  assert.deepEqual(meetingWeekdays(""), []);
});

test("every meeting in the term, minus days off", () => {
  const dates = lectureDates(bio, term).map((l) => l.date);
  assert.deepEqual(dates, ["2027-01-06", "2027-01-08", "2027-01-11", "2027-01-13", "2027-01-15", "2027-01-20"]);
  assert.equal(lectureDates(bio, term).at(-1).number, 6);
});

test("no dates without term dates or meeting days", () => {
  assert.deepEqual(lectureDates(bio, { start_date: null, end_date: null }), []);
  assert.deepEqual(lectureDates({ meeting_days: "" }, term), []);
});

test("schedule marks recorded, missed, today, upcoming and extra sessions", () => {
  const recs = [
    { id: "r1", date: "2027-01-06" },
    { id: "r2", date: "2027-01-09" }, // Saturday review session
  ];
  const rows = lectureSchedule(bio, term, recs, "2027-01-11");
  const by = Object.fromEntries(rows.map((r) => [r.date, r.state]));
  assert.equal(by["2027-01-06"], "recorded");
  assert.equal(by["2027-01-08"], "missed");
  assert.equal(by["2027-01-09"], "extra");
  assert.equal(by["2027-01-11"], "today");
  assert.equal(by["2027-01-13"], "upcoming");
  assert.deepEqual(rows.map((r) => r.date), [...rows.map((r) => r.date)].sort());
});

test("default titles are capitalized and numbered", async () => {
  const { recordingTitle } = await import("../src/lib/lectures.js");
  assert.equal(recordingTitle(bio, term, "2027-01-08", "lecture"), "Lecture 2");
  assert.equal(recordingTitle(bio, term, "2027-01-09", "lecture"), "Lecture");
  assert.equal(recordingTitle(bio, term, "2027-01-08", "review"), "Review session");
  assert.equal(recordingTitle(null, null, null, "other"), "Recording");
});

test("lectures carry their notes, and written notes on other days are listed", () => {
  const n = (date, written, kind = "lecture") => ({ date, written, kind });
  const rows = lectureSchedule(bio, { start_date: "2027-01-06", end_date: "2027-01-08" }, [], "2027-01-06",
    [n("2027-01-06", true), n("2027-01-07", true), n("2027-01-09", false), n("2027-01-05", true, "note")]);
  assert.deepEqual(rows.map((r) => [r.date, r.number, r.state, Boolean(r.note?.written)]),
    [["2027-01-06", 1, "today", true], ["2027-01-07", null, "extra", true], ["2027-01-08", 2, "upcoming", false]]);
});
