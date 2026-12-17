import Foundation

/// One row of the due-soon list, as the widget and the app show it.
struct DueItem: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var className: String
    var colorHex: String
    var due: Date
    var hasTime: Bool
    var type: String
    var progress: Int

    var overdue: Bool { due < Date() }
}

struct DueSnapshot: Codable {
    var items: [DueItem]
    var fetchedAt: Date
}

enum DueSoon {
    static let daysAhead = 7

    /// Assignments not done yet, due within `daysAhead` days (overdue ones from the last
    /// two weeks too), soonest first.
    static func items(assignments: [AssignmentInfo], classes: [ClassInfo], now: Date = Date()) -> [DueItem] {
        let byId = Dictionary(uniqueKeysWithValues: classes.map { ($0.id, $0) })
        let cal = Calendar.current
        let horizon = cal.date(byAdding: .day, value: daysAhead, to: cal.startOfDay(for: now))!
        let oldest = cal.date(byAdding: .day, value: -14, to: cal.startOfDay(for: now))!
        return assignments.compactMap { a -> DueItem? in
            guard a.status != "done", let day = ServerDate.day(a.due_date) else { return nil }
            if let c = byId[a.class_id], c.archived == true { return nil }
            var due = cal.date(bySettingHour: 23, minute: 59, second: 0, of: day)!
            var hasTime = false
            let bits = a.due_time.split(separator: ":").compactMap { Int($0) }
            if bits.count >= 2, let t = cal.date(bySettingHour: bits[0], minute: bits[1], second: 0, of: day) {
                due = t
                hasTime = true
            }
            guard due >= oldest, due < horizon else { return nil }
            let c = byId[a.class_id]
            return DueItem(id: a.id, title: a.title, className: c?.name ?? "", colorHex: c?.color ?? "#56633A",
                           due: due, hasTime: hasTime, type: a.type, progress: a.progress)
        }
        .sorted { $0.due < $1.due }
    }

    /// Fetch from the server and save a copy for offline use and the widget.
    static func refresh() async throws -> DueSnapshot {
        guard let api = APIClient.shared, SharedStore.signedIn else { throw APIError.notSignedIn }
        async let a = api.get("/assignments", as: [AssignmentInfo].self)
        async let c = api.get("/classes", as: [ClassInfo].self)
        let (assignments, classes) = try await (a, c)
        SharedStore.classes = classes
        let snap = DueSnapshot(items: items(assignments: assignments, classes: classes), fetchedAt: Date())
        SharedStore.dueSoon = snap
        return snap
    }

    /// "Today 11:59 PM", "Tomorrow", "Thu 2:00 PM", "Overdue · Mon"
    static func label(_ item: DueItem, now: Date = Date()) -> String {
        let cal = Calendar.current
        let time = item.hasTime ? " " + item.due.formatted(date: .omitted, time: .shortened) : ""
        if item.overdue {
            return "Overdue · " + (cal.isDateInToday(item.due) ? "today" + time : item.due.formatted(.dateTime.weekday(.abbreviated)))
        }
        if cal.isDateInToday(item.due) { return "Today" + time }
        if cal.isDateInTomorrow(item.due) { return "Tomorrow" + time }
        return item.due.formatted(.dateTime.weekday(.abbreviated)) + time
    }

    static func shortLabel(_ item: DueItem) -> String {
        let cal = Calendar.current
        if item.overdue { return "Late" }
        if cal.isDateInToday(item.due) { return item.hasTime ? item.due.formatted(date: .omitted, time: .shortened) : "Today" }
        if cal.isDateInTomorrow(item.due) { return "Tmrw" }
        return item.due.formatted(.dateTime.weekday(.abbreviated))
    }
}
