import PDFKit
import SwiftUI
import UIKit

// Your notes (the web's pages/Notes.jsx, pages/Note.jsx and components/NoteList.jsx): every
// note by class, one note with its editor, and the cards on class and lecture pages.
// Saving, offline copies and clashes are in NoteStore.swift, what the Markdown means in
// NoteText.swift, and how it looks in NoteReader.swift.

extension NoteStore {
    /// The app is going to the background: send what's typed, with the little time iOS gives.
    func flushInBackground() {
        guard !drafts.isEmpty else { return }
        var task = UIBackgroundTaskIdentifier.invalid
        let end = {
            if task != .invalid { UIApplication.shared.endBackgroundTask(task); task = .invalid }
        }
        task = UIApplication.shared.beginBackgroundTask(withName: "notes") { end() }
        Task { await flush(); end() }
    }
}

// MARK: lists

private struct NoteRow: View {
    var note: NoteItem
    var next: String?
    /// Its lecture's handwriting.
    var drawn: HandPage?
    @EnvironmentObject var router: Router

    var body: some View {
        let lecture = note.kind == "lecture", written = note.written || drawn != nil
        let about = [lecture ? "" : note.folder,
                     lecture && !note.scheduled ? "Not on the schedule" : "",
                     note.date == next && !written ? (note.date == Day.today ? "Today" : "Next class") : "",
                     note.preview, drawn == nil ? "" : "Handwritten"].filter { !$0.isEmpty }.joined(separator: " · ")
        Button { if let drawn, !note.written { router.push(NativeRoute.hand(drawn.id)) } else { router.push(NativeRoute.note(note.id)) } } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: lecture ? "calendar" : "doc.text")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(written ? Theme.accent : Theme.ink.opacity(0.3))
                    .frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(note.name).font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink.opacity(written ? 1 : 0.55)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Day.format(note.date, "MMMd")).font(.caption).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.5))
                    }
                    Text(about.isEmpty ? "Blank" : about).font(.caption)
                        .foregroundStyle(Theme.ink.opacity(about.isEmpty ? 0.4 : 0.55)).lineLimit(1)
                }
            }
            .padding(.vertical, 8)
            .frame(minHeight: 52)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
    }
}

/// One class's notes (or a semester's General ones): your own, then one per lecture.
private struct NoteListView: View {
    var notes: [NoteItem]
    /// The same class's handwriting.
    var pages: [HandPage] = []
    @State private var all = false

    var body: some View {
        let drawn = Dictionary(pages.filter { $0.kind == "lecture" && !$0.blank }.map { ($0.date, $0) }, uniquingKeysWith: { a, _ in a })
        let g = NoteGroups(notes, today: Day.today, showAll: all, drawn: Set(drawn.keys)), loose = HandStore.loose(pages, beside: notes).sorted { ($0.updated_at ?? "9") > ($1.updated_at ?? "9") }
        VStack(alignment: .leading, spacing: 12) {
            if notes.isEmpty, loose.isEmpty {
                Text("No notes yet.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
            }
            if !g.own.isEmpty || !loose.isEmpty {
                VStack(spacing: 0) {
                    ForEach(loose) { p in HandNoteRow(page: p); if p.id != loose.last?.id || !g.own.isEmpty { Divider().overlay(Theme.line.opacity(0.7)) } }
                    if !g.own.isEmpty { rows(g.own, nil, [:]) }
                }
            }
            if !g.lectures.isEmpty || g.blank > 0 {
                VStack(alignment: .leading, spacing: 2) {
                    FieldLabel("Lecture notes")
                    rows(g.lectures, g.next, drawn)
                    if g.blank > 0 {
                        Button(all ? "Hide blank ones" : "Show \(g.blank) blank one\(g.blank == 1 ? "" : "s")") { all.toggle() }
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
                            .frame(minHeight: 44)
                    }
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func rows(_ list: [NoteItem], _ next: String?, _ drawn: [String: HandPage]) -> some View {
        LazyVStack(spacing: 0) {
            ForEach(Array(list.enumerated()), id: \.element.id) { i, n in
                NoteRow(note: n, next: next, drawn: drawn[n.date])
                if i < list.count - 1 { Divider().overlay(Theme.line.opacity(0.7)) }
            }
        }
    }
}

/// A handwritten page in a list of notes.
private struct HandNoteRow: View {
    var page: HandPage
    @EnvironmentObject var router: Router
    var body: some View {
        Button { PadNav.shared.words = ""; router.push(NativeRoute.hand(page.id)) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Image(systemName: "pencil.and.scribble").font(.system(size: 15, weight: .semibold)).foregroundStyle(page.blank ? Theme.ink.opacity(0.3) : Theme.accent).frame(width: 20)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(page.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(page.blank ? 0.55 : 1)).lineLimit(1)
                        Spacer(minLength: 8)
                        Text(Day.format(page.date, "MMMd")).font(.caption).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.5))
                    }
                    Text(page.text.split(separator: "\n").first.map(String.init) ?? (page.blank ? "Blank" : "Handwritten")).font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(1)
                }
            }.padding(.vertical, 8).frame(minHeight: 52).contentShape(Rectangle())
        }.buttonStyle(.plain).accessibilityElement(children: .combine).accessibilityHint("Handwritten")
    }
}

extension HandStore {
    /// This device writes pages. Everything else shows them.
    var canWrite: Bool { if #available(iOS 26.0, *) { Device.isPad && PaletteStore.isGlass && loaded && !unsupported } else { false } }
    /// A lecture's page, or a new one to start writing on.
    func forLecture(_ classId: String, _ date: String) -> String? {
        if let p = lecture(classId, date) { return p.id }
        let k = Store.shared.klass(classId), n = k.flatMap { k in Lectures.dates(k, Store.shared.terms.first { $0.name == k.term }).first { $0.date == date }?.number }
        return make(kind: "lecture", classId: classId, term: k?.term ?? "", date: date, number: n)
    }
}

/// Makes a note and opens it.
@MainActor private func newNote(classId: String?, term: String) {
    guard let id = NoteStore.shared.create(classId: classId, term: term, today: Day.today) else {
        Store.shared.say("Couldn't make a note. Check your connection.", error: true)
        return
    }
    Router.shared.push(NativeRoute.newNote(id))
}

/// A class's notes that aren't for one lecture, under its lectures (ClassLectures.jsx).
struct OtherNotesCard: View {
    var klass: ClassInfo
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    private func draw() {
        guard let id = hand.make(classId: klass.id, term: klass.term ?? "", date: Day.today) else { Store.shared.say("Couldn't make a page. Check your connection.", error: true); return }
        PadNav.shared.words = ""; Router.shared.push(NativeRoute.hand(id))
    }

    var body: some View {
        if !notes.unsupported {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    CardTitle(text: "Other notes", symbol: "doc.text").accessibilityAddTraits(.isHeader)
                    Spacer()
                    Group {
                        if hand.canWrite {
                            Menu {
                                Button("Typed", systemImage: "keyboard") { newNote(classId: klass.id, term: klass.term ?? "") }
                                Button("Handwritten", systemImage: "pencil.and.scribble", action: draw)
                            } label: { Label("New note", systemImage: "plus") }
                        } else { Button { newNote(classId: klass.id, term: klass.term ?? "") } label: { Label("New note", systemImage: "plus") } }
                    }.buttonStyle(.ghost).disabled(!notes.loaded)
                }
                if notes.loaded {
                    let own = notes.inClass(klass.id).filter { $0.kind != "lecture" }, pages = hand.all.filter { $0.kind == "page" && $0.class_id == klass.id }
                    if own.isEmpty, pages.isEmpty {
                        Text("No other notes yet.")
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
                    } else { NoteListView(notes: own, pages: pages) }
                } else { LoadingNotes() }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 20)
        }
    }
}

private struct LoadingNotes: View {
    @ObservedObject private var notes = NoteStore.shared
    var body: some View {
        if notes.unreachable {
            Text("Couldn't load your notes. Check your connection.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                .frame(maxWidth: .infinity, alignment: .leading)
        } else {
            ProgressView().frame(maxWidth: .infinity).padding(.vertical, 12)
        }
    }
}

/// Your notes for one lecture, on that lecture's page. Nothing is made until you ask for it.
struct LectureNoteCard: View {
    var classId: String
    var date: String
    @EnvironmentObject var router: Router
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @State private var busy = false

    var body: some View {
        if !notes.unsupported {
            let note = notes.lecture(classId, date)
            let text = note.map { notes.text($0.id).trimmingCharacters(in: .whitespacesAndNewlines) } ?? ""
            VStack(alignment: .leading, spacing: 12) {
                CardTitle(text: "My notes", symbol: "square.and.pencil")
                if let note, !text.isEmpty {
                    NoteReader(text: notes.text(note.id), limit: 700) { tick(note.id, $0) }
                }
                Button(action: open) {
                    Label(text.isEmpty ? "Write notes for this lecture" : "Open note", systemImage: "pencil")
                }
                .buttonStyle(.ghost)
                .disabled(busy)
                let page = hand.lecture(classId, date)
                if let page, !page.blank {
                    Button { router.push(NativeRoute.hand(page.id)) } label: { HandPeek(page: page) }.buttonStyle(.plain).accessibilityLabel("Handwriting")
                } else if hand.canWrite {
                    Button { PadNav.shared.words = ""; if let id = hand.forLecture(classId, date) { router.push(NativeRoute.hand(id)) } } label: { Label("Write by hand", systemImage: "pencil.and.scribble") }.buttonStyle(.ghost)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 20)
            .task(id: date) { async let h: Void = hand.refresh(); await notes.refresh(names: false); await h }
        }
    }

    private func open() {
        busy = true
        Task {
            defer { busy = false }
            do {
                let id = try await notes.openLecture(classId, date)
                router.push(NativeRoute.note(id))
            } catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }
}

/// The top of a handwritten page.
private struct HandPeek: View {
    var page: HandPage
    @Environment(\.horizontalSizeClass) private var width
    @State private var picture: UIImage?
    var body: some View {
        Color.white.frame(height: width == .regular ? 420 : 220).frame(maxWidth: .infinity)
            .overlay(alignment: .top) { if let picture { Image(uiImage: picture).resizable().scaledToFill().frame(maxWidth: .infinity, alignment: .topLeading) } }
            .clipShape(.rect(cornerRadius: 14)).overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Theme.line) }.contentShape(.rect)
            .task(id: "\(page.id) \(page.ink_rev)") {
                guard let d = try? await HandStore.shared.pdf(page.id) else { return }
                let made = await Task.detached { () -> UIImage? in
                    guard let p = PDFDocument(data: d)?.page(at: 0) else { return nil }
                    let b = p.bounds(for: .mediaBox), scale = min(2, 1400 / b.width), tall = min(b.height, b.width * 0.9), f = UIGraphicsImageRendererFormat(); f.scale = scale; f.opaque = true
                    return UIGraphicsImageRenderer(size: CGSize(width: b.width, height: tall), format: f).image { c in
                        UIColor.white.setFill(); c.fill(CGRect(x: 0, y: 0, width: b.width, height: tall))
                        c.cgContext.translateBy(x: 0, y: b.height); c.cgContext.scaleBy(x: 1, y: -1); p.draw(with: .mediaBox, to: c.cgContext)
                    }
                }.value
                if !Task.isCancelled { picture = made }
            }
    }
}

/// A handwritten page to read, where it can't be written on.
struct HandReader: View {
    var id: String
    @ObservedObject private var hand = HandStore.shared
    @State private var pdf: PDFDocument?
    @State private var problem: String?
    var body: some View {
        let p = hand.page(id)
        Group {
            if let pdf { Sheet(pdf: pdf).ignoresSafeArea(edges: .bottom) }
            else if let problem { Text(problem).foregroundStyle(Theme.ink.opacity(0.6)).padding(20).frame(maxWidth: .infinity, maxHeight: .infinity) }
            else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .paperBackground(Store.shared.klass(p?.class_id)).navigationTitle(p?.name ?? "").navigationBarTitleDisplayMode(.inline).paperBar()
        .task(id: p?.ink_rev) {
            do { let d = try await hand.pdf(id); guard !Task.isCancelled else { return }; pdf = PDFDocument(data: d); problem = pdf == nil ? "This page couldn't be opened." : nil } catch { if !Task.isCancelled { problem = error.localizedDescription } }
        }
        // New writing on the iPad shows up while the page is open.
        .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(10)); await hand.refresh() } }
    }
    private struct Sheet: UIViewRepresentable {
        var pdf: PDFDocument
        func makeUIView(context: Context) -> PDFView { let v = PDFView(); v.backgroundColor = .white; v.displayMode = .singlePageContinuous; v.displaysPageBreaks = false; v.pageShadowsEnabled = false; v.autoScales = true; v.accessibilityLabel = "Handwriting"; return v }
        func updateUIView(_ v: PDFView, context: Context) {
            guard v.document !== pdf else { return }
            let first = v.document == nil
            v.document = pdf; v.autoScales = true
            if first { DispatchQueue.main.async { v.minScaleFactor = v.scaleFactorForSizeToFit; v.maxScaleFactor = 5; v.goToFirstPage(nil) } }
        }
    }
}

/// Ticks a checklist item while reading.
@MainActor private func tick(_ id: String, _ line: Int) {
    NoteStore.shared.type(id, NoteText.toggleTask(NoteStore.shared.text(id), line: line))
}

/// Every note, one semester at a time.
struct NotesPage: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @State private var picked: String?
    @State private var deleted: [NoteItem]?

    private var term: String { picked ?? notes.currentTerm }
    private var terms: [String] {
        Array(Set(notes.folders.filter { $0.kind == "term" }.map(\.term) + [term]))
            .sorted { (termSortKey($0), $0) > (termSortKey($1), $1) }
    }

    var body: some View {
        let here = notes.all.filter { $0.term == term }, pages = hand.all.filter { $0.kind != "file" && (store.klass($0.class_id)?.term ?? $0.term) == term }, loose = HandStore.loose(pages, beside: here)
        let classes = Array(Set(here.compactMap(\.class_id) + loose.compactMap(\.class_id))).sorted { (store.klass($0)?.name ?? "") < (store.klass($1)?.name ?? "") }
        let general = here.filter { $0.class_id == nil }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.card) {
                HStack(spacing: 10) {
                    Text("Notes").displayFont(32, relativeTo: .largeTitle).foregroundStyle(Theme.ink).accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { newNote(classId: nil, term: term) } label: { Label("New note", systemImage: "plus") }
                        .buttonStyle(.primary)
                        .disabled(!notes.loaded)
                }
                if terms.count > 1 {
                    Menu {
                        Picker("Semester", selection: Binding(get: { term }, set: { picked = $0 })) {
                            ForEach(terms, id: \.self) { Text($0.isEmpty ? "No semester" : $0).tag($0) }
                        }
                    } label: {
                        Label(term.isEmpty ? "No semester" : term, systemImage: "chevron.up.chevron.down")
                            .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent).frame(minHeight: 36)
                    }
                }
                if notes.unsupported {
                    EmptyStateView(symbol: "square.and.pencil", title: "Your server needs an update",
                                   message: "Press Update now in Settings, Server.").card()
                } else if !notes.loaded {
                    LoadingNotes().card(padding: 20)
                } else if here.isEmpty, loose.isEmpty {
                    EmptyStateView(symbol: "square.and.pencil", title: "No notes yet",
                                   message: "Classes need meeting days and semester dates.").card()
                }
                ForEach(classes, id: \.self) { id in
                    section(store.klass(id)?.name ?? "Class", store.klass(id).map { Color(hex: $0.color) }, here.filter { $0.class_id == id }, pages.filter { $0.class_id == id }, id)
                }
                if !general.isEmpty || loose.contains(where: { $0.class_id == nil }) { section("General", nil, general, pages.filter { $0.class_id == nil }, nil) }
                if notes.loaded { recentlyDeleted }
            }
            .pageInsets()
            .padding(.bottom, 32)
        }
        .paperBackground()
        .navigationBarTitleDisplayMode(.inline)
        .paperBar()
        .task { await load() }
        .refreshable { await load() }
    }

    private func load() async { async let h: Void = hand.refresh(); await notes.refresh(); await h }

    private func section(_ name: String, _ color: Color?, _ list: [NoteItem], _ pages: [HandPage], _ classId: String?) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(color ?? Theme.ink.opacity(0.15)).frame(height: PaletteStore.isGlass ? 0 : 6)
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button { if let classId { router.push(NativeRoute.klass(classId)) } } label: {
                        Text(name).displayFont(20, relativeTo: .title3).foregroundStyle(Theme.ink).lineLimit(1)
                    }
                    .buttonStyle(.plain)
                    .allowsHitTesting(classId != nil)
                    Spacer()
                    Button { newNote(classId: classId, term: term) } label: {
                        Image(systemName: "plus").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.ink.opacity(0.65))
                            .frame(width: 44, height: 44).contentShape(Rectangle())
                    }
                    .accessibilityLabel("New note in \(name)")
                }
                NoteListView(notes: list, pages: pages)
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 16)
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .card(padding: 0)
    }

    @ViewBuilder private var recentlyDeleted: some View {
        Button {
            if deleted != nil { deleted = nil; return }
            Task {
                do { deleted = try await notes.recentlyDeleted() } catch { store.say(error.localizedDescription, error: true) }
            }
        } label: {
            Label(deleted == nil ? "Recently deleted" : "Hide recently deleted", systemImage: "trash")
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.55)).frame(minHeight: 44)
        }
        if let deleted {
            VStack(alignment: .leading, spacing: 0) {
                if deleted.isEmpty {
                    Text("Nothing deleted in the last 30 days.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
                }
                ForEach(deleted) { n in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(n.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                            Text([store.klass(n.class_id)?.name ?? "General", n.preview].filter { !$0.isEmpty }.joined(separator: " · "))
                                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(1)
                        }
                        Spacer(minLength: 4)
                        Button("Restore") {
                            Task {
                                do {
                                    try await notes.restore(n.id)
                                    self.deleted?.removeAll { $0.id == n.id }
                                } catch { store.say(error.localizedDescription, error: true) }
                            }
                        }
                        .buttonStyle(.ghost)
                    }
                    .frame(minHeight: 56)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .card(padding: 20)
        }
    }
}

// MARK: one note

struct NotePage: View {
    /// The note being shown. After a clash this moves to the copy you're typing in.
    @State private var id: String
    var fresh: Bool
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.dismiss) private var dismiss
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @Environment(\.bare) private var bare
    @StateObject private var editor = NoteTextController()
    @StateObject private var tools = GlassNoteTools()
    /// The room a note has while reading.
    @State private var tall: CGFloat = 0
    @State private var reading = false
    @State private var other: String?  // the version from somewhere else, after a clash
    @State private var renaming = false
    @State private var newName = ""
    @State private var deleting = false
    @State private var opened = false
    @State private var typing = false

    init(id: String, fresh: Bool = false) {
        _id = State(initialValue: id)
        self.fresh = fresh
    }

    var body: some View {
        Group {
            if let note = notes.notes[id] {
                page(note)
            } else if notes.loaded {
                ScrollView {
                    EmptyStateView(symbol: "square.and.pencil", title: "Note not found",
                                   message: "It may be under Recently deleted.").card().padding(16)
                }
            } else {
                LoadingNotes().padding(20)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .paperBackground(store.klass(notes.notes[id]?.class_id))
        .navigationBarTitleDisplayMode(.inline)
        .paperBar()
        .task {
            // Changes from Obsidian or another device show up while the note is open.
            while !Task.isCancelled {
                await notes.refresh(names: false)
                start()
                try? await Task.sleep(for: .seconds(10))
            }
        }
        .onAppear(perform: start)
        .onDisappear { Task { await notes.flush() } }
        .onChange(of: notes.moved[id]) { _, copy in
            guard let copy else { return }
            other = id
            id = copy
        }
    }

    /// A note with writing in it opens to read; a blank one is there to be written in.
    private func start() {
        guard !opened, notes.notes[id] != nil else { return }
        opened = true
        reading = !fresh && !notes.text(id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        if fresh { newName = ""; renaming = true }
    }

    private func page(_ note: NoteItem) -> some View {
        let klass = store.klass(note.class_id)
        let color = klass.map { Color(hex: $0.color) } ?? Theme.accent
        let lecture = note.kind == "lecture" && note.class_id != nil
        let head = VStack(alignment: .leading, spacing: reading ? 6 : 4) {
                Eyebrow([klass?.name ?? "General", lecture ? (note.number.map { "Lecture \($0)" } ?? "Not on the schedule") : note.term]
                    .filter { !$0.isEmpty }.joined(separator: " · "), color: color)
                Text(note.name).displayFont(reading ? 30 : 22, relativeTo: .title2).foregroundStyle(Theme.ink).lineLimit(2)
                    .accessibilityAddTraits(.isHeader)
                HStack(spacing: 14) {
                    Text(Day.format(note.date, "EEEMMMd"))
                    if lecture, let c = note.class_id {
                        Button { router.push(MissedLectureRoute(classId: c, date: note.date, number: note.number)) } label: {
                            Label("Lecture page", systemImage: "waveform").labelStyle(TightLabel()).fontWeight(.semibold)
                        }
                        .foregroundStyle(Theme.accent)
                        // The iPad's Notes page has a switch for this.
                        if !bare, hand.canWrite || hand.lecture(c, note.date)?.blank == false {
                            Button { PadNav.shared.words = ""; if let p = hand.lecture(c, note.date)?.id ?? (hand.canWrite ? hand.forLecture(c, note.date) : nil) { router.push(NativeRoute.hand(p)) } } label: {
                                Label("Handwriting", systemImage: "pencil.and.scribble").labelStyle(TightLabel()).fontWeight(.semibold)
                            }.foregroundStyle(Theme.accent)
                        }
                    }
                    Spacer()
                    status
                }
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
            }
        let banners = Group {
            if note.deleted_at != nil {
                banner("This note was deleted. Writing in it brings it back.", "Restore") {
                    Task { do { try await notes.restore(id) } catch { store.say(error.localizedDescription, error: true) } }
                }
            }
            if let other {
                banner("This note was also changed somewhere else. Your version is this one, \(note.title).", "See the other") {
                    router.push(NativeRoute.note(other))
                }
            }
        }
        return Group {
            if reading {
                ScrollView {
                    VStack(alignment: .leading, spacing: Space.card) {
                        banners
                        VStack(alignment: .leading, spacing: 0) {
                            Rectangle().fill(color).frame(height: PaletteStore.isGlass ? 0 : 8)
                            head.padding(20)
                            Divider().overlay(Theme.line)
                            Group {
                                if notes.text(id).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                                    Text("Nothing written yet.").font(.subheadline).foregroundStyle(Theme.ink.opacity(0.45))
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                } else {
                                    NoteReader(text: notes.text(id)) { tick(id, $0) }.textSelection(.enabled)
                                }
                            }
                            .padding(20)
                        }
                        // A short note still gets the whole page.
                        .frame(minHeight: PaletteStore.isGlass ? max(0, tall - 44) : nil, alignment: .top)
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                        .card(padding: 0)
                    }
                    .pageInsets()
                    .padding(.bottom, PaletteStore.isGlass ? 16 : 32)
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    head
                    banners
                    if #available(iOS 26.0, *), PaletteStore.isGlass {
                        GlassNoteEditor(text: notes.text(id), tools: tools) { notes.type(id, $0) }
                            // Lines fade out under the top edge instead of being cut.
                            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16); Color.black } }
                            .background(Ink.page).clipShape(.rect(cornerRadius: 24))
                            .overlay(alignment: .bottom) { GlassNoteBar(tools: tools) }
                    } else {
                        VStack(spacing: 0) {
                            FormatBar(controller: editor)
                            Divider().overlay(Theme.line)
                            NoteTextView(noteId: id, text: notes.text(id), controller: editor) { notes.type(id, $0) }
                        }
                        .background(Theme.surface)
                        .clipShape(RoundedRectangle(cornerRadius: 16, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
                    }
                }
                .pageInsets()
                // The room kept for the dock isn't needed while the keyboard covers it.
                .padding(.bottom, PaletteStore.isGlass ? 8 : typing ? -58 : 8)
                // While you write, the tab bar gives its room to the note.
                .toolbarVisibility(PaletteStore.isGlass ? .hidden : .automatic, for: .tabBar)
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillShowNotification)) { _ in typing = true }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardWillHideNotification)) { _ in typing = false }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(reading ? "Edit" : "Done") {
                    if reading { reading = false; focus() } else { editor.endEditing(); tools.endEditing(); reading = true }
                }
                .fontWeight(.semibold).tint(Theme.accent)
            }
            ToolbarItem(placement: .topBarTrailing) {
                Menu {
                    Button { newName = note.title; renaming = true } label: { Label("Rename", systemImage: "pencil") }
                    if !lecture {
                        Picker(selection: Binding(get: { note.class_id ?? "" }, set: { move(note, $0) })) {
                            Text("General").tag("")
                            ForEach(store.classes.filter { $0.id == note.class_id || $0.term == note.term || $0.archived != true }) { Text($0.name).tag($0.id) }
                        } label: { Label("Kept in", systemImage: "folder") }
                        .pickerStyle(.menu)
                    }
                    Button(role: .destructive) { deleting = true } label: { Label("Delete", systemImage: "trash") }
                } label: { Image(systemName: "ellipsis.circle").foregroundStyle(Theme.ink.opacity(0.75)) }
                .accessibilityLabel("Note options")
            }
        }
        .alert(fresh && newName.isEmpty ? "Name this note" : "Rename note", isPresented: $renaming) {
            TextField("Exam 1 ideas", text: $newName)
            Button("Save") {
                let name = newName.trimmingCharacters(in: .whitespacesAndNewlines)
                if !name.isEmpty, name != note.title {
                    Task { do { try await notes.rename(id, name) } catch { store.say(error.localizedDescription, error: true) } }
                }
                if !reading { focus() }
            }
            Button("Cancel", role: .cancel) {}
        }
        .confirmationDialog("Delete this note?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                editor.endEditing(); tools.endEditing()
                Task {
                    do {
                        try await notes.delete(id)
                        dismiss()
                    } catch { store.say(error.localizedDescription, error: true) }
                }
            }
        } message: { Text("It's deleted here and in Obsidian. You can get it back for 30 days.") }
    }

    private func focus() { if PaletteStore.isGlass { tools.focusSoon() } else { editor.focusSoon() } }

    private func move(_ note: NoteItem, _ classId: String) {
        let klass = store.klass(classId)
        Task {
            do { try await notes.move(id, classId: klass?.id, term: klass?.term ?? note.term) } catch { store.say(error.localizedDescription, error: true) }
        }
    }

    @ViewBuilder private var status: some View {
        switch notes.state(id) {
        case .saved: Text("Saved").font(.caption).foregroundStyle(Theme.ink.opacity(0.45))
        case .saving: Text("Saving").font(.caption).foregroundStyle(Theme.ink.opacity(0.45))
        case .waiting: Label("Kept on this \(Device.name)", systemImage: "icloud.slash").font(.caption).foregroundStyle(Theme.danger)
        case .refused(let why): Label(why, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(Theme.danger).lineLimit(3)
        }
    }

    private func banner(_ text: String, _ button: String, action: @escaping () -> Void) -> some View {
        HStack(spacing: 10) {
            Text(text).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
            Spacer(minLength: 4)
            Button(button, action: action).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.accent)
        }
        .padding(12)
        .background(Theme.accent.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }
}

/// Bold, italic, highlight colors, headings and lists. In one row where it fits, otherwise two.
private struct FormatBar: View {
    @ObservedObject var controller: NoteTextController

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 0) { tools; colors.padding(.leading, 8); Spacer(minLength: 0) }
            VStack(alignment: .leading, spacing: 0) { tools; colors }
        }
        .padding(.horizontal, 6)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.wash.opacity(0.6))
    }

    private var tools: some View {
        HStack(spacing: 0) {
            tool(.bold, "bold", "Bold", controller.active.bold)
            tool(.italic, "italic", "Italic", controller.active.italic)
            tool(.heading, "textformat.size", "Heading"); tool(.bullet, "list.bullet", "Bulleted list")
            tool(.number, "list.number", "Numbered list"); tool(.task, "checklist", "Checklist")
        }
    }

    private var colors: some View {
        HStack(spacing: 0) {
            Image(systemName: "highlighter").font(.system(size: 16, weight: .medium)).foregroundStyle(Theme.ink.opacity(0.65))
                .frame(width: 42, height: 42).accessibilityHidden(true)
            ForEach(NoteText.Highlight.allCases, id: \.self) { c in
                let on = controller.active.highlight == c
                Button { controller.apply(.highlight(c)) } label: {
                    Circle().fill(c.swatch).frame(width: 22, height: 22)
                        .overlay(Circle().strokeBorder(.black.opacity(0.15)))
                        .padding(3)
                        .overlay(Circle().strokeBorder(on ? Theme.accent : .clear, lineWidth: 2))
                        .frame(width: 42, height: 42).contentShape(Rectangle())
                }
                .accessibilityLabel("\(c.rawValue.capitalized) highlight").accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }

    private func tool(_ t: NoteMarkdown.Tool, _ symbol: String, _ label: String, _ on: Bool = false) -> some View {
        Button { controller.apply(t) } label: {
            Image(systemName: symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(on ? Theme.accent : Theme.ink.opacity(0.7))
                .frame(width: 42, height: 36)
                .background(on ? Theme.accent.opacity(0.16) : .clear, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .frame(height: 44).contentShape(Rectangle())
        }
        .accessibilityLabel(label).accessibilityAddTraits(on ? .isSelected : [])
    }
}

// MARK: the text

/// Lets the buttons above the text reach the text view.
@MainActor
final class NoteTextController: ObservableObject {
    fileprivate weak var view: UITextView?
    /// What the cursor is in, to show those buttons pressed.
    @Published fileprivate(set) var active: (bold: Bool, italic: Bool, highlight: NoteText.Highlight?) = (false, false, nil)

    fileprivate func look(_ v: UITextView) {
        // Only the lines selected: a long note stays quick.
        let all = v.text as NSString, lines = all.lineRange(for: v.selectedRange)
        let now = NoteText.active(all.substring(with: lines), NSRange(location: v.selectedRange.location - lines.location, length: v.selectedRange.length))
        DispatchQueue.main.async { if now != self.active { self.active = now } }
    }

    func apply(_ tool: NoteMarkdown.Tool) {
        guard let v = view else { return }
        let r = NoteMarkdown.format(v.text, v.selectedRange, tool)
        v.replaceAll(with: r.text, selection: r.selection)
        v.becomeFirstResponder()
    }
    func endEditing() { view?.resignFirstResponder() }
    /// Once the text view is on screen.
    func focusSoon() { DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { self.view?.becomeFirstResponder() } }
}

private extension UITextView {
    /// Changes the text as one step you can undo, touching only the part that's different.
    func replaceAll(with new: String, selection: NSRange) {
        let a = text as NSString, b = new as NSString
        var head = 0
        while head < min(a.length, b.length), a.character(at: head) == b.character(at: head) { head += 1 }
        var tail = 0
        while tail < min(a.length, b.length) - head, a.character(at: a.length - 1 - tail) == b.character(at: b.length - 1 - tail) { tail += 1 }
        // Never split an emoji's two halves.
        if head > 0, UTF16.isLeadSurrogate(a.character(at: head - 1)) { head -= 1 }
        if tail > 0, UTF16.isTrailSurrogate(a.character(at: a.length - tail)) { tail -= 1 }
        if let from = position(from: beginningOfDocument, offset: head), let to = position(from: beginningOfDocument, offset: a.length - tail),
           let range = textRange(from: from, to: to) {
            replace(range, withText: b.substring(with: NSRange(location: head, length: b.length - tail - head)))
        }
        if text != new { text = new }
        selectedRange = selection
        delegate?.textViewDidChange?(self)
    }
}

private struct NoteTextView: UIViewRepresentable {
    var noteId: String
    var text: String
    var controller: NoteTextController
    var onChange: (String) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    func makeUIView(context: Context) -> UITextView {
        let v = UITextView()
        v.delegate = context.coordinator
        v.backgroundColor = .clear
        v.typingAttributes = NoteLook.base
        v.tintColor = UIColor(Theme.accent)
        v.textContainerInset = UIEdgeInsets(top: 14, left: 12, bottom: 24, right: 12)
        v.alwaysBounceVertical = true
        v.keyboardDismissMode = .interactive
        // Curly quotes and long dashes would change what Markdown and Obsidian see.
        v.smartQuotesType = .no
        v.smartDashesType = .no
        v.accessibilityLabel = "Note"
        v.text = text
        v.selectedRange = NSRange(location: 0, length: 0)  // Edit starts at the top, where reading did
        controller.view = v
        context.coordinator.restyle(v, everything: true)
        return v
    }

    func updateUIView(_ v: UITextView, context: Context) {
        context.coordinator.parent = self
        // Not in the middle of composing a character (Japanese, accents, dictation).
        guard v.text != text, v.markedTextRange == nil else { return }
        let sel = v.selectedRange, old = v.text ?? ""
        let start = NoteMarkdown.moveCursor(old, text, sel.location), end = NoteMarkdown.moveCursor(old, text, NSMaxRange(sel))
        v.text = text
        v.selectedRange = NSRange(location: start, length: max(0, end - start))
        context.coordinator.restyle(v, everything: true)
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: NoteTextView
        init(_ p: NoteTextView) { parent = p }

        /// Lines styled for a cursor that has since moved on, and where the cursor last was.
        private var last = NSRange(location: 0, length: 0)

        func restyle(_ v: UITextView, everything: Bool = false) {
            guard v.markedTextRange == nil else { return }
            let length = (v.text as NSString).length, caret = v.isFirstResponder ? v.selectedRange : nil
            if everything {
                NoteLook.apply(v.textStorage, NSRange(location: 0, length: length), caret: caret)
            } else {
                let old = NSRange(location: min(last.location, length), length: 0)
                NoteLook.apply(v.textStorage, old, caret: caret)
                NoteLook.apply(v.textStorage, v.selectedRange, caret: caret)
            }
            last = v.selectedRange
            v.typingAttributes = NoteLook.base
            parent.controller.look(v)
        }

        func textViewDidChange(_ v: UITextView) {
            parent.onChange(v.text)
            // A small note is restyled whole, so a code block opening or closing shows everywhere.
            restyle(v, everything: v.textStorage.length < 20_000)
        }
        func textViewDidBeginEditing(_ v: UITextView) { restyle(v) }
        func textViewDidEndEditing(_ v: UITextView) { restyle(v) }

        func textViewDidChangeSelection(_ v: UITextView) {
            guard v.markedTextRange == nil else { return }
            // Never stop inside a highlight's hidden tag.
            let sel = v.selectedRange, all = v.text as NSString, lines = all.lineRange(for: NSRange(location: sel.location, length: 0))
            if sel.length == 0, sel.location != last.location {
                let at = sel.location - lines.location, forward = sel.location > last.location
                for x in NoteText.spans(all.substring(with: lines)) where x.tag {
                    for (a, b) in [(x.from, x.a), (x.b, x.to)] where at > a && at < b {
                        v.selectedRange = NSRange(location: lines.location + (forward ? b : a), length: 0)
                        return
                    }
                }
            }
            restyle(v)
        }

        func textView(_ v: UITextView, shouldChangeTextIn range: NSRange, replacementText s: String) -> Bool {
            if s.isEmpty, range.length > 0, v.selectedRange.length == 0, v.markedTextRange == nil,
               NSMaxRange(range) == v.selectedRange.location, let r = NoteText.deleteNearTags(v.text, v.selectedRange.location) {
                v.replaceAll(with: (v.text as NSString).replacingCharacters(in: r, with: ""), selection: NSRange(location: r.location, length: 0))
                return false
            }
            guard s == "\n", range.length == 0, v.markedTextRange == nil,
                  let r = NoteMarkdown.continueList(v.text, at: range.location) else { return true }
            v.replaceAll(with: r.text, selection: NSRange(location: r.at, length: 0))
            return false
        }
    }
}
