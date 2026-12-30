import SwiftUI

struct SemestersTab: View {
    @ObservedObject private var store = Store.shared
    @State private var editing: TermEdit?
    @State private var exports: [TermExport]?
    @State private var audio = true
    @State private var clearing: TermExport?
    @State private var archiving: TermInfo?

    struct TermExport: Decodable, Identifiable {
        var term: String, archived: Bool, classes: Int, assignments: Int, lectures: Int, photos: Int, photo_bytes: Int64, file_bytes: Int64, audio_bytes: Int64
        var id: String { term }
    }
    struct TermEdit: Identifiable { var name: String?; var id: String { name ?? "" } }

    var body: some View {
        Panel(title: "Start a new semester") {
            SetRow(title: "Set up a semester", hint: "Archive the last one, then add your classes, course links and calendar feeds in one go.") {
                Button { DesignSwitch.setup() } label: { MainLabel("Set Up...") }.modifier(MainButton())
            }
        }
        Panel(title: "Semesters") {
            Say("Dates set which week you're in and which lectures each class expects.")
            ForEach(store.terms.sorted { ($0.start_date ?? "") > ($1.start_date ?? "") }, id: \.name) { t in
                OpenRow(symbol: t.archived == true ? "archivebox" : "calendar", title: t.name, detail: line(t), end: t.archived == true ? "Archived" : "", quiet: t.archived == true) { editing = .init(name: t.name) }
                    .contextMenu {
                        Button("Edit...") { editing = .init(name: t.name) }
                        if (t.classes ?? 0) > 0 { if t.archived == true { Button("Bring Back Its Classes") { Task { await store.archiveSemester(t.name, archived: false); await store.reloadTerms() } } } else { Button("Archive Its Classes...") { archiving = t } } }
                    }
            }
            HStack(spacing: 10) { Button("New Semester...") { editing = .init(name: nil) }; Spacer() }.padding(.top, 5)
        }
        .sheet(item: $editing) { TermEditor(original: $0.name) }
        .confirmationDialog("Archive \(archiving?.name ?? "")?", isPresented: Binding(get: { archiving != nil }, set: { if !$0 { archiving = nil } }), presenting: archiving) { t in
            Button("Archive") { Task { await store.archiveSemester(t.name); await store.reloadTerms() } }
        } message: { _ in Text("Its classes leave the sidebar and your planner. Nothing is deleted, and you can bring them back.") }
        Panel(title: "Wrap up a semester") {
            Say("Download everything as one zip, with a folder for each class: assignments as a spreadsheet, files, and each lecture's summary, transcript, audio and photos. Then delete the photos to free up space.")
            if let exports {
                if exports.isEmpty { Say("No classes yet.") } else { SetSwitch("Include lecture audio", "The biggest part.", on: $audio) }
                ForEach(exports) { t in
                    SetRow(title: t.term.isEmpty ? "No semester" : t.term, hint: line(t)) {
                        Button("Download...") { Task { await Settle.save("/semester/export.zip", ["term": t.term, "audio": audio ? "true" : "false"], name: "\(t.term.isEmpty ? "No semester" : t.term).zip") } }
                        Button("Delete Photos", role: .destructive) { clearing = t }.disabled(t.photos == 0)
                    }
                }
                if !exports.isEmpty { Say("Photos are lecture photos and pictures attached to assignments. To delete audio, use Recordings.") }
            } else { ProgressView().controlSize(.small) }
        }
        .task { await load() }
        .confirmationDialog("Delete \(Settle.many(clearing?.photos ?? 0, "photo")) from \(clearing?.term ?? "")?", isPresented: Binding(get: { clearing != nil }, set: { if !$0 { clearing = nil } }), presenting: clearing) { t in
            Button("Delete Photos", role: .destructive) { Task { await Settle.run { api in
                let r = try await api.ok("DELETE", "/semester/photos", query: ["term": t.term]).dict
                store.say("Deleted \(Settle.many(r["deleted"] as? Int ?? 0, "photo")) and freed \(Settle.size((r["bytes"] as? NSNumber)?.int64Value ?? 0)).")
            }; await load() } }
        } message: { _ in Text("This can't be undone. Download the semester first if you want to keep them.") }
    }
    private func load() async { exports = (try? await APIClient.shared?.get("/semester/terms", as: [TermExport].self)) ?? exports ?? [] }
    private func line(_ t: TermInfo) -> String {
        func d(_ s: String) -> String { Day.format(s, "MMMd") }
        var bits = [Settle.many(t.classes ?? 0, "class", "classes")]
        if let s = t.start_date, let e = t.end_date { bits.append("\(d(s)) to \(d(e))") } else { bits.append("no dates yet") }
        if let s = t.finals_start { let e = t.finals_end ?? s; bits.append(s == e ? "finals \(d(s))" : "finals \(d(s)) to \(d(e))") }
        if let n = t.days_off?.count, n > 0 { bits.append(Settle.many(n, "break")) }
        return bits.joined(separator: ", ")
    }
    private func line(_ t: TermExport) -> String {
        var b = [Settle.many(t.classes, "class", "classes"), Settle.many(t.assignments, "assignment"), Settle.many(t.lectures, "lecture")]
        if t.photos > 0 { b.append("\(Settle.many(t.photos, "photo")) (\(Settle.size(t.photo_bytes)))") }
        let n = t.file_bytes + t.photo_bytes + (audio ? t.audio_bytes : 0); if n > 0 { b.append("about \(Settle.size(n))") }
        return b.joined(separator: ", ")
    }
}

/// A term's name, dates, finals, breaks and classes.
struct TermEditor: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var store = Store.shared
    var original: String?
    var saved: (String) -> Void = { _ in }
    struct Off: Identifiable { let id = UUID(); var start: String, end: String, label: String }
    @State private var name = ""
    @State private var start = ""
    @State private var end = ""
    @State private var finals = ""
    @State private var finalsEnd = ""
    @State private var off: [Off] = []
    @State private var adding: Set<String> = []
    @State private var problem: String?
    @State private var clash: String?
    @State private var saving = false
    @State private var removing = false

    var body: some View {
        let mine = store.classes.filter { original != nil && $0.term == original }, others = store.classes.filter { $0.archived != true && (original == nil || $0.term != original) }
        let t = store.terms.first { $0.name == original }, dated = t.map { $0.start_date != nil || $0.end_date != nil || $0.finals_start != nil || !($0.days_off ?? []).isEmpty } ?? false
        SetSheet(title: original.map { "Edit \($0)" } ?? "New semester", width: 540) {
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    line("Name") { FormField(hint: "like Winter 2027", text: $name, starts: original == nil) }
                    line("Classes") { span($start, $end, "First day", "Last day") }
                    line("Finals") { span($finals, $finalsEnd, "Starts", "Ends") }
                    Text("Days off").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.top, 8)
                    ForEach($off) { $d in
                        HStack(spacing: 8) {
                            FormField(hint: "like Spring break", text: $d.label)
                            DatePill(date: d.start, name: "From") { d.start = $0; if !d.end.isEmpty, d.end < $0 { d.end = "" } }.frame(width: 142)
                            DateOrNone(date: $d.end, none: "One day", name: "To").frame(width: 142)
                            Button("Remove", systemImage: "xmark") { off.removeAll { $0.id == d.id } }.labelStyle(.iconOnly).buttonStyle(InPill()).frame(height: 32)
                        }
                    }
                    Button("Add Days Off") { off.append(.init(start: start.isEmpty ? Day.today : start, end: "", label: "")) }
                    if !mine.isEmpty || !others.isEmpty { Text("Its classes").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.top, 8) }
                    ForEach(mine) { c in pick(c, on: true, note: "", locked: true) }
                    ForEach(others) { c in pick(c, on: adding.contains(c.id), note: (c.term ?? "").isEmpty ? "" : "Now in \(c.term!)", locked: false) }
                }.padding(.horizontal, 3).padding(.vertical, 2)
            }
            .scrollIndicators(.never).modifier(EdgeFade(depth: 20)).frame(maxHeight: 460).padding(.horizontal, -3)
            if let clash {
                VStack(alignment: .leading, spacing: 10) {
                    Text("You already have \(clash). Put \(original ?? "this one") into it? Their classes come together, and dates you leave empty here stay as they are there.").foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 10) { Button("Merge Them") { save(merge: true) }; Button("Keep Both") { self.clash = nil } }
                }.padding(13).background(Ink.row, in: .rect(cornerRadius: 14))
            }
            if let problem { Say(problem, bad: true) }
        } buttons: {
            if original != nil, dated || mine.isEmpty { Button(mine.isEmpty ? "Delete" : "Clear Dates", role: .destructive) { removing = true } }
            Spacer()
            Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            Button { save() } label: { MainLabel(original == nil ? "Add Semester" : "Save") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(saving)
        }
        .confirmationDialog(mine.isEmpty ? "Delete this semester?" : "Clear its dates?", isPresented: $removing) {
            Button(mine.isEmpty ? "Delete" : "Clear Dates", role: .destructive) { Task { await store.deleteTermDates(original!); dismiss() } }
        } message: { Text(mine.isEmpty ? "It has no classes, so it goes away." : "Its classes stay in it. Only the dates, finals and days off are cleared.") }
        .onAppear {
            name = original ?? ""; start = t?.start_date ?? ""; end = t?.end_date ?? ""; finals = t?.finals_start ?? ""; finalsEnd = t?.finals_end ?? ""
            off = (t?.days_off ?? []).map { .init(start: $0.start, end: $0.end == $0.start ? "" : $0.end ?? "", label: $0.label ?? "") }
            // A new one starts with the classes that aren't in any.
            if original == nil { adding = Set(store.classes.filter { $0.archived != true && ($0.term ?? "").isEmpty }.map(\.id)) }
        }
    }
    private func line<C: View>(_ n: String, @ViewBuilder _ c: () -> C) -> some View { FormLine(name: n) { c() } }
    private func span(_ a: Binding<String>, _ b: Binding<String>, _ an: String, _ bn: String) -> some View {
        HStack(spacing: 8) { DateOrNone(date: a, none: an, name: an); Text("to").foregroundStyle(Ink.quiet); DateOrNone(date: b, none: bn, name: bn) }
    }
    private func pick(_ c: ClassInfo, on: Bool, note: String, locked: Bool) -> some View {
        Button { if adding.contains(c.id) { adding.remove(c.id) } else { adding.insert(c.id) } } label: {
            HStack(spacing: 10) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.system(size: 16)).foregroundStyle(on ? Ink.accent : Ink.quiet)
                Circle().fill(Ink.tint(c.color)).frame(width: 9, height: 9)
                Text(c.name).foregroundStyle(Ink.ink).lineLimit(1); Spacer(minLength: 8); Text(note).font(.callout).foregroundStyle(Ink.quiet)
            }.padding(.horizontal, 12).frame(height: 36).background(Ink.row, in: .rect(cornerRadius: 11)).contentShape(.rect)
        }.buttonStyle(.plain).disabled(locked).modifier(Outline()).accessibilityAddTraits(on ? .isSelected : [])
    }
    private func save(merge: Bool = false) {
        let n = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        problem = n.isEmpty ? "Give it a name, like Winter 2027." : original == nil && store.terms.contains { $0.name == n } ? "You already have \(n). Edit that one instead." : nil
        guard problem == nil else { return }
        func v(_ s: String) -> Any { s.isEmpty ? NSNull() : s }
        let body: [String: Any] = ["name": n, "merge": merge, "start_date": v(start), "end_date": v(end), "finals_start": v(finals), "finals_end": v(finalsEnd),
                                   "days_off": off.map { ["start": $0.start, "end": v($0.end), "label": $0.label] as [String: Any] }, "class_ids": Array(adding)]
        saving = true
        Task {
            defer { saving = false }
            do { let t = try await store.saveTerm(original ?? n, body); saved(t.name); dismiss() }
            catch Store.TermError.exists(let x) { clash = x } catch Store.TermError.other(let x) { problem = x } catch { problem = error.localizedDescription }
        }
    }
}

/// A date that can also be left out.
struct DateOrNone: View {
    @Binding var date: String
    var none: String, name: String
    var body: some View {
        DatePill(date: date, name: name, none: none) { date = $0 }.contextMenu { if !date.isEmpty { Button("Clear") { date = "" } } }
            .overlay(alignment: .trailing) {
                if !date.isEmpty { Button("Clear \(name.lowercased())", systemImage: "xmark.circle.fill") { date = "" }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.quiet).padding(.trailing, 12).frame(height: 32).contentShape(.rect) }
            }
    }
}
