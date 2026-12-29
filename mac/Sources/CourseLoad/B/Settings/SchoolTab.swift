import SwiftUI
import UniformTypeIdentifiers

/// Everything that comes in from somewhere else: calendars, Canvas and Learning Suite, spreadsheets.
struct SchoolTab: View {
    var body: some View { CalendarsPanel(); FeedsPanel(); ImportPanel() }
}

private struct CalendarsPanel: View {
    struct Cal: Decodable, Identifiable {
        var id: String
        var name: String
        var color: String
        var shared: Bool
        var events: Int
        var last_synced_at: String?
        var error: String
        /// How many repeating events are left out.
        var hidden: Int?
    }
    struct Series: Decodable, Identifiable {
        var key: String
        var title: String
        var when: String
        var same_as: String
        var hidden: Bool
        var id: String { key }
    }
    @ObservedObject private var schedules = Schedules.shared
    @State private var list: [Cal]?
    @State private var adding = false
    @State private var busy = false
    @State private var removing: Cal?
    @State private var opened: String?
    @State private var series: [Series]?

    var body: some View {
        Panel(title: "Google calendars") {
            Say("Events show in Today, Week and Day, apart from homework. CourseLoad checks every 30 minutes, but Google can take a few hours to pass changes on. Nothing here changes your Google Calendar.")
            if let list { ForEach(list) { row($0) } } else { ProgressView().controlSize(.small) }
            HStack {
                Button("Add a Calendar...") { adding = true }
                if list?.isEmpty == false { Button(busy ? "Checking..." : "Check Now") { Task { busy = true; await act("POST", "/calendars/refresh"); busy = false } }.disabled(busy) }
                Spacer()
            }.padding(.top, 2)
        }
        .task { await act("GET", "/calendars", changed: false); await schedules.loadPeople() }
        .sheet(isPresented: $adding) { AddCalendar(count: list?.count ?? 0, family: family) { list = $0; Task { await schedules.calendarsChanged() } } }
        .confirmationDialog("Remove \(removing?.name ?? "") from CourseLoad?", isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }), presenting: removing) { c in
            Button("Remove", role: .destructive) { Task { await act("DELETE", "/calendars/\(c.id)") } }
        } message: { _ in Text("Your Google Calendar isn't changed.") }
    }
    private var family: Bool { schedules.people.count > 1 }

    private func row(_ c: Cal) -> some View {
        let open = opened == c.id
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 11) {
                PickSwatch(name: "Color of \(c.name)", hex: Binding(get: { c.color }, set: { v in recolor(c, v) }), on: true, size: 16, ring: false)
                VStack(alignment: .leading, spacing: 2) {
                    Text(c.name).fontWeight(.semibold).foregroundStyle(Ink.ink)
                    Text(c.error.isEmpty ? Settle.many(c.events, "event") + ((c.hidden ?? 0) > 0 ? ", \(c.hidden!) repeating hidden" : "") : "Couldn't update: \(c.error)").font(.callout).foregroundStyle(c.error.isEmpty ? Ink.quiet : Ink.late)
                }.fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if c.hidden != nil { Button(open ? "Done" : "Repeating Events...") { withAnimation(.snappy(duration: 0.25)) { opened = open ? nil : c.id; series = nil }; if !open { Task { await load(c) } } } }
                Button("Remove", role: .destructive) { removing = c }
            }
            if family {
                HStack { Text("Family can see it when you share your day or week").foregroundStyle(Ink.ink); Spacer(minLength: 8); Toggle("Family can see it", isOn: Binding(get: { c.shared }, set: { v in Task { await act("PATCH", "/calendars/\(c.id)", ["shared": v]) } })).labelsHidden().toggleStyle(.switch).tint(Ink.accent) }
            }
            if open {
                if let series {
                    Text(series.isEmpty ? "Nothing in this calendar repeats." : "Turn off the ones you don't want here, like classes CourseLoad already has. New dates stay hidden too.").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                    ForEach(series) { s in
                        HStack(spacing: 12) {
                            Toggle(s.title, isOn: Binding(get: { !s.hidden }, set: { on in Task { await hide(s, !on, c) } })).labelsHidden().toggleStyle(.switch).tint(Ink.accent)
                            VStack(alignment: .leading, spacing: 1) { Text(s.title).fontWeight(.medium).foregroundStyle(s.hidden ? Ink.quiet : Ink.ink); Text(s.same_as.isEmpty ? s.when : "\(s.when), same time as \(s.same_as)").font(.callout).foregroundStyle(Ink.quiet) }
                        }
                    }
                } else { ProgressView().controlSize(.small) }
            }
        }
        .padding(.horizontal, 13).padding(.vertical, 9).frame(maxWidth: .infinity, minHeight: 46, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 11))
    }
    /// The picker sends every shade it passes over; only the one you stop on is saved.
    @State private var painting: Task<Void, Never>?
    private func recolor(_ c: Cal, _ hex: String) {
        if let i = list?.firstIndex(where: { $0.id == c.id }) { list?[i].color = hex }
        painting?.cancel()
        painting = Task { try? await Task.sleep(for: .milliseconds(500)); if !Task.isCancelled { await act("PATCH", "/calendars/\(c.id)", ["color": hex]) } }
    }
    private func act(_ method: String, _ path: String, _ body: [String: Any]? = nil, changed: Bool = true) async {
        await Settle.run { api in list = try await api.ok(method, path, json: body).decode([Cal].self); if changed { await schedules.calendarsChanged() } }
        if list == nil { list = [] }
    }
    private func load(_ c: Cal) async {
        let ok = await Settle.run { api in let got = try await api.get("/calendars/\(c.id)/series", as: [Series].self); if opened == c.id { series = got } }
        if !ok, opened == c.id { opened = nil }
    }
    private func hide(_ s: Series, _ off: Bool, _ c: Cal) async {
        func mark(_ v: Bool) { if let i = series?.firstIndex(where: { $0.key == s.key }) { series?[i].hidden = v } }
        mark(off)
        let ok = await Settle.run { api in
            let got = try await api.ok("PUT", "/calendars/\(c.id)/series", json: ["key": s.key, "hidden": off]).decode([Series].self)
            if let i = list?.firstIndex(where: { $0.id == c.id }) { list?[i].hidden = got.filter(\.hidden).count }
            await schedules.calendarsChanged()
        }
        if !ok { mark(!off) }
    }

    struct AddCalendar: View {
        @Environment(\.dismiss) private var dismiss
        var count: Int, family: Bool, done: ([Cal]) -> Void
        static let colors = ["#2D6296", "#A84F2E", "#3F7D58", "#7A4E9E", "#B7791F", "#B23A6B"]
        @State private var url = ""
        @State private var name = ""
        @State private var color = ""
        @State private var shared = true
        @State private var busy = false
        @State private var problem: String?
        var body: some View {
            SetSheet(title: "Add a Google calendar") {
                Say("At calendar.google.com, point at the calendar's name, click the three dots, then Settings and sharing. Under Integrate calendar, copy \"Secret address in iCal format\". Some school and work accounts don't offer it.")
                VStack(spacing: 9) {
                    FormLine(name: "Address") { SecretField(hint: "Paste the secret address", text: $url) }
                    FormLine(name: "Name") { FormField(hint: "Campus events", text: $name) }
                    FormLine(name: "Color") { ColorDots(colors: Self.colors, hex: $color) }
                    if family { FormLine(name: "Family") { Toggle("Can see it when you share your day or week", isOn: $shared).toggleStyle(.switch).tint(Ink.accent).foregroundStyle(Ink.ink) } }
                }
                Say("Anyone with that address can read the calendar, so CourseLoad keeps it private and never shows it again.")
                if let problem { Say(problem, bad: true) }
            } buttons: {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button { add() } label: { MainLabel(busy ? "Loading Events..." : "Add Calendar") }.modifier(MainButton()).keyboardShortcut(.defaultAction).disabled(busy || url.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .onAppear { color = Self.colors[count % Self.colors.count] }.interactiveDismissDisabled(busy)
        }
        private func add() {
            guard let api = APIClient.shared else { return }
            busy = true; problem = nil
            Task {
                defer { busy = false }
                do { done(try await api.ok("POST", "/calendars", json: ["url": url.trimmingCharacters(in: .whitespaces), "name": name, "color": color, "shared": shared] as [String: Any]).decode([Cal].self)); dismiss() } catch { problem = error.localizedDescription }
            }
        }
    }
}

/// Colors to choose from, and one of your own.
struct ColorDots: View {
    var colors: [String]
    @Binding var hex: String
    var body: some View {
        let own = !hex.isEmpty && !colors.contains { $0.uppercased() == hex.uppercased() }
        HStack(spacing: 9) {
            ForEach(Array(colors.enumerated()), id: \.element) { i, h in
                let on = hex.uppercased() == h.uppercased()
                Button { hex = h } label: { Circle().fill(Color(hex: h)).frame(width: 24, height: 24).overlay { Circle().strokeBorder(on ? Ink.ink : .clear, lineWidth: 2).padding(-4) }.contentShape(.circle) }
                    .buttonStyle(.plain).pointerStyle(.link).accessibilityLabel("Color \(i + 1)").accessibilityAddTraits(on ? .isSelected : [])
            }
            PickSwatch(name: "Another color", hex: $hex, on: own)
        }.padding(.leading, 4)
    }
}

private struct ImportPanel: View {
    @ObservedObject private var store = Store.shared
    @State private var choosing = false
    @State private var over = false
    @State private var busy = false
    @State private var note: (ok: Bool, text: String)?
    var body: some View {
        Panel(title: "Import a spreadsheet") {
            Say("Add many assignments at once from a CSV file saved by Excel, Google Sheets or Numbers. Importing the same file again only adds the new rows.")
            SetRow(title: busy ? "Importing..." : "Drop a CSV file here", hint: "Each row needs at least a class, a title and a due date.") {
                Button("Get the Template...") { Task { await Settle.save("/import/csv-template", name: "CourseLoad import template.csv") } }
                Button("Choose a File...") { choosing = true }.disabled(busy)
            }
            .overlay { if over { RoundedRectangle(cornerRadius: 11).strokeBorder(Ink.accent, lineWidth: 2) } }
            .dropDestination(for: URL.self) { u, _ in guard !busy, let f = u.first, f.isFileURL else { return false }; read(f); return true } isTargeted: { over = $0 }
            if let note { Say(note.text, bad: !note.ok) }
        }
        .fileImporter(isPresented: $choosing, allowedContentTypes: [.commaSeparatedText, .tabSeparatedText, .plainText]) { if case .success(let u) = $0 { read(u) } }
    }
    private func read(_ u: URL) {
        guard ["csv", "tsv", "txt"].contains(u.pathExtension.lowercased()) else { note = (false, "That isn't a CSV file. In your spreadsheet app, export or download it as CSV first."); return }
        let scoped = u.startAccessingSecurityScopedResource(); defer { if scoped { u.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: u) else { note = (false, "Couldn't read that file."); return }
        busy = true; note = nil
        Task {
            defer { busy = false }
            switch await store.importFile(classId: nil, filename: u.lastPathComponent, data: data) {
            case .success(let r):
                var s = ["Brought in \(Settle.many(r["created"] as? Int ?? 0, "assignment"))."]
                if let c = r["classes_created"] as? [String], !c.isEmpty { s.append("New classes: \(c.joined(separator: ", ")).") }
                if let d = r["duplicates_skipped"] as? Int, d > 0 { s.append("\(d) already here.") }
                if let e = r["errors"] as? [String], !e.isEmpty { s.append("\(Settle.many(e.count, "row")) skipped: \(e.joined(separator: " "))") }
                note = (true, s.joined(separator: " "))
            case .failure(let e): note = (false, e.localizedDescription)
            }
        }
    }
}
