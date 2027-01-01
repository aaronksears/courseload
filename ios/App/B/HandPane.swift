import SwiftUI

/// The writing itself, kept in step with other devices.
@available(iOS 26.0, *)
struct HandBoard: View {
    @Binding var id: String
    @ObservedObject var tools: HandTools
    var words = ""
    /// Writing goes on in this copy, because the page also changed somewhere else.
    var copied: (String) -> Void = { _ in }
    @ObservedObject private var hand = HandStore.shared
    @State private var version = 0
    var body: some View {
        if let p = hand.page(id) {
            HandCanvas(id: id, paper: Paper(rawValue: p.paper) ?? .grid, tools: tools, version: version, words: words)
                .overlay { if let s = tools.problem { Text(s).foregroundStyle(Ink.quiet).padding(20) } }
                .onChange(of: hand.isStale(id)) { if $1 { version += 1 } }
                .onChange(of: hand.moved[id]) { _, copy in
                    guard let copy else { return }
                    id = copy
                    copied(copy)
                    Store.shared.say("This page was also changed somewhere else, so your version is kept as a copy.")
                }
                .task { while !Task.isCancelled { try? await Task.sleep(for: .seconds(10)); await hand.refresh() } }
        }
    }
}

/// Pens, paper and the whole screen.
@available(iOS 26.0, *)
struct HandButtons: View {
    var page: HandPage
    @ObservedObject var tools: HandTools
    /// Nil where there's nothing to hide.
    var full: Binding<Bool>?
    var hides = "Show the list"
    var body: some View {
        let paper = Paper(rawValue: page.paper) ?? .grid
        Button { tools.toggle() } label: { Self.round("pencil.tip", on: tools.out) }.accessibilityLabel(tools.out ? "Put the pens away" : "Pens")
        Menu {
            Picker("Paper", selection: Binding(get: { paper }, set: { tools.paper($0) })) { ForEach(Paper.allCases) { Label($0.title, systemImage: $0.symbol).tag($0) } }
        } label: { Self.round(paper.symbol) }.accessibilityLabel("Paper")
        if let full {
            Button { full.wrappedValue.toggle() } label: { Self.round(full.wrappedValue ? "arrow.down.right.and.arrow.up.left" : "arrow.up.left.and.arrow.down.right") }.accessibilityLabel(full.wrappedValue ? hides : "Full page")
        }
    }
    static func round(_ s: String, on: Bool = false) -> some View {
        Image(systemName: s).font(.body.weight(.semibold)).foregroundStyle(on ? Ink.onAccent : Ink.accent).frame(width: 44, height: 44).contentShape(.circle)
            .glassEffect(on ? .regular.tint(Ink.accent).interactive() : .regular.interactive(), in: .circle).hoverEffect(.highlight)
    }
}

/// A handwritten page with its name, paper and pens.
@available(iOS 26.0, *)
struct HandPane: View {
    @State private var id: String
    /// Opened over another page, not beside the list.
    var alone = false
    @ObservedObject private var hand = HandStore.shared
    @ObservedObject private var nav = PadNav.shared
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @StateObject private var tools = HandTools()
    @State private var title = ""
    @State private var deleting = false
    @FocusState private var naming: Bool

    init(id: String, alone: Bool = false) { _id = State(initialValue: id); self.alone = alone }

    var body: some View {
        if let p = hand.page(id) {
            VStack(spacing: 0) {
                head(p)
                HandBoard(id: $id, tools: tools, words: nav.words) { if !alone { nav.carryOn(in: $0) } }
            }
            .background(Ink.sheet, in: .rect(cornerRadius: 26)).clipShape(.rect(cornerRadius: 26)).padding(.horizontal, 16).padding(.bottom, 12)
            .onAppear { title = p.title }
            .onChange(of: p.title) { if !naming { title = $1 } }
            .onChange(of: naming) { if !$1 { rename(p) } }
            .onChange(of: tools.out) { if $1 { naming = false } }
            .onDisappear { if alone || nav.hand != id { hand.forget(id) }; if alone { nav.full = false } }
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
            HandButtons(page: p, tools: tools, full: alone && !nav.on ? nil : $nav.full)
            Menu {
                if p.kind == "page" {
                    Picker(selection: Binding(get: { p.class_id ?? "" }, set: { c in attempt { try await hand.move(id, classId: c.isEmpty ? nil : c, term: store.klass(c)?.term ?? p.term) } })) {
                        Text("General").tag(""); ForEach(store.classes.filter { $0.id == p.class_id || $0.term == p.term || $0.archived != true }) { Text($0.name).tag($0.id) }
                    } label: { Label("Kept in", systemImage: "folder") }.pickerStyle(.menu)
                }
                Button("Delete", systemImage: "trash", role: .destructive) { deleting = true }
            } label: { HandButtons.round("ellipsis") }.accessibilityLabel("Page options")
            .confirmationDialog("Delete \(p.name)?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { attempt { try await hand.delete(id); if alone { dismiss() } else { nav.hand = nil; if p.kind == "lecture", let c = p.class_id { nav.note = NoteStore.shared.lecture(c, p.date)?.id } } } }
            } message: { Text("You can get it back for 30 days.") }
        }
        .buttonStyle(.plain).padding(.horizontal, 18).padding(.vertical, 12)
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

/// A lecture's handwriting, ready to write on. Nothing is kept until the first stroke.
@available(iOS 26.0, *)
struct HandSide: View {
    var classId: String?, date: String
    @Binding var page: String?
    @ObservedObject var tools: HandTools
    @ObservedObject private var hand = HandStore.shared
    /// Goes up when another page is opened, but not when writing goes on in a copy.
    @State private var visit = 0
    var body: some View {
        Group {
            if let c = classId {
                if let id = page, let p = hand.page(id), p.class_id == c, p.date == date {
                    HandBoard(id: Binding(get: { page ?? id }, set: { page = $0 }), tools: tools).id(visit)
                        // Started on another device while this one was still empty.
                        .onChange(of: hand.lecture(c, date)?.id) { if let there = $1, hand.isFresh(id) { page = there; visit += 1; hand.forget(id) } }
                } else if hand.unsupported { Text("Your server needs an update. Press Update now in Settings, Server.").foregroundStyle(Ink.quiet).padding(20) }
                else if !hand.loaded { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
                else { Color.clear.onAppear { open(c) } }
            } else { Text("To add notes, choose a class in Edit Details.").foregroundStyle(Ink.quiet).padding(20) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { await hand.refresh() }
        // The page stays chosen: when the sides trade places, the other side opens it before this one goes.
        .onDisappear { if let page { hand.forget(page) } }
    }
    private func open(_ c: String) { page = hand.forLecture(c, date); visit += 1 }
}
