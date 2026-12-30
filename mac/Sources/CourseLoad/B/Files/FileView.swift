import PDFKit
import Quartz
import SwiftUI

/// Shows a file here in the app. PDFs get pages, zoom and search; text can be selected; Quick Look draws the rest.
struct FileView: View {
    var file: FileSpot
    @State private var url: URL?
    @State private var problem: String?
    @State private var pdf: PDFDocument?
    @State private var text: String?
    @State private var tries = 0

    var body: some View {
        Group {
            if let problem {
                VStack(spacing: 14) {
                    Text(problem).foregroundStyle(Ink.quiet).multilineTextAlignment(.center)
                    HStack(spacing: 10) { Button("Try Again") { tries += 1 }; if url != nil { Button("Open in Another App") { FileCache.openElsewhere(file) } } }
                }.padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let pdf { PDFReader(id: file.id, document: pdf) } else if let text { PlainText(text: text) } else if let url { QuickLook(url: url) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: "\(file.id) \(tries)") { await load() }
        .accessibilityElement(children: .contain).accessibilityLabel(file.title)
    }
    private func load() async {
        url = nil; problem = nil; pdf = nil; text = nil
        do {
            let u = try await FileCache.url(file); guard !Task.isCancelled else { return }
            switch FileKind.of(u.lastPathComponent) {
            case .pdf: if let d = PDFDocument(url: u) { pdf = d } else { url = u; problem = "This PDF couldn't be read. It may be damaged."; return }
            case .text:
                let t = await Task.detached { () -> String? in guard let d = try? Data(contentsOf: u), d.count < 5 << 20 else { return nil }; return String(data: d, encoding: .utf8) ?? String(data: d, encoding: .windowsCP1252) }.value
                guard !Task.isCancelled else { return }; text = t
            case .other: break
            }
            url = u
        } catch APIError.http(404, _) { problem = "This file was deleted." } catch { if !Task.isCancelled { problem = error.localizedDescription } }
    }
}

// MARK: PDFs

/// What the controls need from the PDF on screen.
@MainActor
private final class PDFDesk: ObservableObject {
    weak var view: PDFView?
    @Published var page = 1
    @Published var finding = false
    @Published var words = ""
    @Published var found: [PDFSelection] = []
    @Published var at = 0

    func zoom(_ by: CGFloat) { guard let v = view else { return }; v.autoScales = false; v.scaleFactor = min(6, max(0.2, v.scaleFactor * by)) }
    func fit() { view?.autoScales = true }
    func search() {
        let w = words.trimmingCharacters(in: .whitespaces)
        found = w.count < 2 ? [] : view?.document?.findString(w, withOptions: [.caseInsensitive, .diacriticInsensitive]) ?? []
        // Starts from the page you're reading, not from the beginning.
        let here = view?.currentPage.flatMap { view?.document?.index(for: $0) } ?? 0
        at = found.firstIndex { $0.pages.first.flatMap { view?.document?.index(for: $0) } ?? 0 >= here } ?? 0
        show()
    }
    func step(_ n: Int) { guard !found.isEmpty else { return }; at = (at + n + found.count) % found.count; show() }
    func stop() { finding = false; words = ""; found = []; view?.highlightedSelections = nil; view?.clearSelection() }
    private func show() {
        for (i, s) in found.enumerated() { s.color = NSColor(Ink.accent).withAlphaComponent(i == at ? 0.55 : 0.22) }
        view?.highlightedSelections = found.isEmpty ? nil : found
        if found.indices.contains(at) { view?.go(to: found[at]) }
    }
}
private struct PDFReader: View {
    var id: String, document: PDFDocument
    @StateObject private var desk = PDFDesk()
    @FocusState private var typing: Bool
    var body: some View {
        PDFPages(id: id, document: document, desk: desk)
            .overlay(alignment: .bottom) { controls.padding(.bottom, 14).padding(.horizontal, 10) }
            .onChange(of: desk.finding) { if $1 { typing = true } }
    }
    private var controls: some View {
        HStack(spacing: 4) {
            if desk.finding {
                TextField("Find in this file", text: $desk.words, prompt: Text("Find")).textFieldStyle(.plain).foregroundStyle(Ink.ink).focused($typing).frame(minWidth: 70, maxWidth: 170).padding(.leading, 8)
                    .onChange(of: desk.words) { desk.search() }.onSubmit { desk.step(1); typing = true }.onKeyPress(.escape) { desk.stop(); return .handled }
                Text(desk.words.count < 2 ? "" : desk.found.isEmpty ? "None" : "\(desk.at + 1) of \(desk.found.count)").font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).fixedSize()
                Button("Previous", systemImage: "chevron.up") { desk.step(-1) }.disabled(desk.found.isEmpty).help("Previous match")
                Button("Next", systemImage: "chevron.down") { desk.step(1) }.disabled(desk.found.isEmpty).help("Next match (Return)")
                Button("Stop Finding", systemImage: "xmark") { desk.stop() }.help("Stop finding (Escape)")
            } else {
                Button("Zoom Out", systemImage: "minus.magnifyingglass") { desk.zoom(1 / 1.2) }.help("Zoom out")
                Button("Zoom In", systemImage: "plus.magnifyingglass") { desk.zoom(1.2) }.help("Zoom in")
                Button("Fit the Width", systemImage: "arrow.left.and.right") { desk.fit() }.help("Fit the width")
                Text("\(desk.page) of \(document.pageCount)").font(.callout.monospacedDigit()).foregroundStyle(Ink.ink).padding(.horizontal, 6).fixedSize().accessibilityLabel("Page \(desk.page) of \(document.pageCount)")
                Button("Find", systemImage: "magnifyingglass") { desk.finding = true }.help("Find in this file")
            }
        }
        .labelStyle(.iconOnly).buttonStyle(InPill()).padding(.horizontal, 8).frame(height: 44).background(Ink.page.opacity(0.55), in: .capsule).glassEffect(.regular, in: .capsule)
    }
}
private struct PDFPages: NSViewRepresentable {
    var id: String, document: PDFDocument, desk: PDFDesk

    /// Find in the menu bar works here as it does in notes.
    final class Pages: PDFView {
        weak var desk: PDFDesk?
        override func performTextFinderAction(_ sender: Any?) { desk?.finding = true }
        // Files dropped on it belong to the page around it.
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); unregisterDraggedTypes() }
    }
    func makeCoordinator() -> Coordinator { Coordinator() }
    func makeNSView(context: Context) -> Pages {
        let v = Pages(); v.desk = desk; desk.view = v
        v.displayMode = .singlePageContinuous; v.displaysPageBreaks = true; v.pageBreakMargins = NSEdgeInsets(top: 4, left: 10, bottom: 8, right: 10); v.backgroundColor = .clear; v.autoScales = true
        v.document = document; context.coordinator.follow(v, id, desk)
        return v
    }
    func updateNSView(_ v: Pages, context: Context) {}
    static func dismantleNSView(_ v: Pages, coordinator: Coordinator) { coordinator.stop() }

    /// Keeps the page number, and remembers it so a file opens where you left it.
    @MainActor final class Coordinator {
        private static let key = "b.file.pages"
        private var token: NSObjectProtocol?
        func follow(_ v: Pages, _ id: String, _ desk: PDFDesk) {
            let last = (UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Int])?[id] ?? 0
            // It can only turn to a page once it has a size.
            DispatchQueue.main.async { [weak v] in
                if last > 0, let p = v?.document?.page(at: last) { v?.go(to: p) }
                self.token = NotificationCenter.default.addObserver(forName: .PDFViewPageChanged, object: v, queue: .main) { [weak v, weak desk] _ in
                    MainActor.assumeIsolated {
                        guard let v, let p = v.currentPage, let n = v.document?.index(for: p) else { return }
                        desk?.page = n + 1
                        var all = UserDefaults.standard.dictionary(forKey: Self.key) as? [String: Int] ?? [:]
                        if all.count > 300 { all = [:] }
                        all[id] = n; UserDefaults.standard.set(all, forKey: Self.key)
                    }
                }
                if last > 0 { desk.page = last + 1 }
            }
        }
        func stop() { if let token { NotificationCenter.default.removeObserver(token) } }
    }
}

// MARK: everything else

private struct PlainText: NSViewRepresentable {
    var text: String
    func makeNSView(context: Context) -> NSScrollView {
        let s = NSTextView.scrollableTextView(); s.drawsBackground = false; s.scrollerStyle = .overlay
        if let v = s.documentView as? NSTextView {
            v.isEditable = false; v.isRichText = false; v.drawsBackground = false; v.usesFindBar = true; v.textContainerInset = NSSize(width: 19, height: 18)
            let p = NSMutableParagraphStyle(); p.lineSpacing = 4
            v.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: [.font: NSFont.systemFont(ofSize: 14), .foregroundColor: NSColor(Ink.ink), .paragraphStyle: p]))
            v.unregisterDraggedTypes()
        }
        return s
    }
    func updateNSView(_ s: NSScrollView, context: Context) {}
}
private struct QuickLook: NSViewRepresentable {
    var url: URL
    func makeNSView(context: Context) -> NSView {
        guard let v = QLPreviewView(frame: .zero, style: .normal) else { return NSView() }
        v.autostarts = false; v.shouldCloseWithWindow = false; v.previewItem = url as NSURL
        return v
    }
    func updateNSView(_ v: NSView, context: Context) {}
    static func dismantleNSView(_ v: NSView, coordinator: ()) { (v as? QLPreviewView)?.close() }
}

/// A file on a page of its own.
struct FilePage: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    var file: FileSpot
    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            HStack(alignment: .title, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(file.title).font(.system(size: 34, weight: .bold)).tracking(-0.5).foregroundStyle(Ink.ink).lineLimit(1).truncationMode(.middle).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).alignmentGuide(.title) { $0[VerticalAlignment.center] }
                    Text([store.klass(file.classId)?.name ?? "", file.detail].filter { !$0.isEmpty }.joined(separator: ", ")).font(.title3).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                Spacer()
                RoundButton("Save a Copy", "square.and.arrow.down", help: "Save a copy") { FileCache.save(file) }
                RoundButton("Open in Another App", "arrow.up.forward.app", help: "Open in another app") { FileCache.openElsewhere(file) }
            }
            FileView(file: file).id(file).frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(Ink.page, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line).allowsHitTesting(false) }.clipShape(.rect(cornerRadius: 18))
        }
        .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 24)
        .onAppear { nav.heading = file.title }
    }
}
