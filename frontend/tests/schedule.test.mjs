import test from "node:test";
import assert from "node:assert/strict";
import { firstName, freeTimes, splitEvents, splitShared, timedItems } from "../src/lib/schedule.js";

const day = (over = {}) => ({ meetings: [], events: [], blocks: [], work: [], ...over });
const event = (key, start, end, more = {}) => ({ key, title: key, start, end, all_day: false, busy: true, color: "#000000", place: "", ...more });
const span = (list) => list.map((f) => [f.start / 60, f.end / 60]);

test("free times are the gaps in everyone's day", () => {
  const me = day({ meetings: [{ title: "Bio", start: "09:00", end: "10:00" }] });
  const her = day({ events: [event("fair", "09:30", "12:00")], blocks: [{ title: "Gym", start: "17:00", minutes: 60 }] });
  assert.deepEqual(span(freeTimes([me, her])), [[8, 9], [12, 17], [18, 22]]);
});

test("short gaps, all-day events and events marked free don't change it", () => {
  const d = day({ events: [event("a", "08:00", "12:00"), event("b", "12:20", "21:45"), event("trip", "", "", { all_day: true }), event("fyi", "12:00", "12:20", { busy: false })] });
  assert.deepEqual(freeTimes([d]), []);
});

test("an empty day is free from 8 to 10, and one that runs all day isn't", () => {
  assert.deepEqual(span(freeTimes([day(), day()])), [[8, 22]]);
  assert.deepEqual(freeTimes([day({ events: [event("x", "00:00", "24:00")] })]), []);
});

test("an event on both calendars shows once, unless something else is on then", () => {
  const both = event("fair", "12:00", "13:00");
  let s = splitShared([day({ events: [both, event("mine", "15:00", "16:00")] }), day({ events: [both] })]);
  assert.deepEqual(s.together.map((x) => x.key), ["fair"]);
  assert.deepEqual(s.columns.map((c) => c.map((x) => x.key)), [["mine"], []]);
  s = splitShared([day({ events: [both, event("mine", "12:30", "16:00")] }), day({ events: [both] })]);
  assert.deepEqual(s.together, []);
  assert.deepEqual(s.columns.map((c) => c.length), [2, 1]);
  assert.deepEqual(splitShared([day({ events: [both] })]).together, []);
});

test("lists pull out shared events, all-day ones too", () => {
  const trip = event("trip", "", "", { all_day: true });
  const s = splitEvents([day({ events: [trip, event("a", "09:00", "10:00")] }), day({ events: [trip] })]);
  assert.deepEqual(s.together.map((e) => e.key), ["trip"]);
  assert.deepEqual(s.days.map((d) => d.events.length), [1, 0]);
});

test("timed items are in order and names are short", () => {
  assert.deepEqual(timedItems(day({ blocks: [{ title: "b", start: "10:00", minutes: 30 }], meetings: [{ title: "m", start: "09:00", end: "10:00" }] })).map((x) => x.title), ["m", "b"]);
  assert.deepEqual(timedItems(undefined), []);
  assert.equal(firstName("Mary Ann Lee"), "Mary");
});
