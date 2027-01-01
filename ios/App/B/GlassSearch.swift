import SwiftUI

/// Finds classes, assignments, topics, notes, and words said in lectures.
@available(iOS 26.0, *)
struct GlassSearch: View {
    @EnvironmentObject private var store: Store
    @ObservedObject private var notes = NoteStore.shared
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var found: Found?
    @State private var looking = false
    @State private var picked: IdentifiedString?
    @FocusState private var typing: Bool

    /// What the server found inside things.
    private struct Found: Decodable {
        struct Lecture: Decodable { var recording_id: String, title: String, class_id: String?, date: String, start: Double, snippet: String }
        struct Note: Decodable { var id: String, title: String, class_id: String?, date: String?, snippet: String? }
        struct Topic: Decodable { var id: String, name: String, class_id: String, lectures: Int }
        struct Work: Decodable { var id: String }
        var assignments: [Work], lectures: [Lecture], notes: [Note]?, drawings: [Note]?, topics: [Topic]?
    }
    private struct Hit: Identifiable { var id: String, symbol: String, title: String, detail = "", end = "", klass: ClassInfo? = nil, marked = false; var run: () -> Void }

    var body: some View {
        let q = query.trimmingCharacters(in: .whitespaces), groups = q.isEmpty ? [] : groups(q)
        NavigationStack {
            GlassPage {
                ForEach(groups, id: \.name) { g in GlassPart(g.name) { GlassRows(items: g.hits, inset: 60) { row($0) } } }
                if !q.isEmpty, groups.isEmpty { if looking { ProgressView().frame(maxWidth: .infinity).padding(.top, 30) } else { GlassEmpty("Nothing matches \u{201C}\(q)\u{201D}.") } }
            }
            .scrollDismissesKeyboard(.immediately)
            .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Search everything").searchFocused($typing).autocorrectionDisabled()
            .navigationTitle("Search").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Close", systemImage: "xmark") { dismiss() } } }
        }
        .onAppear { typing = true }
        .task(id: q) {
            guard q.count > 1 else { found = nil; looking = false; return }
            looking = true
            try? await Task.sleep(for: .milliseconds(250)); guard !Task.isCancelled else { return }
            let r = try? await APIClient.shared?.get("/search", query: ["q": q], as: Found.self)
            guard !Task.isCancelled else { return }
            found = r; looking = false
        }
        // On top of search, so closing it comes back to the results.
        .sheet(item: $picked) { AssignmentQuickView(id: $0.id) }
    }

    private func groups(_ q: String) -> [(name: String, hits: [Hit])] {
        let router = Router.shared, named = Dictionary(store.classes.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let classes = Jump.rank(q, store.classes, limit: 5) { ($0.name, $0.class_number ?? "") }.map { k in
            Hit(id: "class:" + k.id, symbol: "", title: k.name, detail: k.class_number ?? "", klass: k) { close { router.push(NativeRoute.klass(k.id)) } }
        }
        // By name first, then what the server found in the text of others.
        let mine = Jump.rank(q, store.assignments.sorted { ($0.isDone ? 1 : 0, $0.due_date) < ($1.isDone ? 1 : 0, $1.due_date) }, limit: 12) { ($0.title, named[$0.class_id]?.name ?? "") }
        let more = (found?.assignments ?? []).compactMap { store.assignment($0.id) }.filter { a in !mine.contains { $0.id == a.id } }
        let work = (mine + more).prefix(20).map { a in Hit(id: "work:" + a.id, symbol: a.kind.symbol, title: a.title, detail: named[a.class_id]?.name ?? "", end: a.isDone ? "Done" : Day.pretty(a.due_date)) { UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil); picked = IdentifiedString(id: a.id) } }
        let topics = (found?.topics ?? []).prefix(6).map { t in
            Hit(id: "topic:" + t.id, symbol: "tag", title: t.name, detail: [named[t.class_id]?.name, TopicWords.plural(t.lectures, "lecture")].compactMap { $0 }.joined(separator: ", ")) { close { GlassClass.wanted = (.topics, t.name); router.push(NativeRoute.klass(t.class_id)) } }
        }
        let said = (found?.lectures ?? []).prefix(8).enumerated().map { i, l in
            Hit(id: "said:\(i)", symbol: "waveform", title: l.title.isEmpty ? "Lecture" : l.title, detail: l.snippet, end: Clock.format(l.start), marked: true) { close { router.push(LectureRoute(id: l.recording_id, at: l.start)) } }
        }
        let titled = Jump.rank(q, notes.all.sorted { $0.date > $1.date }, limit: 6) { ($0.name, named[$0.class_id ?? ""]?.name ?? "") }.filter(\.written)
        // What's on this phone is searched too, so notes are found with no signal.
        let inside = notes.all.filter { n in !titled.contains { $0.id == n.id } && notes.text(n.id).localizedCaseInsensitiveContains(q) }.prefix(6)
        let known = Set((titled + inside).map(\.id))
        var written: [Hit] = []
        for n in titled + Array(inside) {
            let detail = [named[n.class_id ?? ""]?.name ?? "General", n.preview].filter { !$0.isEmpty }.joined(separator: ", ")
            written.append(Hit(id: "note:" + n.id, symbol: "note.text", title: n.name, detail: detail, end: Day.format(n.date, "MMMd")) { close { router.push(NativeRoute.note(n.id)) } })
        }
        for n in (found?.notes ?? []).filter({ !known.contains($0.id) }).prefix(6) {
            let title: String = notes.notes[n.id]?.name ?? n.title, end: String = n.date.map { Day.format($0, "MMMd") } ?? ""
            written.append(Hit(id: "note:" + n.id, symbol: "note.text", title: title, detail: n.snippet ?? "", end: end, marked: true) { close { router.push(NativeRoute.note(n.id)) } })
        }
        // Handwriting opens where it can be written on, so only the iPad finds it.
        if Device.isPad {
            let pages = HandStore.shared.all.filter { $0.kind != "file" }.sorted { $0.date > $1.date }
            let here = pages.filter { p in p.name.localizedCaseInsensitiveContains(q) || p.text.localizedCaseInsensitiveContains(q) }.prefix(6), known = Set(here.map(\.id))
            func open(_ id: String) { close { PadNav.shared.words = q; if PadNav.shared.on { PadNav.shared.go(.notes); PadNav.shared.hand = id } else { router.push(NativeRoute.hand(id)) } } }
            for p in here {
                let line = p.text.split(separator: "\n").first { $0.localizedCaseInsensitiveContains(q) }.map(String.init) ?? ""
                written.append(Hit(id: "hand:" + p.id, symbol: "pencil.and.scribble", title: p.name, detail: ["Handwritten", named[p.class_id ?? ""]?.name ?? "General", line].filter { !$0.isEmpty }.joined(separator: ", "), end: Day.format(p.date, "MMMd")) { open(p.id) })
            }
            for d in (found?.drawings ?? []).filter({ d in !known.contains(d.id) && pages.contains { $0.id == d.id } }).prefix(6) {
                written.append(Hit(id: "hand:" + d.id, symbol: "pencil.and.scribble", title: d.title, detail: ["Handwritten", d.snippet ?? ""].filter { !$0.isEmpty }.joined(separator: ", "), end: d.date.map { Day.format($0, "MMMd") } ?? "") { open(d.id) })
            }
        }
        let all: [(name: String, hits: [Hit])] = [("Classes", classes), ("Assignments", Array(work)), ("Topics", Array(topics)), ("Notes", written), ("Said in lectures", Array(said))]
        return all.filter { !$0.hits.isEmpty }
    }

    private func row(_ h: Hit) -> some View {
        Button(action: h.run) {
            HStack(spacing: 0) {
                Group { if let k = h.klass { GlassTile(klass: k, size: 36) } else { Image(systemName: h.symbol).font(.body.weight(.medium)).foregroundStyle(Ink.accent) } }.frame(width: 60)
                VStack(alignment: .leading, spacing: 2) {
                    Text(h.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                    if !h.detail.isEmpty { (h.marked ? Jump.marked(h.detail) : Text(h.detail)).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(2).multilineTextAlignment(.leading) }
                }
                Spacer(minLength: 10)
                Text(h.end).font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize()
            }.padding(.trailing, 16).padding(.vertical, 9).frame(minHeight: 58).contentShape(.rect)
        }.buttonStyle(.plain).accessibilityElement(children: .combine)
    }

    /// Closes search, then opens what was picked once the sheet is gone. The keyboard goes first: opening a page while
    /// it's still closing crashes UIKit.
    private func close(then open: @escaping () -> Void) {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { dismiss(); DispatchQueue.main.asyncAfter(deadline: .now() + 0.55, execute: open) }
    }
}
