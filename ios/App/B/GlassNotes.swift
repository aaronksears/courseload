import SwiftUI

/// Every note, one semester at a time and one class at a time. A class folds away with a tap on its name.
@available(iOS 26.0, *)
struct GlassNotes: View {
    @EnvironmentObject private var store: Store
    @EnvironmentObject private var router: Router
    @ObservedObject private var notes = NoteStore.shared
    @AppStorage("b.notes.shut") private var shut = ""
    @State private var picked: String?
    @State private var deleted: [NoteItem]?
    @State private var text = ""
    @State private var blank: Set<String> = []

    @Environment(\.openNote) private var openNote
    private var term: String { picked ?? notes.currentTerm }
    var body: some View {
        let q = text.trimmingCharacters(in: .whitespaces), here = notes.all.filter { $0.term == term && (q.isEmpty || $0.name.localizedCaseInsensitiveContains(q) || notes.text($0.id).localizedCaseInsensitiveContains(q) || $0.preview.localizedCaseInsensitiveContains(q)) }
        let terms = Array(Set(notes.folders.filter { $0.kind == "term" }.map(\.term) + [term])).sorted { (termSortKey($0), $0) > (termSortKey($1), $1) }
        let classes = Array(Set(here.compactMap(\.class_id))).sorted { (store.klass($0)?.name ?? "") < (store.klass($1)?.name ?? "") }, general = here.filter { $0.class_id == nil }
        let written = notes.all.filter { $0.term == term && $0.written }.count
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
                    Button("General Note", systemImage: "doc.text") { make(nil) }
                    Divider()
                    ForEach(store.visibleClasses) { k in Button { make(k) } label: { Label(k.name, systemImage: ClassIcon.of(k).symbol) } }
                } label: { round("square.and.pencil") }.glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("New note").disabled(!notes.loaded)
            }
            if notes.unsupported { GlassEmpty("Your server needs an update. Press Update now in Settings, Server, and notes will show up here.") }
            else if !notes.loaded { if notes.unreachable { GlassEmpty("Couldn't load your notes. Check your connection.") } else { ProgressView().frame(maxWidth: .infinity).padding(.top, 40) } }
            else if here.isEmpty { GlassEmpty(q.isEmpty ? "No notes yet. Add a class with its meeting days, and set the semester's dates, to get a note for each lecture." : "Nothing matches.") }
            ForEach(classes, id: \.self) { id in part(store.klass(id)?.name ?? "Class", id, here.filter { $0.class_id == id }, find: !q.isEmpty) }
            if !general.isEmpty { part("General", "general", general, find: !q.isEmpty) }
            if notes.loaded { bin }
        }
        .navigationBarTitleDisplayMode(.inline)
        .task { await notes.refresh() }.refreshable { await notes.refresh() }
    }
    private func round(_ s: String) -> some View { Image(systemName: s).font(.body.weight(.semibold)).foregroundStyle(Ink.accent).frame(width: 46, height: 46).contentShape(.circle) }

    private func part(_ name: String, _ key: String, _ list: [NoteItem], find: Bool) -> some View {
        let g = NoteGroups(list, today: Day.today, showAll: blank.contains(key) || find), rows = g.own + g.lectures.reversed(), off = Set(shut.split(separator: "|").map(String.init))
        let open = Binding(get: { find || !off.contains(key) }, set: { on in var s = off; if on { s.remove(key) } else { s.insert(key) }; shut = s.sorted().joined(separator: "|") })
        return GlassPart(name, open: open) { Text("\(list.filter(\.written).count)").foregroundStyle(Ink.quiet).accessibilityLabel("\(list.filter(\.written).count) written") } content: {
            VStack(spacing: 0) {
                if rows.isEmpty { Text("Nothing written yet.").foregroundStyle(Ink.quiet).frame(maxWidth: .infinity, minHeight: 54, alignment: .leading).padding(.horizontal, 16) }
                ForEach(rows) { n in
                    if n.id != rows.first?.id { Rectangle().fill(Ink.line).frame(height: 1).padding(.leading, 66) }
                    GlassNoteRow(note: n, klass: store.klass(n.class_id), next: n.date == g.next && !n.written)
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
    @ViewBuilder private var bin: some View {
        Button { if deleted != nil { deleted = nil } else { Task { do { deleted = try await notes.recentlyDeleted() } catch { store.say(error.localizedDescription, error: true) } } } } label: {
            Label(deleted == nil ? "Recently deleted" : "Hide recently deleted", systemImage: "trash").font(.subheadline.weight(.semibold)).frame(minHeight: 32)
        }.buttonStyle(.glass).foregroundStyle(Ink.ink)
        if let deleted {
            if deleted.isEmpty { GlassEmpty("Nothing deleted in the last 30 days.") } else {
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
    @EnvironmentObject private var router: Router
    @Environment(\.openNote) private var openNote
    @ObservedObject private var pad = PadNav.shared
    var body: some View {
        let lecture = note.kind == "lecture"
        Button { if let openNote { openNote(note.id, false) } else { router.push(NativeRoute.note(note.id)) } } label: {
            HStack(spacing: 14) {
                Image(systemName: lecture ? "calendar" : "doc.text").font(.system(size: 17, weight: .medium)).foregroundStyle(note.written ? Ink.accent : Ink.quiet).frame(width: 38, height: 38).background(note.written ? Ink.accent.opacity(0.13) : Ink.line, in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(note.name).fontWeight(.semibold).foregroundStyle(note.written ? Ink.ink : Ink.quiet).lineLimit(1)
                    Text(next ? (note.date == Day.today ? "Today" : "Next class") : note.preview.isEmpty ? "Blank" : note.preview).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(Day.format(note.date, "MMMd")).font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize()
            }.padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 62).contentShape(.rect)
                .background { if openNote != nil, pad.note == note.id { RoundedRectangle(cornerRadius: 14).fill(Ink.accent.opacity(0.14)).padding(4) } }
        }.buttonStyle(.plain).hoverEffect(.highlight).accessibilityElement(children: .combine)
    }
}
