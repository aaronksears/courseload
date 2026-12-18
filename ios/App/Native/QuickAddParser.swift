import Foundation

// Quick add: turn "Bio lab report Thu 11:59" into an assignment.
// A line-for-line port of the web's frontend/src/lib/quickadd.js, so the same
// words mean the same thing on both; frontend/tests/quickadd.test.mjs holds the
// cases both are checked against. Everything runs on the phone.
// Foundation only, so it can be tested on its own.

struct QuickAddClass {
    var id: String
    var name: String
    var classNumber: String?
    var nicknames: String?
    var meetingDays: String?
}

struct QuickAddResult: Equatable {
    enum Part: Hashable { case `class`, date, time, type, points }
    var title: String
    var classId: String?
    var dueDate: String       // "yyyy-MM-dd", or "" when none was typed
    var dueTime: String       // "HH:mm"; nothing typed means 23:59
    var type: String
    var points: String
    var found: Set<Part>
}

enum QuickAddParser {
    private static let weekdays: [String: Int] = [
        "sun": 0, "sunday": 0,
        "mon": 1, "monday": 1,
        "tue": 2, "tues": 2, "tuesday": 2,
        "wed": 3, "weds": 3, "wednesday": 3,
        "thu": 4, "thur": 4, "thurs": 4, "thursday": 4,
        "fri": 5, "friday": 5,
        "sat": 6, "saturday": 6,
    ]
    private static let months: [String: Int] = [
        "jan": 0, "january": 0, "feb": 1, "february": 1, "mar": 2, "march": 2, "apr": 3, "april": 3, "may": 4,
        "jun": 5, "june": 5, "jul": 6, "july": 6, "aug": 7, "august": 7, "sep": 8, "sept": 8, "september": 8,
        "oct": 9, "october": 9, "nov": 10, "november": 10, "dec": 11, "december": 11,
    ]
    /// Words that set the type. They stay in the title.
    static let typeWords: [String: String] = [
        "exam": "exam", "midterm": "exam", "final": "exam", "finals": "exam", "test": "exam",
        "quiz": "quiz", "quizzes": "quiz",
        "reading": "reading", "read": "reading", "chapter": "reading", "ch": "reading", "chapters": "reading",
        "project": "project", "essay": "project", "paper": "project", "presentation": "project",
        "study": "study", "review": "study",
    ]
    /// Little words that only connect a date or time ("due Thu", "by 5pm").
    private static let filler: Set<String> = ["due", "on", "by", "at", "@", "before"]
    /// Class meeting days as the class form stores them ("M,W,F") or typed ("MWF", "TTh").
    private static let dayCodes: [String: Int] = ["su": 0, "m": 1, "tu": 2, "t": 2, "w": 3, "th": 4, "r": 4, "f": 5, "sa": 6, "s": 6]

    private static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    // MARK: small helpers

    private static func isWord(_ ch: Character) -> Bool { ch.isASCII && (ch.isLetter || ch.isNumber || ch == "_") }

    /// Lowercase, without punctuation at either end (the web's `clean`).
    static func clean(_ w: String) -> String {
        var s = Substring(w.lowercased())
        while let f = s.first, !(isWord(f) || f == "@" || f == "/" || f == ":") { s.removeFirst() }
        while let l = s.last, !(isWord(l) || l == "/" || l == ":") { s.removeLast() }
        return String(s)
    }

    /// The groups of a whole-string match (nil for a group that didn't take part), or nil.
    private static func match(_ pattern: String, _ s: String) -> [String?]? {
        guard let re = try? NSRegularExpression(pattern: pattern),
              let m = re.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) else { return nil }
        return (0..<m.numberOfRanges).map { i in Range(m.range(at: i), in: s).map { String(s[$0]) } }
    }
    private static func test(_ pattern: String, _ s: String) -> Bool { match(pattern, s) != nil }

    private static func iso(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = cal
        f.timeZone = cal.timeZone
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
    }
    private static func pad(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
    private static func addDays(_ d: Date, _ n: Int) -> Date { cal.date(byAdding: .day, value: n, to: d) ?? d }
    /// Sunday is 0, like JavaScript's getDay.
    private static func dow(_ d: Date) -> Int { cal.component(.weekday, from: d) - 1 }

    /// A real calendar day (month counted from 0), or nil for one like Feb 30.
    private static func make(_ year: Int, _ month: Int, _ day: Int) -> Date? {
        guard (0...11).contains(month), day >= 1,
              let d = cal.date(from: DateComponents(year: year, month: month + 1, day: day)),
              cal.component(.month, from: d) == month + 1 else { return nil }
        return d
    }

    private static func nextWeekday(_ today: Date, _ weekday: Int, weeksAhead: Int = 0) -> Date {
        var diff = (weekday - dow(today) + 7) % 7
        if diff == 0 { diff = 7 } // "Thu" on a Thursday means next Thursday
        return addDays(today, diff + 7 * weeksAhead)
    }

    /// A month and day with no year: this year, or next year if it already passed.
    private static func upcoming(_ today: Date, _ month: Int, _ day: Int) -> Date? {
        let year = cal.component(.year, from: today)
        guard let d = make(year, month, day) else { return nil }
        return d < today ? make(year + 1, month, day) : d
    }

    static func meetingDays(_ raw: String?) -> [Int] {
        let raw = (raw ?? "").lowercased()
        let parts: [String]
        if raw.contains(",") {
            parts = raw.split(separator: ",", omittingEmptySubsequences: false).map(String.init)
        } else {
            let re = try! NSRegularExpression(pattern: "su|sa|tu|th|m|t|w|r|f|s")
            parts = re.matches(in: raw, range: NSRange(raw.startIndex..., in: raw)).compactMap { Range($0.range, in: raw).map { String(raw[$0]) } }
        }
        var out: [Int] = []
        for p in parts {
            if let d = dayCodes[p.trimmingCharacters(in: .whitespaces)], !out.contains(d) { out.append(d) }
        }
        return out
    }

    private static func nextClassDay(_ today: Date, _ klass: QuickAddClass) -> Date? {
        let days = meetingDays(klass.meetingDays)
        guard !days.isEmpty else { return nil }
        for i in 1...7 {
            let d = addDays(today, i)
            if days.contains(dow(d)) { return d }
        }
        return nil
    }

    /// Hour and minute with an optional am/pm; without one, 1–7 (and 11:59) are read as pm.
    private static func toTime(_ hs: String?, _ ms: String?, _ mer: String?) -> String? {
        guard var h = Int(hs ?? "") else { return nil }
        let m = Int(ms ?? "0") ?? 0
        if h > 23 || m > 59 { return nil }
        if let mer, !mer.isEmpty {
            if h > 12 || h == 0 { return nil }
            if mer.hasPrefix("p") && h < 12 { h += 12 }
            if mer.hasPrefix("a") && h == 12 { h = 0 }
        } else if (1...7).contains(h) {
            h += 12
        } else if h == 11 && m == 59 {
            h = 23
        }
        return "\(pad(h)):\(pad(m))"
    }

    // MARK: reading dates and times

    private enum DateRead { case date(Date), nextClass }

    private static func readDate(_ t: [String], _ i: Int, _ today: Date) -> (DateRead, Int)? {
        let w = t[i]
        let next = i + 1 < t.count ? t[i + 1] : nil
        if ["today", "tonight", "tn"].contains(w) { return (.date(today), 1) }
        if ["tomorrow", "tmrw", "tmr", "tomorow"].contains(w) { return (.date(addDays(today, 1)), 1) }
        if let wd = weekdays[w] { return (.date(nextWeekday(today, wd)), 1) }
        if w == "next", let next, let wd = weekdays[next] { return (.date(nextWeekday(today, wd, weeksAhead: 1)), 2) }
        if w == "next", next == "class" || next == "lecture" { return (.nextClass, 2) }
        if w == "next", next == "week" { return (.date(addDays(today, 7)), 2) }
        if w == "in", let next {
            let n = next == "a" || next == "one" ? 1 : (Int(next) ?? 0)
            let unit = i + 2 < t.count ? t[i + 2] : ""
            if n > 0 && n < 400 && test("^days?$", unit) { return (.date(addDays(today, n)), 3) }
            if n > 0 && n < 60 && test("^weeks?$", unit) { return (.date(addDays(today, 7 * n)), 3) }
        }
        // 12/18, 12-18, 12/18/26, 12/18/2026
        if let m = match("^(\\d{1,2})[/-](\\d{1,2})(?:[/-](\\d{2}|\\d{4}))?$", w) {
            let month = Int(m[1]!)! - 1, day = Int(m[2]!)!
            if let y = m[3] {
                let year = y.count == 2 ? 2000 + Int(y)! : Int(y)!
                return make(year, month, day).map { (.date($0), 1) }
            }
            return upcoming(today, month, day).map { (.date($0), 1) }
        }
        // Dec 18, December 18th
        if let mon = months[w], let next, let m = match("^(\\d{1,2})(st|nd|rd|th)?$", next) {
            return upcoming(today, mon, Int(m[1]!)!).map { (.date($0), 2) }
        }
        // 18 Dec, 18th of December
        if let m = match("^(\\d{1,2})(st|nd|rd|th)?$", w) {
            let off = next == "of" ? 1 : 0
            if i + 1 + off < t.count, let mon = months[t[i + 1 + off]] {
                return upcoming(today, mon, Int(m[1]!)!).map { (.date($0), 2 + off) }
            }
        }
        return nil
    }

    private static func readTime(_ t: [String], _ i: Int, prev: String?) -> (String, Int)? {
        let w = t[i]
        let next = i + 1 < t.count ? t[i + 1] : ""
        if w == "noon" { return ("12:00", 1) }
        if w == "midnight" || w == "eod" { return ("23:59", 1) }
        if let m = match("^(\\d{1,2}):(\\d{2})(am|pm|a|p)?$", w) {
            if m[3] == nil && test("^(am|pm|a\\.?m\\.?|p\\.?m\\.?)$", next) {
                return toTime(m[1], m[2], String(next.prefix(1))).map { ($0, 2) }
            }
            return toTime(m[1], m[2], m[3]).map { ($0, 1) }
        }
        if let m = match("^(\\d{1,2})(am|pm|a|p)$", w) {
            return toTime(m[1], "0", m[2]).map { ($0, 1) }
        }
        let bare = match("^(\\d{1,2})$", w)
        if let m = bare, test("^(am|pm)$", next) {
            return toTime(m[1], "0", next).map { ($0, 2) }
        }
        // "at 5" / "by 9": a bare hour after one of those words
        if let m = bare, prev == "at" || prev == "by" || prev == "@" {
            return toTime(m[1], "0", nil).map { ($0, 1) }
        }
        if let m = match("^@(\\d{1,2})(?::(\\d{2}))?(am|pm|a|p)?$", w) {
            return toTime(m[1], m[2], m[3]).map { ($0, 1) }
        }
        return nil
    }

    // MARK: classes

    /// Names a class answers to, strongest first: (alias, strength).
    private static func aliases(_ c: QuickAddClass) -> [(String, Int)] {
        var out: [(String, Int)] = []
        func add(_ a: String?, _ s: Int) {
            var a = (a ?? "").lowercased()
            a = a.map { isWord($0) || $0.isWhitespace ? String($0) : " " }.joined()
            a = a.split(whereSeparator: { $0.isWhitespace }).joined(separator: " ")
            if !a.isEmpty { out.append((a, s)) }
        }
        (c.nicknames ?? "").split(separator: ",", omittingEmptySubsequences: false).forEach { add(String($0), 5) }
        add(c.name, 4)
        if let n = c.classNumber, !n.isEmpty {
            add(n, 4)
            add(n.filter { !$0.isWhitespace }, 4) // "bio100"
        }
        let words = nameWords(c.name)
        if words.count > 1 {
            let stop: Set<String> = ["of", "and", "the", "to", "in", "for", "a"]
            add(words.filter { !stop.contains($0) }.compactMap { $0.first.map(String.init) }.joined(), 2)
        }
        // The department code of a class number, e.g. "bio" from "BIO 100"
        if let m = match("^([a-zA-Z]+)\\s*\\d", c.classNumber ?? ""), let dept = m[1] { add(dept, 3) }
        return out
    }

    private static func nameWords(_ name: String) -> [String] {
        name.lowercased().split(whereSeparator: { !($0.isASCII && ($0.isLetter || $0.isNumber)) }).map(String.init)
    }

    private static func prefixStrength(_ span: [String], _ name: String) -> Int {
        if span.contains(where: { $0.count < 3 || typeWords[$0] != nil || weekdays[$0] != nil }) { return 0 }
        let words = nameWords(name)
        guard span.count <= words.count else { return 0 }
        for start in 0...(words.count - span.count) {
            if span.indices.allSatisfy({ words[start + $0].hasPrefix(span[$0]) }) {
                if span.count > 1 { return 3 }
                return words[start] == span[0] ? 2 : 1
            }
        }
        return 0
    }

    private static func matchClass(_ t: [String], _ used: [Bool], _ classes: [QuickAddClass]) -> (id: String, i: Int, len: Int)? {
        var best: (id: String, i: Int, len: Int, score: Int)?
        for i in t.indices where !used[i] {
            for len in stride(from: min(4, t.count - i), through: 1, by: -1) {
                if (i..<(i + len)).contains(where: { used[$0] }) { continue }
                let slice = Array(t[i..<(i + len)])
                let span = slice.joined(separator: " ")
                var hits: [(String, Int)] = []
                for c in classes {
                    var strength = 0
                    for (alias, s) in aliases(c) where alias == span { strength = max(strength, s) }
                    // Words of the class name, whole or started: "chem" for "Organic Chemistry".
                    if strength == 0 { strength = prefixStrength(slice, c.name) }
                    if strength > 0 { hits.append((c.id, strength)) }
                }
                guard let top = hits.map(\.1).max() else { continue }
                let winners = hits.filter { $0.1 == top }
                if winners.count != 1 { continue } // more than one class fits: let the user pick
                let score = top * 10 + len
                if best == nil || score > best!.score { best = (winners[0].0, i, len, score) }
            }
        }
        return best.map { ($0.id, $0.i, $0.len) }
    }

    // MARK: parse

    static func parse(_ text: String, classes: [QuickAddClass], today todayDate: Date = Date()) -> QuickAddResult {
        let today = cal.startOfDay(for: todayDate)
        let raw = text.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let tokens = raw.map(clean)
        var used = raw.map { _ in false }
        var found = Set<QuickAddResult.Part>()
        var date: Date?
        var nextClass = false
        var time: String?
        var points = ""

        var i = 0
        while i < tokens.count {
            defer { i += 1 }
            if used[i] { continue }
            if date == nil && !nextClass, let (d, len) = readDate(tokens, i, today) {
                switch d {
                case .date(let day): date = day
                case .nextClass: nextClass = true
                }
                for k in 0..<len { used[i + k] = true }
                if i > 0 && filler.contains(tokens[i - 1]) { used[i - 1] = true }
                continue
            }
            if time == nil, let (t, len) = readTime(tokens, i, prev: i > 0 ? tokens[i - 1] : nil) {
                time = t
                for k in 0..<len { used[i + k] = true }
                if i > 0 && filler.contains(tokens[i - 1]) { used[i - 1] = true }
                continue
            }
            if points.isEmpty {
                if let m = match("^(\\d+(?:\\.\\d+)?)(pts?|points?)$", tokens[i]) {
                    points = m[1]!
                    used[i] = true
                    continue
                }
                if test("^\\d+(?:\\.\\d+)?$", tokens[i]), i + 1 < tokens.count, test("^(pts?|points?)$", tokens[i + 1]) {
                    points = tokens[i]
                    used[i] = true
                    used[i + 1] = true
                    continue
                }
            }
        }

        let cm = matchClass(tokens, used, classes)
        var classId: String?
        if let cm {
            classId = cm.id
            for k in 0..<cm.len { used[cm.i + k] = true }
            found.insert(.class)
        }
        if nextClass {
            if let klass = classes.first(where: { $0.id == classId }), let d = nextClassDay(today, klass) {
                date = d
            } else {
                // No schedule to go on: "next class" stays in the title so nothing is lost.
                for (k, t) in tokens.enumerated() where used[k] && ["next", "class", "lecture"].contains(t) {
                    if let cm, k >= cm.i && k < cm.i + cm.len { continue }
                    used[k] = false
                }
            }
        }

        var type = "homework"
        if let t = tokens.first(where: { typeWords[$0] != nil }) {
            type = typeWords[t]!
            found.insert(.type)
        }

        // The title is whatever is left, without dangling connector words.
        var words = raw.indices.filter { !used[$0] }.map { raw[$0] }
        func dangling(_ w: String) -> Bool {
            let c = clean(w)
            return filler.contains(c) || ["for", "in", "-", "–"].contains(c.isEmpty ? w : c)
        }
        while let l = words.last, dangling(l) { words.removeLast() }
        while let f = words.first, dangling(f) { words.removeFirst() }
        words = words.filter { clean($0) != "-" && $0 != "-" }
        var title = words.joined(separator: " ")
        if let re = try? NSRegularExpression(pattern: "\\s+([,.;:!?])") {
            title = re.stringByReplacingMatches(in: title, range: NSRange(title.startIndex..., in: title), withTemplate: "$1")
        }
        title = title.trimmingCharacters(in: .whitespaces)
        if let f = title.first { title = f.uppercased() + title.dropFirst() }

        if date != nil { found.insert(.date) }
        if time != nil { found.insert(.time) }
        if !points.isEmpty { found.insert(.points) }

        return QuickAddResult(title: title, classId: classId, dueDate: date.map(iso) ?? "",
                              dueTime: time ?? "23:59", type: type, points: points, found: found)
    }
}

// MARK: repeats

/// Mirrors backend/app/recurrence.py (and the web's lib/recurrence.js), so the form
/// can say how many a series will make before saving. Weekdays are 0 = Monday … 6 = Sunday.
enum Recurrence {
    static let maxOccurrences = 150
    enum Freq: String, CaseIterable, Identifiable {
        case none, daily, weekly, biweekly, monthly
        var id: String { rawValue }
        var label: String {
            switch self {
            case .none: "Once"
            case .daily: "Daily"
            case .weekly: "Weekly"
            case .biweekly: "Every 2 weeks"
            case .monthly: "Monthly"
            }
        }
        var isWeekly: Bool { self == .weekly || self == .biweekly }
    }
    static let weekdayLetters = ["M", "Tu", "W", "Th", "F", "Sa", "Su"]

    private static var cal: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        return c
    }

    /// Monday is 0, like Python.
    static func pyWeekday(_ d: Date) -> Int { (cal.component(.weekday, from: d) + 5) % 7 }

    static func dates(from start: Date, _ freq: Freq, until: Date, weekdays: [Int] = []) -> [Date] {
        let start = cal.startOfDay(for: start), until = cal.startOfDay(for: until)
        if until < start { return [start] }
        var out: [Date] = []
        func add(_ n: Int, _ d: Date) -> Date { cal.date(byAdding: .day, value: n, to: d)! }
        switch freq {
        case .none:
            return [start]
        case .daily:
            var d = start
            while d <= until && out.count < maxOccurrences { out.append(d); d = add(1, d) }
        case .monthly:
            let day = cal.component(.day, from: start)
            let first = cal.date(from: cal.dateComponents([.year, .month], from: start))!
            var i = 0
            while out.count < maxOccurrences {
                let m = cal.date(byAdding: .month, value: i, to: first)!
                let days = cal.range(of: .day, in: .month, for: m)!.count
                let d = cal.date(byAdding: .day, value: min(day, days) - 1, to: m)!
                if d > until { break }
                out.append(d)
                i += 1
            }
        case .weekly, .biweekly:
            let days = Set(weekdays.isEmpty ? [pyWeekday(start)] : weekdays)
            let step = freq == .biweekly ? 2 : 1
            let week0 = add(-pyWeekday(start), start)
            var d = start
            while d <= until && out.count < maxOccurrences {
                let weekIndex = (cal.dateComponents([.day], from: week0, to: d).day ?? 0) / 7
                if days.contains(pyWeekday(d)) && weekIndex % step == 0 { out.append(d) }
                d = add(1, d)
            }
        }
        return out.isEmpty ? [start] : out
    }
}
