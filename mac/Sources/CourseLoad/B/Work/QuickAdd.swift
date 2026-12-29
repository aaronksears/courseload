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
    // More options
    @State private var more = false
    @State private var templateId = ""
    @State private var plan: String?
    @State private var points: String?
    @State private var notes = ""
    @State private var freq = Recurrence.Freq.none
    @State private var on: Set<Int> = []
    @State private var until = ""
    /// Naming a new template made from what's here.
    @State private var keeping = false
    @State private var keepName = ""

    var body: some View {
        let classes = store.visibleClasses
        let p = QuickAddParser.parse(text, classes: classes.map { .init(id: $0.id, name: $0.name, classNumber: $0.class_number, nicknames: $0.nicknames, meetingDays: $0.meeting_days) })
        let here: String? = if case .klass(let id) = nav.page { id } else { nil }
        let klass = store.klass(classId ?? p.classId ?? here), due = day.map(Day.string) ?? p.dueDate, type = kind ?? AssignmentKind(p.type)
        let time = clock ?? p.dueTime
        let title = named ?? (!p.title.isEmpty ? p.title : p.found.contains(.type) ? type.label : "")
        VStack(alignment: .leading, spacing: 15) {
            HStack {
                Text("New assignment").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
                Spacer()
                if !store.templates.isEmpty { FormMenu(name: "Template", items: [("", "No template", "minus")] + store.templates.map { ($0.id, $0.name, AssignmentKind($0.type).symbol) }, choice: templateId) { use($0) } }
            }
            TextField("Describe the assignment", text: $text, prompt: Text("")).modifier(Hint(text: "like Bio lab report Thu 11:59", empty: text.isEmpty)).textFieldStyle(.plain).font(.system(size: 17)).foregroundStyle(Ink.ink).focused($focused)
                .padding(.horizontal, 14).frame(height: 44).background(Color(0xFFFFFF, 0x0F111B).opacity(0.55), in: .rect(cornerRadius: 16)).overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(focused ? Ink.accent : Ink.ink.opacity(0.18), lineWidth: focused ? 2 : 1) }
                .onSubmit { save(title, klass, due, time, p, type) }.onChange(of: text) { problem = nil }
            VStack(spacing: 9) {
                FormLine(name: "Title") { FormField(hint: "What is it?", text: Binding(get: { title }, set: { named = $0.isEmpty ? nil : $0; problem = nil }), submit: { save(title, klass, due, time, p, type) }) }
                FormLine(name: "Class") { FormMenu(name: "Class", items: FormMenu.classes(classes, none: "Pick a class"), choice: klass?.id ?? "", wide: true) { classId = $0.isEmpty ? nil : $0; problem = nil } }
                FormLine(name: "Due") {
                    HStack(spacing: 8) {
                        DatePill(date: due, name: "Due date") { day = Day.date($0); problem = nil }
                        TimePill(time: time, name: "Due time", none: nil) { clock = $0 }.frame(width: 126)
                    }
                }
                FormLine(name: "Type") { FormMenu(name: "Type", items: FormMenu.kinds, choice: type.rawValue, wide: true) { kind = AssignmentKind($0) } }
                if let t = template, let n = t.subtasks, !n.isEmpty { Text("Starts with \(Settle.many(n.count, "step")): \(n.map(\.title).joined(separator: ", "))").font(.callout).foregroundStyle(Ink.quiet).lineLimit(2).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 74) }
                if more { options(due, time, type, p) }
            }
            if let problem { Label(problem, systemImage: "exclamationmark.circle").foregroundStyle(Ink.late) }
            HStack {
                Button(more ? "Fewer Options" : "More Options") { withAnimation(.snappy(duration: 0.25)) { more.toggle() } }.controlSize(.large)
                Spacer()
                Button("Cancel") { nav.adding = false }.controlSize(.large).keyboardShortcut(.cancelAction)
                Button { save(title, klass, due, time, p, type) } label: { MainLabel(freq == .none || until.isEmpty || due.isEmpty ? "Add" : "Add \(dates(due).count)") }.modifier(MainButton()).disabled(saving)
            }
        }
        .padding(22).frame(width: 440)
        .background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) }
        .onAppear { focused = true }
    }

    @ViewBuilder private func options(_ due: String, _ time: String, _ type: AssignmentKind, _ p: QuickAddResult) -> some View {
        FormLine(name: "Do it by") { DateOrNone(date: Binding(get: { planned(due) }, set: { plan = $0 }), none: "The day it's due", name: "Do it by") }
        FormLine(name: "Points") { FormField(hint: "like 100", text: Binding(get: { points ?? p.points }, set: { points = $0 })) }
        FormLine(name: "Repeats") { FormMenu(name: "Repeats", items: Recurrence.Freq.allCases.map { ($0.rawValue, $0.label, $0 == .none ? "minus" : "repeat") }, choice: freq.rawValue, wide: true) { freq = Recurrence.Freq(rawValue: $0) ?? .none; problem = nil; if freq != .none, until.isEmpty, !due.isEmpty { until = Day.add(28, to: due) } } }
        if freq != .none {
            if freq.isWeekly { FormLine(name: "On") { HStack(spacing: 7) { ForEach([6, 0, 1, 2, 3, 4, 5], id: \.self) { i in DayDot(name: Recurrence.weekdayLetters[i], on: weekdays(due).contains(i)) { var d = weekdays(due); if d.contains(i) { d.remove(i) } else { d.insert(i) }; if !d.isEmpty { on = d } } } } } }
            FormLine(name: "Until") { DatePill(date: until, name: "Until", none: "Pick the last day") { until = $0; problem = nil } }
            Text(series(due)).font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).padding(.leading, 74)
        }
        FormLine(name: "Notes", tall: true) { FormField(hint: "Instructions, links, page numbers", text: $notes, lines: 3...6) }
        FormLine(name: "Template") {
            if keeping {
                HStack(spacing: 8) { FormField(hint: "Name it, like Lab report", text: $keepName, starts: true); Button("Save") { keep(due, time, type, p) }.disabled(keepName.trimmingCharacters(in: .whitespaces).isEmpty) }
            } else { Button("Save as a Template...") { keeping = true } }
        }
    }

    private var template: AssignmentTemplate? { store.templates.first { $0.id == templateId } }
    /// Fills in what the template knows. A name you've already typed stays.
    private func use(_ id: String) {
        let was = template
        templateId = id; problem = nil
        guard let t = template else { return }
        func some(_ s: String?) -> String? { s.flatMap { $0.isEmpty ? nil : $0 } }
        if text.isEmpty, named == nil || named == some(was?.title) ?? was?.name { named = some(t.title) ?? t.name }
        kind = AssignmentKind(t.type)
        if let x = some(t.due_time) { clock = x }
        if let x = some(t.points) { points = x }
        if let x = some(t.description) { notes = x }
        plan = nil
    }
    /// The day to do it by: yours, or as early as the template says.
    private func planned(_ due: String) -> String { plan ?? (due.isEmpty ? "" : (template?.lead_days).flatMap { $0 > 0 ? Day.add(-$0, to: due) : nil } ?? "") }
    private func weekdays(_ due: String) -> Set<Int> { on.isEmpty ? Day.date(due).map { [Recurrence.pyWeekday($0)] } ?? [] : on }
    private func dates(_ due: String) -> [Date] { guard let a = Day.date(due), let b = Day.date(until) else { return [] }; return Recurrence.dates(from: a, freq, until: b, weekdays: weekdays(due).sorted()) }
    private func series(_ due: String) -> String {
        let d = dates(due); guard let last = d.last else { return "Pick a due date and a last day." }
        return "Makes \(Settle.many(d.count, "assignment"))\(d.count >= Recurrence.maxOccurrences ? ", the most at once" : ""), the last due \(Day.inline(Day.string(last))). Put {n} in the title to number them, like Quiz {n}."
    }
    private func keep(_ due: String, _ time: String, _ type: AssignmentKind, _ p: QuickAddResult) {
        let by = planned(due)
        let body: [String: Any] = ["name": keepName.trimmingCharacters(in: .whitespaces), "title": "", "type": type.rawValue, "points": points ?? p.points, "due_time": time, "description": notes,
                                   "lead_days": by.isEmpty || due.isEmpty ? 0 : max(0, Day.between(by, due)), "subtasks": (template?.subtasks ?? []).map { ["title": $0.title] }]
        Task { if let t = await store.saveTemplate(id: nil, body) { templateId = t.id; keeping = false; keepName = ""; store.say("Saved the \(t.name) template.") } else { problem = store.notice?.text ?? "Couldn't save the template."; store.notice = nil } }
    }

    private func save(_ title: String, _ klass: ClassInfo?, _ due: String, _ time: String, _ p: QuickAddResult, _ type: AssignmentKind) {
        guard !title.isEmpty, let klass, !due.isEmpty else { problem = title.isEmpty ? "Type what the assignment is." : klass == nil ? "Pick a class." : "Pick a due date."; return }
        if freq != .none, until.isEmpty || until < due { problem = until.isEmpty ? "Pick the last day it repeats." : "The last day comes before the first one is due."; return }
        guard !saving else { return }
        var body: [String: Any] = ["title": title, "due_date": due, "due_time": time, "type": type.rawValue, "points": (points ?? p.points).trimmingCharacters(in: .whitespaces)]
        if !notes.isEmpty { body["description"] = notes }
        let by = planned(due); if !by.isEmpty { body["preferred_date"] = by }
        saving = true
        Task {
            defer { saving = false }
            var made: [Assignment] = []
            if freq != .none {
                body["repeat"] = ["freq": freq.rawValue, "weekdays": weekdays(due).sorted(), "until": until] as [String: Any]; body["template_id"] = templateId.isEmpty ? NSNull() : templateId as Any
                made = await store.createSeries(classId: klass.id, body)
            } else if !templateId.isEmpty { made = [await store.applyTemplate(templateId, classId: klass.id, body)].compactMap { $0 } } else { made = [await store.create(classId: klass.id, body)].compactMap { $0 } }
            guard let a = made.first else { problem = store.notice?.text ?? "Couldn't add that one."; store.notice = nil; return }
            nav.adding = false; nav.picked = a.id
            store.say(made.count == 1 ? "Added \(a.title) to \(klass.name), due \(Day.inline(a.due_date))." : "Added \(made.count) assignments to \(klass.name).", action: "Undo") { Task { for x in made { _ = await store.delete(x.id) } } }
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
