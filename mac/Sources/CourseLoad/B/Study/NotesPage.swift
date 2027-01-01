import SwiftUI

struct NotesPage: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @ObservedObject private var store = Store.shared
    @State private var find = ""
    @ObservedObject private var folds = Folds.shared
    @State private var deleted: [NoteItem]?
    @State private var binned: [HandPage] = []
    @State private var narrow = false
    @FocusState private var listed: Bool

    var body: some View {
        HStack(spacing: 14) {
            list.padding(12).frame(width: narrow ? 230 : 290).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
            if let id = nav.note, hand.pages[id] != nil || notes.notes[id] != nil {
                VStack(spacing: 10) {
                    if let both { Segments(items: [("typed", "Typed"), ("hand", "Handwritten")], choice: id == both.page ? "hand" : "typed", name: "Kind of note") { k in
                        if k == "hand" { nav.note = both.page } else if let n = both.note { nav.note = n } else { Task { do { nav.note = try await notes.openLecture(both.klass, both.date) } catch { store.say(error.localizedDescription, error: true) } } }
                    }.frame(width: 240) }
                    if hand.pages[id] != nil { HandPane(id: id) } else { NotePane(id: id) }
                }
            } else {
                ContentUnavailableView { Label(notes.loaded ? "Choose a note" : "Loading your notes", systemImage: "note.text").foregroundStyle(Ink.ink) } description: { if notes.unreachable { Text("Can't reach your CourseLoad server right now.").foregroundStyle(Ink.quiet) } }
                    .frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.page, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
            }
        }
        .padding(26)
        .onGeometryChange(for: Bool.self) { $0.size.width < 820 } action: { narrow = $0 }
        .task { async let drawn: Void = hand.refresh(); await notes.refresh(); await drawn; if nav.note == nil { nav.note = nearest.map(target) } }
    }

    /// The open note's lecture, if it has handwriting.
    private var both: (klass: String, date: String, note: String?, page: String)? {
        guard let id = nav.note else { return nil }
        let p = hand.pages[id], n = notes.notes[id]
        guard p?.kind == "lecture" || n?.kind == "lecture", let c = p?.class_id ?? n?.class_id, let d = p?.date ?? n?.date, let page = hand.lecture(c, d), !page.blank else { return nil }
        return (c, d, notes.lecture(c, d)?.id, page.id)
    }
    /// A lecture is one row. It opens on its handwriting if that's all it has, or if only that has the words looked for.
    private func target(_ n: NoteItem) -> String {
        guard n.kind == "lecture", let c = n.class_id, let p = hand.lecture(c, n.date), !p.blank else { return n.id }
        let q = find.trimmingCharacters(in: .whitespaces).lowercased()
        if q.isEmpty { return n.written ? n.id : p.id }
        return (n.name + " " + n.title + " " + notes.text(n.id)).lowercased().contains(q) ? n.id : p.id
    }
    private func chosen(_ r: Row) -> Bool { if case .note(let n) = r, let b = both { b.note == n.id } else { r.id == nav.note } }
    /// What to open first: today's lecture, else the note you wrote last, else the next class.
    private var nearest: NoteItem? {
        let all = sections.flatMap(\.rows).compactMap { if case .note(let n) = $0 { n } else { nil } }, today = Day.today
        return (all.first { $0.date == today } ?? all.filter { $0.date < today }.max { $0.date < $1.date } ?? all.min { $0.date < $1.date })
    }
    private struct Part { var id: String, name: String, color: String?, rows: [Row], next: String? }
    private enum Row: Identifiable {
        case note(NoteItem), hand(HandPage)
        var id: String { switch self { case .note(let n): n.id; case .hand(let p): p.id } }
        var when: String { switch self { case .note(let n): n.updated_at ?? "9"; case .hand(let p): p.updated_at ?? "9" } }
    }
    private func shut(_ s: Part) -> Bool { find.isEmpty && folds.shut.contains(s.id) }
    private var sections: [Part] {
        let q = find.trimmingCharacters(in: .whitespaces).lowercased(), today = Day.today
        func pick(_ l: [NoteItem], _ drawn: [HandPage]) -> (rows: [Row], next: String?) {
            let match = drawn.filter { $0.kind != "file" && (q.isEmpty || ($0.name + " " + $0.text).lowercased().contains(q)) }, drawn = HandStore.loose(match, beside: l).map(Row.hand), days = Set(match.filter { $0.kind == "lecture" && !$0.blank }.map(\.date))
            if !q.isEmpty { return (drawn + l.filter { $0.kind == "lecture" && days.contains($0.date) || ($0.name + " " + $0.title + " " + notes.text($0.id)).lowercased().contains(q) }.sorted { $0.date > $1.date }.map(Row.note), nil) }
            let g = NoteGroups(l, today: today, drawn: days)
            return ((g.own.map(Row.note) + drawn).sorted { $0.when > $1.when } + g.lectures.reversed().map(Row.note), g.next)
        }
        var out = store.visibleClasses.map { c in let p = pick(notes.inClass(c.id), hand.all.filter { $0.class_id == c.id }); return Part(id: "note:\(c.id)", name: c.name, color: c.color, rows: p.rows, next: p.next) }
        let general = pick(notes.all.filter { $0.class_id == nil }, hand.all.filter { $0.class_id == nil }); out.append(Part(id: "note:general", name: "General", color: nil, rows: general.rows, next: nil))
        return out.filter { !$0.rows.isEmpty }
    }

    private var list: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("Notes").font(.system(size: 28, weight: .bold)).foregroundStyle(Ink.ink).accessibilityAddTraits(.isHeader)
                Spacer()
                Menu {
                    ForEach(store.visibleClasses) { c in Button(c.name) { add(c) } }
                    Button("General") { add(nil) }
                    Divider()
                    Button("Recently Deleted…") { Task { do { binned = hand.unsupported ? [] : try await hand.recentlyDeleted(); deleted = try await notes.recentlyDeleted() } catch { store.say(error.localizedDescription, error: true) } } }
                } label: { Image(systemName: "square.and.pencil") }
                    .menuStyle(.button).buttonStyle(RoundGlass()).menuIndicator(.hidden).help("New note").accessibilityLabel("New note")
            }
            .padding(.leading, 12)
            HStack(spacing: 7) { Image(systemName: "magnifyingglass").foregroundStyle(Ink.quiet); TextField("Find in notes", text: $find, prompt: Text("")).textFieldStyle(.plain).foregroundStyle(Ink.ink).modifier(Hint(text: "Find in notes", empty: find.isEmpty)) }
                .padding(.horizontal, 12).frame(height: 32).background(Ink.row, in: .capsule)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 4) {
                    ForEach(sections, id: \.id) { s in
                        FoldHead(key: s.id, all: sections.map(\.id), count: s.rows.count, shut: shut(s)) {
                            if let c = s.color { Circle().fill(Ink.tint(c)).frame(width: 9, height: 9) }
                            Text(s.name).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).lineLimit(1)
                        }.padding(.top, s.id == sections.first?.id ? 4 : 18).padding(.bottom, shut(s) ? 0 : 5).padding(.horizontal, 12)
                        if !shut(s) { ForEach(s.rows) { r in
                            Group { switch r {
                            case .note(let n): NoteLine(note: n, next: n.date == s.next && !n.written, drawn: n.kind == "lecture" ? n.class_id.flatMap { hand.lecture($0, n.date) }.flatMap { $0.blank ? nil : $0 } : nil, on: chosen(r)) { nav.note = target(n); listed = true }
                            case .hand(let p): HandLine(page: p) { nav.note = p.id; listed = true }
                            } }.id(r.id)
                        } }
                    }
                    if sections.isEmpty, notes.loaded { Text(find.isEmpty ? "No notes yet." : "No notes with those words.").foregroundStyle(Ink.quiet).padding(8) }
                }
            }
            .scrollIndicators(.never).modifier(EdgeFade())
            .focusable().focusEffectDisabled().focused($listed)
            .onKeyPress(.downArrow) { step(1) }.onKeyPress(.upArrow) { step(-1) }
        }
        .popover(isPresented: Binding(get: { deleted != nil }, set: { if !$0 { deleted = nil } }), arrowEdge: .trailing) {
            VStack(alignment: .leading, spacing: 10) {
                Text("Recently deleted").font(.system(size: 17, weight: .bold)).foregroundStyle(Ink.ink)
                if deleted?.isEmpty ?? true, binned.isEmpty { Text("Nothing deleted in the last 30 days.").foregroundStyle(Ink.quiet) }
                ForEach(binned) { p in HStack { Label(p.name, systemImage: "pencil.and.scribble").foregroundStyle(Ink.ink).lineLimit(1); Spacer(); Button("Restore") { Task { do { try await hand.restore(p.id); binned.removeAll { $0.id == p.id }; nav.note = p.id } catch { store.say(error.localizedDescription, error: true) } } } } }
                ForEach(deleted ?? []) { n in HStack { Text(n.name).foregroundStyle(Ink.ink).lineLimit(1); Spacer(); Button("Restore") { Task { do { try await notes.restore(n.id); deleted?.removeAll { $0.id == n.id }; nav.note = n.id } catch { store.say(error.localizedDescription, error: true) } } } } }
            }.padding(18).frame(width: 320).buttonStyle(ClearGlass())
        }
    }
    private func step(_ n: Int) -> KeyPress.Result {
        let all = sections.filter { !shut($0) }.flatMap(\.rows)
        guard !all.isEmpty else { return .ignored }
        let i = all.firstIndex(where: chosen) ?? -1, to = all[max(0, min(all.count - 1, i + n))]
        if case .note(let n) = to { nav.note = target(n) } else { nav.note = to.id }
        return .handled
    }
    private func add(_ c: ClassInfo?) {
        if let id = notes.create(classId: c?.id, term: c?.term ?? notes.currentTerm, today: Day.today) { find = ""; nav.note = id; nav.naming = true } else { store.say("Your notes haven't loaded yet. Try again in a moment.", error: true) }
    }
}

private struct NoteLine: View {
    var note: NoteItem, next: Bool, drawn: HandPage?, on: Bool, choose: () -> Void
    var body: some View {
        let faint = on ? Ink.onAccent : Ink.quiet, said = drawn.map { $0.text.split(separator: "\n").first.map(String.init) ?? "Handwritten" }
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 2) {
                HStack { Text(note.name).fontWeight(.semibold).foregroundStyle(on ? Ink.onAccent : Ink.ink).lineLimit(1); Spacer(); Text(when).font(.callout).foregroundStyle(faint) }
                HStack(spacing: 5) { if drawn != nil { Image(systemName: "pencil.and.scribble").accessibilityLabel("Handwritten") }; Text(!note.written && said != nil ? said! : note.date == Day.today && !note.written ? "Today's lecture" : next ? "Next lecture" : note.preview.isEmpty ? "Nothing written yet" : note.preview).lineLimit(1) }.font(.callout).foregroundStyle(faint)
            }
            .padding(.horizontal, 12).padding(.vertical, 10).background(on ? Ink.accent : .clear, in: .rect(cornerRadius: 11)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline()).accessibilityAddTraits(on ? .isSelected : [])
        .contextMenu { Button("Open in New Window") { DesignSwitch.newWindow(.note(note.id)) } }
    }
    private var when: String { let n = Day.between(note.date, Day.today); return n == 0 ? "Today" : (1...6).contains(n) ? Day.format(note.date, "EEE") : Day.format(note.date, "MMMd") }
}

/// One note with its title, saving state and formatting buttons.
struct NotePane: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var store = Store.shared
    var id: String
    /// Beside a lecture there's a heading already, and less room.
    var bare = false
    @State private var tools = NoteTools()
    @State private var title = ""
    @State private var deleting = false
    @State private var tight = false
    @FocusState private var naming: Bool

    var body: some View {
        if let n = notes.notes[id] {
            VStack(alignment: .leading, spacing: 0) {
                if !bare { head(n) }
                if n.deleted_at != nil { HStack { Text("This note was deleted. Writing in it brings it back.").foregroundStyle(Ink.ink); Button("Restore") { attempt { try await notes.restore(id) } } }.padding(.horizontal, 44).padding(.bottom, 8) }
                NoteEditor(id: id, text: notes.text(id), tools: tools, inset: NSSize(width: bare || tight ? 19 : 39, height: 8)) { notes.type(id, $0) }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .background { if !bare { RoundedRectangle(cornerRadius: 18).fill(Ink.page) } }
            .overlay { if !bare { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) } }
            .overlay(alignment: .bottom) { FormatBar(tools: tools, tight: tight).padding(.bottom, bare ? 12 : 20) }
            .clipShape(.rect(cornerRadius: 18))
            .onGeometryChange(for: Bool.self) { $0.size.width < 480 } action: { tight = $0 }
            .task(id: id) {
                // Changes from Obsidian or another device show up while the note is open.
                while !Task.isCancelled { try? await Task.sleep(for: .seconds(10)); await notes.refresh(names: false) }
            }
            .onAppear { nav.tools = tools; title = n.name; if nav.naming { nav.naming = false; title = ""; naming = true } }
            .onChange(of: id) { title = notes.notes[id]?.name ?? ""; if nav.naming { nav.naming = false; title = ""; naming = true } }
            .onChange(of: n.name, initial: true) { if !naming { title = $1 }; if !bare { nav.heading = $1 } }
            .onDisappear { Task { await notes.flush() } }
            .onChange(of: notes.moved[id]) { if let copy = $1 { if nav.note == id { nav.note = copy }; store.say("This note was also changed somewhere else, so your version is kept as a copy.") } }
            .confirmationDialog("Delete \(n.name)?", isPresented: $deleting) { Button("Delete", role: .destructive) { attempt { try await notes.delete(id); if nav.small { DesignSwitch.windows.first { $0.nav === nav }?.window.close() } else { nav.note = nil } } } } message: { Text("It's deleted here and in Obsidian. You can get it back for 30 days.") }
        }
    }

    private func head(_ n: NoteItem) -> some View {
        let k = store.klass(n.class_id), lecture = n.kind == "lecture" && n.class_id != nil
        return VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if lecture { Text(n.name).font(.system(size: 32, weight: .bold)).foregroundStyle(Ink.ink).lineLimit(1).fixedSize(horizontal: n.name.count < 16, vertical: false).accessibilityAddTraits(.isHeader); Spacer(minLength: 0) } else {
                    TextField("Name this note", text: $title, prompt: Text("")).modifier(Hint(text: "Name this note", empty: title.isEmpty)).textFieldStyle(.plain).font(.system(size: 32, weight: .bold)).foregroundStyle(Ink.ink).focused($naming)
                        .onSubmit { rename(n); tools.focus() }.onChange(of: naming) { if !$1 { rename(n) } }
                }
                if lecture, n.date <= Day.today { ViewThatFits(in: .horizontal) {
                        Button("Open Lecture Beside It", systemImage: "waveform") { beside(n) }.buttonStyle(ClearGlass(height: 36)).fixedSize()
                        Button("Open Lecture Beside It", systemImage: "waveform") { beside(n) }.buttonStyle(RoundGlass()).help("Open lecture beside it")
                    } }
                Menu {
                    Button("Open in New Window") { DesignSwitch.newWindow(.note(id)) }
                    if !lecture { Picker("Kept In", selection: Binding(get: { n.class_id ?? "" }, set: { c in attempt { try await notes.move(id, classId: c.isEmpty ? nil : c, term: store.klass(c)?.term ?? n.term) } })) { Text("General").tag(""); ForEach(store.visibleClasses) { Text($0.name).tag($0.id) } } }
                    Divider(); Button("Delete…", role: .destructive) { deleting = true }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.button).buttonStyle(RoundGlass()).menuIndicator(.hidden).accessibilityLabel("Note options")
            }
            HStack(alignment: .firstTextBaseline, spacing: 4) { Text([k?.name ?? "General", Day.format(n.date, "EEEEMMMMd")].joined(separator: ", ") + ".").foregroundStyle(Ink.quiet).lineLimit(1); SavingText(id: id).fixedSize(horizontal: notes.state(id) == .saved, vertical: false) }
        }
        .padding(.leading, tight ? 24 : 44).padding(.trailing, 22).padding(.top, 24).padding(.bottom, 10)
    }
    private func rename(_ n: NoteItem) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { title = n.name } else if t != n.name { attempt { try await notes.rename(n.id, t) } }
    }
    private func beside(_ n: NoteItem) {
        guard let c = n.class_id else { return }
        attempt {
            let all = try await APIClient.shared?.get("/recordings", query: ["class_id": c, "date_from": n.date, "date_to": n.date], as: [ClassRecording].self) ?? []
            if let r = all.first(where: { $0.kind != "other" }) ?? all.first {
                // The point is to see both, so make sure the notes are on one side.
                let d = UserDefaults.standard, note = LecturePage.Side.notes.rawValue
                if (d.string(forKey: "b.lecture.left") ?? "") != note { d.set(note, forKey: "b.lecture.right") }
                nav.go(.lecture(r.id)) } else { store.say("There's no recording for this lecture.") }
        }
    }
    private func attempt(_ work: @escaping @MainActor () async throws -> Void) { Task { do { try await work() } catch { store.say(error.localizedDescription, error: true) } } }
}

/// A note in a window of its own.
struct NotePage: View {
    var id: String
    @ObservedObject private var hand = HandStore.shared
    var body: some View { Group { if hand.pages[id] != nil { HandPane(id: id) } else { NotePane(id: id) } }.padding(26).task { async let drawn: Void = hand.refresh(); await NoteStore.shared.refresh(); await drawn } }
}

/// Whether what you typed is safe yet.
struct SavingText: View {
    @ObservedObject private var notes = NoteStore.shared
    var id: String
    var body: some View {
        switch notes.state(id) {
        case .saved: Text("Saved.").foregroundStyle(Ink.quiet)
        case .saving: Text("Saving.").foregroundStyle(Ink.quiet)
        case .waiting: Text("Not synced yet").foregroundStyle(Ink.late)
        case .refused(let why): Text(why).foregroundStyle(Ink.late).lineLimit(2)
        }
    }
}
