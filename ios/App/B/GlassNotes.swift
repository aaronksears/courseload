import SwiftUI

/// Every note, one semester at a time and one class at a time. A class folds away with a tap on its name.
@available(iOS 26.0, *)
struct GlassNotes: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var hand = HandStore.shared
    @AppStorage("b.notes.shut") private var shut = ""
    @State private var picked: String?
    @State private var deleted: [NoteItem]?
    @State private var binned: [HandPage] = []
    @State private var text = ""
    @State private var blank: Set<String> = []

    @Environment(\.openNote) private var openNote
    private var term: String { picked ?? notes.currentTerm }
    var body: some View {
        let q = text.trimmingCharacters(in: .whitespaces), everyHand = hand.all.filter { p in p.kind != "file" && (store.klass(p.class_id)?.term ?? p.term) == term }, found = everyHand.filter { p in q.isEmpty || p.name.localizedCaseInsensitiveContains(q) || p.text.localizedCaseInsensitiveContains(q) }
        let typed = notes.all.filter { $0.term == term }, drawnOn = Set(found.filter { $0.kind == "lecture" && !$0.blank }.map { ($0.class_id ?? "") + $0.date })
        let here = typed.filter { n in q.isEmpty || n.kind == "lecture" && drawnOn.contains((n.class_id ?? "") + n.date) || n.name.localizedCaseInsensitiveContains(q) || notes.text(n.id).localizedCaseInsensitiveContains(q) || n.preview.localizedCaseInsensitiveContains(q) }
        let drawn = HandStore.loose(found, beside: typed)
        let terms = Array(Set(notes.folders.filter { $0.kind == "term" }.map(\.term) + [term])).sorted { (termSortKey($0), $0) > (termSortKey($1), $1) }
        let classes = Array(Set(here.compactMap(\.class_id) + drawn.compactMap(\.class_id))).sorted { (store.klass($0)?.name ?? "") < (store.klass($1)?.name ?? "") }, general = here.filter { $0.class_id == nil }
        let allDrawn = Set(everyHand.filter { $0.kind == "lecture" && !$0.blank }.map { ($0.class_id ?? "") + $0.date })
        let written = typed.filter { n in n.written || n.kind == "lecture" && allDrawn.contains((n.class_id ?? "") + n.date) }.count + HandStore.loose(everyHand, beside: typed).filter { !$0.blank }.count
        GlassPage {
            GlassHead(title: "Notes", line: !notes.loaded ? "Loading..." : "\(written) \(written == 1 ? "note" : "notes")" + (term.isEmpty ? "" : " in \(term)"))
            HStack(spacing: 10) {
                HStack(spacing: 8) { Image(systemName: "magnifyingglass").foregroundStyle(Ink.quiet); TextField("Find in your notes", text: $text, prompt: Text("Find in your notes").foregroundStyle(Ink.quiet)).foregroundStyle(Ink.ink).submitLabel(.search).autocorrectionDisabled() }
                    .padding(.horizontal, 16).frame(height: 46).background(Ink.row, in: .capsule)
                if terms.count > 1 {
                    Menu { Picker("Semester", selection: Binding(get: { term }, set: { picked = $0 })) { ForEach(terms, id: \.self) { Text($0.isEmpty ? "No Semester" : $0).tag($0) } } } label: { round("calendar") }
                        .glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Semester")
                }
                Menu {
                    if hand.canWrite {
                        Menu("Typed", systemImage: "keyboard") { places { make($0) } }
                        Menu("Handwritten", systemImage: "pencil.and.scribble") { places { draw($0) } }
                    } else { places { make($0) } }
                } label: { round("square.and.pencil") }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("New note").disabled(!notes.loaded)
            }
            if notes.unsupported { GlassEmpty("Your server needs an update. Press Update now in Settings, Server.") }
            else if !notes.loaded { if notes.unreachable { GlassEmpty("Couldn't load your notes. Check your connection.") } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) } }
            else if here.isEmpty, drawn.isEmpty { GlassEmpty(q.isEmpty ? "No notes yet. Classes need meeting days and semester dates." : "Nothing matches.") }
            ForEach(classes, id: \.self) { id in part(store.klass(id)?.name ?? "Class", id, here.filter { $0.class_id == id }, drawn.filter { $0.class_id == id }, find: !q.isEmpty) }
            let loose = drawn.filter { $0.class_id == nil }
            if !general.isEmpty || !loose.isEmpty { part("General", "general", general, loose, find: !q.isEmpty) }
            if notes.loaded { bin }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }.refreshable { await load() }
    }
    private func round(_ s: String) -> some View { Image(systemName: s).font(.body.weight(.semibold)).foregroundStyle(Ink.accent).frame(width: 46, height: 46).contentShape(.circle) }

    private func load() async {
        async let n: Void = notes.refresh()
        await hand.refresh(); await hand.refreshNames()
        await n
    }
    /// Where a new note can go.
    @ViewBuilder private func places(_ go: @escaping (ClassInfo?) -> Void) -> some View {
        Button("General Note", systemImage: "doc.text") { go(nil) }
        Divider()
        ForEach(store.visibleClasses) { k in Button { go(k) } label: { Label(k.name, systemImage: ClassIcon.of(k).symbol) } }
    }
    private enum Line: Identifiable {
        case note(NoteItem), hand(HandPage)
        var id: String { switch self { case .note(let n): n.id; case .hand(let p): p.id } }
        var when: String { switch self { case .note(let n): n.updated_at ?? "9"; case .hand(let p): p.updated_at ?? "9" } }
    }

    private func part(_ name: String, _ key: String, _ list: [NoteItem], _ drawn: [HandPage], find: Bool) -> some View {
        let g = NoteGroups(list, today: Day.today, showAll: blank.contains(key) || find, drawn: hand.drawn(key)), rows = (g.own.map(Line.note) + drawn.map(Line.hand)).sorted { $0.when > $1.when } + g.lectures.reversed().map(Line.note), written = list.filter { n in n.written || n.kind == "lecture" && hand.drawn(key).contains(n.date) }.count + drawn.filter { !$0.blank }.count, off = Set(shut.split(separator: "|").map(String.init))
        let open = Binding(get: { find || !off.contains(key) }, set: { on in var s = off; if on { s.remove(key) } else { s.insert(key) }; shut = s.sorted().joined(separator: "|") })
        return GlassPart(name, open: open) { Text("\(written)").foregroundStyle(Ink.quiet).accessibilityLabel("\(written) written") } content: {
            VStack(spacing: 0) {
                if rows.isEmpty { Text("Nothing written yet.").foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).padding(.horizontal, 16) }
                ForEach(rows) { n in
                    if n.id != rows.first?.id { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 66) }
                    switch n {
                    case .note(let n): GlassNoteRow(note: n, klass: store.klass(n.class_id), next: n.date == g.next && !n.written, find: text.trimmingCharacters(in: .whitespaces))
                    case .hand(let p): HandRow(page: p, find: text.trimmingCharacters(in: .whitespaces))
                    }
                }
                if g.blank > 0, !find {
                    Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 16)
                    Button(blank.contains(key) ? "Hide blank ones" : "Show \(g.blank) blank \(g.blank == 1 ? "one" : "ones")") { withAnimation(.snappy) { if blank.contains(key) { blank.remove(key) } else { blank.insert(key) } } }
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Ink.accent).frame(maxWidth: .infinity, minHeight: 48)
                }
            }.background(Ink.row, in: .rect(cornerRadius: 20))
        }
    }
    private func make(_ k: ClassInfo?) {
        guard let id = notes.create(classId: k?.id, term: k?.term ?? term, today: Day.today) else { store.say("Couldn't make a note. Check your connection.", error: true); return }
        if let openNote { openNote(id, true) } else { router.push(NativeRoute.newNote(id)) }
    }
    private func draw(_ k: ClassInfo?) {
        guard let id = hand.make(classId: k?.id, term: k?.term ?? term, date: Day.today) else { store.say("Couldn't make a page. Check your connection.", error: true); return }
        PadNav.shared.words = ""
        text = ""
        if openNote != nil { PadNav.shared.hand = id } else { router.push(NativeRoute.hand(id)) }
    }
    @ViewBuilder private var bin: some View {
        Button { if deleted != nil { deleted = nil } else { Task { do { binned = !hand.unsupported ? try await hand.recentlyDeleted() : []; deleted = try await notes.recentlyDeleted() } catch { store.say(error.localizedDescription, error: true) } } } } label: {
            Label(deleted == nil ? "Recently deleted" : "Hide recently deleted", systemImage: "trash").font(.subheadline.weight(.semibold)).frame(minHeight: 32)
        }.buttonStyle(.glass).foregroundStyle(Ink.ink)
        if let deleted {
            if deleted.isEmpty, binned.isEmpty { GlassEmpty("Nothing deleted in the last 30 days.") }
            if !binned.isEmpty {
                GlassRows(items: binned, inset: 16) { p in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) { Text(p.name).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1); Text([store.klass(p.class_id)?.name ?? "General", "Handwritten"].joined(separator: ", ")).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1) }
                        Spacer(minLength: 4)
                        Button("Restore") { Task { do { try await hand.restore(p.id); binned.removeAll { $0.id == p.id } } catch { store.say(error.localizedDescription, error: true) } } }.buttonStyle(.glass).foregroundStyle(Ink.accent)
                    }.padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 62)
                }
            }
            if !deleted.isEmpty {
                GlassRows(items: deleted, inset: 16) { n in
                    HStack(spacing: 12) {
                        VStack(alignment: .leading, spacing: 2) { Text(n.name).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1); Text([store.klass(n.class_id)?.name ?? "General", n.preview].filter { !$0.isEmpty }.joined(separator: ", ")).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1) }
                        Spacer(minLength: 4)
                        Button("Restore") { Task { do { try await notes.restore(n.id); self.deleted?.removeAll { $0.id == n.id } } catch { store.say(error.localizedDescription, error: true) } } }.buttonStyle(.glass).foregroundStyle(Ink.accent)
                    }.padding(.horizontal, 16).padding(.vertical, 8).frame(minHeight: 62)
                }
            }
        }
    }
}

struct GlassNoteRow: View {
    var note: NoteItem, klass: ClassInfo?, next = false
    /// What's being looked for in the list.
    var find = ""
    @ObservedObject private var hand = HandStore.shared
    @EnvironmentObject private var router: Router
    @Environment(\.openNote) private var openNote
    @ObservedObject private var pad = PadNav.shared
    var body: some View {
        let lecture = note.kind == "lecture", drawn = lecture ? note.class_id.flatMap { hand.lecture($0, note.date) }.flatMap { $0.blank ? nil : $0 } : nil, written = note.written || drawn != nil
        let said = drawn?.text.split(separator: "\n").map(String.init) ?? [], hit = find.isEmpty ? nil : said.first { $0.localizedCaseInsensitiveContains(find) }
        let line = hit ?? (next && drawn == nil ? (note.date == Day.today ? "Today" : "Next class") : !note.preview.isEmpty ? note.preview : drawn != nil ? said.first ?? "Handwritten" : "Blank")
        let on = openNote != nil && (pad.note == note.id || lecture && pad.hand.flatMap { hand.page($0) }.map { $0.kind == "lecture" && $0.class_id == note.class_id && $0.date == note.date } == true)
        Button { if openNote != nil { pad.open(note, find: find) } else if let drawn, !note.written || hit != nil { pad.words = find; router.push(NativeRoute.hand(drawn.id)) } else { router.push(NativeRoute.note(note.id)) } } label: {
            HStack(spacing: 14) {
                Image(systemName: lecture ? "calendar" : "doc.text").font(.system(size: 17, weight: .medium)).foregroundStyle(written ? Ink.accent : Ink.quiet).frame(width: 38, height: 38).background(written ? Ink.accent.opacity(0.13) : Ink.line, in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.name).fontWeight(.semibold).foregroundStyle(written ? Ink.ink : Ink.quiet).lineLimit(1)
                    HStack(spacing: 5) { if drawn != nil { Image(systemName: "pencil.and.scribble").accessibilityLabel("Handwritten") }; Text(line).lineLimit(1) }.font(.subheadline).foregroundStyle(Ink.quiet)
                }
                Spacer(minLength: 6)
                Text(Day.format(note.date, "MMMd")).font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize()
            }.padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 62).contentShape(.rect)
                .background { if on { RoundedRectangle(cornerRadius: 14).fill(Ink.accent.opacity(0.14)).padding(4) } }
        }.buttonStyle(.plain).hoverEffect(.highlight).accessibilityElement(children: .combine)
    }
}
