// Run from frontend/: npm test
import { test } from "node:test";
import assert from "node:assert/strict";
import { parseQuickAdd } from "../src/lib/quickadd.js";

const classes = [
  { id: "bio", name: "Biology", class_number: "BIO 100", meeting_days: "M,W,F" },
  { id: "chem", name: "Organic Chemistry", class_number: "CHEM 351", nicknames: "orgo, ochem", meeting_days: "Tu,Th" },
  { id: "calc", name: "Calculus II", class_number: "MATH 113" },
  { id: "eng", name: "English Composition", class_number: "WRTG 150" },
];
const today = new Date(2026, 11, 15); // Tuesday, Dec 15 2026
const p = (text) => parseQuickAdd(text, classes, today);

const cases = [
  ["Bio lab report Thu 11:59", { title: "Lab report", classId: "bio", due_date: "2026-12-17", due_time: "23:59", type: "homework" }],
  ["orgo quiz tomorrow", { title: "Quiz", classId: "chem", due_date: "2026-12-16", due_time: "23:59", type: "quiz" }],
  ["read ch 4 for calc by fri 5pm", { title: "Read ch 4", classId: "calc", due_date: "2026-12-18", due_time: "17:00", type: "reading" }],
  ["WRTG 150 essay draft 12/18 20pts", { title: "Essay draft", classId: "eng", due_date: "2026-12-18", type: "project", points: "20" }],
  ["midterm 2 bio next thu", { title: "Midterm 2", classId: "bio", due_date: "2026-12-24", type: "exam" }],
  ["chem problem set next class", { title: "Problem set", classId: "chem", due_date: "2026-12-17" }],
  ["calc hw in 3 days noon", { classId: "calc", due_date: "2026-12-18", due_time: "12:00" }],
  ["BIO100 exam Dec 22 9am", { classId: "bio", due_date: "2026-12-22", due_time: "09:00", type: "exam" }],
  ["english comp paper on 1/5 at 3", { title: "Paper", classId: "eng", due_date: "2027-01-05", due_time: "15:00" }],
  ["ochem final exam tonight midnight", { title: "Final exam", classId: "chem", due_date: "2026-12-15", due_time: "23:59" }],
  ["bio reading 18th of december 11:59 pm", { title: "Reading", due_date: "2026-12-18", due_time: "23:59" }],
  ["Tue worksheet bio", { due_date: "2026-12-22" }], // same weekday means next week
  ["bio worksheet in 2 weeks", { due_date: "2026-12-29" }],
  ["bio worksheet 12/18/2026 8:30am", { due_date: "2026-12-18", due_time: "08:30" }],
  ["bio worksheet 10 points 5p", { points: "10", due_time: "17:00" }],
  ["calc 12/31 hw", { due_date: "2026-12-31", title: "Hw" }],
  ["calc hw 1/2", { due_date: "2027-01-02" }], // already passed this year
];

for (const [text, want] of cases) {
  test(text, () => {
    const got = p(text);
    for (const [k, v] of Object.entries(want)) assert.equal(got[k], v, `${k} for "${text}"`);
  });
}

test("no time typed means 11:59 pm", () => assert.equal(p("bio worksheet fri").due_time, "23:59"));
test("no class match leaves the class empty", () => assert.equal(p("worksheet fri").classId, null));
test("no date leaves the date empty", () => assert.equal(p("bio worksheet").due_date, ""));
test("next class without a schedule stays in the title", () => {
  const got = p("calc worksheet next class");
  assert.equal(got.due_date, "");
  assert.equal(got.title, "Worksheet next class");
});
