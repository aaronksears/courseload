import SwiftUI
import UniformTypeIdentifiers

// Studying for tests: an exam's study plan (StudyPlanCard.jsx, StudyPlanModal.jsx),
// its study guide (StudyGuideCard.jsx, pages/StudyGuide.jsx, ShareLinks.jsx) and a
// class's guides and materials (ClassStudy.jsx).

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
        AppGroup.defaults.bool(forKey: "week.showSunday") ? [] : [6]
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

// MARK: study plan

struct StudyPlanCard: View {
    var exam: Assignment
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @State private var planning = false
    @State private var busy = false

    var body: some View {
        let sessions = StudyPlan.sessions(exam, in: store.assignments)
        let done = sessions.filter(\.isDone).count
        let take = StudyPlan.takeDay(exam)
        let today = Day.today
        let respread = StudyPlan.needsRespread(exam, sessions)
        let missed = sessions.filter { !$0.isDone && $0.due_date < today }.count
        return VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(alignment: .firstTextBaseline) {
                    CardTitle(text: "Study plan")
                    Spacer(minLength: 8)
                    if let c = Store.countdown(exam) { CountdownPill(countdown: c, long: true) }
                }
                Text(["Taking it \(Day.format(take, "EEEMMMd"))",
                      take != exam.due_date ? "window closes \(Day.format(exam.due_date, "EEEMMMd"))" : nil,
                      exam.window_start.map { "opens \(Day.format($0, "EEEMMMd"))" }].compactMap { $0 }.joined(separator: " · "))
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
            }
            if sessions.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Spread review sessions over your lightest days before the test.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                    Button { planning = true } label: { Label("Make a study plan", systemImage: "sparkles") }
                        .buttonStyle(.primary(fullWidth: true))
                }
                .padding(14)
                .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
            } else {
                if respread {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(missed > 0 ? "\(missed) missed \(missed == 1 ? "session" : "sessions")."
                             : "The test day moved, so some sessions are no longer before it.")
                        Button { Task { busy = true; await store.respreadStudyPlan(exam.id); busy = false } } label: {
                            Label(missed > 0 ? "Reschedule missed sessions" : "Re-spread sessions", systemImage: "arrow.clockwise")
                                .font(.subheadline.weight(.semibold))
                        }
                        .disabled(busy)
                    }
                    .font(.subheadline)
                    .foregroundStyle(Color(hex: "#B47F1C"))
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(12)
                    .background(Color(hex: "#B47F1C").opacity(0.14), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Text("\(done) of \(sessions.count) sessions done").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.6))
                VStack(spacing: 0) {
                    ForEach(sessions) { s in
                        HStack(spacing: 6) {
                            StatusRing(status: s.workStatus, size: 20) { st in Task { await store.setStatus(s.id, st) } }
                            Button { router.push(NativeRoute.assignment(s.id)) } label: {
                                HStack(spacing: 10) {
                                    Text(Day.format(s.scheduled_date ?? s.due_date, "EEEMMMd"))
                                        .font(.subheadline.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(!s.isDone && s.due_date < today ? Theme.danger : Theme.ink)
                                        .frame(width: 92, alignment: .leading)
                                    Text(s.title.replacingOccurrences(of: "\(exam.title) · ", with: ""))
                                        .font(.subheadline)
                                        .strikethrough(s.isDone)
                                        .foregroundStyle(Theme.ink.opacity(s.isDone ? 0.45 : 0.8))
                                        .lineLimit(1)
                                    Spacer(minLength: 4)
                                    if let m = s.estimated_minutes {
                                        Text("\(m) min").font(.caption).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.5))
                                    }
                                }
                                .frame(minHeight: 44)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                HStack(spacing: 8) {
                    Button { planning = true } label: { Label("Redo plan", systemImage: "sparkles") }
                        .buttonStyle(.ghost(fullWidth: true))
                    if !respread {
                        Button { Task { busy = true; await store.respreadStudyPlan(exam.id); busy = false } } label: {
                            Label("Re-spread", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(.ghost(fullWidth: true))
                        .disabled(busy)
                    }
                }
            }
        }
        .card(padding: 20)
        .sheet(isPresented: $planning) { StudyPlanSheet(exam: exam, hasPlan: !sessions.isEmpty) }
    }
}

/// Spread review sessions over the days before a test, with a live preview of the dates.
struct StudyPlanSheet: View {
    var exam: Assignment
    var hasPlan: Bool
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var form: StudyPlan.Form?
    @State private var preview: [Store.PlanPreview.Session]?
    @State private var error = ""
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                if let f = Binding($form) {
                    VStack(alignment: .leading, spacing: 16) {
                        dateRow("I'll take it on", f.take, note: "Due (last day) \(Day.format(exam.due_date, "EEEMMMd"))",
                                range: (f.windowStart.wrappedValue.isEmpty ? nil : f.windowStart.wrappedValue, exam.due_date))
                        optionalDateRow("Window opens", f.windowStart)
                        dateRow("Start studying", f.start, note: nil, range: (Day.today, f.take.wrappedValue))
                        HStack(spacing: 12) {
                            stepper("Sessions", value: f.sessions, range: 1...30, step: 1, unit: "")
                            stepper("Minutes each", value: f.minutes, range: 5...600, step: 5, unit: " min")
                        }
                        InputField(label: "Topics (optional, one per line, one per session)", text: f.topics,
                                   prompt: "Ch. 4 cell respiration\nCh. 5 photosynthesis", axis: .vertical)
                        previewBox
                    }
                    .padding(16)
                }
            }
            .background(Theme.surface)
            .navigationTitle(hasPlan ? "Redo study plan" : "Make a study plan")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : hasPlan ? "Replace" : "Add") { Task { await save() } }
                        .fontWeight(.semibold)
                        .disabled(saving || preview == nil || !error.isEmpty)
                }
            }
            .task(id: form) {
                guard form != nil else { return }
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled else { return }
                do {
                    preview = try await store.previewStudyPlan(exam.id, requestBody())
                    error = ""
                } catch {
                    preview = nil
                    self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't make a plan with those settings."
                }
            }
        }
        .presentationBackground(Theme.surface)
        .onAppear { if form == nil { form = StudyPlan.defaults(exam) } }
    }

    private var previewBox: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("SESSIONS GO ON YOUR LIGHTEST DAYS", systemImage: "calendar.badge.checkmark")
                .font(.caption.weight(.semibold)).tracking(0.4).foregroundStyle(Theme.ink.opacity(0.6))
            if !error.isEmpty {
                Text(error).font(.subheadline).foregroundStyle(Theme.danger)
            } else if let preview {
                ForEach(Array(preview.enumerated()), id: \.offset) { _, s in
                    HStack(spacing: 12) {
                        Text(Day.format(s.date, "EEEMMMd")).font(.subheadline.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.ink).frame(width: 92, alignment: .leading)
                        Text(s.title.replacingOccurrences(of: "\(exam.title) · ", with: ""))
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.75)).lineLimit(1)
                    }
                }
                if let f = form, preview.count < f.sessions {
                    Text("Only \(preview.count) days fit before the test, so that's how many sessions you'll get.")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                }
            } else {
                Text("Working it out…").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.5))
            }
            if hasPlan {
                Text("Sessions you've finished are kept; unfinished ones are replaced.")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(14)
        .background(Theme.wash.opacity(0.4), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
    }

    private func dateRow(_ label: String, _ value: Binding<String>, note: String?, range: (String?, String)) -> some View {
        let lower = range.0.flatMap(Day.date) ?? .distantPast
        let upper = Day.date(range.1) ?? .distantFuture
        return VStack(alignment: .leading, spacing: 4) {
            HStack {
                FieldLabel(label)
                Spacer()
                DatePicker(label, selection: Binding(get: { Day.date(value.wrappedValue) ?? Date() },
                                                    set: { value.wrappedValue = Day.string($0) }),
                           in: min(lower, upper)...max(lower, upper), displayedComponents: .date)
                    .labelsHidden()
            }
            if let note { Text(note).font(.caption).foregroundStyle(Theme.ink.opacity(0.55)) }
        }
    }

    private func optionalDateRow(_ label: String, _ value: Binding<String>) -> some View {
        HStack {
            FieldLabel(label + " (optional)")
            Spacer()
            if value.wrappedValue.isEmpty {
                Button("Set") { value.wrappedValue = Day.add(-3, to: exam.due_date) }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            } else {
                DatePicker(label, selection: Binding(get: { Day.date(value.wrappedValue) ?? Date() },
                                                    set: { value.wrappedValue = Day.string($0) }),
                           in: ...(Day.date(exam.due_date) ?? .distantFuture), displayedComponents: .date)
                    .labelsHidden()
                Button { value.wrappedValue = "" } label: { Image(systemName: "xmark.circle.fill") }
                    .foregroundStyle(Theme.ink.opacity(0.35))
                    .accessibilityLabel("Clear the window")
            }
        }
    }

    private func stepper(_ label: String, value: Binding<Int>, range: ClosedRange<Int>, step: Int, unit: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            FieldLabel(label)
            HStack(spacing: 0) {
                Button { value.wrappedValue = max(range.lowerBound, value.wrappedValue - step) } label: {
                    Image(systemName: "minus").frame(width: 40, height: 44)
                }
                .accessibilityLabel("Fewer")
                Text("\(value.wrappedValue)\(unit)").font(.body.weight(.semibold)).monospacedDigit()
                    .frame(maxWidth: .infinity)
                Button { value.wrappedValue = min(range.upperBound, value.wrappedValue + step) } label: {
                    Image(systemName: "plus").frame(width: 40, height: 44)
                }
                .accessibilityLabel("More")
            }
            .foregroundStyle(Theme.ink)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            .accessibilityElement(children: .combine)
            .accessibilityValue("\(value.wrappedValue)\(unit)")
            .accessibilityAdjustableAction { d in
                value.wrappedValue = d == .increment ? min(range.upperBound, value.wrappedValue + step)
                    : max(range.lowerBound, value.wrappedValue - step)
            }
        }
    }

    private func requestBody() -> [String: Any] {
        guard let f = form else { return [:] }
        return ["take_date": f.take, "start_date": f.start, "sessions": f.sessions, "minutes": f.minutes,
                "topics": f.topics.split(separator: "\n", omittingEmptySubsequences: false).map(String.init),
                "window_start": f.windowStart.isEmpty ? NSNull() : f.windowStart as Any,
                "skip_weekdays": StudyPlan.skipWeekdays, "today": Day.today]
    }

    private func save() async {
        saving = true
        defer { saving = false }
        if await store.saveStudyPlan(exam.id, requestBody()) { dismiss() }
    }
}

// MARK: study guide

struct StudyGuideRoute: Hashable { var examId: String }

private struct GuideStatus: Decodable {
    var status: String
    var lectures_in_range: Int?
}

struct GuideBadge: View {
    var status: String?
    var body: some View {
        let (label, tone): (String, Color?) = switch status {
        case "queued": ("Being written", Theme.accent)
        case "failed": ("Didn't work", Theme.danger)
        case "done": ("Ready", Theme.success)
        default: ("No guide yet", nil)
        }
        return Text(label).font(.caption.weight(.semibold)).fixedSize()
            .foregroundStyle(tone ?? Theme.ink.opacity(0.5))
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background((tone ?? Theme.ink).opacity(tone == nil ? 0.06 : 0.15), in: Capsule())
    }
}

/// On an exam or quiz page: the way into its study guide.
struct StudyGuideCard: View {
    var exam: Assignment
    @EnvironmentObject var router: Router
    @State private var info: GuideStatus?

    var body: some View {
        Button { router.push(StudyGuideRoute(examId: exam.id)) } label: {
            HStack(spacing: 14) {
                Image(systemName: "graduationcap").font(.system(size: 18, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44).background(Theme.accent.opacity(0.15), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text("Study guide").displayFont(18, relativeTo: .headline).foregroundStyle(Theme.ink)
                    let n = info?.lectures_in_range
                    Text(info.map { $0.status != "none" } == true ? "Open the guide Claude wrote from your lectures."
                         : n == nil ? "Have Claude write one from your lectures."
                         : "Have Claude write one from \(n == 1 ? "the 1 lecture" : "the \(n!) lectures") since the last exam.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                        .multilineTextAlignment(.leading)
                }
                Spacer(minLength: 4)
                if let s = info?.status, s != "none" { GuideBadge(status: s) }
                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.35))
            }
            .card(padding: 18)
        }
        .buttonStyle(PressableStyle(scale: 0.98))
        .task(id: exam.id) { info = try? await APIClient.shared?.get("/exams/\(exam.id)/guide-status", as: GuideStatus.self) }
    }
}

private struct StudyGuide: Decodable {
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

struct ClassStudyData: Decodable {
    struct ExamRow: Decodable, Identifiable {
        struct Guide: Decodable { var id: String; var status: String? }
        let id: String
        var title: String
        var type: String
        var date: String?
        var due_date: String
        var default_start: String?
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
        let order = ["slides", "reading", "old_exam", "notes", "other"]
        return kinds.sorted { (order.firstIndex(of: $0.key) ?? 9) < (order.firstIndex(of: $1.key) ?? 9) }.map { ($0.key, $0.value) }
    }
}

struct StudyGuidePage: View {
    var examId: String
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router

    @State private var guide: StudyGuide?
    @State private var study: ClassStudyData?
    @State private var settings: ClaudeSettings?
    @State private var model: String?
    @State private var mode: String?
    @State private var recordingIds: [String] = []
    @State private var materialIds: [String] = []
    @State private var noteIds: [String] = []
    @State private var notesPicked = false
    @State private var showOtherNotes = false
    @State private var source = "summaries"
    @State private var instructions = ""
    @State private var rewriting = false
    @State private var editing = false
    @State private var sharing = false
    @State private var showOthers = false
    @State private var showInstructions = false
    @State private var busy = false
    @State private var error: String?
    @State private var lastJob: (mode: String?, status: String?, error: String?)?
    @State private var shareFile: SharedFile?

    private var hasGuide: Bool { !(guide?.content_md ?? "").isEmpty && guide?.status != "queued" }

    var body: some View {
        ScrollView {
            if let guide {
                content(guide)
            } else if let error {
                EmptyStateView(symbol: "graduationcap", title: "Couldn't open this study guide", message: error).card().padding(16)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(.top, 80)
            }
        }
        .paperBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.paper, for: .navigationBar)
        .dockSpace()
        .task(id: examId) { await load() }
        .task(id: guide?.status == "queued") {
            guard let g = guide, g.status == "queued" else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(lastJob?.mode == "standard" ? 10 : 30))
                if let r = try? await APIClient.shared?.ok("POST", "/study-guides/\(g.id)/check").decode(StudyGuide.self),
                   r.status != "queued" {
                    guide = r
                    rewriting = false
                    await loadJob()
                    return
                }
            }
        }
        .sheet(isPresented: $sharing) {
            if let g = guide { ShareLinksSheet(guideId: g.id) { n in guide?.share_count = n } }
        }
        .sheet(isPresented: $editing) {
            MarkdownEditSheet(title: "Edit study guide", text: guide?.content_md ?? "") { md in
                guard let g = guide, let api = APIClient.shared else { return false }
                do {
                    guide = try await api.ok("PATCH", "/study-guides/\(g.id)", json: ["content_md": md]).decode(StudyGuide.self)
                    return true
                } catch {
                    self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't save your changes."
                    return false
                }
            }
        }
        .sheet(item: $shareFile) { ActivitySheet(items: [$0.url]) }
    }

    private func content(_ g: StudyGuide) -> some View {
        let klass = store.klass(g.class_id)
        let color = klass.map { Color(hex: $0.color) } ?? Theme.accent
        let showBuilder = rewriting || (!hasGuide && g.status != "queued")
        return VStack(alignment: .leading, spacing: Space.card) {
            VStack(alignment: .leading, spacing: 0) {
                Rectangle().fill(color).frame(height: 8)
                VStack(alignment: .leading, spacing: Space.subtitle) {
                    VStack(alignment: .leading, spacing: Space.eyebrow) {
                        Eyebrow(klass?.name ?? "Study guide", color: color)
                        Text("\(g.exam?.title ?? g.title) study guide").displayFont(32, relativeTo: .largeTitle).foregroundStyle(Theme.ink)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityAddTraits(.isHeader)
                    }
                    FlowRow(spacing: 10, lineSpacing: 4) {
                        if let e = g.exam {
                            Label("\(e.type == "quiz" ? "Quiz" : "Exam") \(Day.format(e.date ?? e.due_date, "EEEMMMd"))", systemImage: "graduationcap")
                                .labelStyle(TightLabel())
                        }
                        Text("\(recordingIds.count == 1 ? "1 lecture" : "\(recordingIds.count) lectures")"
                             + (pickedNotes.isEmpty ? "" : " · \(pickedNotes.count) note\(pickedNotes.count == 1 ? "" : "s")")
                             + (materialIds.isEmpty ? "" : " · \(materialIds.count) material\(materialIds.count == 1 ? "" : "s")"))
                        if let b = g.built_at {
                            Text("Written \(Day.format(String(b.prefix(10)), "MMMd"))\(g.edited ? ", edited by you" : "")")
                        }
                    }
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    if hasGuide {
                        HStack(spacing: 8) {
                            Button { sharing = true } label: {
                                Label("Share\(g.share_count > 0 ? " (\(g.share_count))" : "")", systemImage: "link").lineLimit(1)
                            }
                            .buttonStyle(.primary(fullWidth: true))
                            Button { editing = true } label: { Label("Edit", systemImage: "pencil") }
                                .buttonStyle(.ghost(fullWidth: true))
                            Menu {
                                Button { rewriting.toggle() } label: { Label("Rewrite with Claude", systemImage: "arrow.clockwise") }
                                    .disabled(settings?.has_key != true)
                                Button { Task { await download(g) } } label: { Label("Save or send the .md file", systemImage: "square.and.arrow.up") }
                            } label: {
                                Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                                    .foregroundStyle(Theme.ink.opacity(0.75))
                                    .frame(width: 44, height: 44)
                                    .background(Theme.surface, in: Circle())
                                    .overlay(Circle().strokeBorder(Theme.line))
                            }
                            .accessibilityLabel("More")
                        }
                        .padding(.top, Space.actions - Space.subtitle)
                    }
                }
                .padding(20)
            }
            .background(Theme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .card(padding: 0)

            if g.status == "queued" {
                HStack(spacing: 10) {
                    ProgressView()
                    Text(lastJob?.mode == "standard"
                         ? "Claude is writing the study guide. It usually takes a minute or two; you can leave this page."
                         : "Claude is writing the study guide. Batch requests usually take a few minutes; you can leave this page.")
                }
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.7))
                .frame(maxWidth: .infinity, alignment: .leading)
                .card(padding: 20)
            }

            if showBuilder { builder(g) }

            if hasGuide {
                VStack(alignment: .leading, spacing: 8) {
                    MarkdownText(text: citeLinks(g.content_md, g.lectures), font: .callout)
                        .environment(\.openURL, OpenURLAction { url in
                            guard url.host == "lecture.courseload.invalid" else { return InAppLinks.result(url) }
                            let parts = url.pathComponents.filter { $0 != "/" }
                            if let id = parts.first, let lec = g.lectures[id] {
                                router.push(LectureRoute(id: lec.recording_id, at: parts.count > 1 ? Double(parts[1]) : nil))
                            }
                            return .handled
                        })
                    if lastJob?.status == "failed" && g.status == "done", let e = lastJob?.error {
                        Text("The last rewrite didn't work: \(e)").font(.caption).foregroundStyle(Theme.danger)
                    }
                }
                .card(padding: 20)
            }
        }
        .pageInsets()
        .padding(.bottom, 24)
    }

    // MARK: builder

    private func builder(_ g: StudyGuide) -> some View {
        let lectures = study?.lectures ?? []
        let materials = (study?.materials ?? []).filter(\.usable)
        let inside = lectures.filter { inRange($0.date, g.default_start, g.default_end) }
        let outside = lectures.filter { !inRange($0.date, g.default_start, g.default_end) }
        let noKey = settings.map { !$0.has_key } ?? false
        return VStack(alignment: .leading, spacing: 20) {
            VStack(alignment: .leading, spacing: 4) {
                CardTitle(text: hasGuide ? "Rewrite the study guide" : "Make the study guide", symbol: "sparkles")
                Text((g.default_start.map { "Starting with the lectures since the last exam (\(Day.format($0, "MMMd")))." } ?? "Starting with every lecture before the exam.")
                     + " Change anything below; nothing is sent until you press the button.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    FieldLabel("Lectures")
                    Spacer()
                    Menu("Choose") {
                        Button("Since the last exam") { setLectures(inside.map(\.id)) }
                        Button("All") { setLectures(lectures.map(\.id)) }
                        Button("None") { setLectures([]) }
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                }
                if lectures.isEmpty {
                    Text("No lectures in \(store.klass(g.class_id)?.name ?? "this class") have a transcript or summary yet. Record or upload lectures first.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    VStack(spacing: 0) {
                        if inside.isEmpty {
                            Text("No lectures recorded since the last exam.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
                                .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        }
                        ForEach(inside) { l in lectureRow(l) }
                        if !outside.isEmpty {
                            Button { showOthers.toggle() } label: {
                                Text("\(showOthers ? "Hide" : "Show") \(outside.count) other lecture\(outside.count == 1 ? "" : "s") in this class")
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 12)
                            }
                        }
                        if showOthers { ForEach(outside) { l in lectureRow(l) } }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                FieldLabel("From each lecture, use")
                PillSegmented(selection: Binding(get: { source }, set: { source = $0; savePicks() }),
                              options: [("summaries", "Summaries"), ("transcripts", "Full transcripts")])
                Text(source == "summaries" ? "Cheaper and focused. Lectures without a summary use their transcript."
                     : "Catches every detail and example, but costs several times more.")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
            }

            if let notes = study?.notes { notePicker(notes, g) }

            VStack(alignment: .leading, spacing: 8) {
                FieldLabel("Class materials")
                if materials.isEmpty {
                    Text("Add slides, readings or old exams in the Study section of the class page and they can go into the guide too. Old exams help Claude write practice questions in the same style.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                        .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                } else {
                    VStack(spacing: 0) {
                        ForEach(materials) { m in
                            checkRow(on: materialIds.contains(m.id), title: m.title, detail: "\(m.kind_label) · \(m.words.formatted()) words") {
                                materialIds = materialIds.contains(m.id) ? materialIds.filter { $0 != m.id } : materialIds + [m.id]
                                savePicks()
                            }
                        }
                    }
                    .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                }
            }

            DisclosureGroup(isExpanded: $showInstructions) {
                VStack(alignment: .leading, spacing: 6) {
                    TextEditor(text: Binding(get: { instructions }, set: { instructions = $0; savePicks() }))
                        .font(.footnote.monospaced())
                        .scrollContentBackground(.hidden)
                        .frame(minHeight: 200)
                        .padding(8)
                        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                    Button("Back to the default") { instructions = g.default_instructions; savePicks() }
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                }
                .padding(.top, 8)
            } label: {
                Text("Change what the guide includes").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
            }
            .tint(Theme.accent)

            if g.edited && hasGuide {
                Label("You've edited this guide. Rewriting replaces your edits with Claude's new version.", systemImage: "exclamationmark.triangle")
                    .font(.subheadline).foregroundStyle(Theme.danger)
                    .padding(10).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.danger.opacity(0.1), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            }

            if noKey {
                Text("To write study guides with Claude, add your Anthropic API key in Settings.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
            } else {
                VStack(alignment: .leading, spacing: 8) {
                    Button { Task { await build(g) } } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(Theme.accentInk) } else { Image(systemName: "sparkles") }
                            Text(hasGuide ? "Rewrite study guide" : "Write study guide")
                        }
                    }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(busy || (recordingIds.isEmpty && pickedNotes.isEmpty) || study == nil || settings == nil)
                    HStack(spacing: 14) {
                        Text(costLine).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                        Spacer()
                        modelMenu
                        if hasGuide { Button("Cancel") { rewriting = false }.font(.subheadline.weight(.semibold)) }
                    }
                }
            }
            if g.status == "failed", let e = lastJob?.error { Text(e).font(.subheadline).foregroundStyle(Theme.danger) }
            if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
        }
        .card(padding: 20)
    }

    private var pickedNotes: [ClassStudyData.Note] { (study?.notes ?? []).filter { noteIds.contains($0.id) } }

    private func setNotes(_ ids: [String]) {
        noteIds = ids
        notesPicked = true
        savePicks()
    }

    private func notePicker(_ notes: [ClassStudyData.Note], _ g: StudyGuide) -> some View {
        let inside = notes.filter { inRange($0.date, g.default_start, g.default_end) }
        let outside = notes.filter { !inRange($0.date, g.default_start, g.default_end) }
        return VStack(alignment: .leading, spacing: 8) {
            HStack {
                FieldLabel("My notes")
                Spacer()
                if !notes.isEmpty {
                    Menu("Choose") {
                        Button("Since the last exam") { setNotes(inside.map(\.id)) }
                        Button("All") { setNotes(notes.map(\.id)) }
                        Button("None") { setNotes([]) }
                    }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                }
            }
            if notes.isEmpty {
                Text("Notes you write for this class, here or in Obsidian, can go into the guide too.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    if inside.isEmpty {
                        Text("No notes written since the last exam.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
                            .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(inside) { noteRow($0) }
                    if !outside.isEmpty {
                        Button { showOtherNotes.toggle() } label: {
                            Text("\(showOtherNotes ? "Hide" : "Show") \(outside.count) other note\(outside.count == 1 ? "" : "s") in this class")
                                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading).padding(.horizontal, 12)
                        }
                    }
                    if showOtherNotes { ForEach(outside) { noteRow($0) } }
                }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            }
        }
    }

    private func noteRow(_ n: ClassStudyData.Note) -> some View {
        checkRow(on: noteIds.contains(n.id), title: n.name, detail: "\(Day.format(n.date, "EEEMMMd")) · \(n.words.formatted()) words") {
            setNotes(noteIds.contains(n.id) ? noteIds.filter { $0 != n.id } : noteIds + [n.id])
        }
    }

    private func lectureRow(_ l: ClassStudyData.Lecture) -> some View {
        let (words, summary) = l.words(source)
        return checkRow(on: recordingIds.contains(l.id), title: l.title,
                        detail: "\(Day.format(l.date, "EEEMMMd")) · \(words.formatted()) words",
                        tag: summary ? ("Summary", Theme.success) : ("Transcript", nil)) {
            setLectures(recordingIds.contains(l.id) ? recordingIds.filter { $0 != l.id } : recordingIds + [l.id])
        }
    }

    private func checkRow(on: Bool, title: String, detail: String, tag: (String, Color?)? = nil, toggle: @escaping () -> Void) -> some View {
        Button(action: toggle) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 20))
                    .foregroundStyle(on ? Theme.accent : Theme.ink.opacity(0.35))
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                    Text(detail).font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                }
                Spacer(minLength: 4)
                if let tag {
                    Text(tag.0).font(.caption2.weight(.semibold)).foregroundStyle(tag.1 ?? Theme.ink.opacity(0.55))
                        .padding(.horizontal, 8).padding(.vertical, 2)
                        .background((tag.1 ?? Theme.ink).opacity(tag.1 == nil ? 0.06 : 0.15), in: Capsule())
                }
            }
            .padding(.horizontal, 12).frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }

    private var tokens: (Int, Int, Int) {
        let picked = Set(recordingIds), mats = Set(materialIds)
        let lw = (study?.lectures ?? []).filter { picked.contains($0.id) }.reduce(0) { $0 + $1.words(source).0 }
        let mw = (study?.materials ?? []).filter { $0.usable && mats.contains($0.id) }.reduce(0) { $0 + $1.words }
        let nw = pickedNotes.reduce(0) { $0 + $1.words }
        guard let base = settings?.guide_estimate else { return (Int(Double(lw + mw + nw) * 2.2) + 1500, 12000, lw + mw + nw) }  // older server
        let lc = (study?.lectures ?? []).filter { picked.contains($0.id) }.reduce(0) { $0 + (($1.words(source).1 ? $1.summary_chars : $1.transcript_chars) ?? 0) }
        let mc = (study?.materials ?? []).filter { $0.usable && mats.contains($0.id) }.reduce(0) { $0 + ($1.chars ?? 0) }
        let nc = pickedNotes.reduce(0) { $0 + $1.chars }
        return (base.input_tokens + Int(Double(lc + mc + nc) / base.chars_per_token), base.output_tokens, lw + mw + nw)
    }

    private var costLine: String {
        guard let s = settings, let m = s.models.first(where: { $0.id == model }), let mode else { return "" }
        let (tin, tout, _) = tokens
        let modeName = s.modes.first { $0.id == mode }?.name.lowercased() ?? ""
        return "\(m.name), \(modeName) · about \(ClaudeSettings.money(ClaudeSettings.cost(m, mode: mode, tokensIn: tin, tokensOut: tout)))"
    }

    private var modelMenu: some View {
        Menu {
            if let s = settings {
                let (tin, tout, _) = tokens
                ForEach(s.modes) { md in
                    Section(md.name + (md.blurb.map { ": \($0)" } ?? "")) {
                        ForEach(s.models) { m in
                            Button { model = m.id; mode = md.id } label: {
                                let c = ClaudeSettings.money(ClaudeSettings.cost(m, mode: md.id, tokensIn: tin, tokensOut: tout))
                                if model == m.id && mode == md.id { Label("\(m.name)  \(c)", systemImage: "checkmark") } else { Text("\(m.name)  \(c)") }
                            }
                        }
                    }
                }
            }
        } label: {
            Text("Change model").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
        }
    }

    // MARK: actions

    private func inRange(_ date: String, _ start: String?, _ end: String?) -> Bool {
        (start == nil || date >= start!) && (end == nil || date < end!)
    }

    private func setLectures(_ ids: [String]) {
        recordingIds = ids
        savePicks()
    }

    @State private var saveTask: Task<Void, Never>?

    /// Keeps the picks on the server so they're there next time.
    private func savePicks() {
        saveTask?.cancel()
        guard let id = guide?.id else { return }
        var body: [String: Any] = ["recording_ids": recordingIds, "material_ids": materialIds, "source": source, "instructions": instructions]
        // Only once you've changed which are picked: until then, new ones join in by themselves.
        if notesPicked { body["note_ids"] = noteIds }
        saveTask = Task {
            try? await Task.sleep(for: .milliseconds(700))
            guard !Task.isCancelled else { return }
            _ = try? await APIClient.shared?.ok("PATCH", "/study-guides/\(id)", json: body)
        }
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        do {
            let g = try await api.get("/exams/\(examId)/guide", as: StudyGuide.self)
            guide = g
            recordingIds = g.recording_ids
            materialIds = g.material_ids
            noteIds = g.note_ids ?? []
            source = g.source
            instructions = g.instructions.isEmpty ? g.default_instructions : g.instructions
            study = try? await api.get("/classes/\(g.class_id)/study", as: ClassStudyData.self)
            await loadJob()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't open this study guide."
        }
        if let s = try? await api.get("/claude/settings", as: ClaudeSettings.self) {
            settings = s
            if model == nil { model = s.model; mode = s.mode }
        }
    }

    private func loadJob() async {
        guard let id = guide?.id,
              let r = try? await APIClient.shared?.ok("GET", "/study-guides/\(id)/jobs"),
              let first = ((try? JSONSerialization.jsonObject(with: r.data)) as? [[String: Any]])?.first else { return }
        lastJob = (first["mode"] as? String, first["status"] as? String, first["error"] as? String)
    }

    private func build(_ g: StudyGuide) async {
        guard let api = APIClient.shared else { return }
        busy = true
        error = nil
        saveTask?.cancel()
        defer { busy = false }
        do {
            var picks: [String: Any] = ["recording_ids": recordingIds, "material_ids": materialIds, "source": source, "instructions": instructions]
            // Exactly the notes shown and priced above, and no others.
            if study?.notes != nil { picks["note_ids"] = pickedNotes.map(\.id) }
            try await api.ok("PATCH", "/study-guides/\(g.id)", json: picks)
            guide = try await api.ok("POST", "/study-guides/\(g.id)/build", json: ["model": model as Any, "mode": mode as Any]).decode(StudyGuide.self)
            rewriting = false
            lastJob = (mode, "queued", nil)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't start the study guide."
        }
    }

    private func download(_ g: StudyGuide) async {
        guard let r = try? await APIClient.shared?.ok("GET", "/study-guides/\(g.id)/download") else { return }
        let name = "\(g.exam?.title ?? g.title) study guide.md".replacingOccurrences(of: "/", with: "-")
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try? r.data.write(to: url)
        shareFile = SharedFile(url: url)
    }

    /// [L3 12:34] and [L3] become links that open that lecture there.
    private func citeLinks(_ md: String, _ lectures: [String: StudyGuide.LectureLink]) -> String {
        md.replacing(/\[L(\d+)(?:\s+(\d{1,2}:\d{2}(?::\d{2})?))?\](?!\()/) { m in
            let id = "L\(m.1)"
            let title = lectures[id]?.title ?? id
            let t = m.2.map { String($0) }
            let label = title + (t.map { " · \($0)" } ?? "")
            guard lectures[id] != nil else { return "`\(label)`" }
            let sec = t.map { $0.split(separator: ":").compactMap { Int($0) }.reduce(0) { $0 * 60 + $1 } }
            return "[\(label)](https://lecture.courseload.invalid/\(id)\(sec.map { "/\($0)" } ?? ""))"
        }
    }
}

// MARK: share links

private struct GuideShareLink: Decodable, Identifiable {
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

/// Read-only links to a study guide that anyone can open without an account.
struct ShareLinksSheet: View {
    var guideId: String
    var onCount: (Int) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var links: [GuideShareLink]?
    @State private var label = ""
    @State private var expiry = 0
    @State private var busy = false
    @State private var error: String?
    @State private var revoking: GuideShareLink?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Anyone with a link can read this guide. They don't need an account, and they can't see anything else: not your lectures, recordings or other classes. Turn a link off any time.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                    InputField(label: "Who it's for (optional)", text: $label)
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("How long it works")
                        PillSegmented(selection: $expiry, options: [(0, "Until I turn it off"), (7, "A week"), (30, "30 days")])
                    }
                    Button { Task { await create() } } label: {
                        HStack(spacing: 8) {
                            if busy { ProgressView().tint(Theme.accentInk) } else { Image(systemName: "link") }
                            Text("Make link and copy it")
                        }
                    }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(busy)
                    if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }

                    if let links, !links.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(Array(links.enumerated()), id: \.element.id) { i, l in
                                if i > 0 { Divider().overlay(Theme.line) }
                                row(l)
                            }
                        }
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
                    }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle("Share links")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.semibold) } }
            .task { await load() }
            .confirmationDialog("Turn off this link?", isPresented: Binding(get: { revoking != nil }, set: { if !$0 { revoking = nil } }),
                                titleVisibility: .visible, presenting: revoking) { l in
                Button("Turn off", role: .destructive) {
                    Task {
                        _ = try? await APIClient.shared?.ok("DELETE", "/shares/\(l.id)")
                        await load()
                    }
                }
            } message: { _ in
                Text("Anyone who has it won't be able to open the guide anymore.")
            }
        }
        .presentationBackground(Theme.surface)
    }

    private func row(_ l: GuideShareLink) -> some View {
        let opened = l.views == 0 ? "not opened yet" : "opened \(l.views == 1 ? "once" : "\(l.views) times")"
        let until = l.expires_at.map { l.expired ? " · expired" : " · works until \(Day.format(String($0.prefix(10)), "MMMd"))" } ?? ""
        return HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 2) {
                Text(l.label.isEmpty ? "Link" : l.label).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text("Made \(Day.format(String(l.created_at.prefix(10)), "MMMd")) · \(opened)\(until)")
                    .font(.caption).foregroundStyle(l.expired ? Theme.danger : Theme.ink.opacity(0.55))
            }
            Spacer(minLength: 4)
            if !l.expired {
                ShareLink(item: address(l)) { Image(systemName: "square.and.arrow.up").frame(width: 40, height: 44) }
                    .accessibilityLabel("Share \(l.label.isEmpty ? "this link" : l.label)")
                Button { copy(l) } label: { Image(systemName: "doc.on.doc").frame(width: 40, height: 44) }
                    .accessibilityLabel("Copy link")
            }
            Button { revoking = l } label: { Image(systemName: "trash").frame(width: 40, height: 44) }
                .foregroundStyle(Theme.danger)
                .accessibilityLabel("Turn off \(l.label.isEmpty ? "this link" : l.label)")
        }
        .foregroundStyle(Theme.ink.opacity(0.7))
        .padding(.horizontal, 12).padding(.vertical, 6)
    }

    /// The server's PUBLIC_URL address when it has one, else the address the app uses.
    private func address(_ l: GuideShareLink) -> URL {
        if let u = l.url, let url = URL(string: u) { return url }
        let base = APIClient.shared?.base.absoluteString.trimmingCharacters(in: CharacterSet(charactersIn: "/")) ?? ""
        return URL(string: base + l.path) ?? URL(string: "https://invalid")!
    }

    private func copy(_ l: GuideShareLink) {
        UIPasteboard.general.url = address(l)
        store.say("Link copied")
    }

    private func load() async {
        links = (try? await APIClient.shared?.get("/study-guides/\(guideId)/shares", as: [GuideShareLink].self)) ?? links ?? []
        onCount(links?.count ?? 0)
    }

    private func create() async {
        guard let api = APIClient.shared else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let l = try await api.ok("POST", "/study-guides/\(guideId)/shares",
                                     json: ["label": label, "expires_in_days": expiry == 0 ? NSNull() : expiry as Any]).decode(GuideShareLink.self)
            label = ""
            copy(l)
            await load()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't make a link."
        }
    }
}

// MARK: a class's study section

/// On a class page: a study guide for each exam, and the class's materials
/// (slides, readings, old exams, notes) that guides can draw on.
struct ClassStudySection: View {
    var klass: ClassInfo
    @EnvironmentObject var router: Router
    @EnvironmentObject var store: Store
    @State private var data: ClassStudyData?
    @State private var kind = "slides"
    @State private var picking = false
    @State private var uploading = false
    @State private var pasting = false
    @State private var error: String?
    @State private var removing: ClassStudyData.Material?
    @State private var shareFile: SharedFile?

    var body: some View {
        VStack(alignment: .leading, spacing: Space.card) {
            Text("Study").displayFont(24, relativeTo: .title2).foregroundStyle(Theme.ink)
                .accessibilityAddTraits(.isHeader)
                .padding(.top, Space.section - Space.card)
                .padding(.bottom, Space.heading - Space.card)
            if let data {
                exams(data)
                materials(data)
            } else {
                ProgressView().frame(maxWidth: .infinity).padding(20)
            }
        }
        .task(id: klass.id) { await load() }
        .fileImporter(isPresented: $picking, allowedContentTypes: [.pdf, .presentation, .text, .plainText, .item],
                      allowsMultipleSelection: true) { result in
            if case .success(let urls) = result { Task { await upload(urls) } }
        }
        .sheet(isPresented: $pasting) {
            PasteMaterialSheet(kinds: data?.kindList ?? []) { title, text, kind in
                guard let api = APIClient.shared else { return "Not signed in." }
                do {
                    try await api.ok("POST", "/classes/\(klass.id)/materials/text", json: ["title": title, "text": text, "kind": kind])
                    await load()
                    return nil
                } catch {
                    return (error as? LocalizedError)?.errorDescription ?? "Couldn't save that."
                }
            }
        }
        .sheet(item: $shareFile) { ActivitySheet(items: [$0.url]) }
        .confirmationDialog("Remove this material?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
                            titleVisibility: .visible, presenting: removing) { m in
            Button("Remove \(m.title)", role: .destructive) {
                Task {
                    _ = try? await APIClient.shared?.ok("DELETE", "/materials/\(m.id)")
                    await load()
                }
            }
        }
    }

    private func exams(_ data: ClassStudyData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Exam study guides", symbol: "graduationcap")
            Text("Claude writes each guide from your lectures since the exam before it, plus any materials you pick. You see the cost before anything is sent.")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
            if data.exams.isEmpty {
                Text("No exams or quizzes in \(klass.name) yet. Add one as an assignment with the type Exam or Quiz and it shows up here.")
                    .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(data.exams.enumerated()), id: \.element.id) { i, e in
                        if i > 0 { Divider().overlay(Theme.line.opacity(0.7)) }
                        Button { router.push(StudyGuideRoute(examId: e.id)) } label: {
                            HStack(spacing: 10) {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(e.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                    Text("\(e.type == "quiz" ? "Quiz" : "Exam") \(Day.format(e.date ?? e.due_date, "EEEMMMd")) · "
                                         + "\(e.lectures_in_range == 1 ? "1 lecture" : "\(e.lectures_in_range) lectures")"
                                         + (e.default_start.map { " since \(Day.format($0, "MMMd"))" } ?? " from the start of term"))
                                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(2)
                                }
                                Spacer(minLength: 4)
                                GuideBadge(status: e.guide?.status)
                                Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.3))
                            }
                            .padding(.horizontal, 12).frame(minHeight: 60)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            }
        }
        .card(padding: 20)
    }

    private func materials(_ data: ClassStudyData) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Class materials", symbol: "books.vertical")
            Text("Slides, readings, old exams and notes. PDFs, PowerPoint (.pptx), Word (.docx) and text files are read for study guides.")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
            HStack(spacing: 8) {
                Menu {
                    ForEach(data.kindList, id: \.0) { k in
                        Button { kind = k.0; picking = true } label: { Text(k.1) }
                    }
                } label: {
                    HStack(spacing: 8) {
                        if uploading { ProgressView().tint(Theme.accentInk) } else { Image(systemName: "plus") }
                        Text(uploading ? "Reading…" : "Add files")
                    }
                    .font(.body.weight(.semibold))
                    .foregroundStyle(Theme.accentInk)
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .background(Theme.accent, in: Capsule())
                }
                .disabled(uploading)
                Button { pasting = true } label: { Label("Paste text", systemImage: "doc.on.clipboard") }
                    .buttonStyle(.ghost(fullWidth: true))
            }
            if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
            if data.materials.isEmpty {
                Text("Nothing added yet.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    .padding(12).frame(maxWidth: .infinity, alignment: .leading)
                    .background(Theme.wash.opacity(0.6), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            } else {
                VStack(spacing: 0) {
                    ForEach(Array(data.materials.enumerated()), id: \.element.id) { i, m in
                        if i > 0 { Divider().overlay(Theme.line.opacity(0.7)) }
                        materialRow(m, data)
                    }
                }
                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(Theme.line))
            }
        }
        .card(padding: 20)
    }

    private func materialRow(_ m: ClassStudyData.Material, _ data: ClassStudyData) -> some View {
        let icon = ["slides": "rectangle.on.rectangle", "reading": "book", "old_exam": "graduationcap"][m.kind] ?? "doc.text"
        return HStack(spacing: 10) {
            Image(systemName: icon).foregroundStyle(Theme.ink.opacity(0.45)).frame(width: 22).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(m.title).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text((m.usable ? "\(m.words.formatted()) words" : m.note) + (!m.filename.isEmpty && m.filename != m.title ? " · \(m.filename)" : ""))
                    .font(.caption).foregroundStyle(m.usable ? Theme.ink.opacity(0.55) : Theme.danger).lineLimit(2)
            }
            Spacer(minLength: 4)
            Menu {
                Picker("Kind", selection: Binding(get: { m.kind }, set: { k in
                    Task {
                        _ = try? await APIClient.shared?.ok("PATCH", "/materials/\(m.id)", json: ["kind": k])
                        await load()
                    }
                })) {
                    ForEach(data.kindList, id: \.0) { Text($0.1).tag($0.0) }
                }
                if m.has_file {
                    Button { Task { await open(m) } } label: { Label("Open or save the file", systemImage: "square.and.arrow.up") }
                }
                Button(role: .destructive) { removing = m } label: { Label("Remove", systemImage: "trash") }
            } label: {
                HStack(spacing: 4) {
                    Text(m.kind_label).font(.caption.weight(.semibold))
                    Image(systemName: "ellipsis").font(.caption.weight(.bold))
                }
                .foregroundStyle(Theme.ink.opacity(0.6))
                .padding(.horizontal, 10).frame(minHeight: 36)
                .background(Theme.ink.opacity(0.06), in: Capsule())
            }
            .accessibilityLabel("\(m.title): \(m.kind_label). Options")
        }
        .padding(.horizontal, 12).padding(.vertical, 8)
    }

    private func load() async {
        do {
            data = try await APIClient.shared?.get("/classes/\(klass.id)/study", as: ClassStudyData.self)
        } catch {
            self.error = "Couldn't load study guides."
        }
    }

    private func upload(_ urls: [URL]) async {
        guard let api = APIClient.shared, !urls.isEmpty else { return }
        uploading = true
        error = nil
        defer { uploading = false }
        let boundary = "CourseLoad-\(UUID().uuidString)"
        var body = Data()
        func add(_ s: String) { body.append(s.data(using: .utf8)!) }
        for url in urls {
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let data = try? Data(contentsOf: url) else { continue }
            let name = url.lastPathComponent.replacingOccurrences(of: "\"", with: "'")
            let type = UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
            add("--\(boundary)\r\nContent-Disposition: form-data; name=\"files\"; filename=\"\(name)\"\r\nContent-Type: \(type)\r\n\r\n")
            body.append(data)
            add("\r\n")
        }
        add("--\(boundary)\r\nContent-Disposition: form-data; name=\"kind\"\r\n\r\n\(kind)\r\n--\(boundary)--\r\n")
        do {
            let r = try await api.send("POST", "/classes/\(klass.id)/materials", body: body, contentType: "multipart/form-data; boundary=\(boundary)")
            guard r.ok else { throw APIError.http(r.status, r.detail) }
            await load()
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Upload failed."
        }
    }

    private func open(_ m: ClassStudyData.Material) async {
        guard let r = try? await APIClient.shared?.ok("GET", "/materials/\(m.id)/file") else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent((m.filename.isEmpty ? m.title : m.filename).replacingOccurrences(of: "/", with: "-"))
        try? r.data.write(to: url)
        shareFile = SharedFile(url: url)
    }
}

private struct PasteMaterialSheet: View {
    var kinds: [(String, String)]
    var onSave: (String, String, String) async -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var text = ""
    @State private var kind = "notes"
    @State private var error: String?
    @State private var saving = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    InputField(label: "Name", text: $title, prompt: "Chapter 4 reading")
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Kind")
                        Picker("Kind", selection: $kind) { ForEach(kinds, id: \.0) { Text($0.1).tag($0.0) } }
                            .pickerStyle(.menu).tint(Theme.ink)
                    }
                    InputField(label: "Text", text: $text, prompt: "Paste the text here", axis: .vertical)
                    if let error { Text(error).font(.subheadline).foregroundStyle(Theme.danger) }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle("Paste text")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") {
                        Task {
                            saving = true
                            error = await onSave(title, text, kind)
                            saving = false
                            if error == nil { dismiss() }
                        }
                    }
                    .fontWeight(.semibold)
                    .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty || text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .presentationBackground(Theme.surface)
    }
}
