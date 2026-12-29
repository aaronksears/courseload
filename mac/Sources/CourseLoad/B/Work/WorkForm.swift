import SwiftUI

/// Changes an assignment's own fields, inside its pop-up.
struct WorkForm: View {
    @ObservedObject private var store = Store.shared
    var a: Assignment
    var asksToDelete = false
    var done: () -> Void
    @State private var title = ""
    @State private var kind = AssignmentKind.other
    @State private var due = Date()
    @State private var time = ""
    @State private var points = ""
    @State private var notes = ""
    @State private var later = false
    @State private var deleting = false
    @State private var saving = false

    var body: some View {
        let series = a.series_id.map { s in store.assignments.filter { $0.series_id == s } } ?? []
        let after = series.filter { $0.due_date >= a.due_date }.count, sessions = store.assignments.filter { $0.study_for_id == a.id }.count
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            VStack(spacing: 9) {
                FormLine(name: "Title") { FormField(hint: "Title", text: $title, lines: 1...4) }
                FormLine(name: "Type") { FormMenu(name: "Type", items: FormMenu.kinds, choice: kind.rawValue, wide: true) { kind = AssignmentKind($0) } }
                FormLine(name: "Due") {
                    HStack(spacing: 8) {
                        DatePill(date: Day.string(due), name: "Due date") { due = Day.date($0) ?? due }
                        TimePill(time: time, name: "Due time", none: "Any time") { time = $0 }.frame(width: 110)
                    }
                }
                FormLine(name: "Points") { FormField(hint: "None", text: $points) }
                FormLine(name: "Details", tall: true) { FormField(hint: "Description", text: $notes, lines: 3...8) }
            }
            if after > 1 { Toggle("Also change the \(after - 1) after this", isOn: $later).help("Title, type, time, points and description. Each keeps its own date.") }
            HStack {
                Button("Delete", role: .destructive) { deleting = true }.controlSize(.large)
                Spacer()
                Button("Cancel", action: done).controlSize(.large).keyboardShortcut(.cancelAction)
                Button { save() } label: { Text("Save").modifier(OnFill()) }.buttonStyle(.glassProminent).controlSize(.large).keyboardShortcut("s")
                    .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if asksToDelete { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { deleting = true } }
            title = a.title; kind = a.kind; due = Day.date(a.due_date) ?? Date(); points = a.points ?? ""; notes = a.description ?? ""
            time = a.due_time ?? ""
        }
        .confirmationDialog("Delete \(a.title)?", isPresented: $deleting) {
            if series.count > 1 {
                Button("Just This One", role: .destructive) { remove { _ = await store.delete(a.id) } }
                if after > 1 && after < series.count { Button("This and the \(after - 1) After It", role: .destructive) { remove { await store.deleteSeries(a.series_id!, from: a.due_date) } } }
                Button("All \(series.count) in the Series", role: .destructive) { remove { await store.deleteSeries(a.series_id!, from: nil) } }
            } else if sessions > 0 {
                Button("Delete the Test and Its Sessions", role: .destructive) { remove { _ = await store.delete(a.id, withSessions: true) } }
                Button("Delete the Test, Keep the Sessions") { remove { _ = await store.delete(a.id) } }
            } else { Button("Delete", role: .destructive) { remove { _ = await store.delete(a.id) } } }
        } message: { Text(series.count > 1 ? "It's part of a series of \(series.count)." : sessions > 0 ? "It has \(sessions) study sessions on your planner." : "This can't be undone.") }
    }
    private func remove(_ work: @escaping @MainActor () async -> Void) { Task { await work() }; done() }

    private func save() {
        saving = true
        let shared: Patch = ["title": title.trimmingCharacters(in: .whitespaces), "type": kind.rawValue, "due_time": time, "points": points, "description": notes]
        Task {
            // If saving fails the form stays open, so nothing typed is lost.
            var p = shared; p["due_date"] = Day.string(due)
            let ok = await store.update(a.id, p)
            if ok, later, let s = a.series_id { await store.updateSeries(s, from: a.due_date, JSONPatch.body(shared)) }
            saving = false
            if ok { done() }
        }
    }
}
