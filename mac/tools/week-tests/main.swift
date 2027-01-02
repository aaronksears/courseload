import Foundation

// The rules behind design B's Week page: where work shows, how it averages, and what is saved.
var failed = 0
func check(_ name: String, _ ok: Bool) { print(ok ? "ok   " : "FAIL ", name); if !ok { failed += 1 } }
func work(_ id: String, due: String, planned: String? = nil, preferred: String? = nil, status: String = "not_started", progress: Int = 0, time: String = "", steps: [Bool] = []) -> Assignment {
    var d: [String: Any] = ["id": id, "class_id": "c", "title": id, "type": "homework", "due_date": due, "due_time": time, "status": status, "progress": progress,
                            "subtasks": steps.enumerated().map { ["id": "s\($0.offset)", "title": "s", "done": $0.element] }]
    d["scheduled_date"] = planned; d["preferred_date"] = preferred
    return try! JSONDecoder().decode(Assignment.self, from: JSONSerialization.data(withJSONObject: d))
}
let start = "2027-01-10", today = "2027-01-13"
func plan(_ a: [Assignment], held: (id: String, day: String?)? = nil) -> WeekPlan { WeekPlan(a, start: start, today: today, held: held) }
func ids(_ a: [Assignment]) -> [String] { a.map(\.id) }

// Where it shows
check("seven days from Sunday", plan([]).days == ["2027-01-10", "2027-01-11", "2027-01-12", "2027-01-13", "2027-01-14", "2027-01-15", "2027-01-16"])
check("shows on its due day until planned", ids(plan([work("a", due: "2027-01-14")]).byDay["2027-01-14"]!) == ["a"])
check("shows on the planned day", ids(plan([work("a", due: "2027-01-16", planned: "2027-01-12")]).byDay["2027-01-12"]!) == ["a"])
check("shows on the preferred day", ids(plan([work("a", due: "2027-01-16", preferred: "2027-01-11")]).byDay["2027-01-11"]!) == ["a"])
check("due later with no day waits in Unplanned", ids(plan([work("a", due: "2027-02-01")]).unplanned) == ["a"])
check("planned in another week isn't in Unplanned", plan([work("a", due: "2027-02-01", planned: "2027-01-20")]).unplanned.isEmpty)
check("left behind in the past waits in Unplanned", ids(plan([work("a", due: "2027-02-01", planned: "2027-01-05")]).unplanned) == ["a"])
check("finished work isn't in Unplanned", plan([work("a", due: "2027-02-01", status: "done"), work("b", due: "2027-01-02", status: "done")]).unplanned.isEmpty)
check("a held card counts where it is", { let p = plan([work("a", due: "2027-01-14")], held: ("a", "2027-01-11")); return ids(p.byDay["2027-01-11"]!) == ["a"] && p.byDay["2027-01-14"]!.isEmpty }())
check("a held card over Unplanned", ids(plan([work("a", due: "2027-01-14")], held: ("a", nil)).unplanned) == ["a"])
check("open first, then by time, untimed last", ids(plan([work("d", due: today, status: "done", time: "08:00"), work("n", due: today), work("l", due: today, time: "23:59"), work("e", due: today, time: "09:00")]).byDay[today]!) == ["e", "l", "n", "d"])

// What gets celebrated
func kind(_ id: String, _ type: String, points: String? = nil, due: String = today, status: String = "done") -> Assignment { var a = work(id, due: due, status: status); a.type = type; a.points = points; return a }
func cheer(_ a: Assignment, _ rest: [Assignment] = []) -> String? { Finish(a, all: [a] + rest, today: today).map { $0.week ? "week" : "work" } }
check("an exam", cheer(kind("a", "exam")) == "work")
check("a project", cheer(kind("a", "project")) == "work")
check("50 points", cheer(kind("a", "homework", points: "50")) == "work" && cheer(kind("a", "homework", points: "49")) == nil)
check("ordinary homework isn't", cheer(kind("a", "homework"), [work("b", due: today, status: "done")]) == nil)
let rest = [work("b", due: start, status: "done"), work("c", due: "2027-01-16", status: "done")]
check("the last of three in a week", cheer(kind("a", "homework"), rest) == "week")
check("a week wins over an exam", cheer(kind("a", "exam"), rest) == "week")
check("not with one left", cheer(kind("a", "homework"), rest + [work("d", due: today)]) == nil)
check("next week's work doesn't count", cheer(kind("a", "homework"), rest + [work("d", due: "2027-01-17")]) == "week")
check("work planned here from later counts", cheer(kind("a", "homework"), rest + [work("d", due: "2027-02-01", planned: today)]) == nil)
check("only a week has a note", Finish(kind("a", "exam"), all: [], today: today)?.note == nil)
check("says which week", Finish(kind("a", "homework"), all: [kind("a", "homework")] + rest, today: today)?.note == "This week is cleared"
    && Finish(kind("a", "homework"), all: [kind("a", "homework")] + rest, today: "2027-01-20")?.note == "The week of Jan 10 is cleared")

// Without Sunday
func six(_ a: [Assignment], held: (id: String, day: String?)? = nil) -> WeekPlan { WeekPlan(a, start: start, today: today, held: held, sunday: false) }
check("hiding Sunday leaves Monday to Saturday", six([]).days == Array(plan([]).days.dropFirst()))
check("late work from the hidden Sunday waits in Unplanned", ids(six([work("a", due: start)]).unplanned) == ["a"])
check("finished work on the hidden Sunday doesn't", six([work("a", due: start, status: "done")]).unplanned.isEmpty)
check("other days are the same without Sunday", ids(six([work("a", due: "2027-01-14")]).byDay["2027-01-14"]!) == ["a"])
check("a held card still counts where it is without Sunday", ids(six([work("a", due: start)], held: ("a", "2027-01-11")).byDay["2027-01-11"]!) == ["a"])

// How it averages
let mixed = plan([work("a", due: today, status: "done", progress: 40), work("b", due: today, status: "in_progress", progress: 45), work("c", due: today)])
check("part progress counts in the average (100, 45, 0)", mixed.progress == 48 && mixed.left == 2)
check("an empty week is 0", plan([]).progress == 0)

// What is saved
func same(_ p: Patch?, _ want: [String: String]?) -> Bool { p?.mapValues { $0.map { "\($0)" } ?? "null" } == want }
let fresh = work("a", due: "2027-01-14"), some = work("a", due: "2027-01-14", planned: "2027-01-12", status: "in_progress", progress: 45), done = work("a", due: "2027-01-14", status: "done", progress: 100)
check("5% starts it", same(WeekPlan.progress(fresh, 5), ["progress": "5", "status": "in_progress"]))
check("more progress leaves the status", same(WeekPlan.progress(some, 70), ["progress": "70"]))
check("100% finishes it", same(WeekPlan.progress(some, 100), ["progress": "100", "status": "done"]))
check("back to 60% from done reopens it", same(WeekPlan.progress(done, 60), ["progress": "60", "status": "in_progress"]))
check("0% from done is not started", same(WeekPlan.progress(done, 0), ["progress": "0", "status": "not_started"]))
check("no change saves nothing", WeekPlan.progress(some, 45) == nil && WeekPlan.move(some, to: "2027-01-12") == nil && WeekPlan.move(fresh, to: nil) == nil)
check("moving picks the day", same(WeekPlan.move(fresh, to: "2027-01-11"), ["scheduled_date": "2027-01-11"]))
check("Unplanned clears the day", same(WeekPlan.move(some, to: nil), ["scheduled_date": "null"]))
check("undoing a first move clears the day again", same(WeekPlan.undo(["scheduled_date": "2027-01-11"], on: fresh), ["scheduled_date": "null"]))
check("undoing a move restores the day", same(WeekPlan.undo(["scheduled_date": nil], on: some), ["scheduled_date": "2027-01-12"]))
check("undoing progress restores both", same(WeekPlan.undo(["progress": 100, "status": "done"], on: some), ["progress": "45", "status": "in_progress"]))
let paused = work("a", due: today, status: "done", progress: 45)
check("done keeps the amount reached", same(WeekPlan.status(some, .done), ["status": "done"]) && paused.effectiveProgress == 100)
check("reopening brings the amount back", same(WeekPlan.status(paused, .inProgress), ["status": "in_progress"]))
check("reopening from a full 100% starts at 0", same(WeekPlan.status(done, .inProgress), ["status": "in_progress", "progress": "0"]))
check("not started is 0%", same(WeekPlan.status(paused, .notStarted), ["status": "not_started", "progress": "0"]) && WeekPlan.status(fresh, .notStarted) == nil)
let list = work("a", due: today, status: "in_progress", progress: 33, steps: [false, true, false])
check("undoing done restores the exact ticks", WeekPlan.undo(["status": "done", "progress": 100], on: list)["done_items"] as? [String] == ["s1"])
let ticked = WeekPlan.applied(["status": "done"], to: list), reopened = WeekPlan.applied(["status": "in_progress"], to: ticked), cleared = WeekPlan.applied(["status": "not_started"], to: ticked)
check("done ticks every step", ticked.subtasks!.allSatisfy(\.done) && ticked.progress == 100)
check("reopening leaves the last step", reopened.subtasks!.map(\.done) == [true, true, false] && reopened.effectiveProgress == 67)
check("not started clears the steps", cleared.subtasks!.allSatisfy { !$0.done } && cleared.effectiveProgress == 0)
check("undo brings the ticks back", WeekPlan.applied(WeekPlan.undo(["status": "done"], on: list), to: ticked) == list)
var round = done; for s in [WorkStatus.notStarted, .inProgress, .done, .notStarted] { round = WeekPlan.applied(WeekPlan.status(round, s)!, to: round); check("around the circle: \(s.rawValue)", round.workStatus == s && round.effectiveProgress == (s == .done ? 100 : 0)) }
check("days are lowercase inside a sentence", Day.inline(Day.today) == "today" && Day.inline(Day.add(-1, to: Day.today)) == "yesterday" && Day.inline(Day.add(1, to: Day.today)) == "tomorrow")
check("dates keep their capitals", Day.inline("2027-01-09").contains("Jan"))
check("weeks are named by distance", ["2027-01-10", "2027-01-17", "2027-01-03", "2027-01-31", "2026-12-20"].map { Day.weekName($0, today: today) } == ["This Week", "Next Week", "Last Week", "In 3 Weeks", "3 Weeks Ago"])
check("days are named by distance", ["2027-01-13", "2027-01-14", "2027-01-12", "2027-01-17", "2027-01-09"].map { Day.dayName($0, today: today) } == ["Today", "Tomorrow", "Yesterday", "In 4 Days", "4 Days Ago"])
// Day
func klass(_ id: String, _ days: String, _ a: String, _ b: String) -> ClassInfo { try! JSONDecoder().decode(ClassInfo.self, from: JSONSerialization.data(withJSONObject: ["id": id, "name": id, "meeting_days": days, "start_time": a, "end_time": b, "term": "T", "room": "R1"])) }
func term(_ off: String) -> TermInfo { try! JSONDecoder().decode(TermInfo.self, from: JSONSerialization.data(withJSONObject: ["name": "T", "start_date": "2027-01-04", "end_date": "2027-04-20", "days_off": [["start": off]]])) }
func block(_ id: String, _ start: String, _ n: Int, _ a: String? = nil) -> WorkBlock { WorkBlock(id: id, assignment_id: a, title: "free", date: today, start: start, minutes: n, done: false) }
let chem = klass("c", "M,W,F", "09:00", "09:50"), math = klass("m", "TTh", "10:00", "11:00")
func day(_ d: String = today, off: String = "2027-02-02", blocks: [WorkBlock] = [], work w: [Assignment] = []) -> DayPlan { DayPlan(d, today: today, classes: [chem, math], terms: [term(off)], events: [], blocks: blocks, work: w) }
check("a class shows on the days it meets", day().slots.map(\.title) == ["c"] && day("2027-01-14").slots.map(\.title) == ["m"])
check("no classes on a day off, or outside the term", day(off: today).slots.isEmpty && day("2027-01-01").slots.isEmpty && day("2027-04-21").slots.isEmpty)
let hw = work("a", due: "2027-01-14")
check("only work counts as planned", day(blocks: [block("x", "15:30", 60, "a"), block("y", "12:00", 30)], work: [hw]).planned == 90)
check("a block takes its assignment's name", day(blocks: [block("x", "15:30", 60, "a")], work: [hw]).slots.last?.title == "a")
check("a block for a deleted assignment is left out", day(blocks: [block("x", "15:30", 60, "gone")]).planned == 0)
check("work with a time no longer needs one", ids(day(blocks: [block("x", "15:30", 60, "a")], work: [hw]).needs).isEmpty && ids(day(work: [hw]).needs) == ["a"])
check("overdue work needs a time today, not on other days", ids(day(work: [work("o", due: "2027-01-02")]).needs) == ["o"] && day("2027-01-15", work: [work("o", due: "2027-01-02")]).needs.isEmpty)
check("done and far-off work doesn't", day(work: [work("d", due: today, status: "done"), work("f", due: "2027-02-01")]).needs.isEmpty)
let free = day(blocks: [block("x", "12:00", 60)]).longestFree(from: 8 * 60)
check("longest free stretch is 1 to 10 PM", free?.start == 13 * 60 && free?.end == 22 * 60)
check("no free stretch late at night", day().longestFree(from: 21 * 60 + 45) == nil)
check("first free spot skips what's on", day().firstFree(60, from: 8 * 60 + 20) == 10 * 60 && day().firstFree(30, from: 8 * 60 + 20) == 8 * 60 + 30)
check("the timeline stretches for early and late things", { let p = day(blocks: [block("x", "05:30", 30), block("y", "23:00", 45)]); return p.from == 5 * 60 && p.to == 24 * 60 }())
// Assignments
func typed(_ id: String, _ due: String, _ type: String, points: String = "", status: String = "not_started") -> Assignment { var a = work(id, due: due, status: status); a.type = type; a.points = points; return a }
let mix = [typed("b", "2027-01-14", "homework", points: "10"), typed("a", "2027-01-20", "exam", points: "100"), typed("c", "2027-01-12", "reading"), typed("z", "2027-02-20", "quiz", points: "20 pts"), typed("d", "2027-01-11", "homework", status: "done")]
func names(_ by: WorkSort, _ down: Bool = false) -> [String] { WorkSort.groups(mix, by: by, down: down, today: today).map { $0.name + ":" + $0.work.map(\.id).joined() } }
check("by due date it falls into weeks, done last", names(.due) == ["Overdue:c", "This week:b", "Next week:a", "Later:z", "Done:d"])
check("the other way round, done stays last", names(.due, true) == ["Later:z", "Next week:a", "This week:b", "Overdue:c", "Done:d"])
check("by name and by points", ids(WorkSort.sorted(mix, by: .title, down: false)) == ["a", "b", "c", "d", "z"] && ids(WorkSort.sorted(mix, by: .points, down: true)).prefix(3) == ["a", "z", "b"])
check("by type, each type is a group", names(.type).count == 5 && names(.type).last == "Done:d")
check("a test outweighs homework", Workload.heaviest(mix, today: today) == "2027-01-17")
check("no heaviest week when it's a tie or there's only one", Workload.heaviest([work("x", due: "2027-01-14"), work("y", due: "2027-01-20")], today: today) == nil && Workload.heaviest([work("x", due: "2027-01-14")], today: today) == nil)
check("the line says what's left", Workload.line(mix, today: today).hasPrefix("4 left to do, 1 overdue. The week of ") && Workload.line([], today: today) == "Nothing here yet." && Workload.line([typed("d", today, "quiz", status: "done")], today: today) == "Everything is done.")
check("each day holds its unfinished work", Workload.days(mix, from: start, count: 7).map(\.count) == [0, 0, 1, 0, 1, 0, 0])
check("months step over the year", Workload.month("2027-01-01", -1) == "2026-12-01" && Workload.month("2026-12-01", 1) == "2027-01-01")
let jobs = [("a", nil), ("b", "2027-01-14"), ("c", "2027-01-14"), ("d", nil)].map { Todo(id: $0.0, title: $0.0, date: $0.1, status: "not_started") }
func order(_ l: [Todo]) -> String { l.map(\.id).joined() }
check("a to-do goes in front of the one it's dropped on, and takes its day", order(Todo.moving("d", before: "b", in: jobs)) == "adbc" && Todo.moving("d", before: "b", in: jobs)[1].date == "2027-01-14")
check("dropped on one with no day, it loses its own", Todo.moving("c", before: "a", in: jobs)[0].date == nil)
check("dropped at the end it keeps its day", order(Todo.moving("b", before: nil, in: jobs)) == "acdb" && Todo.moving("b", before: nil, in: jobs)[3].date == "2027-01-14")
check("dropped on a day, it goes last there", order(Todo.on("2027-01-14", Todo.moving("a", before: nil, day: "2027-01-14", in: jobs))) == "bca")
check("dropped between two on a day, it goes between them", order(Todo.on("2027-01-14", Todo.moving("a", before: "c", day: "2027-01-14", in: jobs))) == "bac")
check("dropped on itself, or gone, nothing changes", Todo.moving("a", before: "a", in: jobs) == jobs && Todo.moving("x", before: "a", in: jobs) == jobs)
check("the order dragged into holds within a day", order(Todo.open(Todo.moving("c", before: "b", in: jobs))) == "cbad")
// Lectures with handwriting.
func typed(_ d: String, _ written: Bool) -> NoteItem { NoteItem(id: d, class_id: "k", term: "W", kind: "lecture", date: d, number: nil, scheduled: true, path: "", title: d, written: written, preview: "", body_rev: 0) }
let pages = [typed("2027-01-06", true), typed("2027-01-08", false), typed("2027-01-11", false), typed("2027-01-13", false), typed("2027-01-15", false)]
let groups = NoteGroups(pages, today: "2027-01-12", drawn: ["2027-01-08"])
check("a blank note whose lecture has handwriting is listed", groups.lectures.map(\.date) == ["2027-01-06", "2027-01-08", "2027-01-13"] && groups.blank == 2)
let bio = try! JSONDecoder().decode(ClassInfo.self, from: Data(##"{"id":"k","name":"Bio","color":"#336699","meeting_days":"MWF"}"##.utf8))
let met = Lectures.schedule(bio, nil, [], today: today, notes: [typed("2027-01-09", true)], drawn: ["2027-01-09", "2027-01-10"])
check("handwriting on a day that isn't scheduled is listed once", met.map(\.date) == ["2027-01-09", "2027-01-10"] && met.allSatisfy { $0.drawn })
if failed > 0 { print("\(failed) failed"); exit(1) }
