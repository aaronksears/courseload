import PDFKit
import QuickLook
import SwiftUI

/// What either side of a lecture can show.
enum LectureSide: String, CaseIterable {
    case transcript = "Transcript", notes = "Your notes", summary = "Summary", topics = "Topics", explained = "Explanations", file = "Files"
    var symbol: String { switch self { case .transcript: "text.quote"; case .notes: "note.text"; case .summary: "text.alignleft"; case .topics: "tag"; case .explained: "lightbulb"; case .file: "doc" } }
}

/// Two parts of a lecture side by side, with a handle between them. You choose what's on each side.
@available(iOS 26.0, *)
struct LectureSides<C: View>: View {
    @ViewBuilder var content: (LectureSide) -> C
    @AppStorage("b.lecture.left") private var left = LectureSide.transcript
    @AppStorage("b.lecture.right") private var right = LectureSide.notes
    @AppStorage("b.lecture.share") private var share = 0.52
    var body: some View {
        GeometryReader { g in
            HStack(spacing: 0) {
                side(left, true).frame(width: max(290, min(g.size.width - 314, (g.size.width - 24) * share)))
                Color.clear.frame(width: 24).overlay { Capsule().fill(Ink.ink.opacity(0.3)).frame(width: 5, height: 48) }.contentShape(.rect).hoverEffect(.highlight)
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("sides")).onChanged { share = min(0.72, max(0.28, $0.location.x / g.size.width)) })
                    .onTapGesture(count: 2) { withAnimation(.snappy) { share = 0.5 } }
                    .accessibilityElement().accessibilityLabel("Resize the sides").accessibilityAdjustableAction { share = min(0.72, max(0.28, share + ($0 == .increment ? 0.05 : -0.05))) }
                side(right, false)
            }.coordinateSpace(.named("sides"))
        }
    }
    private func pick(_ s: LectureSide, _ onLeft: Bool) {
        withAnimation(.snappy) { if onLeft { if s == right { right = left }; left = s } else { if s == left { left = right }; right = s } }
    }
    private func side(_ s: LectureSide, _ onLeft: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Menu { Picker("Show", selection: Binding(get: { s }, set: { pick($0, onLeft) })) { ForEach(LectureSide.allCases, id: \.self) { Label($0.rawValue, systemImage: $0.symbol).tag($0) } } } label: {
                HStack(spacing: 7) { Text(s.rawValue).font(.headline); Image(systemName: "chevron.down").font(.footnote.weight(.bold)).foregroundStyle(Ink.quiet) }.foregroundStyle(Ink.ink).padding(.horizontal, 16).frame(height: 42).contentShape(.capsule)
            }
            .glassEffect(.regular.interactive(), in: .capsule).padding(12).accessibilityLabel("\(onLeft ? "Left" : "Right") side: \(s.rawValue)")
            content(s).environment(\.bare, true).frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Ink.sheet, in: .rect(cornerRadius: 24)).clipShape(.rect(cornerRadius: 24))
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
                    Text("No notes for this lecture yet.").foregroundStyle(Ink.quiet)
                    Button("Start Notes") { Task { do { _ = try await notes.openLecture(c, date) } catch { Store.shared.say(error.localizedDescription, error: true) } } }.buttonStyle(.glassProminent).foregroundStyle(Ink.onAccent).controlSize(.large)
                }.padding(20).task { await notes.refresh() }
            }
        } else { Text("Give this recording a class to keep notes with it: More, then Edit Details.").foregroundStyle(Ink.quiet).padding(20) }
    }
}

/// A file beside the lecture: one of its own, or any from its class.
@available(iOS 26.0, *)
struct LectureFileSide<More: View>: View {
    var classId: String?
    var date: String
    /// The recording's photos and audio parts, under the list.
    @ViewBuilder var more: More
    @StateObject private var shelf = FileShelf()
    @State private var listing = false
    var body: some View {
        Group {
            if let f = shelf.now, !listing {
                VStack(spacing: 0) {
                    HStack(spacing: 10) {
                        Button { listing = true } label: { Label("All files", systemImage: "chevron.left").font(.subheadline.weight(.semibold)).frame(minHeight: 28) }.buttonStyle(.glass).foregroundStyle(Ink.accent)
                        Text(f.title).font(.subheadline).foregroundStyle(Ink.quiet).lineLimit(1).truncationMode(.middle); Spacer(minLength: 0)
                    }.padding(.horizontal, 14).padding(.bottom, 10)
                    FilePane(file: f).id(f)
                }
            } else {
                SideScroll {
                    if let classId { LectureFilesPart(classId: classId, date: date) { shelf.show(FileSpot($0, classId)); listing = false } }
                    list("Rest of the class", shelf.others)
                    list("From assignments", shelf.work)
                    if let p = shelf.problem { Text(p).font(.subheadline).foregroundStyle(Ink.late) }
                    more
                }
            }
        }
        .task(id: (classId ?? "") + date) { await shelf.load(classId, date) }
        .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if $0.object as? String == classId { Task { await shelf.load(classId, date) } } }
    }
    @ViewBuilder private func list(_ name: String, _ l: [FileSpot]) -> some View {
        if !l.isEmpty {
            GlassPart(name) {
                GlassRows(items: l, inset: 62) { f in
                    Button { shelf.show(f); listing = false } label: {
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
            if let url { if FileKind.of(file.filename) == .pdf { PDFPane(url: url) } else { LookPane(url: url) } }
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
