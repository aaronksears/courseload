import SwiftUI
import UniformTypeIdentifiers

/// One class: what's next in it, its assignments, lectures and topics, and studying for its tests.
struct ClassPage: View {
    @Environment(Navigator.self) private var nav
    @Environment(\.openURL) private var openURL
    @ObservedObject private var store = Store.shared
    @StateObject private var data: ClassData
    @State private var deleting = false
    @State private var importing = false
    @State private var dropping = false
    @State private var facts = false
    @State private var adding = false
    @State private var over = false
    @State private var narrow = false
    @FocusState private var focused: Bool
    var id: String
    init(id: String) { self.id = id; _data = StateObject(wrappedValue: .of(id)) }

    var body: some View {
        let part = nav.parts[id] ?? .overview
        if let k = store.klass(id) {
            Group {
                if part == .topics { VStack(alignment: .leading, spacing: 18) { top(k, part); TopicsPart(klass: k, data: data) }.modifier(Pad()) } else {
                    ScrollView {
                        VStack(alignment: .leading, spacing: 18) {
                            top(k, part)
                            switch part {
                            case .assignments: AssignmentBar(classId: id); AssignmentParts(classId: id)
                            case .lectures: LecturesPart(klass: k, data: data)
                            case .study: StudyPart(klass: k, data: data, narrow: narrow)
                            default: Overview(klass: k, data: data, narrow: narrow)
                            }
                        }
                        .modifier(Pad())
                    }
                    .scrollIndicators(.never).modifier(EdgeFade())
                }
            }
            .onGeometryChange(for: Bool.self) { $0.size.width < 860 } action: { narrow = $0 }
            .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }.onChange(of: nav.shown) { focused = $1 }
            .task { async let n: Void = NoteStore.shared.refresh(); async let h: Void = HandStore.shared.refresh(); async let d: Void = data.load(); async let c: Void = ClaudeDesk.shared.load(); _ = await (n, h, d, c) }
            .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if $0.object as? String == id { Task { await data.loadStudy() } } }
            .dropDestination(for: URL.self) { urls, _ in let f = urls.filter(\.isFileURL); guard !f.isEmpty else { return false }; Task { await Materials.add(id, f) }; return true } isTargeted: { dropping = $0 }
            .modifier(DropGlow(on: dropping, words: "Add to \(k.name)"))
            .confirmationDialog("Delete \(k.name)?", isPresented: $deleting) {
                Button("Delete Class", role: .destructive) { Task { if await store.deleteClass(id) { store.say("Deleted \(k.name)."); nav.go(.today) } } }
            } message: { Text("Its \(store.assignments.filter { $0.class_id == id }.count) assignments are deleted too. This can't be undone. You can archive it instead.") }
        } else if store.loadedAt == nil { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) } else {
            ContentUnavailableView { Label("This class was deleted", systemImage: "book.closed").foregroundStyle(Ink.ink) }
        }
    }

    private struct Pad: ViewModifier { func body(content: Content) -> some View { content.padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 24) } }

    private func top(_ k: ClassInfo, _ part: ClassPart) -> some View {
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .title, spacing: 10) {
                ClassHead(klass: k)
                Spacer()
                RoundButton("Class Details", "info", help: "Class details") { facts = true }
                    .popover(isPresented: $facts, arrowEdge: .bottom) { ClassFacts(klass: k) { facts = false; nav.classForm = id } }
                RoundButton("Syllabus", "list.clipboard", help: syllabus == nil ? "Add the syllabus" : "Open the syllabus") { if let s = syllabus { nav.go(.file(FileSpot(s, id))) } else { adding = true } }
                    .popover(isPresented: $adding, arrowEdge: .bottom) {
                        VStack(alignment: .leading, spacing: 14) {
                            Text("Syllabus").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
                            DropSlot(title: "Choose the syllabus", hint: "Or drop it here", symbol: "list.clipboard", over: over) { adding = false; Materials.choose(id, kind: "syllabus") }
                                .dropDestination(for: URL.self) { u, _ in guard let f = u.first(where: \.isFileURL) else { return false }; adding = false; Task { await Materials.add(id, [f], kind: "syllabus") }; return true } isTargeted: { over = $0 }
                        }.modifier(PopUp(width: 370))
                    }
                if let u = ClassPage.site(k) { RoundButton("Course Site", "globe", help: "Open the course site") { openURL(u) } }
                RoundMenu(name: "Class options") {
                    Button("Edit Class…") { nav.classForm = id }
                    Button("New Assignment…") { nav.adding = true }
                    Button("Add Files…") { Materials.choose(id) }
                    Divider()
                    Button(importing ? "Importing" : "Import Assignments…") { importFile() }.disabled(importing)
                    Button("Save an Import Template…") { template() }
                    Divider()
                    Button("Open in New Tab") { DesignSwitch.newWindow(.klass(id), tab: true) }
                    Button("Open in New Window") { DesignSwitch.newWindow(.klass(id)) }
                    Divider()
                    Button(k.archived == true ? "Bring Back from the Archive" : "Archive") { archive(k) }
                    Button("Delete…", role: .destructive) { deleting = true }
                }
            }
            Segments(items: ClassPart.allCases.map { ($0.rawValue, $0.rawValue) }, choice: part.rawValue, name: "Part of the class") { if let p = ClassPart(rawValue: $0) { nav.parts[id] = p } }.frame(maxWidth: 540)
        }
    }

    /// "Mon, Wed and Fri", and "9:00 AM to 9:50 AM".
    static func days(_ k: ClassInfo) -> String {
        let names = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"], d = Lectures.weekdays(k.meeting_days).map { names[$0] }
        return d.count < 2 ? d.first ?? "" : d.dropLast().joined(separator: ", ") + " and " + d.last!
    }
    static func place(_ k: ClassInfo) -> String { [k.location, k.room].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ") }
    static func site(_ k: ClassInfo) -> URL? { k.site_url.flatMap(URL.init(string:)).flatMap { ["http", "https"].contains($0.scheme ?? "") ? $0 : nil } }

    /// The newest, if there's more than one.
    private var syllabus: Materials.File? { data.study?.materials.first { $0.kind == "syllabus" } }

    private func archive(_ k: ClassInfo) {
        var c = k; c.archived = !(k.archived ?? false)
        Task { if await store.updateClass(c) { store.say(c.archived == true ? "Archived \(k.name)." : "\(k.name) is back.", action: "Undo") { var b = c; b.archived = k.archived ?? false; Task { await store.updateClass(b) } } } }
    }
    private func importFile() {
        let p = NSOpenPanel(); p.allowedContentTypes = [.commaSeparatedText, .tabSeparatedText, .xml, .plainText]; p.message = "Choose a CSV or XML file of assignments for this class."
        guard p.runModal() == .OK, let u = p.url, let d = try? Data(contentsOf: u) else { return }
        importing = true
        Task {
            defer { importing = false }
            switch await store.importFile(classId: id, filename: u.lastPathComponent, data: d) {
            case .success(let r):
                let n = r["created"] as? Int ?? 0, same = r["duplicates_skipped"] as? Int ?? 0, bad = r["errors"] as? [String] ?? []
                store.say("Imported \(n) assignment\(n == 1 ? "" : "s")." + (same > 0 ? " \(same) already existed." : "") + (bad.isEmpty ? "" : " Skipped \(bad.count): \(bad.prefix(2).joined(separator: " "))"), error: !bad.isEmpty)
            case .failure(let e): store.say(e.localizedDescription, error: true)
            }
        }
    }
    private func template() {
        let s = NSSavePanel(); s.nameFieldStringValue = "assignments template.csv"
        guard s.runModal() == .OK, let u = s.url else { return }
        Task { do { if let r = try await APIClient.shared?.ok("GET", "/import/csv-template") { try r.data.write(to: u); store.say("Saved \(u.lastPathComponent).") } } catch { store.say(error.localizedDescription, error: true) } }
    }
}

/// A class's code, like "CHEM 231", on a little of its color.
struct ClassCode: View {
    var klass: ClassInfo
    var body: some View {
        if let c = klass.class_number?.trimmingCharacters(in: .whitespaces), !c.isEmpty {
            Text(c).font(.system(size: 13, weight: .semibold)).foregroundStyle(Ink.ink).lineLimit(1).padding(.horizontal, 10).frame(height: 24).background(Ink.under, in: .capsule).background(Ink.tint(klass.color).opacity(0.55), in: .capsule)
        }
    }
}
/// What you need at a glance: the name, the code, and when and where it meets. The rest is in its details.
private struct ClassHead: View {
    var klass: ClassInfo
    var body: some View {
        let days = ClassPage.days(klass), place = ClassPage.place(klass)
        let when = days + (Day.time(klass.start_time).map { days.isEmpty ? $0 : " at \($0)" } ?? "")
        VStack(alignment: .leading, spacing: 10) {
            Text(klass.name).font(.system(size: 40, weight: .bold)).tracking(-0.6).foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.6).accessibilityAddTraits(.isHeader).alignmentGuide(.title) { $0[VerticalAlignment.center] }
            HStack(spacing: 10) {
                ClassCode(klass: klass)
                Text([klass.archived == true ? "Archived" : "", when, place].filter { !$0.isEmpty }.joined(separator: ", ")).font(.title3).foregroundStyle(Ink.quiet).lineLimit(1)
            }
            .frame(minHeight: 24)
        }
    }
}
/// Everything else about a class, a line each.
private struct ClassFacts: View {
    @Environment(\.openURL) private var openURL
    var klass: ClassInfo, edit: () -> Void
    @State private var tall: CGFloat = 100
    var body: some View {
        let k = klass, times = [Day.time(k.start_time), Day.time(k.end_time)].compactMap { $0 }.joined(separator: " to "), notes = (k.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = [("Code", k.class_number), ("Section", k.section), ("Professor", k.professor), ("Days", ClassPage.days(k)), ("Time", times), ("Place", ClassPage.place(k)), ("Semester", k.term), ("Credits", k.credits)].filter { !($0.1 ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        VStack(alignment: .leading, spacing: 16) {
            Text("Class details").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            if rows.isEmpty, notes.isEmpty { Text("No details yet.").foregroundStyle(Ink.quiet) }
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 16, verticalSpacing: 9) {
                ForEach(rows, id: \.0) { n, v in GridRow { Text(n).foregroundStyle(Ink.quiet); Text(v ?? "").fontWeight(.medium).foregroundStyle(Ink.ink).textSelection(.enabled).fixedSize(horizontal: false, vertical: true) } }
            }
            if !notes.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notes").foregroundStyle(Ink.quiet)
                    ScrollView {
                        Text((try? AttributedString(markdown: notes, options: .init(interpretedSyntax: .inlineOnlyPreservingWhitespace))) ?? AttributedString(notes))
                            .foregroundStyle(Ink.ink).tint(Ink.accent).lineSpacing(3).textSelection(.enabled).fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                    }.scrollIndicators(.never).modifier(EdgeFade(depth: 20)).frame(height: min(tall, 220))
                }
            }
            HStack {
                if let u = ClassPage.site(k) { Button("Course Site", systemImage: "globe") { openURL(u) } }
                Spacer()
                Button("Edit…", action: edit)
            }.controlSize(.large).padding(.top, 2)
        }
        .modifier(PopUp(width: 370))
    }
}

/// A class at a glance.
private struct Overview: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var notes = NoteStore.shared
    var klass: ClassInfo
    @ObservedObject var data: ClassData
    var narrow: Bool

    var body: some View {
        let all = store.assignments.filter { $0.class_id == klass.id }, left = all.filter { !$0.isDone }
        let next = left.filter { $0.kind != .exam && $0.kind != .quiz }.sorted { ($0.due_date, $0.due_time ?? "", $0.title) < ($1.due_date, $1.due_time ?? "", $1.title) }
        let tests = left.filter { ($0.kind == .exam || $0.kind == .quiz) && StudyPlan.takeDay($0) >= Day.today }.sorted { StudyPlan.takeDay($0) < StudyPlan.takeDay($1) }
        let rows = data.schedule(klass), gone = rows.filter { $0.date <= Day.today }, recorded = gone.filter { !$0.recordings.isEmpty }.count
        let sides = narrow ? AnyLayout(VStackLayout(spacing: 14)) : AnyLayout(HStackLayout(alignment: .top, spacing: 14))
        sides {
            VStack(spacing: 14) {
                box("Due next", all.isEmpty ? "" : "\(all.count - left.count) of \(all.count) done") {
                    if next.isEmpty { Text(all.isEmpty ? "No assignments yet." : "Nothing left to turn in.").foregroundStyle(Ink.quiet).padding(.horizontal, 4).padding(.vertical, 6) }
                    ForEach(next.prefix(3)) { WideRow(a: $0, inClass: true, dated: true) }
                    if next.count > 3 { Button("All Assignments") { nav.parts[klass.id] = .assignments }.padding(.top, 5) }
                }
                box("Lectures", gone.isEmpty ? "" : "\(recorded) of \(gone.count) recorded") {
                    let ahead = rows.first { $0.state == .today || $0.state == .upcoming }
                    if rows.isEmpty { Text(data.recs == nil ? "Loading." : "Needs meeting days and semester dates.").foregroundStyle(Ink.quiet).padding(.horizontal, 4).padding(.vertical, 6) }
                    ForEach((ahead.map { [$0] } ?? []) + gone.reversed().filter { $0.date != ahead?.date }.prefix(3)) { LectureRow(row: $0, klass: klass) }
                    if rows.count > 4 { Button("All Lectures") { nav.parts[klass.id] = .lectures }.padding(.top, 5) }
                }
            }
            VStack(spacing: 14) {
                if let t = tests.first {
                    Panel(title: "Next test") { NextTest(a: t, data: data) }
                }
                let top = (data.topics?.topics ?? []).sorted { $0.score > $1.score }.prefix(5)
                if !top.isEmpty {
                    Panel(title: "Study first") {
                        VStack(spacing: 2) {
                            ForEach(Array(top)) { t in
                                Button { nav.go(class: klass.id, .topics, topic: t.id) } label: { HStack { Text(t.name).font(.body.weight(.medium)).foregroundStyle(Ink.ink).lineLimit(1); Spacer(); Meter(level: t.level, color: klass.color) }.padding(.horizontal, 8).padding(.vertical, 7).contentShape(.rect) }
                                    .buttonStyle(.plain).modifier(Outline(radius: 9)).accessibilityValue(TopicWords.levelLabel(t.level))
                            }
                        }
                    }
                }
            }
            .frame(width: narrow ? nil : 330)
        }
    }
    private func box<C: View>(_ t: String, _ end: String, @ViewBuilder _ c: @escaping () -> C) -> some View {
        Panel(title: t) { c() }.overlay(alignment: .topTrailing) { Text(end).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).padding(.top, 17).padding(.trailing, 18) }
    }
}

/// The next test: how long you have, and the way into its guide and plan.
private struct NextTest: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    var a: Assignment
    @ObservedObject var data: ClassData
    var body: some View {
        let day = StudyPlan.takeDay(a), n = Day.between(Day.today, day), s = StudyPlan.sessions(a, in: store.assignments)
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                DayCount(days: n, color: store.klass(a.class_id)?.color, size: 48)
                VStack(alignment: .leading, spacing: 2) {
                    Text(a.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(2)
                    Text(n > 1 ? "\(DayCount.words(n)), \(Day.format(day, "EEEMMMd"))" : DayCount.words(n)).font(.callout).foregroundStyle(Ink.quiet)
                    if !s.isEmpty { Text("\(s.filter(\.isDone).count) of \(s.count) study sessions done").font(.callout).foregroundStyle(Ink.quiet) }
                }
                Spacer(minLength: 0)
            }
            .padding(4).modifier(OpensWork(a: a, edge: .leading, key: "test:" + a.id))
            HStack(spacing: 10) { GuideButton(a: a, status: data.study?.exams.first { $0.id == a.id }?.guide?.status); PlanButton(a: a) }.padding(.top, 5)
        }
    }
}

/// How stressed a topic is, as a bar in the class's color.
struct Meter: View {
    var level: Int, color: String?
    var body: some View {
        ZStack(alignment: .leading) { Capsule().fill(Ink.ink.opacity(0.1)); Capsule().fill(Ink.tint(color)).frame(width: max(6, 74 * CGFloat(min(100, level)) / 100)) }.frame(width: 74, height: 6).accessibilityHidden(true)
    }
}

/// One of a class's meetings: recorded, still to come, or missed.
struct LectureRow: View {
    @Environment(Navigator.self) private var nav
    var row: Lectures.Row, klass: ClassInfo
    var body: some View {
        let name = row.number.map { "Lecture \($0)" } ?? "Lecture", typed = row.note?.written == true, written = typed || row.drawn
        if row.recordings.isEmpty {
            let ahead = row.state == .today || row.state == .upcoming, today = row.state == .today
            OpenRow(symbol: ahead ? "calendar" : written ? "note.text" : "mic.slash", title: typed && row.number == nil ? row.note!.name : name,
                    detail: ahead ? [Day.time(klass.start_time).map { "\(today ? "Today" : Day.format(row.date, "EEEE")) at \($0)" }, written ? "Your notes are ready" : nil].compactMap { $0 }.joined(separator: ". ") : row.state == .extra ? "Notes only" : written ? "Not recorded. Has notes" : "Not recorded",
                    end: Day.pretty(row.date), quiet: !ahead && !written) { nav.go(.missed(klass.id, row.date)) }
        } else {
            ForEach(row.recordings) { r in
                let ready = r.status == "transcribed", title = r.title.isEmpty ? name : r.title, n = r.topics?.count ?? 0
                let facts = ready ? [title.contains(name) ? nil : name, r.summary_status == "done" ? "Summary" : nil, n > 0 ? TopicWords.plural(n, "topic") : nil, written ? "Notes" : nil].compactMap { $0 }.joined(separator: ", ")
                    : (ClassRecording.statusLabels[r.status] ?? r.status) + (r.status == "transcribing" ? ", \(r.progress ?? 0)%" : "")
                OpenRow(symbol: r.status == "failed" ? "exclamationmark.triangle" : "waveform", title: title, detail: facts, end: [lectureLength(r.duration_sec ?? 0), Day.pretty(r.date)].filter { !$0.isEmpty }.joined(separator: ", ")) { nav.go(.lecture(r.id)) }
                    .contextMenu { Button("Open in New Tab") { DesignSwitch.newWindow(.lecture(r.id), tab: true) }; Button("Open in New Window") { DesignSwitch.newWindow(.lecture(r.id)) } }
            }
        }
    }
}

/// Every lecture of the class, newest first, with the ones still to come folded away.
private struct LecturesPart: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @ObservedObject private var folds = Folds.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    var klass: ClassInfo
    @ObservedObject var data: ClassData
    @State private var only = "all"

    var body: some View {
        let rows = data.schedule(klass), today = Day.today, gone = rows.filter { $0.date <= today }.reversed().filter { only == "all" || (only == "rec") == !$0.recordings.isEmpty }, ahead = rows.filter { $0.date > today }
        let done = rows.filter { $0.date <= today && !$0.recordings.isEmpty }.count, all = rows.filter { $0.date <= today }.count
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 10) {
                Segments(items: [("all", "All"), ("rec", "Recorded"), ("not", "Not recorded")], choice: only, name: "Show") { only = $0 }.frame(width: 300)
                Text(all == 0 ? "" : "\(done) of \(all) recorded").font(.callout).foregroundStyle(Ink.quiet).padding(.leading, 4)
                Spacer()
                Button("Record…") { nav.recordClass = klass.id; nav.recording = true }.disabled(recorder.state != .idle)
                Button("Upload Audio…") { nav.uploadFor = (klass.id, today); nav.uploading = true }
            }
            if rows.isEmpty {
                Panel(title: data.recs == nil ? "Loading" : "No lectures yet") { Text(data.recs == nil ? "Getting this class's recordings." : "Needs meeting days and semester dates.").foregroundStyle(Ink.quiet).padding(.leading, 4) }
            }
            if !ahead.isEmpty, only == "all" {
                let key = "class:ahead", shut = !folds.shut.contains(key) // folded until you open it
                group { FoldHead(key: key, all: [key], count: ahead.count, shut: shut) { Text("Still to come").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink) }; if !shut { ForEach(ahead) { LectureRow(row: $0, klass: klass) } } }
            }
            if only == "all", notes.loaded { others }
            let weeks = Dictionary(grouping: gone) { Day.weekStart($0.date) }.sorted { $0.key > $1.key }, keys = weeks.map { "class:\(klass.id):\($0.key)" }
            // Only the weeks in view are built.
            LazyVStack(alignment: .leading, spacing: 14) { ForEach(weeks, id: \.key) { w, list in
                let key = "class:\(klass.id):\(w)", shut = folds.shut.contains(key), n = Day.between(w, Day.weekStart(today)) / 7
                group {
                    FoldHead(key: key, all: keys, count: list.count, shut: shut) { Text(n == 0 ? "This week" : n == 1 ? "Last week" : WeekPage.span(w)).font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink) }
                    if !shut { ForEach(list) { LectureRow(row: $0, klass: klass) } }
                }
            } }
        }
    }
    /// Notes that aren't for one lecture, typed and handwritten, newest first.
    @ViewBuilder private var others: some View {
        let typed = notes.inClass(klass.id).filter { $0.kind != "lecture" }.map { n in (id: n.id, symbol: "doc.text", name: n.name, detail: n.preview.isEmpty ? "Nothing written yet" : n.preview, date: n.date, at: n.updated_at ?? "9") }
        let drawn = hand.all.filter { $0.kind == "page" && $0.class_id == klass.id }.map { p in (id: p.id, symbol: "pencil.and.scribble", name: p.name, detail: p.text.split(separator: "\n").first.map(String.init) ?? "Handwritten", date: p.date, at: p.updated_at ?? "9") }
        let rows = (typed + drawn).sorted { $0.at > $1.at }, key = "class:\(klass.id):notes", shut = folds.shut.contains(key)
        group {
            HStack(spacing: 10) {
                FoldHead(key: key, all: [key], count: rows.count, shut: shut) { Text("Other notes").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink) }
                Button("New Note", systemImage: "square.and.pencil") {
                    if let id = notes.create(classId: klass.id, term: klass.term ?? "", today: Day.today) { nav.naming = true; nav.note = id; nav.go(.notes) } else { Store.shared.say("Your notes haven't loaded yet. Try again in a moment.", error: true) }
                }.labelStyle(.iconOnly).buttonStyle(RoundGlass()).help("New note")
            }
            if !shut { ForEach(rows, id: \.id) { r in
                OpenRow(symbol: r.symbol, title: r.name, detail: r.detail, end: Day.pretty(r.date)) { nav.note = r.id; nav.go(.notes) }
                    .contextMenu { Button("Open in New Window") { DesignSwitch.newWindow(.note(r.id)) } }
            } }
        }
    }
    private func group<C: View>(@ViewBuilder _ c: () -> C) -> some View {
        VStack(alignment: .leading, spacing: 10) { c() }.padding(14).frame(maxWidth: .infinity, alignment: .topLeading).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
    }
}
