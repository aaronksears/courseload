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
check("days are lowercase inside a sentence", Day.inline(Day.today) == "today" && Day.inline(Day.add(-1, to: Day.today)) == "yesterday" && Day.inline(Day.add(1, to: Day.today)) == "tomorrow")
check("dates keep their capitals", Day.inline("2027-01-09").contains("Jan"))
if failed > 0 { print("\(failed) failed"); exit(1) }
