import Foundation

/// How the assignment list is ordered and grouped (lib/sort.js, with groups).
enum WorkSort: String, CaseIterable {
    case due, type, title, status, points
    var label: String { switch self { case .due: "Due Date"; case .type: "Type"; case .title: "Name"; case .status: "Status"; case .points: "Points" } }

    static func sorted(_ list: [Assignment], by: WorkSort, down: Bool) -> [Assignment] {
        func due(_ a: Assignment) -> (String, String, String, String) { (a.due_date, a.due_time ?? "", a.title, a.id) }
        let kinds = AssignmentKind.allCases, states = ["not_started", "in_progress", "done"]
        func rank(_ a: Assignment) -> Double {
            switch by {
            case .type: Double(kinds.firstIndex(of: a.kind) ?? 9)
            case .status: Double(states.firstIndex(of: a.status) ?? 0)
            case .points: Double((a.points ?? "").prefix { $0.isNumber || $0 == "." }) ?? 0
            default: 0
            }
        }
        let s = list.sorted { a, b in
            if by == .title { let c = a.title.localizedStandardCompare(b.title); if c != .orderedSame { return c == .orderedAscending } }
            let x = rank(a), y = rank(b)
            return x != y ? x < y : due(a) < due(b)
        }
        return down ? s.reversed() : s
    }

    /// By due date, the list falls into when things are due. Finished ones always come last.
    static func groups(_ list: [Assignment], by: WorkSort, down: Bool, today: String) -> [(name: String, work: [Assignment])] {
        let open = sorted(list.filter { !$0.isDone }, by: by, down: down), done = sorted(list.filter(\.isDone), by: by == .due ? .due : by, down: by == .due ? !down : down)
        var out: [(String, [Assignment])] = []
        if by == .due {
            let end = Day.add(6, to: Day.weekStart(today))
            let parts = [("Overdue", open.filter { $0.due_date < today }), ("This week", open.filter { $0.due_date >= today && $0.due_date <= end }), ("Next week", open.filter { $0.due_date > end && $0.due_date <= Day.add(7, to: end) }), ("Later", open.filter { $0.due_date > Day.add(7, to: end) })]
            out = down ? parts.reversed() : parts
        } else if by == .type { out = Dictionary(grouping: open, by: \.kind).map { ($0.key.label, $0.value) }.sorted { (AssignmentKind.allCases.firstIndex(of: $0.1[0].kind)! < AssignmentKind.allCases.firstIndex(of: $1.1[0].kind)!) != down } } else { out = [("To do", open)] }
        return (out + [("Done", done)]).filter { !$0.1.isEmpty }.map { (name: $0.0, work: $0.1) }
    }
}

/// How much is due, and when.
enum Workload {
    /// Unfinished work on each day it's due.
    static func days(_ list: [Assignment], from start: String, count: Int) -> [[Assignment]] {
        let by = Dictionary(grouping: list.filter { !$0.isDone }, by: \.due_date)
        return (0..<count).map { (by[Day.add($0, to: start)] ?? []).sorted { ($0.class_id, $0.title) < ($1.class_id, $1.title) } }
    }
    /// Tests and projects weigh more than a reading (lib/workload.js).
    static func weight(_ a: Assignment) -> Double { switch a.kind { case .exam, .project: 3; case .quiz: 1.5; case .reading: 0.75; default: 1 } }
    /// The Sunday of the fullest week still ahead, if one stands out.
    static func heaviest(_ list: [Assignment], today: String) -> String? {
        let ahead = Dictionary(grouping: list.filter { !$0.isDone && $0.due_date >= today }) { Day.weekStart($0.due_date) }.mapValues { $0.reduce(0) { $0 + weight($1) } }
        let order = ahead.sorted { ($0.value, $1.key) > ($1.value, $0.key) }
        guard order.count > 1, order[0].value > order[1].value else { return nil }
        return order[0].key
    }
    static func line(_ list: [Assignment], today: String) -> String {
        let left = list.filter { !$0.isDone }, late = left.filter { $0.due_date < today }.count
        guard !left.isEmpty else { return list.isEmpty ? "Nothing here yet." : "Everything is done." }
        var s = "\(left.count) left to do" + (late > 0 ? ", \(late) overdue." : ".")
        if let w = heaviest(list, today: today) { s += w == Day.weekStart(today) ? " This week is your heaviest." : " The week of \(Day.format(w, "MMMMd")) is your heaviest." }
        return s
    }
    /// The first day of the month this many away.
    static func month(_ first: String, _ n: Int) -> String {
        guard let d = Day.date(first), let m = Day.calendar.date(byAdding: .month, value: n, to: d) else { return first }
        return String(Day.string(m).prefix(7)) + "-01"
    }
}
