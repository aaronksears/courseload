import Foundation

struct ClassInfo: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var meeting_days: String?
    var start_time: String?
    var end_time: String?
    var term: String?
    var color: String?
    var archived: Bool?
    var room: String?
    var location: String?
    // The rest of the class, for the class page and its edit form.
    var class_number: String?
    var section: String?
    var professor: String?
    var credits: String?
    var notes: String?
    var site_url: String?
    var nicknames: String?
    /// A name from ClassIcon's list. Empty picks one from the class's name.
    var icon: String?
    /// A color for the icon alone. Empty uses the class's color.
    var icon_color: String?
    var summary_instructions: String?
}

struct DayOff: Codable, Hashable {
    var start: String
    var end: String?
    var label: String?
}

struct TermInfo: Codable, Hashable {
    var name: String
    var start_date: String?
    var end_date: String?
    var days_off: [DayOff]?
    var finals_start: String?
    var finals_end: String?
    /// How many classes are in it, and whether they're all archived.
    var classes: Int?
    var archived: Bool?
}

struct AssignmentInfo: Codable, Identifiable, Hashable {
    let id: String
    var class_id: String
    var title: String
    var type: String
    var due_date: String
    var due_time: String
    var status: String
    var progress: Int
}

struct RecordingSummary: Codable, Identifiable, Hashable {
    let id: String
    var class_id: String?
    var title: String
    var kind: String
    var date: String
    var duration_sec: Double
    var status: String
    var parts_count: Int
}

struct PartInfo: Codable, Identifiable, Hashable {
    let id: String
    var started_at: String?
    var duration_sec: Double
    var status: String
    var source: String?
}

struct PhotoInfo: Codable, Identifiable, Hashable {
    let id: String
    var at_sec: Double
    var source_id: String?
    var deleted: Bool?
}

struct RecordingDetail: Codable, Identifiable {
    let id: String
    var class_id: String?
    var title: String
    var kind: String
    var date: String
    var duration_sec: Double
    var status: String
    var marks: [Double]
    var parts: [PartInfo]
    var photos: [PhotoInfo]?
}

// MARK: dates as the server sends them

enum ServerDate {
    /// "2027-01-14" in the phone's own calendar. Lists ask for this thousands of times, so it doesn't use a formatter.
    static func day(_ s: String) -> Date? {
        guard let n = number(s) else { return nil }
        let (y, m, d) = civil(n)
        return calendar.date(from: DateComponents(year: y, month: m, day: d))
    }

    static func dayString(_ d: Date) -> String {
        let c = calendar.dateComponents([.year, .month, .day], from: d)
        return text(c.year ?? 1970, c.month ?? 1, c.day ?? 1)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var kept: Calendar?
    /// Kept until the time zone changes.
    private static var calendar: Calendar {
        lock.lock(); defer { lock.unlock() }
        let zone = TimeZone.current
        if let kept, kept.timeZone == zone { return kept }
        var c = Calendar(identifier: .gregorian); c.timeZone = zone; kept = c
        return c
    }

    // Days as whole numbers, counted from January 1, 1970, so adding and comparing them is plain arithmetic.

    /// nil if it isn't a real day, like February 30.
    static func number(_ s: String) -> Int? {
        let u = Array(s.utf8.prefix(10))
        guard u.count == 10, u[4] == 45, u[7] == 45 else { return nil }
        func part(_ r: Range<Int>) -> Int? { var n = 0; for i in r { guard u[i] >= 48, u[i] <= 57 else { return nil }; n = n * 10 + Int(u[i] - 48) }; return n }
        guard let y = part(0..<4), let m = part(5..<7), let d = part(8..<10), (1...12).contains(m), (1...31).contains(d) else { return nil }
        let n = count(y, m, d), back = civil(n)
        return back.1 == m && back.2 == d ? n : nil
    }
    static func string(number n: Int) -> String { let (y, m, d) = civil(n); return text(y, m, d) }

    private static func text(_ y: Int, _ m: Int, _ d: Int) -> String {
        func two(_ n: Int) -> String { n < 10 ? "0\(n)" : "\(n)" }
        let year = "\(y)"
        return String(repeating: "0", count: max(0, 4 - year.count)) + year + "-" + two(m) + "-" + two(d)
    }
    /// Counts years from March, so a leap day comes last. (Howard Hinnant's days_from_civil and civil_from_days.)
    private static func count(_ year: Int, _ m: Int, _ d: Int) -> Int {
        let y = m <= 2 ? year - 1 : year, era = (y >= 0 ? y : y - 399) / 400, yoe = y - era * 400
        let doy = (153 * (m > 2 ? m - 3 : m + 9) + 2) / 5 + d - 1
        return era * 146_097 + yoe * 365 + yoe / 4 - yoe / 100 + doy - 719_468
    }
    private static func civil(_ n: Int) -> (Int, Int, Int) {
        let z = n + 719_468, era = (z >= 0 ? z : z - 146_096) / 146_097, doe = z - era * 146_097
        let yoe = (doe - doe / 1460 + doe / 36_524 - doe / 146_096) / 365, doy = doe - (365 * yoe + yoe / 4 - yoe / 100)
        let mp = (5 * doy + 2) / 153, m = mp < 10 ? mp + 3 : mp - 9
        return (yoe + era * 400 + (m <= 2 ? 1 : 0), m, doy - (153 * mp + 2) / 5 + 1)
    }

    /// The server stores times in UTC without a zone ("2027-01-14T17:02:11.5").
    static func utc(_ s: String?) -> Date? {
        guard var s, !s.isEmpty else { return nil }
        if let dot = s.firstIndex(of: ".") { s = String(s[..<dot]) }
        if s.hasSuffix("Z") { s.removeLast() }
        if let plus = s.range(of: "+", options: .backwards) { s = String(s[..<plus.lowerBound]) }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
        return f.date(from: s)
    }

    static func iso(_ d: Date) -> String {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.string(from: d)
    }
}

enum Clock {
    static func format(_ seconds: Double) -> String {
        let s = max(0, Int(seconds))
        let h = s / 3600, m = (s % 3600) / 60, sec = s % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, sec) : String(format: "%d:%02d", m, sec)
    }
}
