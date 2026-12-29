import SwiftUI

struct RecordingsPage: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    @State private var rows: [ClassRecording]?
    @State private var failed = false
    @State private var only = ""
    @State private var find = ""
    @AppStorage("b.recordings.by") private var by = "week"
    @ObservedObject private var folds = Folds.shared
    @State private var deleting: ClassRecording?
    @State private var at: String?
    @FocusState private var focused: Bool

    /// A recording, or a lecture that went by without one.
    private struct Row: Identifiable { var id: String, date: String, title: String, klass: ClassInfo?, rec: ClassRecording? }

    private var all: [Row] {
        let seen = Dictionary(store.visibleClasses.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a }), today = Day.today, q = find.trimmingCharacters(in: .whitespaces).lowercased()
        let recs = (rows ?? []).filter { $0.class_id == nil || seen[$0.class_id!] != nil }
        var out = recs.map { r in Row(id: r.id, date: r.date, title: r.title.isEmpty ? "Untitled recording" : r.title, klass: r.class_id.flatMap { seen[$0] }, rec: r) }
        // Missed lectures only matter in classes you record.
        for (c, mine) in Dictionary(grouping: recs.filter { $0.class_id != nil }, by: { $0.class_id! }) {
            guard let k = seen[c], let first = mine.map(\.date).min() else { continue }
            out += Lectures.schedule(k, store.terms.first { $0.name == k.term }, mine, today: today).filter { $0.state == .missed && $0.date > first }.map { l in Row(id: "missed:\(c):\(l.date)", date: l.date, title: l.number.map { "Lecture \($0)" } ?? "Lecture", klass: k, rec: nil) }
        }
        return out.filter { r in (only.isEmpty || r.klass?.id == only) && (q.isEmpty || ([r.title, r.klass?.name ?? ""] + (r.rec?.topics ?? [])).joined(separator: " ").lowercased().contains(q)) }.sorted { ($0.date, $0.id) > ($1.date, $1.id) }
    }

    private struct Bunch: Identifiable { var id: String, name: String, color: String?, rows: [Row], shut: Bool }
    /// By week, newest first, or by class. While you're searching nothing is hidden.
    private func bunches(_ list: [Row]) -> [Bunch] {
        let open = !find.trimmingCharacters(in: .whitespaces).isEmpty
        if by == "class" {
            let g = Dictionary(grouping: list) { $0.klass?.id ?? "" }
            return (store.visibleClasses.map { ($0.id, $0.name, $0.color as String?) } + [("", "No class", nil)]).compactMap { id, name, color in g[id].map { Bunch(id: "rec:class:\(id)", name: name, color: color, rows: $0, shut: !open && folds.shut.contains("rec:class:\(id)")) } }
        }
        return Dictionary(grouping: list) { Day.weekStart($0.date) }.sorted { $0.key > $1.key }.map { Bunch(id: "rec:\($0.key)", name: name($0.key), color: nil, rows: $0.value, shut: !open && folds.shut.contains("rec:\($0.key)")) }
    }

    var body: some View {
        let found = all, groups = bunches(found), list = groups.filter { !$0.shut }.flatMap(\.rows)
        ScrollViewReader { proxy in
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 18) {
                HStack(alignment: .bottom, spacing: 10) {
                    PageHead(title: "Recordings", line: line)
                    Spacer()
                    HStack(spacing: 7) { Image(systemName: "magnifyingglass").foregroundStyle(Ink.quiet); TextField("Find a lecture or topic", text: $find, prompt: Text("")).textFieldStyle(.plain).foregroundStyle(Ink.ink).modifier(Hint(text: "Find a lecture or topic", empty: find.isEmpty)) }
                        .padding(.horizontal, 13).frame(width: 210, height: 34).background(Ink.under, in: .capsule).glassEffect(.regular, in: .capsule)
                    GlassMenu(label: store.klass(only)?.name ?? "All classes", size: 13, weight: .medium, items: [.init(id: "", title: "All classes", symbol: "square.stack", on: only.isEmpty)] + store.visibleClasses.map { .init(id: $0.id, title: $0.name, symbol: "book.closed", on: only == $0.id) }) { only = $0 }
                    Button("Upload Audio", systemImage: "square.and.arrow.up") { nav.uploading = true }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.ink).frame(width: 34, height: 34).contentShape(.circle).glassEffect(.regular.interactive(), in: .circle).help("Upload a Voice Memo or another audio or video file")
                    Menu {
                        Picker("Group", selection: $by) { Text("Group by Week").tag("week"); Text("Group by Class").tag("class") }.pickerStyle(.inline).labelsHidden()
                        Divider()
                        Button("Collapse All") { folds.set(groups.map(\.id), shut: true) }
                        Button("Expand All") { folds.set(groups.map(\.id), shut: false) }
                    } label: { Image(systemName: "ellipsis").foregroundStyle(Ink.ink).frame(width: 34, height: 34) }
                        .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Grouping").help("Group by week or class, and collapse")
                }
                if rows == nil {
                    if failed { Panel(title: "Couldn't load your recordings") { Button("Try Again") { Task { await load() } } } } else { ProgressView().frame(maxWidth: .infinity).padding(60) }
                } else if found.isEmpty {
                    Panel(title: find.isEmpty && only.isEmpty ? "No recordings yet" : "Nothing matches") {
                        Text(find.isEmpty && only.isEmpty ? "Record a lecture here or on your iPhone, or upload an audio file." : "Try another class or fewer words.").foregroundStyle(Ink.quiet).padding(.leading, 4)
                        Button("Upload Audio…") { nav.uploading = true }.controlSize(.large)
                    }
                }
                ForEach(groups) { g in
                    VStack(alignment: .leading, spacing: 10) {
                        FoldHead(key: g.id, all: groups.map(\.id), count: g.rows.count, shut: g.shut) {
                            if let c = g.color { Circle().fill(Ink.tint(c)).frame(width: 11, height: 11) }
                            Text(g.name).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink)
                        }.padding(.horizontal, 4)
                        if !g.shut { ForEach(g.rows) { row($0).id($0.id) } }
                    }
                    .padding(14).frame(maxWidth: .infinity, alignment: .topLeading).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
                }
            }
            .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 24)
        }
        .scrollIndicators(.never).modifier(EdgeFade())
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }.onChange(of: nav.shown) { focused = $1 }
        .onKeyPress(phases: [.down, .repeat]) { k in
            let i = list.firstIndex { $0.id == at }
            switch k.key {
            case .downArrow, .upArrow:
                guard !list.isEmpty else { return .ignored }
                at = list[max(0, min(list.count - 1, (i ?? -1) + (k.key == .downArrow ? 1 : -1)))].id; proxy.scrollTo(at)
            case .return: guard let i else { return .ignored }; open(list[i])
            default: return .ignored
            }
            return .handled
        }
        }
        .dropDestination(for: URL.self) { u, _ in guard let f = u.first, f.isFileURL, !nav.uploading else { return false }; nav.uploadFile = f; nav.uploading = true; return true }
        .task(id: "\(recorder.state) \(nav.uploading)") {
            // While anything is uploading or being transcribed, check again every 15 seconds.
            repeat { await load(); try? await Task.sleep(for: .seconds(15)) } while !Task.isCancelled && (rows ?? []).contains { FullRecording.busy.contains($0.status) }
        }
        .confirmationDialog("Delete \(deleting?.title ?? "this recording")?", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }), presenting: deleting) { r in
            Button("Delete", role: .destructive) { Task { do { try await APIClient.shared?.ok("DELETE", "/recordings/\(r.id)"); await load() } catch { store.say("Couldn't delete it. Check your connection.", error: true) } } }
        } message: { _ in Text("Its audio and transcript are deleted too. This can't be undone.") }
    }

    private func load() async { if let r = try? await APIClient.shared?.get("/recordings", as: [ClassRecording].self) { rows = r; failed = false } else { failed = true } }
    private var line: String {
        let r = (rows ?? []).filter { $0.class_id == nil || store.klass($0.class_id) != nil }, busy = r.filter { $0.status == "transcribing" }.count, wait = r.filter { $0.status == "waiting" }.count
        var s = "\(r.count) recording\(r.count == 1 ? "" : "s"), \(Int((r.compactMap(\.duration_sec).reduce(0, +) / 3600).rounded())) hours."
        if busy > 0 { s += " \(busy) being transcribed." }
        if wait > 0 { s += " \(wait) waiting for \(MacOwner.mac)." }
        return s
    }
    private func name(_ w: String) -> String { let n = Day.between(w, Day.weekStart(Day.today)) / 7; return n == 0 ? "This week" : n == 1 ? "Last week" : WeekPage.span(w) }

    private func row(_ r: Row) -> some View {
        let color = Color(hex: r.klass?.color), rec = r.rec, ready = rec?.status == "transcribed", topics = (rec?.topics ?? []).prefix(4).joined(separator: ", ")
        return Button { open(r) } label: {
            HStack(spacing: 14) {
                ZStack { Circle().fill(color.opacity(rec == nil ? 0.15 : 1)); Image(systemName: rec == nil ? "mic.slash" : ready ? "play.fill" : rec?.status == "failed" ? "exclamationmark" : "waveform").font(.system(size: 13, weight: .semibold)).foregroundStyle(rec == nil ? Ink.quiet : .white) }.frame(width: 34, height: 34)
                VStack(alignment: .leading, spacing: 2) {
                    Text(r.title).font(.body.weight(.semibold)).foregroundStyle(rec == nil ? Ink.quiet : Ink.ink).lineLimit(1)
                    Text([r.klass?.name ?? "No class", topics].filter { !$0.isEmpty }.joined(separator: ": ")).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                Spacer(minLength: 12)
                Text(rec == nil ? "No recording" : ready ? lectureLength(rec!.duration_sec ?? 0) : (ClassRecording.statusLabels[rec!.status] ?? rec!.status) + (rec!.status == "transcribing" ? ", \(rec!.progress ?? 0)%" : ""))
                    .font(.callout.monospacedDigit()).foregroundStyle(rec?.status == "failed" ? Ink.late : rec == nil || ready ? Ink.quiet : Ink.accent)
                Text(Day.format(r.date, "EEEMMMd")).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).frame(width: 90, alignment: .trailing)
            }
            .padding(10).background(Ink.row, in: .rect(cornerRadius: 11)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline(on: at == r.id))
        .contextMenu { if let rec { Button("Open in New Tab") { DesignSwitch.newWindow(.lecture(rec.id), tab: true) }; Button("Open in New Window") { DesignSwitch.newWindow(.lecture(rec.id)) }; Divider(); Button("Delete…", role: .destructive) { deleting = rec } } }
    }
    /// A lecture with no recording still has its notes.
    private func open(_ r: Row) {
        if let rec = r.rec { nav.go(.lecture(rec.id)); return }
        guard let c = r.klass?.id else { return }
        Task { do { nav.note = try await NoteStore.shared.openLecture(c, r.date); nav.go(.notes) } catch { store.say(error.localizedDescription, error: true) } }
    }
}
