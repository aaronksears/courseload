import SwiftUI

/// Study sessions before a test: how many, how long, and where they'd land, before anything is added.
struct PlanForm: View {
    @ObservedObject private var store = Store.shared
    var a: Assignment
    var done: () -> Void
    @State private var form: StudyPlan.Form
    @State private var preview: [Store.PlanPreview.Session]?
    @State private var problem: String?
    @State private var saving = false
    init(a: Assignment, done: @escaping () -> Void) { self.a = a; self.done = done; _form = State(initialValue: StudyPlan.defaults(a)) }

    var body: some View {
        let mine = StudyPlan.sessions(a, in: store.assignments), n = preview?.count ?? form.sessions
        VStack(alignment: .leading, spacing: 14) {
            Text("Study plan for \(a.title)").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink).lineLimit(2).fixedSize(horizontal: false, vertical: true)
            if !mine.isEmpty {
                Text("\(mine.filter(\.isDone).count) of \(TopicWords.plural(mine.count, "session")) done. A new plan keeps the finished ones and replaces the rest.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                if StudyPlan.needsRespread(a, mine) { Respread(a: a, sessions: mine) }
            }
            VStack(spacing: 9) {
                FormLine(name: "Test day") { DatePill(date: form.take, name: "Test day") { form.take = $0 } }
                FormLine(name: "Opens") {
                    // For a take-home or online test you can start any time after some day.
                    if form.windowStart.isEmpty { Button("No Window") { form.windowStart = Day.add(-3, to: a.due_date) }.help("For a test you can take any time from some day on") } else { HStack(spacing: 8) { DatePill(date: form.windowStart, name: "Window opens") { form.windowStart = $0 }; Button("Clear") { form.windowStart = "" } } }
                }
                FormLine(name: "Start") { DatePill(date: form.start, name: "Start studying") { form.start = $0 } }
                FormLine(name: "Sessions") { LengthPill(text: "\(form.sessions)", less: { form.sessions = max(1, form.sessions - 1) }, more: { form.sessions = min(30, form.sessions + 1) }) }
                FormLine(name: "Each") { LengthPill(text: BlockTime.duration(form.minutes), less: { form.minutes = max(5, form.minutes - 5) }, more: { form.minutes = min(600, form.minutes + 5) }) }
                FormLine(name: "Topics", tall: true) { FormField(hint: "One per line, or leave it empty", text: $form.topics, lines: 3...5) }
            }
            Text("On your planner").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet)
            if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) } else if let preview {
                ScrollView {
                    VStack(spacing: 7) { ForEach(Array(preview.enumerated()), id: \.offset) { _, s in HStack { Text(Day.format(s.date, "EEEMMMd")).foregroundStyle(Ink.quiet).monospacedDigit().frame(width: 92, alignment: .leading); Text(s.title.replacingOccurrences(of: a.title + " · ", with: "")).fontWeight(.medium).foregroundStyle(Ink.ink).lineLimit(1); Spacer(minLength: 0) } } }
                }.scrollIndicators(.never).modifier(EdgeFade(depth: 18)).frame(height: min(170, CGFloat(preview.count) * 24))
                Text(preview.count < form.sessions ? "Only \(TopicWords.plural(preview.count, "day")) fit before the test, so that's how many you get." : "They go on your lightest days.").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
            } else { ProgressView().controlSize(.small) }
            HStack {
                Spacer()
                Button("Cancel", action: done).keyboardShortcut(.cancelAction)
                Button { save() } label: { MainLabel(mine.contains { !$0.isDone } ? "Replace the Plan" : "Add \(TopicWords.plural(n, "Session"))") }.buttonStyle(.glassProminent).disabled(saving || preview == nil || problem != nil)
            }.controlSize(.large)
        }
        .task(id: form) {
            try? await Task.sleep(for: .milliseconds(250)); guard !Task.isCancelled else { return }
            do { let p = try await store.previewStudyPlan(a.id, request); if !Task.isCancelled { preview = p; problem = nil } } catch { if !Task.isCancelled { preview = nil; problem = error.localizedDescription } }
        }
    }
    private var request: [String: Any] {
        ["take_date": form.take, "start_date": form.start, "sessions": form.sessions, "minutes": form.minutes, "topics": form.topics.split(separator: "\n", omittingEmptySubsequences: false).map(String.init),
         "window_start": form.windowStart.isEmpty ? NSNull() : form.windowStart as Any, "skip_weekdays": StudyPlan.skipWeekdays, "today": Day.today]
    }
    private func save() {
        saving = true
        Task { let ok = await store.saveStudyPlan(a.id, request); saving = false; if ok { done() } else { problem = store.notice?.text ?? "Couldn't save the plan."; store.notice = nil } }
    }
}
