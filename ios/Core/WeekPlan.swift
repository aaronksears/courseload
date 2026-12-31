import Foundation

/// What goes in each column of the week. Work shows on the day it's planned for, which is
/// the day it's due until you pick one.
struct WeekPlan {
    var days: [String]
    var byDay: [String: [Assignment]] = [:]
    /// Not finished, with no day picked, and due in some other week; and anything left behind in the past.
    var unplanned: [Assignment] = []

    /// `start` is the week's Sunday, which can be left out. `held` is a card in the air: it already counts on the day it's over (nil: Unplanned).
    init(_ all: [Assignment], start: String, today: String, held: (id: String, day: String?)? = nil, sunday: Bool = true) {
        days = (sunday ? 0..<7 : 1..<7).map { Day.add($0, to: start) }
        for d in days { byDay[d] = [] }
        for a in all {
            let over = held?.id == a.id
            let day = over ? held!.day : a.plannedDate
            if let day, byDay[day] != nil { byDay[day]!.append(a) } else if over { unplanned.append(a) }
            else if !a.isDone, a.scheduled_date == nil && a.preferred_date == nil || a.plannedDate < today { unplanned.append(a) }
        }
        for d in days { byDay[d]!.sort(by: WeekPlan.order) }
        unplanned.sort { ($0.due_date, $0.title) < ($1.due_date, $1.title) }
    }

    /// Open work first, then by time, then by name, so cards don't trade places by themselves.
    static func order(_ a: Assignment, _ b: Assignment) -> Bool {
        if a.isDone != b.isDone { return !a.isDone }
        func time(_ x: Assignment) -> String { x.due_time.flatMap { $0.isEmpty ? nil : $0 } ?? "99:99" }
        return (time(a), a.title, a.id) < (time(b), b.title, b.id)
    }

    var all: [Assignment] { days.flatMap { byDay[$0]! } }
    var left: Int { all.filter { !$0.isDone }.count }
    /// Average progress, a finished one counting as 100, as on the website and iPhone.
    var progress: Int { all.isEmpty ? 0 : Int((Double(all.map(\.effectiveProgress).reduce(0, +)) / Double(all.count)).rounded()) }
    /// The day with the most still to do, when one clearly stands out.
    var fullest: String? {
        let counts = days.map { d in (d, byDay[d]!.filter { !$0.isDone }.count) }.sorted { $0.1 > $1.1 }
        return counts[0].1 >= 3 && counts[0].1 > counts[1].1 ? counts[0].0 : nil
    }

    /// What to save when a card is dropped. Unplanned takes the picked day away again.
    static func move(_ a: Assignment, to day: String?) -> Patch? {
        guard let day else { return a.scheduled_date == nil ? nil : ["scheduled_date": nil] }
        return a.plannedDate == day ? nil : ["scheduled_date": day]
    }

    /// A new progress value keeps the status in step (the website's lib/progress.js).
    static func progress(_ a: Assignment, _ value: Int) -> Patch? {
        guard value != a.effectiveProgress else { return nil }
        var p: Patch = ["progress": value]
        if value == 100 { p["status"] = "done" } else if value > 0, a.status != "in_progress" { p["status"] = "in_progress" } else if value == 0, a.isDone { p["status"] = "not_started" }
        return p
    }

    /// Marking it done keeps the amount you'd reached, so reopening brings it back. Not started is always 0%.
    static func status(_ a: Assignment, _ s: WorkStatus) -> Patch? {
        guard s != a.workStatus else { return nil }
        var p: Patch = ["status": s.rawValue]
        let saved = a.progress ?? 0
        if s == .notStarted ? saved > 0 : s == .inProgress && saved >= 100 { p["progress"] = 0 }
        return p
    }

    /// How it looks once `patch` is saved, checklist included (the website's applyLocally, and backend/app/progress.py).
    static func applied(_ patch: Patch, to a: Assignment) -> Assignment {
        var patch = patch
        let ticked = (patch.removeValue(forKey: "done_items") ?? nil) as? [String]
        var new = JSONPatch.apply(patch, to: a)
        guard let steps = a.subtasks, !steps.isEmpty else { return new }
        // Set by the checklist, never directly.
        new.progress = a.progress
        guard patch.keys.contains("status") else { return new }
        var next = steps
        for i in next.indices {
            if let ticked { next[i].done = ticked.contains(next[i].id) } else if new.isDone { next[i].done = true } else if new.workStatus == .notStarted { next[i].done = false }
        }
        // Reopened with every step ticked: the last one is left to do.
        if ticked == nil, new.workStatus == .inProgress, next.allSatisfy(\.done) { next[next.count - 1].done = false }
        new.subtasks = next; new.progress = Int((100 * Double(next.filter(\.done).count) / Double(next.count)).rounded())
        return new
    }

    /// What to save to put a change back, the checklist's exact ticks included.
    static func undo(_ patch: Patch, on before: Assignment) -> Patch {
        var p: Patch = [:]
        if patch.keys.contains("scheduled_date") { p.updateValue(before.scheduled_date, forKey: "scheduled_date") } // assigning a nil would drop the key
        if patch.keys.contains("status") || patch.keys.contains("progress") {
            p["status"] = before.status
            p["progress"] = before.progress ?? 0
            if let steps = before.subtasks, !steps.isEmpty { p["done_items"] = steps.filter(\.done).map(\.id) }
        }
        return p
    }
}

extension Day {
    /// How far a week is from this one: "This Week", "Next Week", "3 Weeks Ago".
    static func weekName(_ start: String, today: String = Day.today) -> String { away(between(weekStart(today), start) / 7, "Week", now: "This Week", next: "Next Week", last: "Last Week") }
    /// How far a day is from today: "Today", "Tomorrow", "In 4 Days".
    static func dayName(_ day: String, today: String = Day.today) -> String { away(between(today, day), "Day", now: "Today", next: "Tomorrow", last: "Yesterday") }
    private static func away(_ n: Int, _ unit: String, now: String, next: String, last: String) -> String {
        switch n { case 0: now; case 1: next; case -1: last; case 2...: "In \(n) \(unit)s"; default: "\(-n) \(unit)s Ago" }
    }
    /// A day inside a sentence: "due yesterday", "due Sat, Jan 9".
    static func inline(_ day: String) -> String {
        let p = pretty(day)
        return ["Today", "Tomorrow", "Yesterday"].contains(p) ? p.lowercased() : p
    }
}
