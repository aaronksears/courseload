import QuickLook
import SwiftUI
import UniformTypeIdentifiers

/// One class, a part at a time: what's next in it, its work, its lectures, its topics, and studying for its tests.
@available(iOS 26.0, *)
struct GlassClass: View {
    var id: String
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @StateObject private var data: ClassData
    @ObservedObject private var notes = NoteStore.shared
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var part = ClassPart.overview
    @Environment(\.pad) private var pad
    @ObservedObject private var side = PadNav.shared
    /// Search asks for a part, and a topic to find in it, before it opens a class.
    static var wanted: (part: ClassPart, topic: String)?
    @State private var topic = ""
    @State private var sheet: Sheet?
    @State private var picking: Pick?
    @State private var pickedFor = Pick.files
    @State private var askSyllabus = false
    @State private var deleting = false
    @State private var busy = ""
    @State private var shown: URL?
    private enum Sheet: String, Identifiable { case details, edit, work, upload; var id: String { rawValue } }
    private enum Pick { case files, syllabus, work }
    init(id: String) { self.id = id; _data = StateObject(wrappedValue: .of(id)) }

    var body: some View {
        if let k = store.klass(id) { page(k) } else {
            GlassPage { if store.loadedAt == nil { ProgressView().frame(maxWidth: .infinity).padding(.top, 80) } else { GlassHead(title: "Not found", line: "This class was deleted.") } }
        }
    }

    private func page(_ k: ClassInfo) -> some View {
        GlassPage(klass: k) {
            head(k)
            Picker("Part of the class", selection: $part) { ForEach(ClassPart.allCases, id: \.self) { Text($0 == .assignments ? "Work" : $0.rawValue).tag($0) } }.pickerStyle(.segmented).frame(maxWidth: pad ? 620 : .infinity)
            if !busy.isEmpty { HStack(spacing: 10) { ProgressView(); Text(busy).foregroundStyle(Ink.ink) }.frame(maxWidth: .infinity, minHeight: 52).background(Ink.row, in: .rect(cornerRadius: 20)) }
            switch part {
            case .overview: ClassGlance(klass: k, data: data, part: $part)
            case .assignments: ClassWork(klass: k, add: { sheet = .work })
            case .lectures: ClassLectures(klass: k, data: data, upload: { sheet = .upload })
            case .topics: ClassTopicsSection(klass: k, find: topic).id(topic)
            case .study: ClassStudySection(klass: k)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Syllabus", systemImage: "list.clipboard") { openSyllabus() }.accessibilityHint(syllabus == nil ? "Adds the syllabus" : "Opens it")
                Menu("More", systemImage: "ellipsis") { more(k) }
            }
        }
        .refreshable { await load() }
        .task { await load() }
        .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if $0.object as? String == id { Task { await data.loadStudy() } } }
        .onChange(of: side.parts[id]) { _, p in if pad, let p { part = p } }.onChange(of: part) { if pad { side.parts[id] = part } }
        .onAppear { router.classOnScreen = id; if pad, let p = side.parts[id] { part = p }; if let w = Self.wanted { part = w.part; topic = w.topic; Self.wanted = nil } }.onDisappear { if router.classOnScreen == id { router.classOnScreen = nil } }
        .quickLookPreview($shown)
        .sheet(item: $sheet) { s in
            Group {
                switch s {
                case .details: ClassDetails(klass: k) { sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { sheet = .edit } }
                case .edit: ClassFormSheet(initial: k, onDelete: { sheet = nil; DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { deleting = true } })
                case .work: AssignmentFormSheet(defaultClassId: id)
                case .upload: UploadAudioSheet(defaultClassId: id) { router.push(LectureRoute(id: $0)) }
                }
            }.tint(Theme.accent)
        }
        .fileImporter(isPresented: Binding(get: { picking != nil }, set: { if !$0 { picking = nil } }),
                      allowedContentTypes: pickedFor == .work ? [.commaSeparatedText, .tabSeparatedText, .xml, .plainText] : [.item], allowsMultipleSelection: pickedFor == .files) { r in
            guard case .success(let urls) = r, !urls.isEmpty else { return }
            Task {
                if pickedFor == .work { busy = "Importing..."; await importWork(urls[0]) } else { busy = "Adding..."; await Materials.add(id, urls, kind: pickedFor == .syllabus ? "syllabus" : nil) }
                busy = ""
            }
        }
        .alert("Add the syllabus?", isPresented: $askSyllabus) { Button("Choose a File") { pick(.syllabus) }; Button("Cancel", role: .cancel) {} } message: { Text("Add it once, and this button opens it from then on. A PDF works best.") }
        .confirmationDialog("Delete \(k.name)?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete Class", role: .destructive) { Task { if await store.deleteClass(id) { store.say("Deleted \(k.name)."); dismiss() } } }
        } message: { Text("Its \(store.assignments.filter { $0.class_id == id }.count) assignments are deleted too. This can't be undone. To keep it but hide it, archive it instead.") }
    }

    private func head(_ k: ClassInfo) -> some View {
        HStack(alignment: .center, spacing: 14) {
            GlassTile(klass: k, size: 62)
            VStack(alignment: .leading, spacing: 3) {
                Text(k.name).font(.title.weight(.bold)).tracking(-0.4).foregroundStyle(Ink.ink).lineLimit(2).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                let line = [k.archived == true ? "Archived" : nil, k.class_number, k.professor, ClassDetails.place(k)].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: ", ")
                if !line.isEmpty { Text(line).font(.subheadline).foregroundStyle(Look.shared.backdrop.film ? Ink.ink : Ink.quiet).lineLimit(2) }
            }
            Spacer(minLength: 0)
        }
    }
    @ViewBuilder private func more(_ k: ClassInfo) -> some View {
        Button("Class Details", systemImage: "info.circle") { sheet = .details }
        if let u = ClassDetails.site(k) { Button("Course Site", systemImage: "globe") { openURL(u) } }
        Button("Edit Class", systemImage: "pencil") { sheet = .edit }
        Divider()
        Button("New Assignment", systemImage: "plus") { sheet = .work }
        Button("Add Files", systemImage: "doc.badge.plus") { pick(.files) }
        Button("Import Assignments", systemImage: "square.and.arrow.down") { pick(.work) }
        if syllabus != nil { Button("Replace the Syllabus", systemImage: "list.clipboard") { pick(.syllabus) } }
        Divider()
        Button(k.archived == true ? "Bring Back from the Archive" : "Archive", systemImage: "archivebox") {
            var c = k; c.archived = !(k.archived ?? false)
            Task { if await store.updateClass(c) { store.say(c.archived == true ? "Archived \(k.name)." : "\(k.name) is back.") } }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
    }
    private func pick(_ p: Pick) { pickedFor = p; picking = p }

    /// The newest, if there's more than one.
    private var syllabus: Materials.File? { data.study?.materials.first { $0.kind == "syllabus" } }
    private func openSyllabus() {
        guard let s = syllabus else {
            if data.study == nil { store.say("Still loading this class. Try again in a moment.") } else { askSyllabus = true }
            return
        }
        busy = "Opening the syllabus..."
        Task { do { shown = try await FileCache.url(FileSpot(s, id)) } catch { store.say(error.localizedDescription, error: true) }; busy = "" }
    }
    private func load() async { async let n: Void = notes.refresh(); async let d: Void = data.load(); _ = await (n, d) }

    private func importWork(_ u: URL) async {
        let lent = u.startAccessingSecurityScopedResource(); defer { if lent { u.stopAccessingSecurityScopedResource() } }
        guard let d = try? Data(contentsOf: u) else { store.say("Couldn't read \(u.lastPathComponent).", error: true); return }
        switch await store.importFile(classId: id, filename: u.lastPathComponent, data: d) {
        case .success(let r):
            let n = r["created"] as? Int ?? 0, same = r["duplicates_skipped"] as? Int ?? 0, bad = r["errors"] as? [String] ?? []
            store.say("Imported \(n) assignment\(n == 1 ? "" : "s")." + (same > 0 ? " \(same) already existed." : "") + (bad.isEmpty ? "" : " Skipped \(bad.count): \(bad.prefix(2).joined(separator: " "))"), error: !bad.isEmpty)
        case .failure(let e): store.say(e.localizedDescription, error: true)
        }
    }
}

// MARK: overview

@available(iOS 26.0, *)
private struct ClassGlance: View {
    var klass: ClassInfo
    @ObservedObject var data: ClassData
    @Binding var part: ClassPart
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @ObservedObject private var notes = NoteStore.shared
    var body: some View {
        let all = store.assignments.filter { $0.class_id == klass.id }, left = all.filter { !$0.isDone }
        let next = left.filter { $0.kind != .exam && $0.kind != .quiz }.sorted { ($0.due_date, $0.due_time ?? "", $0.title) < ($1.due_date, $1.due_time ?? "", $1.title) }
        let test = left.filter { ($0.kind == .exam || $0.kind == .quiz) && StudyPlan.takeDay($0) >= Day.today }.min { StudyPlan.takeDay($0) < StudyPlan.takeDay($1) }
        let rows = data.schedule(klass), gone = rows.filter { $0.date <= Day.today }, ahead = rows.first { $0.state == .today || $0.state == .upcoming }
        GlassSides(side: 440) {
        GlassPart("Due next") { if next.count > 3 { see("See all \(next.count)", .assignments) } } content: {
            if next.isEmpty { GlassEmpty(all.isEmpty ? "No assignments yet." : "Nothing left to turn in.") } else { GlassRows(items: Array(next.prefix(3))) { GlassWork($0, dated: true, inClass: true) } }
        }
        if let test { GlassPart("Next test") { NextTestRow(a: test, guide: data.study?.exams.first { $0.id == test.id }?.guide?.status) } }
        } right: {
        GlassPart("Lectures") { if rows.count > 3 { see("See all", .lectures) } } content: {
            let few = (ahead.map { [$0] } ?? []) + gone.reversed().filter { $0.date != ahead?.date }.prefix(2)
            if few.isEmpty { GlassEmpty(data.recs == nil ? "Loading..." : "Add meeting days to this class, and dates to its semester, to see its lectures here.") } else { GlassRows(items: few, inset: 66) { ClassLectureRow(row: $0, klass: klass) } }
        }
        let top = Array((data.topics?.topics ?? []).sorted { $0.score > $1.score }.prefix(4))
        if !top.isEmpty {
            GlassPart("Study first") { see("All topics", .topics) } content: {
                GlassRows(items: top, inset: 16) { t in
                    Button { part = .topics } label: {
                        HStack(spacing: 12) {
                            Text(t.name).fontWeight(.medium).foregroundStyle(Ink.ink).lineLimit(1); Spacer(minLength: 8)
                            ZStack(alignment: .leading) { Capsule().fill(Ink.ink.opacity(0.1)); Capsule().fill(Ink.tint(klass.color)).frame(width: max(6, 70 * CGFloat(min(100, t.level)) / 100)) }.frame(width: 70, height: 6).accessibilityHidden(true)
                        }.padding(.horizontal, 16).frame(minHeight: 50).contentShape(.rect)
                    }.buttonStyle(.plain).accessibilityValue(TopicWords.levelLabel(t.level))
                }
            }
        }
        }
    }
    private func see(_ t: String, _ p: ClassPart) -> some View { Button(t) { withAnimation(.snappy) { part = p } }.font(.subheadline.weight(.medium)).foregroundStyle(Ink.accent) }
}

/// The next test: how long you have, and the way into its study guide.
private struct NextTestRow: View {
    var a: Assignment, guide: String?
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    var body: some View {
        let day = StudyPlan.takeDay(a), n = max(0, Day.between(Day.today, day)), s = StudyPlan.sessions(a, in: store.assignments)
        VStack(spacing: 0) {
            Button { router.openAssignment(a.id) } label: {
                HStack(spacing: 14) {
                    ZStack { Circle().fill(Ink.tint(store.klass(a.class_id)?.color).opacity(0.24)); Text("\(n)").font(.title3.weight(.bold).monospacedDigit()).foregroundStyle(Ink.ink) }.frame(width: 44, height: 44).accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(a.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(2).multilineTextAlignment(.leading)
                        Text(n == 0 ? "Today" : n == 1 ? "Tomorrow" : "In \(n) days, \(Day.format(day, "EEEMMMd"))").font(.subheadline).foregroundStyle(Ink.quiet)
                        if !s.isEmpty { Text("\(s.filter(\.isDone).count) of \(s.count) study sessions done").font(.subheadline).foregroundStyle(Ink.quiet) }
                    }
                    Spacer(minLength: 0)
                }.padding(14).contentShape(.rect)
            }.buttonStyle(.plain)
            Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 72)
            Button { router.push(StudyGuideRoute(examId: a.id)) } label: {
                HStack(spacing: 14) { Image(systemName: "graduationcap").foregroundStyle(Ink.accent).frame(width: 44); Text("Study guide").fontWeight(.semibold).foregroundStyle(Ink.ink); Spacer(); GuideBadge(status: guide); Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Ink.quiet) }
                    .padding(.horizontal, 14).frame(minHeight: 52).contentShape(.rect)
            }.buttonStyle(.plain)
        }.background(Ink.row, in: .rect(cornerRadius: 20))
    }
}

// MARK: work

@available(iOS 26.0, *)
private struct ClassWork: View {
    var klass: ClassInfo, add: () -> Void
    @EnvironmentObject private var store: Store
    @State private var show = "open"
    @Environment(\.pad) private var pad
    var body: some View {
        let all = store.assignments.filter { $0.class_id == klass.id }, list = all.filter { $0.isDone == (show == "done") }.sorted { show == "done" ? $0.due_date > $1.due_date : ($0.due_date, $0.due_time ?? "99", $0.title) < ($1.due_date, $1.due_time ?? "99", $1.title) }
        HStack(spacing: 10) {
            Picker("Show", selection: $show) { Text("To Do").tag("open"); Text("Done").tag("done"); Text("Month").tag("month") }.pickerStyle(.segmented).frame(maxWidth: pad ? 420 : .infinity)
            Button(action: add) { Image(systemName: "plus").font(.body.weight(.semibold)).foregroundStyle(Ink.accent).frame(width: 44, height: 44).contentShape(.circle) }.buttonStyle(.plain).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("New assignment")
        }
        if show == "month" { MonthCalendar(assignments: all).tint(Theme.accent) }
        else if list.isEmpty { GlassEmpty(show == "done" ? "Nothing finished yet." : all.isEmpty ? "No assignments yet." : "Nothing left to do here.") }
        else { LazyVStack(spacing: 0) { ForEach(list) { a in if a.id != list.first?.id { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 54) }; GlassWork(a, dated: true, inClass: true) } }.background(Ink.row, in: .rect(cornerRadius: 20)) }
    }
}

// MARK: lectures

@available(iOS 26.0, *)
private struct ClassLectures: View {
    var klass: ClassInfo
    @ObservedObject var data: ClassData
    var upload: () -> Void
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var model: AppModel
    @ObservedObject private var notes = NoteStore.shared
    @Environment(\.openRecorder) private var openRecorder
    @State private var ahead = false
    @State private var term: TermEditorTarget?
    var body: some View {
        let rows = data.schedule(klass), today = Day.today, gone = rows.filter { $0.date <= today }, later = rows.filter { $0.date > today }
        let weeks = Dictionary(grouping: gone.reversed()) { Day.weekStart($0.date) }.sorted { $0.key > $1.key }
        HStack(spacing: 10) {
            Button { model.recordClass = klass.id; openRecorder() } label: { Label("Record", systemImage: "mic").frame(maxWidth: .infinity, minHeight: 32) }
            Button(action: upload) { Label("Add audio", systemImage: "square.and.arrow.down").frame(maxWidth: .infinity, minHeight: 32) }
        }.buttonStyle(.glass).fontWeight(.semibold).foregroundStyle(Ink.accent)
        dates
        if rows.isEmpty { GlassEmpty(data.recs == nil ? "Loading..." : "No lectures yet. Record one to see it here.") }
        if !later.isEmpty { GlassPart("Still to come", open: $ahead) { Text("\(later.count)").foregroundStyle(Ink.quiet) } content: { list(later) } }
        ForEach(weeks, id: \.key) { w, l in GlassPart(Day.weekName(w)) { list(l) } }
        OtherNotesCard(klass: klass)
            .sheet(item: $term) { TermEditorSheet(target: $0).tint(Theme.accent) }
    }
    private func list(_ l: [Lectures.Row]) -> some View { GlassRows(items: l, inset: 66) { ClassLectureRow(row: $0, klass: klass) } }
    /// What's missing before every lecture can be listed.
    @ViewBuilder private var dates: some View {
        let t = store.terms.first { $0.name == klass.term }
        if t?.start_date == nil || t?.end_date == nil {
            if let name = klass.term, !name.isEmpty {
                VStack(alignment: .leading, spacing: 12) {
                    Text("Add the first and last day of class for \(name) to list every lecture here.").foregroundStyle(Ink.ink)
                    Button("Set the Dates") { term = .term(name) }.buttonStyle(.glass).foregroundStyle(Ink.accent)
                }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 20))
            } else { GlassEmpty("Give this class a semester, under Edit Class, to list every lecture here.") }
        } else if (klass.meeting_days ?? "").isEmpty { GlassEmpty("Add its meeting days, under Edit Class, to list every lecture here.") }
    }
}

/// One of a class's meetings: recorded, still to come, or missed. A note written for it shows too.
struct ClassLectureRow: View {
    var row: Lectures.Row, klass: ClassInfo
    @EnvironmentObject private var router: Router
    @ObservedObject private var notes = NoteStore.shared
    var body: some View {
        let name = row.number.map { "Lecture \($0)" } ?? "Lecture", written = row.note.map { $0.written || !notes.text($0.id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? false
        if row.recordings.isEmpty {
            let ahead = row.state == .today || row.state == .upcoming
            line(ahead ? "calendar" : written ? "note.text" : "mic.slash", written && row.number == nil ? row.note?.name ?? name : name,
                 ahead ? [Day.time(klass.start_time).map { "\(row.state == .today ? "Today" : Day.format(row.date, "EEEE")) at \($0)" }, written ? "has notes" : nil].compactMap { $0 }.joined(separator: ", ") : row.state == .extra ? "Notes only" : written ? "Not recorded, has notes" : "Not recorded",
                 Day.pretty(row.date), quiet: !ahead && !written) { router.push(MissedLectureRoute(classId: klass.id, date: row.date, number: row.number)) }
        } else {
            VStack(spacing: 0) {
                ForEach(row.recordings) { r in
                    let title = r.title.isEmpty ? name : r.title, ready = r.status == "transcribed"
                    let facts = [ready ? lectureLength(r.duration_sec ?? 0) : (ClassRecording.statusLabels[r.status] ?? r.status) + (r.status == "transcribing" ? ", \(r.progress ?? 0)%" : ""), ready && r.summary_status == "done" ? "summary" : "", written ? "notes" : ""].filter { !$0.isEmpty }.joined(separator: ", ")
                    if r.id != row.recordings.first?.id { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 66) }
                    line(r.status == "failed" ? "exclamationmark.triangle" : "waveform", title, facts, Day.pretty(r.date)) { router.push(LectureRoute(id: r.id)) }
                }
            }
        }
    }
    private func line(_ symbol: String, _ title: String, _ detail: String, _ end: String, quiet: Bool = false, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 14) {
                Image(systemName: symbol).font(.system(size: 17, weight: .medium)).foregroundStyle(quiet ? Ink.quiet : Ink.accent).frame(width: 38, height: 38).background(quiet ? Ink.line : Ink.accent.opacity(0.13), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) { Text(title).fontWeight(.semibold).foregroundStyle(quiet ? Ink.quiet : Ink.ink).lineLimit(2).multilineTextAlignment(.leading); if !detail.isEmpty { Text(detail).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1) } }
                Spacer(minLength: 6)
                Text(end).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize()
            }.padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 62).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }
}

// MARK: details

/// Everything else about a class, a line each.
struct ClassDetails: View {
    var klass: ClassInfo, edit: () -> Void
    @Environment(\.openURL) private var openURL
    @Environment(\.dismiss) private var dismiss
    static func place(_ k: ClassInfo) -> String { [k.location, k.room].compactMap { $0?.isEmpty == false ? $0 : nil }.joined(separator: " ") }
    static func site(_ k: ClassInfo) -> URL? { siteHref(k.site_url) }
    private var days: String {
        let names = Calendar.current.weekdaySymbols, d = Lectures.weekdays(klass.meeting_days).map { names[$0] }
        return d.count < 2 ? d.first ?? "" : d.dropLast().joined(separator: ", ") + " and " + d.last!
    }
    var body: some View {
        let k = klass, times = [Day.time(k.start_time), Day.time(k.end_time)].compactMap { $0 }.joined(separator: " to "), notes = (k.notes ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = [("Code", k.class_number), ("Section", k.section), ("Professor", k.professor), ("Days", days), ("Time", times), ("Place", Self.place(k)), ("Semester", k.term), ("Credits", k.credits)].filter { !($0.1 ?? "").trimmingCharacters(in: .whitespaces).isEmpty }
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    HStack(spacing: 14) { GlassTile(klass: k, size: 52); Text(k.name).font(.title2.weight(.bold)).foregroundStyle(Ink.ink) }
                    if rows.isEmpty, notes.isEmpty { GlassEmpty("Nothing here yet. Add its code, professor, times and place.") }
                    if !rows.isEmpty {
                        VStack(spacing: 0) {
                            ForEach(rows, id: \.0) { n, v in
                                if n != rows.first?.0 { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 16) }
                                HStack(alignment: .firstTextBaseline) { Text(n).foregroundStyle(Ink.quiet); Spacer(minLength: 16); Text(v ?? "").fontWeight(.medium).foregroundStyle(Ink.ink).multilineTextAlignment(.trailing).fixedSize(horizontal: false, vertical: true).textSelection(.enabled) }.padding(.horizontal, 16).padding(.vertical, 12)
                            }
                        }.background(Ink.row, in: .rect(cornerRadius: 20))
                    }
                    if !notes.isEmpty {
                        VStack(alignment: .leading, spacing: 8) { Text("Notes").font(.headline).foregroundStyle(Ink.ink); NoteReader(text: notes).textSelection(.enabled) }.padding(16).frame(maxWidth: .infinity, alignment: .leading).background(Ink.row, in: .rect(cornerRadius: 20))
                    }
                }.padding(16)
            }
            .navigationTitle("Class details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } }
                ToolbarItemGroup(placement: .topBarTrailing) { if let u = Self.site(k) { Button("Course Site", systemImage: "globe") { openURL(u) } }; Button("Edit", action: edit) }
            }
        }
        .presentationDetents(Device.isPad ? [.large] : [.medium, .large])
    }
}
