import PDFKit
import QuickLook
import SwiftUI

/// What either side of a lecture can show.
enum LectureSide: String, CaseIterable {
    case transcript = "Transcript", notes = "Your notes", hand = "Handwriting", summary = "Summary", topics = "Topics", explained = "Explanations", file = "Files"
    var symbol: String { switch self { case .transcript: "text.quote"; case .notes: "note.text"; case .hand: "pencil.and.scribble"; case .summary: "text.alignleft"; case .topics: "tag"; case .explained: "lightbulb"; case .file: "doc" } }
}

/// Two parts of a lecture side by side, with a handle between them. You choose what's on each side.
@available(iOS 26.0, *)
struct LectureSides<C: View>: View {
    var classId: String?, date: String
    @ObservedObject var tools: HandTools
    /// What a side shows, its files, and the other side's files when those are showing too.
    @ViewBuilder var content: (LectureSide, FileShelf, FileShelf?) -> C
    @AppStorage("b.lecture.left") private var left = LectureSide.transcript
    @AppStorage("b.lecture.right") private var right = LectureSide.notes
    @AppStorage("b.lecture.share") private var share = 0.52
    @StateObject private var one = FileShelf()
    @StateObject private var two = FileShelf("2")
    /// Files move with their side when the sides trade places.
    @AppStorage("b.lecture.traded") private var traded = false
    @ObservedObject private var hand = HandStore.shared
    @ObservedObject private var nav = PadNav.shared
    /// The handwritten page open on a side.
    @State private var page: String?
    var body: some View {
        // Full page leaves only the handwriting.
        let alone = nav.full && (left == .hand || right == .hand)
        GeometryReader { g in
            HStack(spacing: 0) {
                if !alone || left == .hand { side(left, true).frame(width: alone ? g.size.width : max(290, min(g.size.width - 314, (g.size.width - 24) * share))) }
                if !alone { Color.clear.frame(width: 24).overlay { Capsule().fill(Ink.ink.opacity(0.3)).frame(width: 5, height: 48) }.contentShape(.rect).hoverEffect(.highlight)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("sides")).onChanged { share = min(0.72, max(0.28, $0.location.x / g.size.width)) })
                    .onTapGesture(count: 2) { withAnimation(.snappy) { share = 0.5 } }
                    .accessibilityElement().accessibilityLabel("Resize the sides").accessibilityAdjustableAction { share = min(0.72, max(0.28, share + ($0 == .increment ? 0.05 : -0.05))) } }
                if !alone || right == .hand { side(right, false) }
            }.coordinateSpace(.named("sides"))
        }
        .onDisappear { nav.full = false }
    }
    private func pick(_ s: LectureSide, _ onLeft: Bool) {
        // Files can be on both sides. Anything else trades places.
        withAnimation(.snappy) { if s != .file, s == (onLeft ? right : left) { (left, right) = (right, left); traded.toggle() } else if onLeft { left = s } else { right = s } }
    }
    private func side(_ s: LectureSide, _ onLeft: Bool) -> some View {
        let first = onLeft != traded, both = left == .file && right == .file
        // Upright, a side has just enough room for the pens' buttons beside its name.
        let snug = s == .hand
        return VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: snug ? 5 : 10) {
                Menu { Picker("Show", selection: Binding(get: { s }, set: { pick($0, onLeft) })) { ForEach(LectureSide.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.symbol).tag($0) } } } label: {
                    HStack(spacing: 7) { Text(s.rawValue).font(.headline).lineLimit(1).minimumScaleFactor(0.8); Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Ink.quiet) }.foregroundStyle(Ink.ink).padding(.horizontal, snug ? 12 : 16).frame(height: 42).contentShape(.capsule)
                }
                .glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel("\(onLeft ? "Left" : "Right") side: \(s.rawValue)")
                Spacer(minLength: 0)
                if s == .file { FilePick(shelf: first ? one : two) }
                if s == .hand, let page, let p = hand.page(page) { HStack(spacing: 5) { HandButtons(page: p, tools: tools, full: nav.on ? $nav.full : nil, hides: "Show both sides") }.buttonStyle(.plain) }
            }.padding(12)
            Group { if s == .hand { HandSide(classId: classId, date: date, page: $page, tools: tools).id((classId ?? "") + date) } else { content(s, first ? one : two, both ? (first ? two : one) : nil) } }.environment(\.bare, true).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Ink.sheet, in: .rect(cornerRadius: 24)).clipShape(.rect(cornerRadius: 24))
    }
}

/// A lecture on a wide iPad: its name, two sides, and the player. The pens come out over the bottom of the
/// screen, so while they're out the player sits beside the name.
@available(iOS 26.0, *)
struct PadLecture<H: View, C: View>: View {
    /// Nil if it can't have notes.
    var classId: String?, date: String
    @ViewBuilder var content: (LectureSide, FileShelf, FileShelf?) -> C
    @ViewBuilder var head: H
    @StateObject private var tools = HandTools()
    @Environment(\.accessibilityReduceMotion) private var still
    var body: some View {
        PlayerSpot(beside: tools.out) {
            VStack(alignment: .leading, spacing: 14) { head }
            LectureSides(classId: classId, date: date, tools: tools, content: content)
            PadPlayer().padding(.horizontal, -28).padding(.vertical, -10)
        }.animation(still ? nil : .smooth(duration: 0.4), value: tools.out)
    }
}
private struct PlayerSpot: Layout {
    var beside: Bool, gap: CGFloat = 14
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize { proposal.replacingUnspecifiedDimensions() }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        guard subviews.count > 1 else { return }
        let player = subviews.count > 2 ? subviews[2] : nil, aside = beside && player != nil
        let pw = aside ? min(620, (b.width * 0.54).rounded()) : b.width, hw = aside ? b.width - pw - 20 : b.width
        let hh = subviews[0].sizeThatFits(.init(width: hw, height: nil)).height, ph = player?.sizeThatFits(.init(width: pw, height: nil)).height ?? 0
        let top = aside ? max(hh, ph) : hh, foot = aside || player == nil ? 0 : ph + gap
        subviews[0].place(at: CGPoint(x: b.minX, y: b.minY + (top - hh) / 2), proposal: .init(width: hw, height: hh))
        subviews[1].place(at: CGPoint(x: b.minX, y: b.minY + top + gap), proposal: .init(width: b.width, height: max(0, b.height - top - gap - foot)))
        player?.place(at: aside ? CGPoint(x: b.maxX - pw, y: b.minY + (top - ph) / 2) : CGPoint(x: b.minX, y: b.maxY - ph), proposal: .init(width: pw, height: ph))
    }
}

/// A side that scrolls, fading out under its heading.
struct SideScroll<C: View>: View {
    @ViewBuilder var content: C
    var body: some View {
        ScrollView { VStack(alignment: .leading, spacing: 14) { content }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 12).padding(.top, 6).padding(.bottom, 24) }
            .scrollIndicators(.hidden).scrollDismissesKeyboard(.interactively)
            .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 8); Color.black; LinearGradient(colors: [.black, .clear], startPoint: .top, endPoint: .bottom).frame(height: 22) } }
    }
}

/// The lecture's own note, ready to type in.
@available(iOS 26.0, *)
struct LectureNoteSide: View {
    var classId: String?
    var date: String
    @ObservedObject private var notes = NoteStore.shared
    @StateObject private var tools = GlassNoteTools()
    var body: some View {
        if let c = classId {
            if let n = notes.lecture(c, date) {
                GlassNoteEditor(text: notes.text(n.id), tools: tools) { notes.type(n.id, $0) }
                    .mask { VStack(spacing: 0) { LinearGradient(colors: [.clear, .black], startPoint: .top, endPoint: .bottom).frame(height: 16); Color.black } }
                    .background(Ink.page).overlay(alignment: .bottom) { GlassNoteBar(tools: tools) }
                    .overlay(alignment: .top) { if case .refused(let r) = notes.state(n.id) { Text(r).font(.footnote).foregroundStyle(Ink.late).padding(10) } }
                    .id(n.id).task { while !Task.isCancelled { await notes.refresh(names: false); try? await Task.sleep(for: .seconds(10)) } }
                    .onDisappear { Task { await notes.flush() } }
            } else {
                VStack(alignment: .leading, spacing: 14) {
                    Text("No notes yet.").foregroundStyle(Ink.quiet)
                    Button("Start Notes") { Task { do { _ = try await notes.openLecture(c, date) } catch { Store.shared.say(error.localizedDescription, error: true) } } }.buttonStyle(.glassProminent).foregroundStyle(Ink.onAccent).controlSize(.large)
                }.padding(20).task { await notes.refresh() }
            }
        } else { Text("To add notes, choose a class in Edit Details.").foregroundStyle(Ink.quiet).padding(20) }
    }
}

/// The dropdown naming the file on a side, as on the Mac.
@available(iOS 26.0, *)
private struct FilePick: View {
    @ObservedObject var shelf: FileShelf
    @State private var adding = false
    var body: some View {
        if let c = shelf.classId, shelf.ready {
            let now = shelf.listing ? nil : shelf.now
            Menu {
                part("This lecture", shelf.lecture); part("Rest of the class", shelf.others); part("From assignments", shelf.work)
                Section {
                    Button("Add Files", systemImage: "plus") { adding = true }
                    Button("All Files", systemImage: "list.bullet") { shelf.listing = true }
                }
            } label: {
                HStack(spacing: 7) { Text(now?.title ?? "Choose a file").font(.subheadline.weight(.medium)).lineLimit(1).truncationMode(.middle); Image(systemName: "chevron.down").font(.caption.weight(.bold)).foregroundStyle(Ink.quiet) }.foregroundStyle(Ink.ink).padding(.horizontal, 16).frame(height: 42).contentShape(.capsule)
            }
            .menuOrder(.fixed).glassEffect(.regular.interactive(), in: .capsule).accessibilityLabel("File: \(now?.title ?? "none")")
            .fileImporter(isPresented: $adding, allowedContentTypes: [.item], allowsMultipleSelection: true) { if case .success(let urls) = $0 { Task { await Materials.add(c, urls, date: shelf.date) } } }
        }
    }
    @ViewBuilder private func part(_ name: String, _ l: [FileSpot]) -> some View {
        if !l.isEmpty {
            Section(name) { ForEach(l) { f in Toggle(isOn: Binding(get: { !shelf.listing && f == shelf.now }, set: { _ in shelf.show(f) })) { Label(f.title, systemImage: f.symbol) } } }
        }
    }
}

/// A file beside the lecture: one of its own, or any from its class.
@available(iOS 26.0, *)
struct LectureFileSide<More: View>: View {
    var classId: String?
    var date: String
    @ObservedObject var shelf: FileShelf
    /// The other side's files, when both sides show one.
    var other: FileShelf?
    /// The recording's photos and audio parts, under the list.
    @ViewBuilder var more: More
    var body: some View {
        Group {
            if let f = shelf.now, !shelf.listing { FilePane(file: f).id(f)
            } else {
                SideScroll {
                    if let classId { LectureFilesPart(classId: classId, date: date) { shelf.show(FileSpot($0, classId)) } }
                    list("Rest of the class", shelf.others)
                    list("From assignments", shelf.work)
                    if let p = shelf.problem { Text(p).font(.subheadline).foregroundStyle(Ink.late) }
                    more
                }
            }
        }
        .task(id: (classId ?? "") + date) { await shelf.load(classId, date, beside: other) }
        .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if $0.object as? String == classId { Task { await shelf.load(classId, date, beside: other) } } }
    }
    @ViewBuilder private func list(_ name: String, _ l: [FileSpot]) -> some View {
        if !l.isEmpty {
            GlassPart(name) {
                GlassRows(items: l, inset: 62) { f in
                    Button { shelf.show(f) } label: {
                        HStack(spacing: 14) {
                            Image(systemName: f.symbol).foregroundStyle(Ink.accent).frame(width: 34, height: 34).background(Ink.accent.opacity(0.13), in: .rect(cornerRadius: 10))
                            VStack(alignment: .leading, spacing: 2) { Text(f.title).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1).truncationMode(.middle); Text(f.detail).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1) }
                            Spacer(minLength: 0)
                        }.padding(.horizontal, 14).frame(minHeight: 60).contentShape(.rect)
                    }.buttonStyle(.plain).hoverEffect(.highlight)
                }
            }
        }
    }
}

/// The file itself. PDFs scroll page after page; everything else opens the way Files shows it.
struct FilePane: View {
    var file: FileSpot
    @State private var url: URL?
    @State private var problem: String?
    var body: some View {
        Group {
            if let url { switch FileKind.of(file.filename) { case .pdf: PDFPane(url: url); case .text: TextPane(url: url); case .other: LookPane(url: url) } }
            else if let problem { Text(problem).foregroundStyle(Ink.late).padding(20) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: file) { do { url = try await FileCache.url(file) } catch { if !Task.isCancelled { problem = error.localizedDescription } } }
    }
}
private struct PDFPane: UIViewRepresentable {
    var url: URL
    func makeUIView(context: Context) -> PDFView { let v = PDFView(); v.backgroundColor = .clear; v.autoScales = true; v.displayMode = .singlePageContinuous; v.pageShadowsEnabled = false; v.document = PDFDocument(url: url); return v }
    func updateUIView(_ v: PDFView, context: Context) {}
}
/// Text to read and select. Apple's own preview of it brings up a hidden keyboard whenever a menu opens.
private struct TextPane: UIViewRepresentable {
    var url: URL
    func makeUIView(context: Context) -> UITextView {
        let v = UITextView(); v.isEditable = false; v.backgroundColor = .clear; v.alwaysBounceVertical = true; v.textContainerInset = UIEdgeInsets(top: 10, left: 15, bottom: 24, right: 15)
        v.adjustsFontForContentSizeCategory = true; v.font = .preferredFont(forTextStyle: .body); v.textColor = UIColor(Ink.ink)
        let d = (try? Data(contentsOf: url)) ?? Data(); v.text = String(data: d, encoding: .utf8) ?? String(data: d, encoding: .isoLatin1); return v
    }
    func updateUIView(_ v: UITextView, context: Context) {}
}
private struct LookPane: UIViewControllerRepresentable {
    var url: URL
    final class Source: NSObject, QLPreviewControllerDataSource {
        let url: URL
        init(_ u: URL) { url = u }
        func numberOfPreviewItems(in c: QLPreviewController) -> Int { 1 }
        func previewController(_ c: QLPreviewController, previewItemAt i: Int) -> QLPreviewItem { url as NSURL }
    }
    func makeCoordinator() -> Source { Source(url) }
    func makeUIViewController(context: Context) -> QLPreviewController { let c = QLPreviewController(); c.dataSource = context.coordinator; return c }
    func updateUIViewController(_ c: QLPreviewController, context: Context) {}
}

/// The player along the bottom of a lecture.
@available(iOS 26.0, *)
struct PadPlayer: View {
    @ObservedObject private var lecture = LecturePlaying.shared
    var body: some View {
        if let p = lecture.player { PlayerStrip(player: p, lecture: lecture).frame(maxWidth: 780).frame(height: 54).glassEffect(.regular, in: .capsule).frame(maxWidth: .infinity).padding(.horizontal, 28).padding(.vertical, 10) }
    }
}
