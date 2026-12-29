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
    @State private var timed = false
    @State private var time = Date()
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
            TextField("Title", text: $title, prompt: Text(""), axis: .vertical).textFieldStyle(.roundedBorder).modifier(Hint(text: "  Title", empty: title.isEmpty)).font(.body.weight(.medium))
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow { label("Type"); FormMenu(name: "Type", items: FormMenu.kinds, choice: kind.rawValue) { kind = AssignmentKind($0) } }
                GridRow { label("Due"); DatePicker("", selection: $due, displayedComponents: .date).labelsHidden() }
                GridRow { label("Time"); HStack { Toggle("", isOn: $timed).labelsHidden(); if timed { DatePicker("", selection: $time, displayedComponents: .hourAndMinute).labelsHidden() } else { Text("Any time").foregroundStyle(Ink.quiet) } } }
                GridRow { label("Points"); TextField("", text: $points).textFieldStyle(.roundedBorder).frame(width: 80) }
            }
            Text("Description").foregroundStyle(Ink.quiet).padding(.bottom, -8)
            TextField("Description", text: $notes, prompt: Text(""), axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(3...8)
            if after > 1 { Toggle("Also change the \(after - 1) after this", isOn: $later).help("Title, type, time, points and description. Each keeps its own date.") }
            HStack {
                Button("Delete", role: .destructive) { deleting = true }.controlSize(.large)
                Spacer()
                Button("Cancel", action: done).controlSize(.large).keyboardShortcut(.cancelAction)
                Button { save() } label: { Text("Save").foregroundStyle(Ink.onAccent) }.buttonStyle(.borderedProminent).controlSize(.large).keyboardShortcut("s")
                    .disabled(saving || title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .onAppear {
            if asksToDelete { DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { deleting = true } }
            title = a.title; kind = a.kind; due = Day.date(a.due_date) ?? Date(); points = a.points ?? ""; notes = a.description ?? ""
            let p = (a.due_time ?? "").split(separator: ":").compactMap { Int($0) }
            timed = p.count == 2
            time = Calendar.current.date(bySettingHour: p.first ?? 23, minute: p.count > 1 ? p[1] : 59, second: 0, of: Date()) ?? Date()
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
    private func label(_ t: String) -> some View { Text(t).foregroundStyle(Ink.quiet) }
    private func remove(_ work: @escaping @MainActor () async -> Void) { Task { await work() }; done() }

    private func save() {
        saving = true
        let c = Calendar.current, hhmm = timed ? String(format: "%02d:%02d", c.component(.hour, from: time), c.component(.minute, from: time)) : ""
        let shared: Patch = ["title": title.trimmingCharacters(in: .whitespaces), "type": kind.rawValue, "due_time": hhmm, "points": points, "description": notes]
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
