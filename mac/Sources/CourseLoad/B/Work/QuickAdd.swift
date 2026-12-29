import SwiftUI

/// The + button: a line like "Bio lab report Thu 11:59" becomes an assignment.
struct QuickAdd: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @State private var text = ""
    @State private var classId: String?
    @State private var day: Date?
    @State private var kind: AssignmentKind?
    @State private var problem: String?
    @State private var saving = false
    @FocusState private var focused: Bool

    var body: some View {
        let classes = store.visibleClasses
        let p = QuickAddParser.parse(text, classes: classes.map { .init(id: $0.id, name: $0.name, classNumber: $0.class_number, nicknames: $0.nicknames, meetingDays: $0.meeting_days) })
        let here: String? = if case .klass(let id) = nav.page { id } else { nil }
        let klass = store.klass(classId ?? p.classId ?? here), due = day.map(Day.string) ?? p.dueDate, type = kind ?? AssignmentKind(p.type)
        let title = !p.title.isEmpty ? p.title : p.found.contains(.type) ? type.label : ""
        VStack(alignment: .leading, spacing: 15) {
            Text("New assignment").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            TextField("Describe the assignment", text: $text, prompt: Text("")).modifier(Hint(text: "Bio lab report Thu 11:59", empty: text.isEmpty)).textFieldStyle(.plain).font(.system(size: 17)).foregroundStyle(Ink.ink).focused($focused)
                .padding(.horizontal, 13).frame(height: 42).background(Ink.row, in: .rect(cornerRadius: 12)).overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(focused ? Ink.accent : Ink.line, lineWidth: focused ? 2 : 1) }
                .onSubmit { save(title, klass, due, p, type) }.onChange(of: text) { problem = nil }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow { label("Title"); Text(title.isEmpty ? "What is it?" : title).foregroundStyle(title.isEmpty ? Ink.quiet : Ink.ink).fontWeight(.medium) }
                GridRow {
                    label("Class")
                    Picker("", selection: Binding(get: { klass?.id ?? "" }, set: { classId = $0.isEmpty ? nil : $0 })) { Text("Pick a class").tag(""); ForEach(classes) { Text($0.name).tag($0.id) } }.labelsHidden().fixedSize()
                }
                GridRow {
                    label("Due")
                    HStack {
                        if due.isEmpty { Button("Pick a date") { day = Date() } } else { DatePicker("", selection: Binding(get: { Day.date(due) ?? Date() }, set: { day = $0 }), displayedComponents: .date).labelsHidden() }
                        if !due.isEmpty, let t = Day.time(p.dueTime) { Text("at " + t).foregroundStyle(Ink.quiet) }
                    }
                }
                GridRow { label("Type"); Picker("", selection: Binding(get: { type }, set: { kind = $0 })) { ForEach(AssignmentKind.allCases) { Text($0.label).tag($0) } }.labelsHidden().fixedSize() }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(Ink.late) }
            HStack {
                Spacer()
                Button("Cancel") { nav.adding = false }.controlSize(.large).keyboardShortcut(.cancelAction)
                Button { save(title, klass, due, p, type) } label: { Text("Add").foregroundStyle(Ink.onAccent) }.buttonStyle(.borderedProminent).controlSize(.large).disabled(saving)
            }
        }
        .padding(22).frame(width: 400)
        .background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        .onAppear { focused = true }
    }
    private func label(_ t: String) -> some View { Text(t).foregroundStyle(Ink.quiet) }

    private func save(_ title: String, _ klass: ClassInfo?, _ due: String, _ p: QuickAddResult, _ type: AssignmentKind) {
        guard !title.isEmpty, let klass, !due.isEmpty else { problem = title.isEmpty ? "Type what the assignment is." : klass == nil ? "Pick a class." : "Pick a due date."; return }
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            guard let a = await store.create(classId: klass.id, ["title": title, "due_date": due, "due_time": p.dueTime, "type": type.rawValue, "points": p.points]) else {
                problem = store.notice?.text ?? "Couldn't add that one."; store.notice = nil; return
            }
            nav.adding = false; nav.picked = a.id
            store.say("Added \(a.title) to \(klass.name), due \(Day.inline(a.due_date)).", action: "Undo") { Task { _ = await store.delete(a.id) } }
        }
    }
}

/// A short message at the bottom of the window: what couldn't be saved, or a way to take something back.
struct NoticeBar: View {
    @ObservedObject private var store = Store.shared
    var body: some View {
        if let n = store.notice {
            HStack(spacing: 12) {
                if n.isError { Image(systemName: "exclamationmark.circle.fill").foregroundStyle(Ink.late) }
                Text(n.text).font(.body.weight(.medium)).foregroundStyle(Ink.ink)
                if let act = n.action { Button(act.label) { act.run(); store.notice = nil }.buttonStyle(.link) }
            }
            .padding(.horizontal, 20).frame(minHeight: 44).background(Color(0xFFFFFF, 0x1F2130).opacity(0.6), in: .capsule).glassEffect(.regular, in: .capsule)
            .padding(.bottom, 26).transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: n.id) { try? await Task.sleep(for: .seconds(n.action != nil ? 7 : n.isError ? 6 : 4)); if store.notice?.id == n.id { store.notice = nil } }
            .accessibilityAddTraits(.updatesFrequently)
        }
    }
}
