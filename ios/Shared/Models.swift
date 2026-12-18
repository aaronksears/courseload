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
    /// "2027-01-14" in the phone's own calendar.
    static func day(_ s: String) -> Date? {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.date(from: String(s.prefix(10)))
    }

    static func dayString(_ d: Date) -> String {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current
        f.dateFormat = "yyyy-MM-dd"
        return f.string(from: d)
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
