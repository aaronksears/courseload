import Foundation

// A class's lectures and recordings, without any screens.

/// A recording as the class page lists it (GET /recordings?class_id=).
struct ClassRecording: Decodable, Identifiable, Hashable {
    let id: String
    var class_id: String?
    var title: String
    var kind: String?
    var date: String
    var duration_sec: Double?
    var status: String
    var parts_count: Int?
    var topics: [String]?
    var progress: Int?
    var summary_status: String?

    var summary: RecordingSummary {
        RecordingSummary(id: id, class_id: class_id, title: title, kind: kind ?? "lecture", date: date,
                         duration_sec: duration_sec ?? 0, status: status, parts_count: parts_count ?? 0)
    }

    static let statusLabels = ["empty": "No audio yet", "recording": "Uploading", "waiting": "Waiting for Mac",
                               "transcribing": "Transcribing", "transcribed": "Ready", "failed": "Failed"]
}

/// A class's lecture schedule (frontend/src/lib/lectures.js): every meeting between
/// the term's first and last day of class, skipping days off, joined with recordings.
enum Lectures {
    enum State { case recorded, missed, today, upcoming, extra }

    struct Row: Identifiable {
        var date: String
        var number: Int?
        var recordings: [ClassRecording]
        var state: State
        var note: NoteItem? = nil
        var drawn = false  // it has handwriting
        var id: String { date }
    }

    private static let codes: [String: Int] = ["su": 0, "m": 1, "tu": 2, "t": 2, "w": 3, "th": 4, "r": 4, "f": 5, "sa": 6, "s": 6]

    /// "M,W,F" (the class form) or typed "MWF" / "TTh" -> [1, 3, 5], Sunday = 0.
    static func weekdays(_ meetingDays: String?) -> [Int] {
        let raw = (meetingDays ?? "").lowercased()
        let parts: [String]
        if raw.contains(",") {
            parts = raw.split(separator: ",").map { $0.trimmingCharacters(in: .whitespaces) }
        } else {
            parts = raw.matches(of: /su|sa|tu|th|m|t|w|r|f|s/).map { String($0.output) }
        }
        return Array(Set(parts.compactMap { codes[$0] })).sorted()
    }

    static func dates(_ klass: ClassInfo, _ term: TermInfo?) -> [(date: String, number: Int)] {
        guard let term, let start = term.start_date, let end = term.end_date else { return [] }
        let days = weekdays(klass.meeting_days)
        guard !days.isEmpty else { return [] }
        var out: [(String, Int)] = []
        var d = start
        var guardCount = 0
        while d <= end && guardCount < 800 {
            guardCount += 1
            if let weekday = Day.weekday(d), days.contains(weekday), term.dayOff(on: d) == nil {
                out.append((d, out.count + 1))
            }
            d = Day.add(1, to: d)
        }
        return out
    }

    static func schedule(_ klass: ClassInfo, _ term: TermInfo?, _ recordings: [ClassRecording], today: String, notes: [NoteItem] = [], drawn: Set<String> = []) -> [Row] {
        var byDate = Dictionary(grouping: recordings, by: \.date)
        var rows: [Row] = dates(klass, term).map { l in
            let recs = byDate.removeValue(forKey: l.date) ?? []
            let state: State = !recs.isEmpty ? .recorded : l.date == today ? .today : l.date < today ? .missed : .upcoming
            return Row(date: l.date, number: l.number, recordings: recs, state: state)
        }
        for (date, recs) in byDate { rows.append(Row(date: date, number: nil, recordings: recs, state: .extra)) }
        let noteOn = Dictionary(notes.filter { $0.kind == "lecture" }.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        var listed = Set(rows.map(\.date))
        // Written notes on a day that isn't a scheduled meeting are listed too.
        for (date, n) in noteOn where n.written && !listed.contains(date) { rows.append(Row(date: date, number: nil, recordings: [], state: .extra)); listed.insert(date) }
        for date in drawn.subtracting(listed) { rows.append(Row(date: date, number: nil, recordings: [], state: .extra)) }
        for i in rows.indices { rows[i].note = noteOn[rows[i].date]; rows[i].drawn = drawn.contains(rows[i].date) }
        return rows.sorted { $0.date < $1.date }
    }
}

/// "Lecture 3", "Review session" or "Recording" (recordingTitle in lib/lectures.js).
func recordingTitle(_ klass: ClassInfo?, _ term: TermInfo?, date: String, kind: String) -> String {
    if kind == "review" { return "Review session" }
    if kind != "lecture" { return "Recording" }
    let n = klass.flatMap { k in Lectures.dates(k, term).first { $0.date == date }?.number }
    return n.map { "Lecture \($0)" } ?? "Lecture"
}

struct FullRecording: Decodable, Identifiable {
    struct Line: Decodable {
        var id: Int?
        var start: Double
        var end: Double
        var speaker: String?
        var text: String
        var original: String?  // what the machine heard, on a line you've corrected
    }

    struct Part: Decodable, Identifiable {
        let id: String
        var duration_sec: Double
        var status: String
        var progress: Int?
        var error: String?
        var original_name: String?
        var ext: String?
        var size: Int?
        var audio_deleted_at: String?
        var lines: [Line]?

        var playable: Bool { audio_deleted_at == nil && status != "recording" }
    }

    struct Photo: Decodable, Identifiable, Hashable {
        let id: String
        var at_sec: Double
        var caption: String?
        var deleted: Bool?
    }

    let id: String
    var class_id: String?
    var title: String
    var kind: String
    var date: String
    var duration_sec: Double
    var status: String
    var progress: Int?
    var speaker_names: [String: String]?
    var marks: [Double]
    var summary_md: String?
    var summary_status: String?
    var summary_edited: Bool?
    var topics_status: String?
    var parts: [Part]
    var photos: [Photo]?

    var hasLines: Bool { parts.contains { !($0.lines ?? []).isEmpty } }
    var livePhotos: [Photo] { (photos ?? []).filter { $0.deleted != true }.sorted { $0.at_sec < $1.at_sec } }

    /// Where each part starts on the combined timeline.
    var offsets: [Double] {
        var o = 0.0
        return parts.map { p in defer { o += p.duration_sec }; return o }
    }

    struct FlatLine: Identifiable {
        var id: Int
        var start: Double
        var speaker: String?
        var text: String
        var partIndex: Int
        var lineId: Int?
        var original: String?
    }

    /// Every transcript line on the combined timeline (flattenLines in lib/recordings.js).
    var flatLines: [FlatLine] {
        let offs = offsets
        var out: [FlatLine] = []
        for (i, p) in parts.enumerated() {
            for l in p.lines ?? [] {
                out.append(FlatLine(id: out.count, start: offs[i] + l.start, speaker: l.speaker, text: l.text, partIndex: i, lineId: l.id, original: l.original))
            }
        }
        return out
    }

    func speakerName(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "" }
        if let n = speaker_names?[id], !n.isEmpty { return n }
        if let m = id.firstMatch(of: /(\d+)/), let n = Int(m.1) { return "Speaker \(n + 1)" }
        return id
    }

    static let kinds = [("lecture", "Lecture"), ("review", "Review"), ("other", "Other")]
    static let busy: Set<String> = ["recording", "waiting", "transcribing"]
}

/// "1:02:03" or "4:05" (formatTimestamp).
func timestamp(_ sec: Double) -> String {
    let s = max(0, Int(sec))
    let h = s / 3600, m = (s % 3600) / 60, r = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
}

/// "1 h 5 min", "45 min", "<1 min" (formatDuration).
func lectureLength(_ sec: Double) -> String {
    let mins = Int((sec / 60).rounded())
    if mins < 1 { return sec > 0 ? "<1 min" : "" }
    return mins >= 60 ? "\(mins / 60) h \(mins % 60) min" : "\(mins) min"
}
