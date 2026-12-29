import SwiftUI

/// Command-K: type a few letters to go to a page, class, assignment or note, or run a command.
struct JumpPanel: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var notes = NoteStore.shared
    @State private var query = ""
    @State private var at = 0
    @FocusState private var focused: Bool

    struct Item: Identifiable { var id: String; var title: String; var detail = ""; var symbol: String; var color: Color?; var run: @MainActor () -> Void }

    private var items: [Item] {
        var out = Page.main.map { p in Item(id: "page:\(p)", title: p.title, detail: "Page", symbol: p.symbol) { nav.go(p) } }
        out += store.visibleClasses.map { c in Item(id: "class:" + c.id, title: c.name, detail: "Class", symbol: "circle.fill", color: Ink.tint(c.color)) { nav.go(.klass(c.id)) } }
        out.append(Item(id: "add", title: "New Assignment", detail: "Command", symbol: "plus") { nav.adding = true })
        out.append(Item(id: "record", title: "New Recording", detail: "Command", symbol: "mic") { nav.recording = true })
        out.append(Item(id: "reload", title: "Reload", detail: "Command", symbol: "arrow.clockwise") { Task { await store.load() } })
        // The long lists only join in once there's something to look for.
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return out }
        let named = Dictionary(uniqueKeysWithValues: store.visibleClasses.map { ($0.id, $0) })
        out += store.visibleAssignments.filter { !$0.isDone }.sorted { $0.due_date < $1.due_date }.map { a in
            Item(id: "work:" + a.id, title: a.title, detail: [named[a.class_id]?.name, "due " + Day.inline(a.due_date)].compactMap { $0 }.joined(separator: ", "), symbol: a.kind.symbol) { nav.show(a) }
        }
        out += notes.notes.values.sorted { $0.title < $1.title }.map { n in
            Item(id: "note:" + n.id, title: n.title, detail: [n.class_id.flatMap { named[$0]?.name }, "note"].compactMap { $0 }.joined(separator: ", "), symbol: "note.text") { nav.note = n.id; nav.go(.notes) }
        }
        return out
    }

    var body: some View {
        let found = Jump.rank(query, items) { ($0.title, $0.detail) }
        VStack(spacing: 0) {
            HStack(spacing: 11) {
                Image(systemName: "magnifyingglass").font(.system(size: 17, weight: .medium)).foregroundStyle(Ink.quiet)
                TextField("Go to a page, class, assignment or note", text: $query, prompt: Text("")).modifier(Hint(text: "Go to a page, class, assignment or note", empty: query.isEmpty))
                    .textFieldStyle(.plain).font(.system(size: 19)).foregroundStyle(Ink.ink).focused($focused)
                    .onSubmit { run(found) }
                    .onKeyPress(.downArrow) { at = min(at + 1, found.count - 1); return .handled }
                    .onKeyPress(.upArrow) { at = max(at - 1, 0); return .handled }
                    .onKeyPress(.escape) { nav.jumping = false; return .handled }
            }
            .padding(.horizontal, 20).frame(height: 58)
            Divider()
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(spacing: 2) {
                        ForEach(Array(found.enumerated()), id: \.element.id) { i, item in
                            Button { at = i; run(found) } label: {
                                HStack(spacing: 11) {
                                    Image(systemName: item.symbol).font(.system(size: item.color == nil ? 14 : 11)).foregroundStyle(item.color ?? Ink.accent).frame(width: 20)
                                    Text(item.title).font(.system(size: 14, weight: .medium)).foregroundStyle(Ink.ink).lineLimit(1)
                                    Spacer(minLength: 16)
                                    Text(item.detail).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1)
                                }
                                .padding(.horizontal, 12).frame(height: 38)
                                .background(i == at ? Ink.accent.opacity(0.16) : .clear, in: .rect(cornerRadius: 11)).contentShape(.rect)
                            }
                            .buttonStyle(.plain).focusable(false).id(i).accessibilityAddTraits(i == at ? .isSelected : [])
                        }
                        if found.isEmpty { Text("Nothing called \u{201C}\(query)\u{201D}").foregroundStyle(Ink.quiet).padding(.vertical, 26) }
                    }
                    .padding(9)
                }
                .scrollIndicators(.never).modifier(EdgeFade()).frame(height: found.isEmpty ? 86 : min(380, CGFloat(found.count) * 40 + 16))
                .onChange(of: at) { scroll.scrollTo(at) }
            }
        }
        .frame(width: 580)
        .background(Color(0xFFFFFF, 0x1F2130).opacity(0.55), in: .rect(cornerRadius: 24))
        .glassEffect(.regular, in: .rect(cornerRadius: 24))
        .shadow(color: .black.opacity(0.2), radius: 28, y: 14)
        .onAppear { focused = true }
        .onChange(of: query) { at = 0 }
        .accessibilityElement(children: .contain).accessibilityLabel("Go to")
    }

    private func run(_ found: [Item]) {
        guard found.indices.contains(at) else { return }
        nav.jumping = false
        found[at].run()
    }
}
