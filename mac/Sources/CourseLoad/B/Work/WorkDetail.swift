import SwiftUI
import UniformTypeIdentifiers

/// An assignment's details: in the pop-up beside its card, beside the page, and in a window of its own.
struct WorkDetail: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.openURL) private var openURL
    @ObservedObject private var store = Store.shared
    var id: String
    enum Place { case popup, side, window }
    var place = Place.popup
    private var full: Bool { place == .window }
    @State private var editing = false
    @State private var deleting = false
    @State private var tall: CGFloat = 300
    @State private var step = ""
    @FocusState private var adding: Bool
    @State private var links: LectureLinksData?
    @State private var planning = false
    @State private var matching = false
    @State private var guide: String?
    @State private var files: [AssignmentFile] = []
    @State private var dropping = false

    var body: some View {
        if let a = store.assignment(id) {
            Group { if planning { ScrollView { PlanForm(a: a) { planning = false }.padding(.horizontal, 3).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }.scrollIndicators(.never).modifier(EdgeFade()).frame(height: place == .popup ? min(tall, 560) : nil).padding(.horizontal, -3) } else if editing { WorkForm(a: a, asksToDelete: deleting) { editing = false; deleting = false } } else { details(a) } }
                .onAppear {
                    if nav.editing == id { editing = true; deleting = nav.deleting; nav.editing = nil; nav.deleting = false }
                    if full { nav.heading = a.title }
                    DispatchQueue.main.async { adding = false }
                } // the pop-up would start with the cursor here
                .task(id: id) {
                    links = try? await APIClient.shared?.get("/assignments/\(id)/lectures", as: LectureLinksData.self)
                    if (a.file_count ?? 0) > 0 { files = await store.files(id) }
                    if a.kind == .exam || a.kind == .quiz { struct S: Decodable { var status: String }; guide = (try? await APIClient.shared?.get("/exams/\(id)/guide-status", as: S.self))?.status }
                }
        } else {
            Text("This assignment was deleted.").foregroundStyle(Ink.quiet)
        }
    }

    private func details(_ a: Assignment) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            // In a pop-up a long one scrolls, and the buttons stay in reach.
            if full { parts(a) } else if place == .side {
                ScrollView { parts(a).padding(.horizontal, 3) }.scrollIndicators(.never).modifier(EdgeFade()).padding(.horizontal, -3).frame(maxHeight: .infinity)
            } else {
                ScrollView { parts(a).padding(.horizontal, 3).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }
                    .scrollIndicators(.never).modifier(EdgeFade()).frame(height: min(tall, 470)).padding(.horizontal, -3)
            }
            buttons(a)
        }
        .dropDestination(for: URL.self) { urls, _ in attach(urls); return true } isTargeted: { dropping = $0 }
    }

    private func parts(_ a: Assignment) -> some View {
        let klass = store.klass(a.class_id)
        return VStack(alignment: .leading, spacing: 22) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 7) {
                    Circle().fill(Ink.tint(klass?.color)).frame(width: 10, height: 10)
                    Text([klass?.name, a.kind.label].compactMap { $0 }.joined(separator: ", ")).font(.callout.weight(.medium)).foregroundStyle(Ink.quiet).lineLimit(1)
                    Spacer()
                    if place == .popup {
                        Button("Open beside the page", systemImage: "arrow.up.left.and.arrow.down.right") { nav.beside(a.id) }
                            .buttonStyle(QuietRound()).help("Open beside the page")
                    } else if place == .side {
                        Button("Open in its own window", systemImage: "macwindow") { nav.side = nil; DesignSwitch.newWindow(.work(a.id)) }.buttonStyle(QuietRound()).help("Open in its own window")
                        Button("Close", systemImage: "xmark") { nav.side = nil }.buttonStyle(QuietRound()).help("Close (Escape)")
                    }
                }
                Text(a.title).font(.system(size: full ? 32 : place == .side ? 24 : 21, weight: .bold)).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled)
                Text("Due " + Day.inline(a.due_date) + (Day.time(a.due_time).map { " at " + $0 } ?? "") + (a.points.map { $0.isEmpty ? "" : ", \($0) points" } ?? ""))
                    .foregroundStyle(!a.isDone && a.due_date < Day.today ? Ink.late : Ink.quiet)
                if a.plannedDate != a.due_date { Text("Planned for " + Day.inline(a.plannedDate)).foregroundStyle(Ink.quiet) }
            }
            ProgressPart(a: a)
            VStack(alignment: .leading, spacing: 10) {
                head("Checklist")
                ForEach(a.subtasks ?? []) { s in
                    Toggle(s.title, isOn: Binding(get: { s.done }, set: { on in Task { await store.updateSubtask(a.id, s.id, ["done": on]) } })).toggleStyle(.checkbox).foregroundStyle(Ink.ink)
                        .contextMenu { Button("Remove", role: .destructive) { Task { await store.deleteSubtask(a.id, s.id) } } }
                }
                TextField("Add a step", text: $step, prompt: Text("")).modifier(Hint(text: "Add a step", empty: step.isEmpty)).focused($adding).textFieldStyle(.plain).foregroundStyle(Ink.ink)
                    .onSubmit { let t = step.trimmingCharacters(in: .whitespaces); step = ""; if !t.isEmpty { Task { await store.addSubtask(a.id, title: t) } } }
            }
            if let d = a.description, !d.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    head("Description")
                    Text(d).foregroundStyle(Ink.ink).lineSpacing(3).textSelection(.enabled).lineLimit(place == .popup ? 6 : nil).fixedSize(horizontal: false, vertical: true)
                }
            }
            if a.kind == .exam || a.kind == .quiz { studying(a) }
            let moments = (links?.topics ?? []).flatMap(\.lectures).reduce(into: [LectureLinksData.Lecture]()) { l, x in if !l.contains(where: { $0.id == x.id }) { l.append(x) } }
            if !moments.isEmpty || !(links?.all_topics ?? []).isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    head("From your lectures")
                    ForEach(moments.prefix(place == .popup ? 3 : 12)) { l in
                        Button((l.title ?? "Lecture") + ", " + Day.inline(l.date), systemImage: "waveform") { nav.open = nil; nav.seek = l.moments.first?.t; nav.go(.lecture(l.recording_id)) }.buttonStyle(.link).lineLimit(1)
                    }
                    if moments.isEmpty { Text("Nothing from your lectures matches this yet.").font(.callout).foregroundStyle(Ink.quiet) }
                    if let links { LectureMatch(id: id, links: links, open: $matching) { self.links = $0 }.padding(.top, 2) }
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                    head("Files")
                    ForEach(files) { f in
                        let spot = FileSpot(f, a.class_id, work: a.title)
                        FileRow(symbol: spot.symbol, title: f.filename, detail: f.size > 0 ? Settle.size(Int64(f.size)) : "") { nav.open = nil; nav.go(.file(spot)) } menu: {
                            Button("Open") { nav.open = nil; nav.go(.file(spot)) }
                            Button("Open in New Tab") { DesignSwitch.newWindow(.file(spot), tab: true) }
                            Button("Open in Another App") { FileCache.openElsewhere(spot) }
                            Button("Save a Copy…") { FileCache.save(spot) }
                            Divider()
                            Button("Remove", role: .destructive) { Task { if await store.deleteFile(f) { files.removeAll { $0.id == f.id } } } }
                        }
                    }
                    DropSlot(hint: "Click, or drop them here", over: dropping) { choose() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func buttons(_ a: Assignment) -> some View {
            HStack(spacing: 10) {
                Button("Edit") { editing = true }.controlSize(.large)
                if let s = a.external_url, let u = URL(string: s), ["http", "https"].contains(u.scheme) { Button("Course Site") { openURL(u) }.controlSize(.large) }
                Spacer()
                Button { Changes.set(a, a.isDone ? .notStarted : .done, nav.undo) } label: { Text(a.isDone ? "Mark as not done" : "Mark as done").modifier(OnFill()) }.buttonStyle(.glassProminent).controlSize(.large)
            }
    }
    /// A test's guide and its study sessions.
    private func studying(_ a: Assignment) -> some View {
        let s = StudyPlan.sessions(a, in: store.assignments)
        return VStack(alignment: .leading, spacing: 8) {
            head("Studying")
            ForEach(s.prefix(place == .popup ? 5 : 30)) { x in
                HStack(spacing: 9) {
                    ProgressRing(assignment: x, color: Ink.tint(store.klass(a.class_id)?.color), size: 16)
                    Text(x.title.replacingOccurrences(of: a.title + " · ", with: "")).strikethrough(x.isDone).foregroundStyle(x.isDone ? Ink.quiet : Ink.ink).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(Day.pretty(x.plannedDate)).font(.callout).foregroundStyle(!x.isDone && x.due_date < Day.today ? Ink.late : Ink.quiet)
                }
            }
            if StudyPlan.needsRespread(a, s) { Respread(a: a, sessions: s) }
            HStack {
                // The page asks what goes in a guide that doesn't exist yet.
                Button(guide == "done" ? "Open Guide" : guide == "queued" ? "Guide Being Written" : "Make a Guide…") { nav.open = nil; nav.go(.guide(a.id)) }
                Button(s.isEmpty ? "Make a Plan…" : "Study Plan") { planning = true }
            }
        }
    }
    private func choose() {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.prompt = "Add"
        if p.runModal() == .OK { attach(p.urls) }
    }
    private func head(_ t: String) -> some View { Text(t).font(.headline).foregroundStyle(Ink.ink) }

    private func attach(_ urls: [URL]) {
        let up = urls.compactMap { u in (try? Data(contentsOf: u)).map { Store.Upload(filename: u.lastPathComponent, contentType: UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream", data: $0) } }
        Task { if await store.uploadFiles(id, up) { files = await store.files(id) } }
    }
}

/// Status and how far along it is. A checklist or study plan sets the amount by itself.
struct ProgressPart: View {
    @Environment(Navigator.self) private var nav
    var a: Assignment
    @State private var value = 0.0
    @State private var sliding = false

    var body: some View {
        let steps = !(a.subtasks ?? []).isEmpty, study = Store.shared.hasStudyPlan(a.id)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 9) {
                ProgressRing(assignment: a, color: Ink.tint(Store.shared.klass(a.class_id)?.color), size: 26)
                Text(a.workStatus.label).font(.headline).foregroundStyle(Ink.ink)
                Spacer()
                Text("\(sliding ? Int(value) : a.effectiveProgress)%").font(.headline.monospacedDigit()).foregroundStyle(Ink.ink)
            }
            Segments(items: WorkStatus.allCases.map { ($0.rawValue, $0.label) }, choice: a.workStatus.rawValue, name: "Status") { if let s = WorkStatus(rawValue: $0) { Changes.set(a, s, nav.undo) } }
            if steps || study {
                ProgressView(value: Double(a.effectiveProgress), total: 100).tint(Ink.accent).accessibilityLabel("Progress")
                Text(steps && study ? "Set by your checklist and study plan" : steps ? "Set by your checklist" : "Set by your study plan").font(.callout).foregroundStyle(Ink.quiet)
            } else {
                Slider(value: $value, in: 0...100, step: 5) { editing in
                    sliding = editing
                    if !editing { Changes.save(a, WeekPlan.progress(a, Int(value)), "Change Progress", nav.undo) }
                }
                .labelsHidden().accessibilityLabel("Progress").accessibilityValue("\(Int(value)) percent")
            }
        }
        .onChange(of: a.effectiveProgress, initial: true) { if !sliding { value = Double($1) } }
    }
}

/// An assignment in a window of its own.
struct WorkPage: View {
    var id: String
    var body: some View {
        ScrollView {
            WorkDetail(id: id, place: .window).padding(30).frame(maxWidth: 680)
                .background(Ink.page, in: .rect(cornerRadius: 22)).overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(Ink.line) }
                .frame(maxWidth: .infinity).padding(26)
        }
        .modifier(EdgeFade())
    }
}

/// Which of the class's topics an assignment covers: matched by its words, by Claude, or picked by you.
private struct LectureMatch: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    var id: String, links: LectureLinksData
    @Binding var open: Bool
    var changed: (LectureLinksData) -> Void
    @State private var choice: ClaudeChoice?
    @State private var busy = false
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if !links.topics.isEmpty { Text("Topics: " + links.topics.map(\.name).joined(separator: ", ")).font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
            if open, let e = links.estimate {
                Text("Claude picks which of this class's topics the assignment covers.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                ClaudeNotice()
                ModelTable(choice: $choice, tokensIn: e.input_tokens, tokensOut: e.output_tokens, rightAway: true)
                HStack {
                    Spacer()
                    Button("Cancel") { open = false }
                    Button { match() } label: { MainLabel(busy ? "Matching" : "Match\(desk.price(choice, e.input_tokens, e.output_tokens).map { ", about \($0)" } ?? "")") }.buttonStyle(.glassProminent).disabled(busy || choice == nil || desk.settings?.has_key != true)
                }
            } else {
                HStack {
                    if links.estimate != nil { Button("Match with Claude…") { open = true } }
                    let left = links.all_topics.filter { t in !links.topics.contains { $0.id == t.id } }
                    Menu("Topics") {
                        if !links.topics.isEmpty { Section("Remove") { ForEach(links.topics) { t in Button(t.name) { call("DELETE", "/assignments/\(id)/topics/\(t.id)", nil) } } } }
                        Section("Add") { ForEach(left) { t in Button(t.name) { call("POST", "/assignments/\(id)/topics", ["topic_id": t.id]) } } }
                    }.menuStyle(.button).menuIndicator(.hidden).fixedSize()
                }
            }
        }
        .task { if desk.settings == nil { await desk.load() } }
        // Haiku is plenty for this.
        .onChange(of: desk.settings?.models.map(\.id), initial: true) { if choice == nil, let m = desk.settings?.models { choice = .init(model: (m.first { $0.id.contains("haiku") } ?? m.first)?.id ?? "", mode: "standard") } }
    }
    private func match() {
        guard let c = choice, !busy else { return }; busy = true
        Task {
            defer { busy = false }
            do { if let r = try await APIClient.shared?.ok("POST", "/assignments/\(id)/lectures/match", json: ["model": c.model]).decode(LectureLinksData.self) { changed(r); open = false; if r.matched == 0 { Store.shared.say("Claude didn't find a topic that fits.") } } } catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }
    private func call(_ m: String, _ path: String, _ json: [String: Any]?) {
        Task { do { if let r = try await APIClient.shared?.ok(m, path, json: json).decode(LectureLinksData.self) { changed(r) } } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
}
