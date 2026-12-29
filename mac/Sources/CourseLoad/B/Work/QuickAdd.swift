import SwiftUI

/// The + button: a line like "Bio lab report Thu 11:59" becomes an assignment.
struct QuickAdd: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @State private var text = ""
    @State private var classId: String?
    @State private var named: String?
    @State private var day: Date?
    @State private var clock: String?
    @State private var kind: AssignmentKind?
    @State private var problem: String?
    @State private var saving = false
    @FocusState private var focused: Bool

    var body: some View {
        let classes = store.visibleClasses
        let p = QuickAddParser.parse(text, classes: classes.map { .init(id: $0.id, name: $0.name, classNumber: $0.class_number, nicknames: $0.nicknames, meetingDays: $0.meeting_days) })
        let here: String? = if case .klass(let id) = nav.page { id } else { nil }
        let klass = store.klass(classId ?? p.classId ?? here), due = day.map(Day.string) ?? p.dueDate, type = kind ?? AssignmentKind(p.type)
        let time = clock ?? p.dueTime
        let title = named ?? (!p.title.isEmpty ? p.title : p.found.contains(.type) ? type.label : "")
        VStack(alignment: .leading, spacing: 15) {
            Text("New assignment").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            TextField("Describe the assignment", text: $text, prompt: Text("")).modifier(Hint(text: "Bio lab report Thu 11:59", empty: text.isEmpty)).textFieldStyle(.plain).font(.system(size: 17)).foregroundStyle(Ink.ink).focused($focused)
                .padding(.horizontal, 14).frame(height: 44).background(Color(0xFFFFFF, 0x0F111B).opacity(0.55), in: .rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(focused ? Ink.accent : Ink.ink.opacity(0.18), lineWidth: focused ? 2 : 1) }
                .onSubmit { save(title, klass, due, time, p, type) }.onChange(of: text) { problem = nil }
            VStack(spacing: 9) {
                FormLine(name: "Title") { FormField(hint: "What is it?", text: Binding(get: { title }, set: { named = $0.isEmpty ? nil : $0; problem = nil }), submit: { save(title, klass, due, time, p, type) }) }
                FormLine(name: "Class") { FormMenu(name: "Class", items: FormMenu.classes(classes, none: "Pick a class"), choice: klass?.id ?? "", wide: true) { classId = $0.isEmpty ? nil : $0; problem = nil } }
                FormLine(name: "Due") {
                    HStack(spacing: 8) {
                        DatePill(date: due, name: "Due date") { day = Day.date($0); problem = nil }
                        TimePill(time: time, name: "Due time", none: nil) { clock = $0 }.frame(width: 110)
                    }
                }
                FormLine(name: "Type") { FormMenu(name: "Type", items: FormMenu.kinds, choice: type.rawValue, wide: true) { kind = AssignmentKind($0) } }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(Ink.late) }
            HStack {
                Spacer()
                Button("Cancel") { nav.adding = false }.controlSize(.large).keyboardShortcut(.cancelAction)
                Button { save(title, klass, due, time, p, type) } label: { Text("Add").modifier(OnFill()) }.buttonStyle(.glassProminent).controlSize(.large).disabled(saving)
            }
        }
        .padding(22).frame(width: 420)
        .background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        .onAppear { focused = true }
    }

    private func save(_ title: String, _ klass: ClassInfo?, _ due: String, _ time: String, _ p: QuickAddResult, _ type: AssignmentKind) {
        guard !title.isEmpty, let klass, !due.isEmpty else { problem = title.isEmpty ? "Type what the assignment is." : klass == nil ? "Pick a class." : "Pick a due date."; return }
        guard !saving else { return }
        saving = true
        Task {
            defer { saving = false }
            guard let a = await store.create(classId: klass.id, ["title": title, "due_date": due, "due_time": time, "type": type.rawValue, "points": p.points]) else {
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
            .padding(.horizontal, 20).frame(minHeight: 44).background(Ink.under, in: .capsule).glassEffect(.regular, in: .capsule)
            .padding(.bottom, 26).transition(.move(edge: .bottom).combined(with: .opacity))
            .task(id: n.id) { try? await Task.sleep(for: .seconds(n.action != nil ? 7 : n.isError ? 6 : 4)); if store.notice?.id == n.id { store.notice = nil } }
            .accessibilityAddTraits(.updatesFrequently)
        }
    }
}
