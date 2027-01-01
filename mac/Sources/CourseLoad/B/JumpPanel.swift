import SwiftUI

/// Command-K: a few letters go to a page, class or assignment, or run a command. The words you type
/// are also looked up in your topics, transcripts and notes.
struct JumpPanel: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var notes = NoteStore.shared
    @State private var query = ""
    @State private var at = 0
    @State private var found: Found?
    @State private var looking = false
    @State private var tall: CGFloat = 200
    @FocusState private var focused: Bool

    struct Item: Identifiable { var id: String; var title: String; var detail = ""; var end = ""; var symbol: String; var color: Color?; var run: @MainActor () -> Void }

    /// What the server found inside things, and the words it looked for.
    private struct Found: Decodable {
        struct Lecture: Decodable { var recording_id: String, title: String, class_id: String?, date: String, start: Double, snippet: String }
        struct Note: Decodable { var id: String, title: String, class_id: String?, date: String?, snippet: String? }
        struct Topic: Decodable { var id: String, name: String, class_id: String, lectures: Int }
        struct Work: Decodable { var id: String }
        var assignments: [Work], lectures: [Lecture], notes: [Note]?, drawings: [Note]?, topics: [Topic]?
    }

    private var places: [Item] {
        var out = Page.main.map { p in Item(id: "page:\(p)", title: p.title, end: "Page", symbol: p.symbol) { nav.go(p) } }
        out += store.visibleClasses.map { c in Item(id: "class:" + c.id, title: c.name, end: "Class", symbol: "circle.fill", color: Ink.tint(c.color)) { nav.go(.klass(c.id)) } }
        out.append(Item(id: "add", title: "New Assignment", end: "Command", symbol: "plus") { nav.adding = true })
        out.append(Item(id: "record", title: "New Recording", end: "Command", symbol: "mic") { nav.recording = true })
        out.append(Item(id: "class", title: "New Class", end: "Command", symbol: "book.closed") { nav.classForm = "" })
        out.append(Item(id: "reload", title: "Reload", end: "Command", symbol: "arrow.clockwise") { Task { await store.load() } })
        return out
    }

    private var groups: [(name: String, items: [Item])] {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [("", places)] }
        let name = { (id: String?) in id.flatMap { store.klass($0)?.name } ?? "" }
        let go = Jump.rank(q, places, limit: 5) { ($0.title, $0.end) }
        let named = Dictionary(uniqueKeysWithValues: store.visibleClasses.map { ($0.id, $0) })
        // By name first, then what the server found in the text of others.
        let mine = Jump.rank(q, store.visibleAssignments.sorted { ($0.isDone ? 1 : 0, $0.due_date) < ($1.isDone ? 1 : 0, $1.due_date) }, limit: 5) { ($0.title, named[$0.class_id]?.name ?? "") }
        let more = (found?.assignments ?? []).compactMap { store.assignment($0.id) }.filter { a in !mine.contains { $0.id == a.id } }
        let work = (mine + more).prefix(6).map { a in Item(id: "work:" + a.id, title: a.title, detail: name(a.class_id), end: a.isDone ? "Done" : Day.pretty(a.due_date), symbol: a.kind.symbol) { nav.show(a) } }
        let titled = Jump.rank(q, notes.notes.values.sorted { $0.title < $1.title }, limit: 4) { ($0.name, $0.class_id.flatMap { named[$0]?.name } ?? "") }
        let written = titled.map { n in Item(id: "note:" + n.id, title: n.name, detail: name(n.class_id), end: Day.format(n.date, "MMMd"), symbol: "note.text") { nav.note = n.id; nav.go(.notes) } }
            + (found?.notes ?? []).filter { n in !titled.contains { $0.id == n.id } }.map { n in Item(id: "note:" + n.id, title: notes.notes[n.id]?.name ?? n.title, detail: n.snippet.map { Jump.excerpt(q, $0) ?? $0 } ?? name(n.class_id), end: n.date.map { Day.format($0, "MMMd") } ?? "", symbol: "note.text") { nav.note = n.id; nav.go(.notes) } }
        let topics = (found?.topics ?? []).map { t in Item(id: "topic:" + t.id, title: t.name, detail: [name(t.class_id), TopicWords.plural(t.lectures, "lecture")].filter { !$0.isEmpty }.joined(separator: ", "), symbol: "tag") { nav.go(class: t.class_id, .topics, topic: t.id) } }
        let said = (found?.lectures ?? []).enumerated().map { i, l in Item(id: "said:\(i)", title: l.title.isEmpty ? "Lecture" : l.title, detail: l.snippet, end: timestamp(l.start), symbol: "waveform") { nav.seek = l.start; nav.go(.lecture(l.recording_id)) } }
        let pages = HandStore.shared.all, drawn = pages.filter { p in p.kind != "file" && (p.name.localizedCaseInsensitiveContains(q) || p.text.localizedCaseInsensitiveContains(q)) }.sorted { $0.date > $1.date }
        let inside = (found?.drawings ?? []).filter { d in !drawn.contains { $0.id == d.id } && pages.contains { $0.id == d.id } }
        let handwritten = drawn.map { p in Item(id: "hand:" + p.id, title: p.name, detail: Jump.excerpt(q, p.text) ?? "Handwritten, " + (p.class_id == nil ? "General" : name(p.class_id)), end: Day.format(p.date, "MMMd"), symbol: "pencil.and.scribble") { nav.note = p.id; nav.go(.notes) } }
            + inside.map { d in Item(id: "hand:" + d.id, title: pages.first { $0.id == d.id }?.name ?? d.title, detail: Jump.excerpt(q, pages.first { $0.id == d.id }?.text ?? "") ?? Jump.excerpt(q, d.snippet ?? "") ?? "Handwritten, " + (d.class_id == nil ? "General" : name(d.class_id)), end: d.date.map { Day.format($0, "MMMd") } ?? "", symbol: "pencil.and.scribble") { nav.note = d.id; nav.go(.notes) } }
        return [("Go to", go), ("Topics", Array(topics.prefix(4))), ("Said in lectures", Array(said.prefix(6))), ("Your notes", Array(written.prefix(handwritten.isEmpty ? 6 : 4)) + handwritten.prefix(4)), ("Assignments", Array(work))].filter { !$0.1.isEmpty }
    }

    var body: some View {
        let groups = groups, all = groups.flatMap(\.items)
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(Ink.quiet)
                TextField("Search", text: $query, prompt: Text("")).modifier(Hint(text: "Search", empty: query.isEmpty))
                    .textFieldStyle(.plain).font(.system(size: 19)).foregroundStyle(Ink.ink).focused($focused)
                    .onSubmit { run() }
                    .onKeyPress(.downArrow) { at = max(0, min(at + 1, self.groups.reduce(0) { $0 + $1.items.count } - 1)); return .handled }
                    .onKeyPress(.upArrow) { at = max(at - 1, 0); return .handled }
                    .onKeyPress(.escape) { nav.jumping = false; return .handled }
                if looking { ProgressView().controlSize(.small) }
            }
            .padding(.horizontal, 20).frame(height: 58)
            Divider()
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(Array(groups.enumerated()), id: \.element.name) { g, group in
                            let before = groups.prefix(g).reduce(0) { $0 + $1.items.count }
                            if !group.name.isEmpty { Text(group.name).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 12).padding(.top, g == 0 ? 3 : 9).padding(.bottom, 2).accessibilityAddTraits(.isHeader) }
                            ForEach(Array(group.items.enumerated()), id: \.element.id) { i, item in
                                Button { at = before + i; run() } label: { row(item, before + i == at) }
                                    .buttonStyle(.plain).focusable(false).id(before + i).accessibilityAddTraits(before + i == at ? .isSelected : [])
                            }
                        }
                        if all.isEmpty { Text(looking ? "Looking" : "Nothing matches \u{201C}\(query)\u{201D}").foregroundStyle(Ink.quiet).frame(maxWidth: .infinity).padding(.vertical, 26) }
                    }
                    .padding(9).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 }
                }
                .scrollIndicators(.never).modifier(EdgeFade()).frame(height: min(470, tall))
                .onChange(of: at) { scroll.scrollTo(at) }
            }
        }
        .frame(width: 620)
        .background(Color(0xFFFFFF, 0x1F2130).opacity(0.55), in: .rect(cornerRadius: 24))
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .shadow(color: .black.opacity(0.2), radius: 28, y: 14)
        .onAppear { focused = true }
        .onChange(of: query) { at = 0 }
        .task(id: query) {
            let q = query.trimmingCharacters(in: .whitespaces)
            guard q.count > 1 else { found = nil; looking = false; return }
            looking = true
            try? await Task.sleep(for: .milliseconds(220)); guard !Task.isCancelled else { return }
            let r = try? await APIClient.shared?.get("/search", query: ["q": q], as: Found.self)
            // What's chosen stays chosen when more results arrive around it.
            guard !Task.isCancelled else { return }
            let now = self.groups.flatMap(\.items), id = now.indices.contains(at) ? now[at].id : nil
            found = r; looking = false
            if at > 0, let id, let i = self.groups.flatMap(\.items).firstIndex(where: { $0.id == id }) { at = i }
        }
        .accessibilityElement(children: .contain).accessibilityLabel("Search")
    }

    private func row(_ item: Item, _ on: Bool) -> some View {
        HStack(spacing: 11) {
            Image(systemName: item.symbol).font(.system(size: item.color == nil ? 14 : 11)).foregroundStyle(item.color ?? Ink.accent).frame(width: 20)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.ink).lineLimit(1)
                if !item.detail.isEmpty { Jump.marked(item.detail).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1) }
            }
            Spacer(minLength: 16)
            Text(item.end).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize()
        }
        .padding(.horizontal, 12).frame(height: item.detail.isEmpty ? 38 : 48)
        .background(on ? Ink.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 11)).contentShape(.rect)
    }

    private func run() {
        // Worked out now: the field can hold on to a list from before the server's results came in.
        let all = groups.flatMap(\.items)
        guard all.indices.contains(at) else { return }
        nav.jumping = false
        all[at].run()
    }
}
