import PDFKit
import SwiftUI

/// A handwritten page in the list of notes.
struct HandLine: View {
    @Environment(Navigator.self) private var nav
    var page: HandPage, choose: () -> Void
    var body: some View {
        let on = nav.note == page.id, faint = on ? Ink.onAccent : Ink.quiet, n = Day.between(page.date, Day.today)
        Button(action: choose) {
            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(page.name).fontWeight(.semibold).foregroundStyle(on ? Ink.onAccent : Ink.ink).lineLimit(1); Spacer()
                    Text(n == 0 ? "Today" : (1...6).contains(n) ? Day.format(page.date, "EEE") : Day.format(page.date, "MMMd")).font(.callout).foregroundStyle(faint)
                }
                HStack(spacing: 5) { Image(systemName: "pencil.and.scribble").accessibilityHidden(true); Text(page.text.split(separator: "\n").first.map(String.init) ?? "Handwritten").lineLimit(1) }.font(.callout).foregroundStyle(faint)
            }
            .padding(.horizontal, 12).padding(.vertical, 10).background(on ? Ink.accent : .clear, in: .rect(cornerRadius: 11)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline()).accessibilityAddTraits(on ? .isSelected : []).accessibilityHint("Handwritten")
        .contextMenu { Button("Open in New Window") { DesignSwitch.newWindow(.note(page.id)) } }
    }
}

/// A page written on the iPad, to read.
struct HandPane: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var hand = HandStore.shared
    @ObservedObject private var store = Store.shared
    var id: String
    @State private var title = ""
    @State private var deleting = false
    @FocusState private var naming: Bool

    var body: some View {
        if let p = hand.pages[id] {
            VStack(spacing: 0) {
                head(p)
                HandSheet(page: p)
            }
            .background(Ink.page).clipShape(.rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
            .onChange(of: p.name, initial: true) { if !naming { title = p.title }; nav.heading = $1 }
            .onChange(of: naming) { if !$1 { rename(p) } }
            .confirmationDialog("Delete \(p.name)?", isPresented: $deleting) {
                Button("Delete", role: .destructive) { attempt { try await hand.delete(id); if nav.small { DesignSwitch.windows.first { $0.nav === nav }?.window.close() } else { nav.note = p.kind == "lecture" ? p.class_id.flatMap { NoteStore.shared.lecture($0, p.date)?.id } : nil } } }
            } message: { Text("You can get it back for 30 days.") }
        }
    }

    private func head(_ p: HandPage) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                if p.kind == "lecture" { Text(p.name).font(.system(size: 32, weight: .bold)).foregroundStyle(Ink.ink).lineLimit(1).accessibilityAddTraits(.isHeader); Spacer(minLength: 0) } else {
                    TextField("Name", text: $title, prompt: Text("")).modifier(Hint(text: "Untitled", empty: title.isEmpty)).textFieldStyle(.plain).font(.system(size: 32, weight: .bold)).foregroundStyle(Ink.ink).focused($naming).onSubmit { naming = false }
                }
                Menu {
                    Button("Open in New Window") { DesignSwitch.newWindow(.note(id)) }
                    if p.kind == "page" { Picker("Kept In", selection: Binding(get: { p.class_id ?? "" }, set: { c in attempt { try await hand.move(id, classId: c.isEmpty ? nil : c, term: store.klass(c)?.term ?? p.term) } })) { Text("General").tag(""); ForEach(store.visibleClasses) { Text($0.name).tag($0.id) } } }
                    Divider(); Button("Delete…", role: .destructive) { deleting = true }
                } label: { Image(systemName: "ellipsis") }.menuStyle(.button).buttonStyle(RoundGlass()).menuIndicator(.hidden).accessibilityLabel("Note options")
            }
            Text([store.klass(p.class_id)?.name ?? "General", Day.format(p.date, "EEEEMMMMd")].joined(separator: ", ") + ".").foregroundStyle(Ink.quiet).lineLimit(1)
        }
        .padding(.leading, 44).padding(.trailing, 22).padding(.top, 24).padding(.bottom, 10)
    }
    private func rename(_ p: HandPage) {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        if t.isEmpty { title = p.title } else if t != p.title { attempt { try await hand.rename(id, t) } }
    }
    private func attempt(_ work: @escaping @MainActor () async throws -> Void) { Task { do { try await work() } catch { store.say(error.localizedDescription, error: true) } } }
}

/// The writing, without a heading. New writing on the iPad shows up while it's open.
struct HandSheet: View {
    @ObservedObject private var hand = HandStore.shared
    var page: HandPage
    @State private var pdf: PDFDocument?
    @State private var problem: String?
    var body: some View {
        PageReader(document: pdf).overlay { if let problem, pdf == nil { Text(problem).foregroundStyle(Ink.quiet).padding(20) } }
            .task(id: "\(page.id) \(page.ink_rev)") {
                do { let d = try await hand.pdf(page.id); guard !Task.isCancelled else { return }; pdf = PDFDocument(data: d); problem = pdf == nil ? "This page couldn't be opened." : nil } catch { if !Task.isCancelled { problem = error.localizedDescription } }
            }
            .task(id: page.id) { while !Task.isCancelled { try? await Task.sleep(for: .seconds(10)); await hand.refresh() } }
            .onChange(of: page.id) { pdf = nil; problem = nil }
    }
}

/// A lecture's handwriting, on one of its sides.
struct HandSide: View {
    var classId: String?
    var date: String
    @ObservedObject private var hand = HandStore.shared
    var body: some View {
        Group {
            if let c = classId {
                if let p = hand.lecture(c, date), !p.blank { HandSheet(page: p) }
                else { Text(hand.loaded ? "No handwriting yet." : "Loading.").foregroundStyle(Ink.quiet).padding(.horizontal, 24) }
            } else { Text("To add notes, choose a class in Edit Details.").foregroundStyle(Ink.quiet).padding(.horizontal, 24) }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .task { while !Task.isCancelled { await hand.refresh(); try? await Task.sleep(for: .seconds(10)) } }
    }
}

/// The page itself, as wide as there's room for. Pinch to zoom.
private struct PageReader: NSViewRepresentable {
    var document: PDFDocument?
    func makeNSView(context: Context) -> PDFView {
        let v = PDFView()
        v.displayMode = .singlePageContinuous; v.displaysPageBreaks = false; v.autoScales = true; v.backgroundColor = .clear; v.pageShadowsEnabled = false
        v.setAccessibilityLabel("Handwriting")
        return v
    }
    func updateNSView(_ v: PDFView, context: Context) {
        guard v.document !== document else { return }
        let was = v.document != nil ? v.currentDestination : nil, page = v.document.flatMap { d in was?.page.map { d.index(for: $0) } }, scale = v.scaleFactor, auto = v.autoScales
        v.document = document
        guard document != nil else { return }
        // The same place after new writing arrives; the top the first time.
        if let was, let page, let same = document?.page(at: page) { if !auto { v.scaleFactor = scale }; v.go(to: PDFDestination(page: same, at: was.point)) } else {
            v.autoScales = true
            DispatchQueue.main.async { if let first = v.document?.page(at: 0) { v.go(to: PDFDestination(page: first, at: NSPoint(x: 0, y: first.bounds(for: .mediaBox).height))) } }
        }
    }
}
