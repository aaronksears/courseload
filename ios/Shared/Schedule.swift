import Foundation

/// The class timetable: which class meets now, and the lecture number for a date.
/// Mirrors frontend/src/lib/lectures.js and recordings.js.
enum Schedule {
    private static let codes: [String: Int] = ["su": 1, "m": 2, "tu": 3, "t": 3, "w": 4, "th": 5, "r": 5, "f": 6, "sa": 7, "s": 7]

    /// "M,W,F" or "MWF" / "TTh" -> Calendar weekdays (Sunday = 1).
    static func weekdays(_ meetingDays: String?) -> Set<Int> {
        let raw = (meetingDays ?? "").lowercased()
        var parts: [String]
        if raw.contains(",") {
            parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        } else {
            parts = []
            var rest = Substring(raw)
            while !rest.isEmpty {
                if let two = ["su", "sa", "tu", "th"].first(where: { rest.hasPrefix($0) }) {
                    parts.append(two)
                    rest = rest.dropFirst(2)
                } else {
                    parts.append(String(rest.prefix(1)))
                    rest = rest.dropFirst()
                }
            }
        }
        return Set(parts.compactMap { codes[$0] })
    }

    static func minutes(_ hhmm: String?) -> Int? {
        let bits = (hhmm ?? "").split(separator: ":").compactMap { Int($0) }
        guard let h = bits.first else { return nil }
        return h * 60 + (bits.count > 1 ? bits[1] : 0)
    }

    /// The class meeting now, allowing 15 minutes either side.
    static func classMeeting(at date: Date, in classes: [ClassInfo]) -> ClassInfo? {
        let cal = Calendar.current
        let wd = cal.component(.weekday, from: date)
        let now = cal.component(.hour, from: date) * 60 + cal.component(.minute, from: date)
        return classes.first { c in
            guard c.archived != true, weekdays(c.meeting_days).contains(wd),
                  let s = minutes(c.start_time), let e = minutes(c.end_time) else { return false }
            return now >= s - 15 && now <= e + 15
        }
    }

    /// Today's remaining and current meetings, for the Record screen.
    static func today(_ classes: [ClassInfo], now: Date = Date()) -> [ClassInfo] {
        let wd = Calendar.current.component(.weekday, from: now)
        return classes
            .filter { $0.archived != true && weekdays($0.meeting_days).contains(wd) && minutes($0.start_time) != nil }
            .sorted { (minutes($0.start_time) ?? 0) < (minutes($1.start_time) ?? 0) }
    }

    static func lectureNumber(_ c: ClassInfo, terms: [TermInfo], date: Date) -> Int? {
        guard let term = terms.first(where: { $0.name == c.term }),
              let start = term.start_date.flatMap(ServerDate.day), let end = term.end_date.flatMap(ServerDate.day) else { return nil }
        let days = weekdays(c.meeting_days)
        guard !days.isEmpty else { return nil }
        let cal = Calendar.current
        let target = ServerDate.dayString(date)
        var n = 0
        var d = start
        while d <= end {
            let iso = ServerDate.dayString(d)
            let off = (term.days_off ?? []).contains { iso >= $0.start && iso <= ($0.end ?? $0.start) }
            if days.contains(cal.component(.weekday, from: d)) && !off {
                n += 1
                if iso == target { return n }
            }
            d = cal.date(byAdding: .day, value: 1, to: d)!
        }
        return nil
    }

    /// "Lecture 15", "Review session" or "Recording", like the web app.
    static func title(for c: ClassInfo?, kind: String, terms: [TermInfo], date: Date = Date()) -> String {
        if kind == "review" { return "Review session" }
        if kind != "lecture" { return "Recording" }
        if let c, let n = lectureNumber(c, terms: terms, date: date) { return "Lecture \(n)" }
        return "Lecture"
    }

    /// One class meeting on a given day.
    struct Meeting: Hashable {
        let klass: ClassInfo
        let start: Date
        let end: Date
    }

    /// Meetings from the one under way at `from` (with the 15-minute allowance),
    /// across the next `days` days, skipping terms' days off.
    static func upcoming(_ classes: [ClassInfo], terms: [TermInfo], from: Date = Date(), days: Int = 7) -> [Meeting] {
        let cal = Calendar.current
        var out: [Meeting] = []
        for offset in 0..<days {
            guard let day = cal.date(byAdding: .day, value: offset, to: cal.startOfDay(for: from)) else { continue }
            let wd = cal.component(.weekday, from: day)
            let iso = ServerDate.dayString(day)
            for c in classes where c.archived != true && weekdays(c.meeting_days).contains(wd) {
                guard let s = minutes(c.start_time), let e = minutes(c.end_time) else { continue }
                if let term = terms.first(where: { $0.name == c.term }) {
                    if let ts = term.start_date, iso < ts { continue }
                    if let te = term.end_date, iso > te { continue }
                    if (term.days_off ?? []).contains(where: { iso >= $0.start && iso <= ($0.end ?? $0.start) }) { continue }
                }
                let start = cal.date(byAdding: .minute, value: s, to: day)!
                let end = cal.date(byAdding: .minute, value: e, to: day)!
                if end.addingTimeInterval(15 * 60) < from { continue }
                out.append(Meeting(klass: c, start: start, end: end))
            }
        }
        return out.sorted { $0.start < $1.start }
    }

    static func timeRange(_ c: ClassInfo) -> String {
        func fmt(_ m: Int?) -> String {
            guard let m else { return "" }
            let d = Calendar.current.date(bySettingHour: m / 60, minute: m % 60, second: 0, of: Date())!
            return d.formatted(date: .omitted, time: .shortened)
        }
        return "\(fmt(minutes(c.start_time)))–\(fmt(minutes(c.end_time)))"
    }
}
