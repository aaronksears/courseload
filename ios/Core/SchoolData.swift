import Foundation

// The server's data as the native screens use it (backend/app/schemas.py).
// Dates stay as the server's "2027-01-14" strings, which sort correctly and
// round-trip without time-zone surprises; `Day` turns them into dates.

struct Subtask: Codable, Identifiable, Hashable {
    let id: String
    var title: String
    var done: Bool
    var position: Int?
}

struct Assignment: Codable, Identifiable, Hashable {
    let id: String
    var class_id: String
    var title: String
    var type: String
    var description: String?
    var due_date: String
    var due_time: String?
    var preferred_date: String?
    var scheduled_date: String?
    var points: String?
    var status: String
    var progress: Int?
    var external_source: String?
    var external_url: String?
    var series_id: String?
    var file_count: Int?
    var subtasks: [Subtask]?
    var study_for_id: String?
    var estimated_minutes: Int?
    var window_start: String?

    var kind: AssignmentKind { AssignmentKind(type) }
    var workStatus: WorkStatus { WorkStatus(status) }
    var isDone: Bool { status == "done" }
    /// The day it's planned for: the day you picked, else your preferred day, else
    /// the day it's due (the web's plannedDate in touch/MoveSheet.jsx).
    var plannedDate: String { scheduled_date ?? preferred_date ?? due_date }

    /// Progress as the web shows it (effectiveProgress): done is always 100.
    var effectiveProgress: Int { isDone ? 100 : max(0, min(100, progress ?? 0)) }
}

struct WorkBlock: Codable, Identifiable, Hashable {
    let id: String
    var assignment_id: String?
    var title: String
    var date: String
    var start: String
    var minutes: Int
    var done: Bool
}

struct TemplateSubtask: Codable, Hashable { var title: String }

struct AssignmentTemplate: Codable, Identifiable, Hashable {
    let id: String
    var name: String
    var title: String?
    var type: String?
    var description: String?
    var points: String?
    var due_time: String?
    var lead_days: Int?
    var subtasks: [TemplateSubtask]?
}

struct AssignmentFile: Codable, Identifiable, Hashable {
    let id: String
    var assignment_id: String
    var filename: String
    var content_type: String
    var size: Int
    var created_at: String
}

/// What the server answers when a change touches several assignments (study plans).
struct AssignmentsChanged: Codable {
    var assignments: [Assignment]?
    var deleted: [String]?
}

// MARK: patches

/// A partial change, sent as JSON and applied to the local copy straight away.
typealias Patch = [String: Any?]

enum JSONPatch {
    /// The value with the patch's fields replaced, by way of its JSON. Nil values clear a field.
    static func apply<T: Codable>(_ patch: Patch, to value: T) -> T {
        guard let data = try? JSONEncoder().encode(value),
              var dict = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return value }
        for (k, v) in patch { dict[k] = v ?? NSNull() }
        guard let merged = try? JSONSerialization.data(withJSONObject: dict),
              let out = try? JSONDecoder().decode(T.self, from: merged) else { return value }
        return out
    }

    /// The patch as a JSON body (nil becomes null).
    static func body(_ patch: Patch) -> [String: Any] {
        patch.mapValues { $0 ?? NSNull() }
    }
}

// MARK: days

/// Calendar helpers on the server's "yyyy-MM-dd" day strings, in the phone's time zone.
enum Day {
    static var calendar: Calendar {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = .current
        c.locale = .current
        return c
    }

    static var today: String { ServerDate.dayString(Date()) }
    static func date(_ s: String) -> Date? { ServerDate.day(s) }
    static func string(_ d: Date) -> String { ServerDate.dayString(d) }

    static func add(_ n: Int, to s: String) -> String { ServerDate.number(s).map { ServerDate.string(number: $0 + n) } ?? s }

    /// Whole days from a to b (negative when b is earlier).
    static func between(_ a: String, _ b: String) -> Int {
        guard let x = ServerDate.number(a), let y = ServerDate.number(b) else { return 0 }
        return y - x
    }

    /// 0 for Sunday to 6 for Saturday.
    static func weekday(_ s: String) -> Int? { ServerDate.number(s).map { (($0 + 4) % 7 + 7) % 7 } }

    /// The Sunday that starts the week holding this day (the web's weeks run Sunday to Saturday).
    static func weekStart(_ s: String) -> String {
        guard let d = weekday(s) else { return s }
        return add(-d, to: s)
    }

    private static let lock = NSLock()
    nonisolated(unsafe) private static var formatters: [String: DateFormatter] = [:]
    static func format(_ s: String, _ style: String) -> String {
        guard let d = date(s) else { return s }
        // One for each style, language and time zone: making one is slow, using it isn't.
        let key = style + "|" + Locale.current.identifier + "|" + TimeZone.current.identifier
        lock.lock(); defer { lock.unlock() }
        if let f = formatters[key] { return f.string(from: d) }
        let f = DateFormatter()
        f.locale = .current
        f.timeZone = .current
        f.setLocalizedDateFormatFromTemplate(style)
        formatters[key] = f
        return f.string(from: d)
    }

    /// "Today", "Tomorrow", "Yesterday", or "Thu, Jan 14" (the web's formatPretty).
    static func pretty(_ s: String) -> String {
        switch between(today, s) {
        case 0: return "Today"
        case 1: return "Tomorrow"
        case -1: return "Yesterday"
        default: return format(s, "EEEMMMd")
        }
    }

    /// "14:30" or "2:30 PM" from the server's "14:30".
    static func time(_ hhmm: String?) -> String? {
        guard let hhmm, !hhmm.isEmpty else { return nil }
        let parts = hhmm.split(separator: ":").compactMap { Int($0) }
        guard parts.count >= 2 else { return hhmm }
        var c = DateComponents(); c.hour = parts[0]; c.minute = parts[1]
        guard let d = calendar.date(from: c) else { return hhmm }
        return d.formatted(date: .omitted, time: .shortened)
    }
}
