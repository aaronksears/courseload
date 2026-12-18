// The web's quick add cases (frontend/tests/quickadd.test.mjs) and the server's repeat
// dates (backend/app/recurrence.py), run against the Swift port. Run: ios/tools/quickadd-tests/run.sh
import Foundation
let classes = [
  QuickAddClass(id: "bio", name: "Biology", classNumber: "BIO 100", nicknames: nil, meetingDays: "M,W,F"),
  QuickAddClass(id: "chem", name: "Organic Chemistry", classNumber: "CHEM 351", nicknames: "orgo, ochem", meetingDays: "Tu,Th"),
  QuickAddClass(id: "calc", name: "Calculus II", classNumber: "MATH 113", nicknames: nil, meetingDays: nil),
  QuickAddClass(id: "eng", name: "English Composition", classNumber: "WRTG 150", nicknames: nil, meetingDays: nil),
]
let today = Calendar.current.date(from: DateComponents(year: 2026, month: 12, day: 15))!
func p(_ t: String) -> QuickAddResult { QuickAddParser.parse(t, classes: classes, today: today) }
let cases: [(String, [String: String?])] = [
  ("Bio lab report Thu 11:59", ["title": "Lab report", "classId": "bio", "due_date": "2026-12-17", "due_time": "23:59", "type": "homework"]),
  ("orgo quiz tomorrow", ["title": "Quiz", "classId": "chem", "due_date": "2026-12-16", "due_time": "23:59", "type": "quiz"]),
  ("read ch 4 for calc by fri 5pm", ["title": "Read ch 4", "classId": "calc", "due_date": "2026-12-18", "due_time": "17:00", "type": "reading"]),
  ("WRTG 150 essay draft 12/18 20pts", ["title": "Essay draft", "classId": "eng", "due_date": "2026-12-18", "type": "project", "points": "20"]),
  ("midterm 2 bio next thu", ["title": "Midterm 2", "classId": "bio", "due_date": "2026-12-24", "type": "exam"]),
  ("chem problem set next class", ["title": "Problem set", "classId": "chem", "due_date": "2026-12-17"]),
  ("calc hw in 3 days noon", ["classId": "calc", "due_date": "2026-12-18", "due_time": "12:00"]),
  ("BIO100 exam Dec 22 9am", ["classId": "bio", "due_date": "2026-12-22", "due_time": "09:00", "type": "exam"]),
  ("english comp paper on 1/5 at 3", ["title": "Paper", "classId": "eng", "due_date": "2027-01-05", "due_time": "15:00"]),
  ("ochem final exam tonight midnight", ["title": "Final exam", "classId": "chem", "due_date": "2026-12-15", "due_time": "23:59"]),
  ("bio reading 18th of december 11:59 pm", ["title": "Reading", "due_date": "2026-12-18", "due_time": "23:59"]),
  ("Tue worksheet bio", ["due_date": "2026-12-22"]),
  ("bio worksheet in 2 weeks", ["due_date": "2026-12-29"]),
  ("bio worksheet 12/18/2026 8:30am", ["due_date": "2026-12-18", "due_time": "08:30"]),
  ("bio worksheet 10 points 5p", ["points": "10", "due_time": "17:00"]),
  ("calc 12/31 hw", ["due_date": "2026-12-31", "title": "Hw"]),
  ("calc hw 1/2", ["due_date": "2027-01-02"]),
  ("bio worksheet fri", ["due_time": "23:59"]),
  ("worksheet fri", ["classId": nil]),
  ("bio worksheet", ["due_date": ""]),
  ("calc worksheet next class", ["due_date": "", "title": "Worksheet next class"]),
]
var fails = 0
for (text, want) in cases {
  let r = p(text)
  let got: [String: String?] = ["title": r.title, "classId": r.classId, "due_date": r.dueDate, "due_time": r.dueTime, "type": r.type, "points": r.points]
  for (k, v) in want where got[k]! != v { fails += 1; print("FAIL \(text): \(k) = \(String(describing: got[k]!)) want \(String(describing: v))") }
}
// Repeats
let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd"
func d(_ s: String) -> Date { f.date(from: s)! }
func show(_ ds: [Date]) -> String { ds.map { f.string(from: $0) }.joined(separator: ",") }
let rc: [(String, String)] = [
  (show(Recurrence.dates(from: d("2026-12-15"), .weekly, until: d("2027-01-05"))), "2026-12-15,2026-12-22,2026-12-29,2027-01-05"),
  (show(Recurrence.dates(from: d("2026-12-15"), .weekly, until: d("2026-12-25"), weekdays: [1, 3])), "2026-12-15,2026-12-17,2026-12-22,2026-12-24"),
  (show(Recurrence.dates(from: d("2026-12-16"), .biweekly, until: d("2027-01-15"), weekdays: [0, 2])), "2026-12-16,2026-12-28,2026-12-30,2027-01-11,2027-01-13"),
  (show(Recurrence.dates(from: d("2027-01-31"), .monthly, until: d("2027-04-30"))), "2027-01-31,2027-02-28,2027-03-31,2027-04-30"),
  (show(Recurrence.dates(from: d("2026-12-30"), .daily, until: d("2027-01-01"))), "2026-12-30,2026-12-31,2027-01-01"),
]
for (g, w) in rc where g != w { fails += 1; print("FAIL repeat: \(g) want \(w)") }
print(fails == 0 ? "all \(cases.count) parser cases and \(rc.count) repeat cases pass" : "\(fails) failures")
if fails > 0 { exit(1) }
