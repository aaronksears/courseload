import Foundation

// Study plans and what a class has to study. The screens are in App/Native/Study.swift.

enum StudyPlan {
    /// The day you'll take a test: its planner day if that's no later than the due date.
    static func takeDay(_ a: Assignment) -> String {
        if let s = a.scheduled_date, s <= a.due_date { return s }
        return a.due_date
    }

    static func sessions(_ exam: Assignment, in all: [Assignment]) -> [Assignment] {
        all.filter { $0.study_for_id == exam.id }.sorted { $0.due_date < $1.due_date }
    }

    /// An unfinished session is in the past, or no longer before the test.
    static func needsRespread(_ exam: Assignment, _ sessions: [Assignment], today: String = Day.today) -> Bool {
        let take = takeDay(exam)
        return sessions.contains { !$0.isDone && ($0.due_date < today || $0.due_date >= take) }
    }

    struct Form: Equatable {
        var take: String
        var windowStart: String
        var start: String
        var sessions: Int
        var minutes: Int
        var topics = ""
    }

    /// Exams start a week out with 5 sessions; quizzes 3 days out with 2 (planDefaults).
    static func defaults(_ exam: Assignment, today: String = Day.today) -> Form {
        let quiz = exam.kind == .quiz
        var take = takeDay(exam)
        if take == exam.due_date {
            let before = Day.add(-1, to: exam.due_date)
            if before > today && (exam.window_start == nil || before >= exam.window_start!) { take = before }
        }
        var start = Day.add(quiz ? -3 : -7, to: take)
        if start < today { start = today }
        return Form(take: take, windowStart: exam.window_start ?? "", start: start,
                    sessions: quiz ? 2 : 5, minutes: quiz ? 30 : 45)
    }

    /// Sunday is left out unless the week shows it (the web's showSunday).
    static var skipWeekdays: [Int] {
        #if os(macOS)
        return UserDefaults.standard.object(forKey: "b.week.sunday") as? Bool ?? true ? [] : [6]
        #else
        return AppGroup.defaults.bool(forKey: "week.showSunday") ? [] : [6]
        #endif
    }
}

extension Store {
    struct PlanPreview: Decodable {
        struct Session: Decodable { var date: String; var title: String }
        var sessions: [Session]
    }

    func previewStudyPlan(_ examId: String, _ body: [String: Any]) async throws -> [PlanPreview.Session] {
        guard let api = APIClient.shared else { throw APIError.offline }
        return try await api.ok("POST", "/assignments/\(examId)/study-plan/preview", json: body).decode(PlanPreview.self).sessions
    }

    func respreadStudyPlan(_ examId: String) async {
        guard let api = APIClient.shared else { return }
        do {
            let r = try await api.ok("POST", "/assignments/\(examId)/study-plan/respread",
                                     json: ["skip_weekdays": StudyPlan.skipWeekdays, "today": Day.today])
            merge(try r.decode(AssignmentsChanged.self))
        } catch {
            say(error.localizedDescription, error: true)
        }
    }
}

struct ClassStudyData: Decodable {
    struct ExamRow: Decodable, Identifiable {
        struct Guide: Decodable { var id: String; var status: String?; var built_at: String? }
        let id: String
        var title: String
        var type: String
        var date: String?
        var due_date: String
        var default_start: String?
        var default_end: String?
        var lectures_in_range: Int
        var guide: Guide?
    }
    struct Material: Decodable, Identifiable {
        let id: String
        var kind: String
        var kind_label: String
        var title: String
        var filename: String
        var has_file: Bool
        var words: Int
        var chars: Int?
        var note: String
        var usable: Bool
        var lecture_date: String?  // the class meeting it's kept with
    }
    struct Lecture: Decodable, Identifiable {
        let id: String
        var title: String
        var date: String
        var has_summary: Bool
        var has_transcript: Bool
        var summary_words: Int
        var transcript_words: Int
        var summary_chars: Int?
        var transcript_chars: Int?

        func words(_ source: String) -> (Int, Bool) {
            if source != "transcripts" && has_summary { return (summary_words, true) }
            if has_transcript { return (transcript_words, false) }
            return (summary_words, true)
        }
    }
    /// One of your notes with writing in it.
    struct Note: Decodable, Identifiable {
        let id: String
        var title: String
        var date: String
        var kind: String
        var number: Int?
        var words: Int
        var chars: Int

        var name: String {
            guard kind == "lecture", title.hasPrefix(date) else { return title }
            return number.map { "Lecture \($0)" } ?? "Lecture notes"
        }
    }
    var exams: [ExamRow]
    var materials: [Material]
    var notes: [Note]?  // nil from an older server
    var lectures: [Lecture]
    var kinds: [String: String]

    var kindList: [(String, String)] {
        let order = ["slides", "reading", "old_exam", "notes", "syllabus", "other"]
        return kinds.sorted { (order.firstIndex(of: $0.key) ?? 9) < (order.firstIndex(of: $1.key) ?? 9) }.map { ($0.key, $0.value) }
    }
}

struct StudyGuide: Decodable {
    struct Exam: Decodable { var id: String; var title: String; var type: String; var due_date: String; var window_start: String?; var date: String? }
    struct LectureLink: Decodable { var recording_id: String; var title: String; var date: String }
    let id: String
    var class_id: String
    var exam: Exam?
    var title: String
    var source: String
    var recording_ids: [String]
    var material_ids: [String]
    var note_ids: [String]?
    var instructions: String
    var default_instructions: String
    var status: String
    var content_md: String
    var edited: Bool
    var built_at: String?
    var lectures: [String: LectureLink]
    var default_start: String?
    var default_end: String?
    var share_count: Int
}

struct GuideShareLink: Decodable, Identifiable {
    let id: String
    var path: String
    var url: String?
    var label: String
    var views: Int
    var last_viewed_at: String?
    var expires_at: String?
    var expired: Bool
    var created_at: String
}

/// [L3 12:34] and [L3] become links that open that lecture there.
func guideLinks(_ md: String, _ lectures: [String: StudyGuide.LectureLink], joined: String = " · ") -> String {
    md.replacing(/\[L(\d+)(?:\s+(\d{1,2}:\d{2}(?::\d{2})?))?\](?!\()/) { m in
        let id = "L\(m.1)"
        let title = lectures[id]?.title ?? id
        let t = m.2.map { String($0) }
        let label = title + (t.map { joined + $0 } ?? "")
        guard lectures[id] != nil else { return "`\(label)`" }
        let sec = t.map { $0.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } }
        return "[\(label)](https://lecture.courseload.invalid/\(id)\(sec.map { "/\($0)" } ?? ""))"
    }
}
