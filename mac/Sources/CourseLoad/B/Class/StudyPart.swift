import SwiftUI

/// Studying for the class's tests, and the files study guides can use.
struct StudyPart: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    var klass: ClassInfo
    @ObservedObject var data: ClassData
    var narrow: Bool
    @State private var pasting = false

    /// What each lecture day is called: its recording's name, or its number.
    private var names: [String: String] {
        var n = Dictionary(data.schedule(klass).compactMap { r in r.number.map { (r.date, "Lecture \($0)") } }, uniquingKeysWith: { a, _ in a })
        for r in data.recs ?? [] where !r.title.isEmpty { n[r.date] = r.title }
        return n
    }

    var body: some View {
        let tests = store.assignments.filter { $0.class_id == klass.id && ($0.kind == .exam || $0.kind == .quiz) }.sorted { StudyPlan.takeDay($0) < StudyPlan.takeDay($1) }
        let ahead = tests.filter { !$0.isDone && StudyPlan.takeDay($0) >= Day.today }, past = tests.filter { t in !ahead.contains { $0.id == t.id } }.reversed()
        let sides = narrow ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        sides {
            Panel(title: "Tests") {
                if tests.isEmpty { Text("No tests yet. Add an assignment with the type Exam or Quiz, and its study guide and plan go here.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true).padding(.horizontal, 4).padding(.vertical, 6) }
                ForEach(ahead) { a in TestRow(a: a, exam: data.study?.exams.first { $0.id == a.id }) }
                if !past.isEmpty {
                    Text("Done").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 4).padding(.top, ahead.isEmpty ? 0 : 8)
                    ForEach(Array(past)) { a in
                        let done = data.study?.exams.first { $0.id == a.id }?.guide?.status == "done"
                        OpenRow(symbol: "checkmark.circle", title: a.title, detail: Day.format(StudyPlan.takeDay(a), "MMMd") + (done ? ". Its guide is still here." : ""), end: done ? "Guide" : "") { if done { nav.go(.guide(a.id)) } else { nav.look(a.id, key: "past:" + a.id) } }
                            .modifier(WorkPopover(a: a, key: "past:" + a.id, edge: .trailing))
                    }
                }
            }
            Panel(title: "Class materials") {
                let all = data.study?.materials ?? [], syllabus = all.filter { $0.kind == "syllabus" }, files = all.filter { $0.kind != "syllabus" }, numbers = names
                Text("Syllabus").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 4)
                FileList(classId: klass.id, files: syllabus) { nav.go(.file($0)) }
                if syllabus.isEmpty { DropSlot(title: "Add the syllabus", hint: "It gets a button at the top of the class", symbol: "list.clipboard") { Materials.choose(klass.id, kind: "syllabus") } }
                Text("Files").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 4).padding(.top, 12)
                Text("Study guides can use these. Files added to a lecture are here too.").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true).padding(.leading, 4)
                FileList(classId: klass.id, files: files, lecture: { numbers[$0] ?? Day.format($0, "MMMd") }, open: { nav.go(.file($0)) }) { f, d in nav.fileBeside = f; nav.lecture(klass.id, d) }
                DropSlot(hint: "Or drop them anywhere on this page") { Materials.choose(klass.id) }
                HStack { Spacer(); Button("Paste Text…", systemImage: "doc.on.clipboard") { pasting = true }.popover(isPresented: $pasting, arrowEdge: .bottom) { PasteText(classId: klass.id) { pasting = false } } }.padding(.top, 5)
            }
            .frame(width: narrow ? nil : 370)
        }
    }
}

private struct TestRow: View {
    @ObservedObject private var store = Store.shared
    var a: Assignment, exam: ClassStudyData.ExamRow?
    var body: some View {
        let day = StudyPlan.takeDay(a), n = Day.between(Day.today, day), s = StudyPlan.sessions(a, in: store.assignments), done = s.filter(\.isDone).count, color = store.klass(a.class_id)?.color
        HStack(alignment: .top, spacing: 14) {
            DayCount(days: n, color: color)
            VStack(alignment: .leading, spacing: 4) {
                Text(a.title).font(.system(size: 16, weight: .semibold)).foregroundStyle(Ink.ink)
                Text(n > 1 ? "\(DayCount.words(n)), \(Day.format(day, "EEEMMMd"))" : DayCount.words(n)).foregroundStyle(Ink.quiet)
                Text(guide).foregroundStyle(exam?.guide?.status == "failed" ? Ink.late : Ink.quiet)
                if !s.isEmpty {
                    HStack(spacing: 5) {
                        ForEach(s.prefix(10)) { x in Capsule().fill(x.isDone ? Ink.tint(color) : Ink.ink.opacity(0.13)).frame(maxWidth: 34).frame(height: 6) }
                        Text("\(done) of \(TopicWords.plural(s.count, "session"))").font(.callout).foregroundStyle(Ink.quiet).padding(.leading, 5).fixedSize()
                    }.padding(.top, 4)
                    if StudyPlan.needsRespread(a, s) { Respread(a: a, sessions: s) }
                }
                HStack(spacing: 10) { GuideButton(a: a, status: exam?.guide?.status); PlanButton(a: a) }.padding(.top, 10)
            }
            Spacer(minLength: 0)
        }
        .padding(14).background(Ink.row, in: .rect(cornerRadius: 13)).modifier(OpensWork(a: a, edge: .trailing, key: "test:" + a.id))
    }
    private var guide: String {
        switch exam?.guide?.status {
        case "done": "Guide written" + (exam?.guide?.built_at.map { " " + Day.format(String($0.prefix(10)), "MMMd") } ?? "")
        case "queued": "Claude is writing its guide"
        case "failed": "Its guide didn't work"
        default: "No guide yet. " + (exam.map { $0.lectures_in_range == 0 ? "" : TopicWords.plural($0.lectures_in_range, "lecture") + " to study" } ?? "")
        }
    }
}

/// Sessions that slipped by, and one button that fits them in again.
struct Respread: View {
    var a: Assignment, sessions: [Assignment]
    @State private var busy = false
    var body: some View {
        let missed = sessions.filter { !$0.isDone && $0.due_date < Day.today }.count
        HStack(spacing: 10) {
            Text(missed > 0 ? "\(TopicWords.plural(missed, "session")) went by unfinished." : "Some sessions are after the test now.").font(.callout).foregroundStyle(Ink.late)
            Button(busy ? "Moving" : "Spread Them Out Again") { busy = true; Task { await Store.shared.respreadStudyPlan(a.id); busy = false } }.disabled(busy)
        }.padding(.top, 2)
    }
}

/// Opens a test's guide, or asks what to put in a new one.
struct GuideButton: View {
    @Environment(Navigator.self) private var nav
    var a: Assignment, status: String?
    @State private var asking = false
    var body: some View {
        Button(status == "done" ? "Open Guide" : status == "queued" ? "Guide Being Written" : "Make a Guide…") { if status == "done" || status == "queued" { nav.open = nil; nav.go(.guide(a.id)) } else { asking = true } }
            .popover(isPresented: $asking, arrowEdge: .bottom) { GuideAsk(examId: a.id, cancel: { asking = false }) { _ in asking = false; nav.go(.guide(a.id)) }.environment(nav).modifier(PopUp(width: 450)) }
    }
}
struct PlanButton: View {
    var a: Assignment
    @State private var open = false
    var body: some View {
        Button(Store.shared.hasStudyPlan(a.id) ? "Study Plan" : "Make a Plan…") { open = true }
            .popover(isPresented: $open, arrowEdge: .bottom) { PlanForm(a: a) { open = false }.modifier(PopUp(width: 390)) }
    }
}
/// The see-through backing and button style every pop-up shares.
struct PopUp: ViewModifier {
    var width: CGFloat
    func body(content: Content) -> some View { content.buttonStyle(ClearGlass()).padding(22).frame(width: width).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) } }
}

private struct PasteText: View {
    var classId: String, done: () -> Void
    @State private var title = ""
    @State private var kind = "notes"
    @State private var text = ""
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add text").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            VStack(spacing: 9) {
                FormLine(name: "Name") { FormField(hint: "like Review sheet", text: $title, starts: true) }
                FormLine(name: "Kind") { FormMenu(name: "Kind", items: Materials.kinds.map { ($0.0, $0.1, Materials.symbol($0.0)) }, choice: kind, wide: true) { kind = $0 } }
            }
            TextEditor(text: $text).font(.system(size: 13)).scrollContentBackground(.hidden).foregroundStyle(Ink.ink).frame(height: 190).padding(8).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 12)).accessibilityLabel("Text")
            HStack { Spacer(); Button("Cancel", action: done).keyboardShortcut(.cancelAction); Button(action: save) { MainLabel("Add") }.buttonStyle(.glassProminent).disabled(busy || [title, text].contains { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }) }.controlSize(.large)
        }
        .modifier(PopUp(width: 450))
    }
    private func save() {
        busy = true
        Task {
            defer { busy = false }
            do { try await APIClient.shared?.ok("POST", "/classes/\(classId)/materials/text", json: ["title": title, "kind": kind, "text": text]); NotificationCenter.default.post(name: .materialsChanged, object: classId); done() } catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }
}
