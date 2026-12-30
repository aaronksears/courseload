import SwiftUI

/// Setups you use a lot, like a lab report with its usual steps.
struct TemplatesTab: View {
    @ObservedObject private var store = Store.shared
    @State private var editing: Draft?
    struct Draft: Identifiable {
        let id = UUID()
        var saved: String?
        var name = ""
        var type = "homework"
        var title = ""
        var points = ""
        var time = ""
        var lead = 0
        var notes = ""
        var steps: [Step] = []
        struct Step: Identifiable { let id = UUID(); var text: String }
        init() {}
        init(_ name: String, _ type: String, _ lead: Int, _ steps: [String]) { self.name = name; self.type = type; self.lead = lead; self.steps = steps.map { .init(text: $0) } }
        init(_ t: AssignmentTemplate) {
            self.init(t.name, t.type ?? "homework", t.lead_days ?? 0, (t.subtasks ?? []).map(\.title))
            saved = t.id; title = t.title ?? ""; points = t.points ?? ""; time = t.due_time ?? ""; notes = t.description ?? ""
        }
    }
    private static let ideas = [
        Draft("Lab report", "project", 1, ["Read the lab handout", "Collect and organize data", "Draft methods and results", "Write the discussion", "Proofread and submit"]),
        Draft("Essay", "project", 2, ["Pick a topic and thesis", "Gather sources", "Outline", "Write a first draft", "Revise", "Check citations and submit"]),
        Draft("Problem set", "homework", 0, ["Read through every problem", "Do the ones you know", "Get help on the hard ones", "Write up and double-check"]),
        Draft("Presentation", "project", 1, ["Outline the talk", "Build the slides", "Write speaker notes", "Practice out loud twice"]),
        Draft("Reading response", "reading", 0, ["Do the reading", "Note two quotes", "Write the response"]),
    ]
    var body: some View {
        let ideas = Self.ideas.filter { i in !store.templates.contains { $0.name.lowercased() == i.name.lowercased() } }
        Panel(title: "Your templates") {
            Say("Pick one when you add an assignment, and it starts with these details and steps.")
            ForEach(store.templates) { t in
                let k = AssignmentKind(t.type)
                OpenRow(symbol: k.symbol, title: t.name, detail: Self.line(t), end: "", quiet: false) { editing = Draft(t) }
                    .contextMenu { Button("Edit...") { editing = Draft(t) } }
            }
            HStack(spacing: 10) { Button("New Template...") { editing = Draft() }; Spacer() }.padding(.top, 5)
        }
        .sheet(item: $editing) { TemplateEditor(start: $0) }
        if !ideas.isEmpty {
            Panel(title: "Ideas") {
                Say("Look one over and change what you like before you save it.")
                ForEach(ideas) { d in SetRow(title: d.name, hint: d.steps.map(\.text).joined(separator: ", ")) { Button("Use...") { editing = d } } }
            }
        }
    }
    private static func line(_ t: AssignmentTemplate) -> String {
        var b = [AssignmentKind(t.type).label]
        if let n = t.subtasks?.count, n > 0 { b.append(Settle.many(n, "step")) }
        if let x = Day.time(t.due_time) { b.append("due at \(x)") }
        if let l = t.lead_days, l > 0 { b.append("done \(Settle.many(l, "day")) early") }
        return b.joined(separator: ", ")
    }
}

private struct TemplateEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    @State private var d: TemplatesTab.Draft
    @State private var step = ""
    @State private var saving = false
    @State private var deleting = false
    @State private var problem: String?
    init(start: TemplatesTab.Draft) { _d = State(initialValue: start) }
    var body: some View {
        SetSheet(title: d.saved == nil ? "New template" : "Edit template") {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    FormLine(name: "Name") { FormField(hint: "like Lab report", text: $d.name, starts: d.saved == nil) }
                    FormLine(name: "Type") { FormMenu(name: "Type", items: FormMenu.kinds, choice: d.type, wide: true) { d.type = $0 } }
                    FormLine(name: "Title") { FormField(hint: "Same as the template's name", text: $d.title) }
                    FormLine(name: "Due at") { HStack(spacing: 8) { TimePill(time: d.time, name: "Due time", none: "No time") { d.time = $0 }; FormField(hint: "Points", text: $d.points).frame(width: 110) } }
                    FormLine(name: "Finish") { LengthPill(text: d.lead == 0 ? "On the day it's due" : "\(Settle.many(d.lead, "day")) early", less: { d.lead = max(0, d.lead - 1) }, more: { d.lead = min(60, d.lead + 1) }, unit: "1 day") }
                    FormLine(name: "Notes", tall: true) { FormField(hint: "Rubric reminders, where to submit", text: $d.notes, lines: 3...6) }
                    Text("Steps").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.top, 8)
                    ForEach($d.steps) { $s in
                        let i = d.steps.firstIndex { $0.id == s.id } ?? 0
                        HStack(spacing: 4) {
                            FormField(hint: "Step \(i + 1)", text: $s.text)
                            Button("Move Up", systemImage: "chevron.up") { withAnimation(.snappy(duration: 0.2)) { d.steps.swapAt(i, i - 1) } }.disabled(i == 0)
                            Button("Move Down", systemImage: "chevron.down") { withAnimation(.snappy(duration: 0.2)) { d.steps.swapAt(i, i + 1) } }.disabled(i == d.steps.count - 1)
                            Button("Remove", systemImage: "xmark") { withAnimation(.snappy(duration: 0.2)) { d.steps.removeAll { $0.id == s.id } } }
                        }.labelStyle(.iconOnly).buttonStyle(InPill()).frame(height: 32)
                    }
                    HStack(spacing: 8) { FormField(hint: "Add a step", text: $step, submit: add); Button("Add", action: add).disabled(step.trimmingCharacters(in: .whitespaces).isEmpty) }
                }.padding(.horizontal, 3).padding(.vertical, 2)
            }
            .scrollIndicators(.never).modifier(EdgeFade(depth: 20)).frame(maxHeight: 480).padding(.horizontal, -3)
            if let problem { Say(problem, bad: true) }
        } buttons: {
            if d.saved != nil { Button("Delete", role: .destructive) { deleting = true } }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button { save() } label: { MainLabel(d.saved == nil ? "Add Template" : "Save") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(saving || d.name.trimmingCharacters(in: .whitespaces).isEmpty)
        }
        .confirmationDialog("Delete \(d.name)?", isPresented: $deleting) { Button("Delete", role: .destructive) { Task { if let id = d.saved { await store.deleteTemplate(id) }; dismiss() } } } message: { Text("Assignments made from it keep their steps.") }
    }
    private func add() { let s = step.trimmingCharacters(in: .whitespaces); guard !s.isEmpty else { return }; withAnimation(.snappy(duration: 0.2)) { d.steps.append(.init(text: s)) }; step = "" }
    private func save() {
        add(); saving = true
        let steps = d.steps.map { $0.text.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        let body: [String: Any] = ["name": d.name.trimmingCharacters(in: .whitespaces), "title": d.title.trimmingCharacters(in: .whitespaces), "type": d.type, "points": d.points, "due_time": d.time, "lead_days": d.lead, "description": d.notes, "subtasks": steps.map { ["title": $0] }]
        Task { if await store.saveTemplate(id: d.saved, body) != nil { dismiss() } else { problem = store.notice?.text ?? "Couldn't save it."; store.notice = nil }; saving = false }
    }
}
