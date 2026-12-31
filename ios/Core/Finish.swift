import Foundation

/// What's worth celebrating when something gets finished: a test, a project or anything worth 50 points or more, or the
/// last thing left in a week of three or more. The same rules as the website (components/Celebrations.jsx).
struct Finish: Equatable {
    var title: String, line: String
    var week = false
    /// The classes it was for.
    var classes: [String]

    init?(_ a: Assignment, all: [Assignment], today: String) {
        let from = Day.weekStart(a.plannedDate), to = Day.add(6, to: from), mine = all.filter { $0.plannedDate >= from && $0.plannedDate <= to }
        if mine.count >= 3, mine.allSatisfy({ $0.isDone || $0.id == a.id }) {
            var seen = [a.class_id]; for m in mine where !seen.contains(m.class_id) { seen.append(m.class_id) }
            title = "Week cleared"; line = from == Day.weekStart(today) ? "All \(mine.count) for this week are done." : "All \(mine.count) for the week of \(Day.format(from, "MMMd")) are done."
            week = true; classes = seen; return
        }
        switch a.kind {
        case .exam: title = "Exam done"
        case .project: title = "Project finished"
        default: guard (a.points.flatMap { Double($0.trimmingCharacters(in: .whitespaces)) } ?? 0) >= 50 else { return nil }; title = "Big one, done"
        }
        line = a.title; classes = [a.class_id]
    }
}
