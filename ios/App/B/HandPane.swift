import SwiftUI

/// A handwritten page with its name, paper and pens.
@available(iOS 26.0, *)
struct HandPane: View {
    @State private var id: String
    /// Opened over another page, so there's no list or sidebar to hide.
    var alone = false
    @ObservedObject private var hand = HandStore.shared
    @ObservedObject private var nav = PadNav.shared
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var tools = HandTools()
    @State private var title = ""
    @State private var deleting = false
    @State private var version = 0
    @FocusState private var naming: Bool

    init(id: String, alone: Bool = false) { _id = State(initialValue: id); self.alone = alone }

    var body: some View {
        if let p = hand.page(id) {
            VStack(spacing: 0) {
                head(p)
                HandCanvas(id: id, paper: Paper(rawValue: p.paper) ?? .grid, tools: tools, version: version, words: nav.words)
                    .overlay { if let s = tools.problem { Text(s).foregroundStyle(Ink.quiet).padding(20) } }
            }
            .background(Ink.sheet, in: .rect(cornerRadius: 26)).clipShape(.rect(cornerRadius: 26)).padding(.horizontal, 16).padding(.bottom, 12)
            .onAppear { title = p.title }
            .onChange(of: p.title) { if !naming { title = $1 } }
            .onChange(of: naming) { if !$1 { rename(p) } }
            .onChange(of: hand.isStale(id)) { if $1 { version += 1 } }
            .onChange(of: hand.moved[id]) { _, copy in
                // Changed somewhere else too: writing goes on here, in the copy.
                guard let copy else { return }
                id = copy
                if !alone { nav.carryOn(in: copy) }
                store.say("This page was also changed somewhere else, so your version is kept as a copy.")
            }
            .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(10)); await hand.refresh() } }
            .onDisappear { if alone || nav.hand != id { hand.forget(id) } }
        }
    }

    private func head(_ p: HandPage) -> some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                if p.kind == "lecture" { Text(p.name).font(.title2.bold()).foregroundStyle(Ink.ink).lineLimit(1).accessibilityAddTraits(.isHeader) } else {
                    TextField("Name", text: $title, prompt: Text("Untitled").foregroundStyle(Ink.quiet)).font(.title2.bold()).foregroundStyle(Ink.ink).focused($naming).submitLabel(.done).accessibilityLabel("Name")
                }
                HStack(spacing: 4) {
                    Text([store.klass(p.class_id)?.name ?? "General", Day.format(p.date, "MMMd")].joined(separator: ", ")).foregroundStyle(Ink.quiet)
                    switch hand.state(id) {
                    case .waiting: Text("Not synced yet").foregroundStyle(Ink.late)
                    case .refused(let why): Text(why).foregroundStyle(Ink.late)
                    default: EmptyView()
                    }
                }.font(.subheadline).lineLimit(1)
            }
            Spacer(minLength: 8)
            Button { naming = false; tools.toggle() } label: { round("pencil.tip", on: tools.out) }.accessibilityLabel(tools.out ? "Put the pens away" : "Pens")
            Menu {
                Picker("Paper", selection: Binding(get: { Paper(rawValue: p.paper) ?? .grid }, set: { tools.paper($0) })) { ForEach(Paper.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
            } label: { round((Paper(rawValue: p.paper) ?? .grid).symbol) }.accessibilityLabel("Paper")
            if !alone {
                Button { nav.full.toggle() } label: { round(nav.full ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }.accessibilityLabel(nav.full ? "Show the list" : "Full page")
            }
            Menu {
                if p.kind == "page" {
                    Picker(selection: Binding(get: { p.class_id ?? "" }, set: { c in attempt { try await hand.move(id, classId: c.isEmpty ? nil : c, term: store.klass(c)?.term ?? p.term) } })) {
                        Text("General").tag(""); ForEach(store.classes.filter { $0.id == p.class_id || $0.term == p.term || $0.archived != true }) { Text($0.name).tag($0.id) }
                    } label: { Label("Kept in", systemImage: "folder") }.pickerStyle(.menu)
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
            } label: { round("ellipsis") }.accessibilityLabel("Page options")
            .confirmationDialog("Delete \(p.name)?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { attempt { try await hand.delete(id); if alone { dismiss() } else { nav.hand = nil; nav.full = false } } }
            } message: { Text("You can get it back for 30 days.") }
        }
        .buttonStyle(.plain).padding(.horizontal, 18).padding(.vertical, 12)
    }
    private func round(_ s: String, on: Bool = false) -> some View {
        Image(systemName: s).font(.body.weight(.semibold)).foregroundStyle(on ? Ink.onAccent : Ink.accent).frame(width: 44, height: 44).contentShape(.circle)
            .glassEffect(on ? .regular.tint(Ink.accent).interactive() : .regular.interactive(), in: .circle).hoverEffect(.highlight)
    }
    private func rename(_ p: HandPage) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { title = p.title } else if t != p.title { attempt { try await hand.rename(id, t) } }
    }
    private func attempt(_ work: @escaping @MainActor () async throws -> Void) { Task { do { try await work() } catch { store.say(error.localizedDescription, error: true) } } }
}

/// A handwritten page in the list of notes.
@available(iOS 26.0, *)
struct HandRow: View {
    var page: HandPage
    /// What's being looked for in the list.
    var find = ""
    @EnvironmentObject private var router: Router
    @Environment(\.openNote) private var openNote
    @ObservedObject private var nav = PadNav.shared
    var body: some View {
        let lines = page.text.split(separator: "\n"), line = (find.isEmpty ? nil : lines.first { $0.localizedCaseInsensitiveContains(find) } ?? nil).map(String.init) ?? lines.first.map(String.init) ?? (page.blank ? "Blank" : "Handwritten")
        Button { nav.words = find; if openNote != nil { nav.hand = page.id } else { router.push(NativeRoute.hand(page.id)) } } label: {
            HStack(spacing: 14) {
                Image(systemName: "pencil.and.scribble").font(.system(size: 17, weight: .medium)).foregroundStyle(page.blank ? Ink.quiet : Ink.accent).frame(width: 38, height: 38).background(page.blank ? Ink.line : Ink.accent.opacity(0.13), in: .rect(cornerRadius: 11))
                VStack(alignment: .leading, spacing: 2) {
                    Text(page.name).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                    Text(line).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                Spacer(minLength: 6)
                Text(Day.format(page.date, "MMMd")).font(.subheadline.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize()
            }.padding(.horizontal, 14).padding(.vertical, 8).frame(minHeight: 62).contentShape(.rect)
                .background { if openNote != nil, nav.hand == page.id { RoundedRectangle(cornerRadius: 14).fill(Ink.accent.opacity(0.14)).padding(4) } }
        }.buttonStyle(.plain).hoverEffect(.highlight).accessibilityElement(children: .combine).accessibilityHint("Handwritten")
    }
}
