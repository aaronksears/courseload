import test from "node:test";
import assert from "node:assert/strict";
import { drawnFor, firstLine, loosePages, pageName, strips } from "../src/lib/handwriting.js";
import { groupByClass, splitNotes } from "../src/lib/notes.js";
import { lectureSchedule } from "../src/lib/lectures.js";

const D = (id, more = {}) => ({ id, kind: "lecture", class_id: "c", term: "W", date: "2027-01-08", title: "", text: "", blank: false, number: 2, ...more });
const N = (id, more = {}) => ({ id, kind: "lecture", class_id: "c", term: "W", date: "2027-01-08", title: "2027-01-08 Bio", written: false, updated_at: "1", ...more });

test("names", () => {
  assert.equal(pageName(D("a")), "Lecture 2");
  assert.equal(pageName(D("a", { kind: "page" })), "Untitled");
  assert.equal(firstLine(D("a", { text: "one\ntwo" })), "one");
});

test("a lecture's handwriting shares its note's row", () => {
  const all = [D("a"), D("b", { date: "2027-01-09" }), D("c", { kind: "page" }), D("d", { date: "2027-01-10", blank: true })];
  assert.deepEqual(loosePages(all, [N("n")]).map((d) => d.id), ["b", "c"]);
  assert.equal(drawnFor(all, "c", "2027-01-08").id, "a");
  assert.equal(drawnFor(all, "c", "2027-01-10"), null);
});

test("a blank note whose lecture has handwriting is listed", () => {
  const notes = [N("n"), N("m", { date: "2027-01-06" }), N("o", { date: "2027-01-11" })];
  const r = splitNotes(notes, "2027-01-11", false, [D("a")]);
  assert.deepEqual(r.lectures.map((n) => n.id), ["n", "o"]);
  assert.equal(r.blank, 1);
});

test("a class with only handwriting is listed", () => {
  const g = groupByClass([], [{ id: "c", name: "Bio" }], "W", [D("a", { kind: "page" }), D("b", { kind: "page", term: "F" }), D("c", { kind: "file" })]);
  assert.deepEqual(g.map((x) => [x.classId, x.drawings.map((d) => d.id)]), [["c", ["a"]]]);
});

test("handwriting on a day that isn't scheduled is listed once", () => {
  const rows = lectureSchedule({ id: "c", meeting_days: "" }, null, [], "2027-01-12", [N("n", { written: true })], [D("a"), D("b", { date: "2027-01-10" })]);
  assert.deepEqual(rows.map((r) => [r.date, r.drawn?.id]), [["2027-01-08", "a"], ["2027-01-10", "b"]]);
});

test("a long page in strips", () => assert.deepEqual(strips(2500, 1000).map((s) => s.height), [1000, 1000, 500]));
