import Foundation

// Where a semester is right now. The screens are in App/Native/Terms.swift.

enum TermPhase { case nodates, before, classes, dayoff, between, finals, after }

struct TermStatus {
    var phase: TermPhase
    var week = 0, weeks = 0
    var startsIn = 0, classesEndIn = 0, finalsIn: Int?, endsIn = 0
    var nextOff: (day: DayOff, inDays: Int)?
    var todayOff: DayOff?
    /// Fractions along the bar from the first day to the last.
    var progress: Double = 0
    var segments: [(kind: String, label: String, from: Double, to: Double)] = []
}

extension TermInfo {
    var hasDates: Bool { start_date != nil && end_date != nil }

    /// The last day anything happens: finals if set, else the last day of class.
    var lastDay: String? {
        if let f = finals_end, f > (end_date ?? "") { return f }
        return end_date
    }

    func dayOff(on day: String) -> DayOff? {
        (days_off ?? []).first { day >= $0.start && day <= ($0.end ?? $0.start) }
    }

    /// Weeks run Sunday to Saturday, so a term starting on a Wednesday is in week 2 that Sunday.
    func week(of day: String) -> Int {
        guard let s = start_date else { return 0 }
        return Day.between(Day.weekStart(s), day) / 7 + 1
    }

    func status(today: String = Day.today) -> TermStatus {
        guard let start = start_date, let end = end_date, let last = lastDay else { return TermStatus(phase: .nodates) }
        let span = Double(max(1, Day.between(start, last) + 1))
        func frac(_ d: String) -> Double { min(1, max(0, Double(Day.between(start, d)) / span)) }
        var s = TermStatus(phase: .classes)
        s.weeks = week(of: end)
        s.startsIn = Day.between(today, start)
        s.classesEndIn = Day.between(today, end)
        s.finalsIn = finals_start.map { Day.between(today, $0) }
        s.endsIn = Day.between(today, last)
        if let d = (days_off ?? []).filter({ ($0.end ?? $0.start) >= today }).sorted(by: { $0.start < $1.start }).first {
            s.nextOff = (d, max(0, Day.between(today, d.start)))
        }
        s.progress = today < start ? 0 : today > last ? 1 : (Double(Day.between(start, today)) + 0.5) / span
        s.segments = (days_off ?? []).filter { $0.start <= last && ($0.end ?? $0.start) >= start }.map {
            ("off", $0.label ?? "", frac($0.start), frac(Day.add(1, to: $0.end ?? $0.start)))
        }
        if let f = finals_start { s.segments.append(("finals", "Finals", frac(f), 1)) }
        if today < start { s.phase = .before; return s }
        if today > last { s.phase = .after; return s }
        if let fs = finals_start, let fe = finals_end, today >= fs, today <= fe { s.phase = .finals; return s }
        if today > end { s.phase = .between; return s }
        s.todayOff = dayOff(on: today)
        s.phase = s.todayOff != nil ? .dayoff : .classes
        s.week = week(of: today)
        return s
    }
}

enum TermPick {
    /// Which term the dashboard shows: the semester picker's, else the term in
    /// session, the next to start, the newest undated one with classes, then the
    /// latest to end. Terms whose classes are all archived are skipped.
    static func pick(_ terms: [TermInfo], today: String = Day.today, filter: String) -> TermInfo? {
        if filter.hasPrefix("term:") {
            let name = String(filter.dropFirst(5))
            return terms.first { $0.name == name }
        }
        let live = terms.filter { $0.archived != true }
        let dated = live.filter(\.hasDates)
        let now = dated.filter { $0.start_date! <= today && today <= $0.lastDay! }
        if let t = now.max(by: { $0.start_date! < $1.start_date! }) { return t }
        if let t = dated.filter({ $0.start_date! > today }).min(by: { $0.start_date! < $1.start_date! }) { return t }
        if let t = live.filter({ !$0.hasDates && ($0.classes ?? 0) > 0 }).max(by: { termSortKey($0.name) < termSortKey($1.name) }) { return t }
        if let t = dated.max(by: { $0.lastDay! < $1.lastDay! }) { return t }
        return live.first
    }
}

/// "today", "tomorrow", "in 5 days", "in 3 weeks".
func inDays(_ n: Int) -> String {
    switch n {
    case 0: return "today"
    case 1: return "tomorrow"
    case -1: return "yesterday"
    case ..<0: return "\(-n) days ago"
    case ..<21: return "in \(n) days"
    default: return "in \(Int((Double(n) / 7).rounded())) weeks"
    }
}

/// Newest semester first: "Fall 2027" > "Summer 2027" > ...; anything else last (lib/termStatus.js).
func termSortKey(_ term: String?) -> Int {
    let order = ["winter": 0, "spring": 1, "summer": 2, "fall": 3]
    guard let term, let m = term.range(of: #"(?i)(winter|spring|summer|fall)\D*(\d{4})"#, options: .regularExpression) else { return -1 }
    let s = String(term[m]).lowercased()
    guard let season = order.first(where: { s.hasPrefix($0.key) }), let year = Int(s.filter(\.isNumber).suffix(4)) else { return -1 }
    return year * 10 + season.value
}
