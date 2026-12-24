// What the Today widget counts as today's. Run: ios/tools/today-tests/run.sh
import Foundation

var fails = 0
func check(_ name: String, _ got: some Equatable, _ want: some Equatable) {
    if "\(got)" != "\(want)" { fails += 1; print("FAIL \(name): \(got), want \(want)") }
}
let cal = Calendar.current
let base = cal.startOfDay(for: Date())
func day(_ n: Int) -> String { ServerDate.dayString(cal.date(byAdding: .day, value: n, to: base)!) }
func at(_ h: Int, _ m: Int = 0, plus n: Int = 0) -> Date {
    cal.date(bySettingHour: h, minute: m, second: 0, of: cal.date(byAdding: .day, value: n, to: base)!)!
}
func ev(_ t: String, _ s: String, _ e: String) -> TodayEvent {
    TodayEvent(key: t, title: t, place: "", color: "#000000", all_day: s.isEmpty, start: s, end: e)
}
func wk(_ t: String, _ due: Int, _ time: String = "23:59", planned: Int? = nil) -> TodayWork {
    TodayWork(id: t, title: t, className: "Bio", color: "#000000", due: day(due), time: time, planned: day(planned ?? due))
}
func td(_ t: String, _ d: Int?, _ s: String = "not_started") -> TodayTodo { TodayTodo(id: t, title: t, date: d.map(day), status: s) }

let snap = TodaySnapshot(
    events: [day(0): [ev("fair", "", ""), ev("late show", "22:00", "24:00"), ev("talk", "11:05", "11:50"), ev("bell", "15:00", "15:00")],
             day(1): [ev("tomorrow", "09:00", "10:00")]],
    work: [wk("tonight", 0), wk("noon", 0, "12:00"), wk("yesterday", -1), wk("ancient", -20), wk("planned", 4, planned: 0),
           wk("moved", 0, planned: 2), wk("next", 1), wk("no time", 0, "")],
    todos: [td("today", 0), td("someday", nil), td("old", -3), td("finished", 0, "done"), td("future", 1), td("started", 0, "in_progress")],
    fetchedAt: base)

let morning = Today.plan(snap, at: at(8))
check("events in order, all-day last", morning.events.map(\.title), ["talk", "bell", "late show", "fair"])
check("today's work by time, then planned, then late", morning.work.map(\.title), ["noon", "moved", "tonight", "no time", "planned", "yesterday"])
check("a passed time moves to the end", Today.plan(snap, at: at(13)).work.map(\.title), ["moved", "tonight", "no time", "planned", "noon", "yesterday"])
check("to-dos for today and earlier", morning.todos.map(\.title), ["today", "started", "old"])
check("during an event", Today.plan(snap, at: at(11, 30)).events[0].label(at: 11 * 60 + 30).hasPrefix("Until"), true)
check("an ended event is gone", Today.plan(snap, at: at(11, 50)).events.map(\.title), ["bell", "late show", "fair"])
check("a moment stays 15 minutes", Today.plan(snap, at: at(15, 14)).events.first?.title ?? "", "bell")
check("then goes", Today.plan(snap, at: at(15, 15)).events.first?.title ?? "", "late show")
check("runs to midnight", Today.plan(snap, at: at(23, 59)).events.map(\.title), ["late show", "fair"])
check("tomorrow, offline", Today.plan(snap, at: at(0, 1, plus: 1)).events.map(\.title), ["tomorrow"])
check("tomorrow's to-dos", Today.plan(snap, at: at(0, 1, plus: 1)).todos.map(\.title), ["future", "today", "started", "old"])
check("on time at noon", wk("x", 0, "12:00").isLate(on: day(0), minute: 720), false)
check("late after noon", wk("x", 0, "12:00").isLate(on: day(0), minute: 721), true)
check("no time isn't late today", wk("x", 0, "").label(on: day(0), minute: 1439), "Due today")
check("no snapshot", Today.plan(nil, at: at(8)).count, 0)

check("shared in turn", Today.share(4, between: [1, 9, 9]), [1, 2, 1])
check("room for all", Today.share(20, between: [2, 0, 3]), [2, 0, 3])
check("nothing", Today.share(5, between: [0, 0, 0]), [0, 0, 0])

let times = Today.changes(snap, from: at(11, 20))
check("starts now", times[0], at(11, 20))
check("redraws when things change", times.contains(at(11, 50)) && times.contains(at(12, 1)) && times.contains(at(22)), true)
check("not for what's passed", times.contains(at(11, 5)), false)
check("ends at midnight", times.last!, at(0, 0, plus: 1))
check("in order", times == times.sorted(), true)

// Checking off on the widget
var one = snap
let t0 = at(9)
one.todos[5] = Today.tapped(one.todos[5], now: t0)
check("checked", one.todos[5].status, "done")
check("stays a moment", Today.plan(one, at: t0.addingTimeInterval(59)).todos.map(\.title), ["today", "started", "old"])
check("isn't counted", Today.plan(one, at: t0).left, Today.plan(snap, at: t0).left - 1)
check("then leaves", Today.plan(one, at: t0.addingTimeInterval(60)).todos.map(\.title), ["today", "old"])
check("redraws when it leaves", Today.changes(one, from: t0).contains(t0.addingTimeInterval(60)), true)
check("undo restores progress", Today.tapped(one.todos[5], now: t0).status, "in_progress")
let fetched = [td("today", 0, "done"), td("started", 0, "done"), td("old", -3)]
check("a fetch keeps only the undo", Today.keepUndo(fetched, from: one.todos, now: t0.addingTimeInterval(30)).map(\.title), ["started", "old"])
check("until it's over", Today.keepUndo(fetched, from: one.todos, now: t0.addingTimeInterval(61)).map(\.title), ["old"])
check("undone elsewhere", Today.keepUndo([td("started", 0)], from: one.todos, now: t0)[0].doneAt == nil, true)

print(fails == 0 ? "today: all passed" : "today: \(fails) failed")
exit(fails == 0 ? 0 : 1)
