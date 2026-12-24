import Foundation

/// A calendar event on one day, as the Today widget keeps it.
struct TodayEvent: Codable, Hashable, Identifiable {
    var key: String
    var title: String
    var place: String
    var color: String
    var all_day: Bool
    var start: String
    var end: String
    var id: String { key }

    var from: Int { all_day ? 0 : Schedule.minutes(start) ?? 0 }
    /// An event with no length stays up for 15 minutes.
    var until: Int { all_day ? 1440 : max(Schedule.minutes(end) ?? 0, from + 15) }

    /// "All day", "11:05 AM", or "Until 11:50 AM" once it has started.
    func label(at minute: Int) -> String {
        if all_day { return "All day" }
        return minute >= from ? "Until \(Today.clock(until))" : Today.clock(from)
    }
    /// "11:05 AM to 11:50 AM"
    var range: String {
        if all_day { return "All day" }
        return start == end ? Today.clock(from) : "\(Today.clock(from)) to \(Today.clock(until))"
    }
}

/// An assignment that isn't done, with the days that decide whether it's today's.
struct TodayWork: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var className: String
    var color: String
    var due: String
    var time: String
    /// The day it's planned for: the same rule as Week and Day.
    var planned: String

    func isLate(on day: String, minute: Int) -> Bool {
        due < day || (due == day && (Schedule.minutes(time).map { minute > $0 } ?? false))
    }
    /// "Due 5:00 PM", "Late, due Mon" or, when it's only planned for today, "Due Fri".
    func label(on day: String, minute: Int) -> String {
        let clock = Schedule.minutes(time).map(Today.clock)
        if isLate(on: day, minute: minute) { return due == day ? "Late, due \(clock ?? "today")" : "Late, due \(Today.weekday(due))" }
        return due == day ? "Due \(clock ?? "today")" : "Due \(Today.weekday(due))"
    }
}

struct TodayTodo: Codable, Hashable, Identifiable {
    var id: String
    var title: String
    var date: String?
    var status: String
    /// Set when it's checked off on the widget: it stays a minute, checked, so a tap by mistake can be undone.
    var doneAt: Date?
    /// What it was before, for the undo.
    var was: String?

    var isDone: Bool { status == "done" }
    func shows(at now: Date) -> Bool { !isDone || doneAt.map { now < $0.addingTimeInterval(Today.undoSeconds) } == true }
}

/// What the widget fetched, with a few days of events so it's still right offline after midnight.
struct TodaySnapshot: Codable {
    var events: [String: [TodayEvent]]
    var work: [TodayWork]
    var todos: [TodayTodo]
    var fetchedAt: Date
}

/// What's left of one day at one moment.
struct TodayPlan {
    var day: String
    var minute: Int
    var events: [TodayEvent] = []
    var work: [TodayWork] = []
    var todos: [TodayTodo] = []
    var count: Int { events.count + work.count + todos.count }
    /// Things to do: everything but the calendar.
    var left: Int { work.count + todos.filter { !$0.isDone }.count }
}

enum Today {
    static let daysAhead = 3
    static let undoSeconds: TimeInterval = 60

    /// Events that haven't ended, work that's late, due today or planned for today, and
    /// to-dos for today or earlier. A to-do with no day isn't today's, the same as in Day.
    static func plan(_ snap: TodaySnapshot?, at now: Date) -> TodayPlan {
        let day = ServerDate.dayString(now)
        let bits = Calendar.current.dateComponents([.hour, .minute], from: now)
        let minute = (bits.hour ?? 0) * 60 + (bits.minute ?? 0)
        var plan = TodayPlan(day: day, minute: minute)
        guard let snap else { return plan }
        let oldest = Calendar.current.date(byAdding: .day, value: -14, to: now).map(ServerDate.dayString) ?? ""
        // What's happening or next comes first; all-day events follow, since they can wait.
        plan.events = (snap.events[day] ?? []).filter { minute < $0.until }
            .sorted { ($0.all_day ? 1 : 0, $0.from, $0.title) < ($1.all_day ? 1 : 0, $1.from, $1.title) }
        // What's still current comes first and what has passed comes last (newest first), so a
        // small widget shows what matters now. Unfinished work stays listed: it's still to do.
        let work = snap.work.filter { ($0.due <= day && $0.due >= oldest) || $0.planned == day }
        func time(_ w: TodayWork) -> String { w.due + " " + (w.time.isEmpty ? "99" : w.time) }
        let late = work.filter { $0.isLate(on: day, minute: minute) }, current = work.filter { !$0.isLate(on: day, minute: minute) }
        plan.work = current.sorted { (time($0), $0.title) < (time($1), $1.title) }
            + late.sorted { (time($1), $0.title) < (time($0), $1.title) }
        let dated = snap.todos.enumerated().filter { $0.element.shows(at: now) && ($0.element.date ?? "9999") <= day }
        plan.todos = dated.sorted { a, b in
            a.element.date == b.element.date ? a.offset < b.offset : (a.element.date ?? "") > (b.element.date ?? "")
        }.map(\.element)
        return plan
    }

    /// Shares `rows` between the lists in turn, so one long list can't push out the others.
    static func share(_ rows: Int, between counts: [Int]) -> [Int] {
        var out = counts.map { _ in 0 }, left = rows
        while left > 0, zip(out, counts).contains(where: { $0 < $1 }) {
            for i in counts.indices where left > 0 && out[i] < counts[i] {
                out[i] += 1
                left -= 1
            }
        }
        return out
    }

    /// When the widget should redraw without fetching: as events start and end, as work
    /// passes its time, and at midnight.
    static func changes(_ snap: TodaySnapshot?, from now: Date) -> [Date] {
        let cal = Calendar.current
        let start = cal.startOfDay(for: now)
        let plan = plan(snap, at: now)
        var minutes = Set(plan.events.filter { !$0.all_day }.flatMap { [$0.from, $0.until] })
        for w in plan.work where w.due == plan.day { if let m = Schedule.minutes(w.time) { minutes.insert(m + 1) } }
        var out = minutes.filter { $0 < 1440 }.compactMap { cal.date(bySettingHour: $0 / 60, minute: $0 % 60, second: 0, of: start) }
        out += (snap?.todos ?? []).compactMap { $0.doneAt?.addingTimeInterval(undoSeconds) }
        if let midnight = cal.date(byAdding: .day, value: 1, to: start) { out.append(midnight) }
        return [now] + out.filter { $0 > now }.sorted()
    }

    // MARK: fetching

    private struct Work: Decodable {
        var id: String, class_id: String, title: String, status: String, due_date: String
        var due_time: String?, preferred_date: String?, scheduled_date: String?
    }
    private struct Days: Decodable {
        struct Day: Decodable { var date: String; var events: [TodayEvent] }
        var days: [Day]
    }

    /// Fetch from the server and save a copy, for when there's no connection.
    static func refresh(now: Date = Date()) async throws -> TodaySnapshot {
        guard let api = APIClient.shared, SharedStore.signedIn else { throw APIError.notSignedIn }
        let before = SharedStore.today
        let last = Calendar.current.date(byAdding: .day, value: daysAhead, to: now) ?? now
        async let a = api.get("/assignments", as: [Work].self)
        async let c = api.get("/classes", as: [ClassInfo].self)
        // If only one of these fails (say, a server from before to-dos), the rest still shows.
        async let t = try? api.get("/todos", as: [TodayTodo].self)
        async let s = try? api.get("/schedule", query: ["view": "week", "start": ServerDate.dayString(now),
                                                        "end": ServerDate.dayString(last)], as: Days.self)
        let (assignments, classes, todos, days) = try await (a, c, t, s)
        let byId = Dictionary(classes.map { ($0.id, $0) }, uniquingKeysWith: { x, _ in x })
        let work = assignments.compactMap { a -> TodayWork? in
            guard a.status != "done", let c = byId[a.class_id], c.archived != true else { return nil }
            return TodayWork(id: a.id, title: a.title, className: c.name, color: c.color ?? "#56633A", due: a.due_date,
                             time: a.due_time ?? "", planned: a.scheduled_date ?? a.preferred_date ?? a.due_date)
        }
        let events = days.map { Dictionary($0.days.map { ($0.date, $0.events) }, uniquingKeysWith: { x, _ in x }) }
        let snap = TodaySnapshot(events: events ?? before?.events ?? [:], work: work,
                                 todos: keepUndo(todos ?? before?.todos ?? [], from: SharedStore.today?.todos ?? [], now: now), fetchedAt: now)
        // Signed out, or into another account, while this was loading: don't keep it.
        guard SharedStore.token == api.token, SharedStore.serverURL == api.base else { throw APIError.notSignedIn }
        SharedStore.today = snap
        return snap
    }

    /// Drops finished to-dos, except one just checked off here that can still be undone.
    static func keepUndo(_ list: [TodayTodo], from saved: [TodayTodo], now: Date) -> [TodayTodo] {
        list.compactMap { t in
            guard t.isDone else { return TodayTodo(id: t.id, title: t.title, date: t.date, status: t.status) }
            return saved.first { $0.id == t.id && $0.isDone && $0.shows(at: now) }
        }
    }

    /// The to-do after a tap on its circle: done, or back to what it was.
    static func tapped(_ t: TodayTodo, now: Date) -> TodayTodo {
        var t = t
        if t.isDone {
            t.status = t.was ?? "not_started"
            t.doneAt = nil
            t.was = nil
        } else {
            t.was = t.status
            t.status = "done"
            t.doneAt = now
        }
        return t
    }

    /// Checks a to-do off, or undoes it. The server is told first, so the widget never shows
    /// a check that didn't save.
    static func tap(todo id: String) async throws {
        guard let api = APIClient.shared, let old = SharedStore.today?.todos.first(where: { $0.id == id }) else { return }
        let new = tapped(old, now: Date())
        try await api.ok("PUT", "/todos/\(id)", json: ["status": new.status])
        guard SharedStore.token == api.token, var snap = SharedStore.today,
              let i = snap.todos.firstIndex(where: { $0.id == id }) else { return }
        snap.todos[i] = new
        SharedStore.today = snap
    }

    // MARK: words

    /// "11:05 AM", the way the phone writes times.
    static func clock(_ minute: Int) -> String {
        let m = minute % 1440
        let d = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date()) ?? Date()
        return d.formatted(date: .omitted, time: .shortened)
    }

    static func weekday(_ day: String) -> String {
        guard let d = ServerDate.day(day) else { return day }
        // A weekday alone is only clear for the days around today.
        let away = abs(Calendar.current.dateComponents([.day], from: Calendar.current.startOfDay(for: Date()), to: d).day ?? 0)
        return away < 7 ? d.formatted(.dateTime.weekday(.abbreviated)) : d.formatted(.dateTime.month(.abbreviated).day())
    }
}
