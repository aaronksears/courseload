import SwiftUI

/// A test's study guide, to read: its parts on the left, the guide beside them.
struct GuidePage: View {
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var desk = ClaudeDesk.shared
    var examId: String
    @State private var guide: StudyGuide?
    @State private var study: ClassStudyData?
    @State private var job: Job?
    @State private var problem: String?
    @State private var asking = false
    @State private var sharing = false
    @State private var editing = false
    @State private var draft = ""
    @State private var leaving = false
    @State private var at = 0
    @State private var width: CGFloat = 1100
    private struct Job: Decodable { var status: String?, mode: String?, model: String?, error: String? }

    var body: some View {
        Group {
            if let g = guide { page(g) } else if let problem {
                ContentUnavailableView { Label("Couldn't open this guide", systemImage: "graduationcap").foregroundStyle(Ink.ink) } description: { Text(problem).foregroundStyle(Ink.quiet) } actions: { Button("Try Again") { Task { await load() } } }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .task(id: examId) { if desk.settings == nil { await desk.load() }; await load() }
        .task(id: guide?.status == "queued") {
            while let g = guide, g.status == "queued", !Task.isCancelled {
                try? await Task.sleep(for: .seconds(job?.mode == "standard" ? 10 : 30))
                if let r = try? await APIClient.shared?.ok("POST", "/study-guides/\(g.id)/check").decode(StudyGuide.self), !Task.isCancelled { guide = r; await loadJob(r.id) }
            }
        }
    }

    private func page(_ g: StudyGuide) -> some View {
        let has = !g.content_md.isEmpty, queued = g.status == "queued", parts = GuideText.parts(g.content_md)
        return VStack(alignment: .leading, spacing: 18) {
            HStack(alignment: .bottom, spacing: 10) {
                PageHead(title: "\(g.exam?.title ?? g.title) guide", line: line(g))
                Spacer()
                if editing {
                    Button("Cancel") { if draft == g.content_md { editing = false } else { leaving = true } }.controlSize(.large)
                    Button { save(g) } label: { MainLabel("Save") }.buttonStyle(.glassProminent).controlSize(.large).keyboardShortcut("s")
                } else if has {
                    RoundButton("Share", "square.and.arrow.up", help: g.share_count > 0 ? "Shared with \(TopicWords.plural(g.share_count, "link"))" : "Share with a link") { sharing = true }
                        .popover(isPresented: $sharing, arrowEdge: .bottom) { ShareLinks(guideId: g.id) { guide?.share_count = $0 }.modifier(PopUp(width: 400)) }
                    RoundButton("Edit", "pencil", help: "Edit this guide") { draft = g.content_md; editing = true }.disabled(queued)
                    RoundMenu(name: "Guide options") {
                        Button("Write Again…") { asking = true }.disabled(queued)
                        Button("Save as Markdown…") { export(g) }
                        Button("Print…") { GuidePrint.run(guideLinks(g.content_md, g.lectures, joined: ", "), title: "\(g.exam?.title ?? g.title) guide") }
                        Divider()
                        Button("Open in New Tab") { DesignSwitch.newWindow(.guide(examId), tab: true) }
                        Button("Go to the Class") { nav.go(class: g.class_id, .study) }
                    }
                }
            }
            if queued { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Claude is writing \(has ? "a new version" : "this guide"). \(job?.mode == "standard" ? "It should be ready in a minute or two." : "This usually takes a few minutes, and can take longer.") You can leave this page.").foregroundStyle(Ink.quiet) }.padding(.leading, 4) }
            if g.status == "failed", let e = job?.error, !e.isEmpty { Text("The last try didn't work: \(e)").foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true).padding(.leading, 4) }
            if editing {
                TextEditor(text: $draft).font(.system(size: 14, design: .monospaced)).lineSpacing(3).scrollContentBackground(.hidden).foregroundStyle(Ink.ink).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.page, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }.accessibilityLabel("Study guide")
            } else if has {
                ScrollViewReader { proxy in
                    HStack(alignment: .top, spacing: 14) {
                        if width > 820 { list(g, parts, proxy).frame(width: 220) }
                        reading(g, parts)
                    }
                }
            } else if !queued {
                ScrollView { GuideAsk(examId: examId, cancel: nil) { g in guide = g; Task { await loadJob(g.id) } }.padding(26).frame(maxWidth: 560).background(Ink.page, in: .rect(cornerRadius: 22)).overlay { RoundedRectangle(cornerRadius: 22).strokeBorder(Ink.line) }.frame(maxWidth: .infinity) }.scrollIndicators(.never).modifier(EdgeFade())
            } else { Spacer() }
        }
        .padding(.horizontal, 26).padding(.bottom, 26).padding(.top, 24)
        .confirmationDialog("Throw away your changes?", isPresented: $leaving) { Button("Throw Away", role: .destructive) { editing = false } }
    }

    /// The model that wrote the guide on screen, if the last job is the one that did.
    private var writer: String? { job?.status == "done" ? desk.settings?.models.first { $0.id == job?.model }?.name : nil }
    private func line(_ g: StudyGuide) -> String {
        let day = g.exam.map { $0.date ?? $0.due_date }, n = day.map { Day.between(Day.today, $0) }
        var s = [store.klass(g.class_id)?.name ?? "", n.map { DayCount.words($0).lowercased() } ?? ""].filter { !$0.isEmpty }.joined(separator: ", ") + "."
        if let b = g.built_at { s += " Written \(Day.format(String(b.prefix(10)), "MMMd"))" + (writer.map { " by \($0)" } ?? "") + (g.edited ? ", edited by you" : "") + "." }
        return s
    }

    private func list(_ g: StudyGuide, _ parts: [GuideText.Part], _ proxy: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(parts.filter { !$0.title.isEmpty }) { p in PartRow(title: p.title, on: p.id == at) { at = p.id; withAnimation(.snappy) { proxy.scrollTo(p.id, anchor: .top) } } }
                    Divider().padding(.vertical, 8)
                    Text("Made from").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.leading, 12)
                    ForEach(madeFrom(g), id: \.self) { Text($0).font(.callout).foregroundStyle(Ink.quiet).lineLimit(1).padding(.leading, 12).padding(.top, 2) }
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.scrollIndicators(.never).modifier(EdgeFade())
            Button("Write Again…") { asking = true }.disabled(g.status == "queued").padding(6)
                .popover(isPresented: $asking, arrowEdge: .trailing) { GuideAsk(examId: examId, cancel: { asking = false }) { g in asking = false; guide = g; Task { await loadJob(g.id) } }.modifier(PopUp(width: 450)) }
        }
        .padding(10).frame(maxHeight: .infinity, alignment: .top).background(Ink.sheet, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
    }
    private func madeFrom(_ g: StudyGuide) -> [String] {
        let notes = g.note_ids?.count ?? 0
        return (g.recording_ids.isEmpty ? [] : [TopicWords.plural(g.recording_ids.count, "lecture")]) + (notes > 0 ? [TopicWords.plural(notes, "note")] : []) + (study?.materials ?? []).filter { g.material_ids.contains($0.id) }.map(\.title)
    }

    private func reading(_ g: StudyGuide, _ parts: [GuideText.Part]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                ForEach(parts) { p in
                    VStack(alignment: .leading, spacing: 14) {
                        if !p.title.isEmpty { Text(p.title).font(.system(size: 24, weight: .bold)).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true).textSelection(.enabled).accessibilityAddTraits(.isHeader) }
                        SelectText(markdown: guideLinks(p.body, g.lectures, joined: ", "), name: p.title, seek: { _ in }, cite: { l, t in if let r = g.lectures[l]?.recording_id { nav.seek = t; nav.go(.lecture(r)) } }, picked: { _, _ in })
                    }
                    .padding(.top, p.id == 0 ? 30 : 12).id(p.id)
                    .onGeometryChange(for: CGFloat.self) { $0.frame(in: .named("guide")).minY } action: { y in tops[p.id] = y; let now = tops.filter { $0.value < 90 }.max { $0.key < $1.key }?.key ?? 0; if now != at { at = now } }
                }
            }
            .frame(maxWidth: 700, alignment: .leading).frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, width > 820 ? 44 : 28).padding(.bottom, 30)
        }
        .coordinateSpace(.named("guide")).modifier(EdgeFade())
        .background(Ink.page, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }
    }
    /// Where each part's top is, for lighting up the one you're reading.
    @State private var tops: [Int: CGFloat] = [:]

    private func load() async {
        guard let api = APIClient.shared else { return }
        do {
            let g = try await api.get("/exams/\(examId)/guide", as: StudyGuide.self)
            guide = g; problem = nil; nav.heading = "\(g.exam?.title ?? g.title) guide"
            await loadJob(g.id)
            study = try? await api.get("/classes/\(g.class_id)/study", as: ClassStudyData.self)
        } catch APIError.http(404, _) { problem = "Its test was deleted." } catch { problem = error.localizedDescription }
    }
    private func loadJob(_ id: String) async { job = (try? await APIClient.shared?.get("/study-guides/\(id)/jobs", as: [Job].self))?.first ?? job }
    private func save(_ g: StudyGuide) {
        Task { do { guide = try await APIClient.shared?.ok("PATCH", "/study-guides/\(g.id)", json: ["content_md": draft]).decode(StudyGuide.self); editing = false } catch { store.say(error.localizedDescription, error: true) } }
    }
    private func export(_ g: StudyGuide) {
        let s = NSSavePanel(); s.nameFieldStringValue = "\(g.exam?.title ?? g.title) guide.md".replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
        guard s.runModal() == .OK, let u = s.url else { return }
        Task { do { if let r = try await APIClient.shared?.ok("GET", "/study-guides/\(g.id)/download") { try r.data.write(to: u); store.say("Saved \(u.lastPathComponent).") } } catch { store.say(error.localizedDescription, error: true) } }
    }
}

private struct PartRow: View {
    var title: String, on: Bool, act: () -> Void
    @State private var hover = false
    var body: some View {
        Button(action: act) { Text(title).fontWeight(on ? .semibold : .regular).foregroundStyle(Ink.ink).lineLimit(2).multilineTextAlignment(.leading).padding(.horizontal, 12).padding(.vertical, 6).frame(maxWidth: .infinity, alignment: .leading).background(on ? Ink.accent.opacity(0.16) : hover ? Ink.ink.opacity(0.06) : .clear, in: .rect(cornerRadius: 10)).contentShape(.rect) }
            .buttonStyle(.plain).onHover { hover = $0 }.accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Prints a guide in black on white, whatever the window looks like.
@MainActor
enum GuidePrint {
    static func view(_ md: String, title: String, width: CGFloat) -> NSTextView {
        let v = PassageView.make { PassageView(frame: NSRect(x: 0, y: 0, width: width, height: 100), textContainer: $0) }
        v.appearance = NSAppearance(named: .aqua); v.linkTextAttributes = [.foregroundColor: NSColor.darkGray]
        let light = NSAppearance(named: .aqua)!
        light.performAsCurrentDrawingAppearance { v.textStorage?.setAttributedString(PassageText.make("# \(title)\n\n" + md)) }
        if let b = v.textContainer, let l = v.layoutManager { b.size = NSSize(width: width, height: .greatestFiniteMagnitude); l.ensureLayout(for: b); v.setFrameSize(NSSize(width: width, height: ceil(l.usedRect(for: b).height))) }
        return v
    }
    static func run(_ md: String, title: String) {
        let info = NSPrintInfo.shared.copy() as! NSPrintInfo
        info.topMargin = 54; info.bottomMargin = 54; info.leftMargin = 60; info.rightMargin = 60; info.isVerticallyCentered = false
        let op = NSPrintOperation(view: view(md, title: title, width: info.paperSize.width - 120), printInfo: info); op.jobTitle = title
        if let w = NSApp.keyWindow { op.runModal(for: w, delegate: nil, didRun: nil, contextInfo: nil) } else { op.run() }
    }
}

/// Links anyone can read a guide with, and how often each was opened.
private struct ShareLinks: View {
    @ObservedObject private var store = Store.shared
    var guideId: String, count: (Int) -> Void
    @State private var links: [GuideShareLink]?
    @State private var label = ""
    @State private var days = ""
    @State private var copied: String?
    @State private var problem: String?
    @State private var busy = false
    @State private var off: GuideShareLink?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Share this guide").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            Text("Anyone with a link can read this guide without an account. They can't see anything else of yours.").foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
            VStack(spacing: 9) {
                FormLine(name: "For") { FormField(hint: "Who it's for, if you like", text: $label, submit: make) }
                FormLine(name: "Works") { FormMenu(name: "How long it works", items: [("", "Until I turn it off", "infinity"), ("7", "For a week", "calendar"), ("30", "For 30 days", "calendar")], choice: days, wide: true) { days = $0 } }
            }
            if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            if local { Text("Your server's address only works on your own network, so these links do too.").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
            HStack { Spacer(); Button(action: make) { MainLabel("Make a Link") }.buttonStyle(.glassProminent).controlSize(.large).disabled(busy) }
            if let links, !links.isEmpty {
                Divider()
                ScrollView {
                    VStack(spacing: 10) {
                        ForEach(links) { l in
                            HStack(spacing: 8) {
                                VStack(alignment: .leading, spacing: 1) {
                                    Text(l.label.isEmpty ? "Link" : l.label).fontWeight(.semibold).foregroundStyle(Ink.ink).lineLimit(1)
                                    Text(about(l)).font(.callout).foregroundStyle(l.expired ? Ink.late : Ink.quiet).fixedSize(horizontal: false, vertical: true)
                                }
                                Spacer(minLength: 4)
                                if !l.expired { Button(copied == l.id ? "Copied" : "Copy") { copy(l) } }
                                Button("Turn Off", systemImage: "trash") { off = l }.labelStyle(.iconOnly).help("Turn off this link")
                            }
                        }
                    }
                }.scrollIndicators(.never).modifier(EdgeFade(depth: 18)).frame(maxHeight: 220).fixedSize(horizontal: false, vertical: true)
            }
        }
        .task { await load() }
        .confirmationDialog("Turn off this link?", isPresented: Binding(get: { off != nil }, set: { if !$0 { off = nil } }), presenting: off) { l in
            Button("Turn Off", role: .destructive) { Task { do { try await APIClient.shared?.ok("DELETE", "/shares/\(l.id)"); await load() } catch { problem = error.localizedDescription } } }
        } message: { _ in Text("Anyone who has it won't be able to open the guide anymore.") }
    }
    private var local: Bool { guard links?.first?.url == nil, let h = APIClient.shared?.base.host else { return false }; return h == "localhost" || h.hasSuffix(".local") || h.firstMatch(of: /^(127\.|10\.|192\.168\.|172\.(1[6-9]|2\d|3[01])\.)/) != nil }
    private func about(_ l: GuideShareLink) -> String {
        "Made \(Day.format(String(l.created_at.prefix(10)), "MMMd")), " + (l.views == 0 ? "not opened yet" : l.views == 1 ? "opened once" : "opened \(l.views) times") + (l.expires_at.map { l.expired ? ", expired" : ", works until \(Day.format(String($0.prefix(10)), "MMMd"))" } ?? "")
    }
    private func address(_ l: GuideShareLink) -> String { l.url ?? (APIClient.shared?.base.absoluteString.trimmingCharacters(in: ["/"]) ?? "") + l.path }
    private func copy(_ l: GuideShareLink) { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(address(l), forType: .string); copied = l.id }
    private func load() async { links = (try? await APIClient.shared?.get("/study-guides/\(guideId)/shares", as: [GuideShareLink].self)) ?? links; count(links?.count ?? 0) }
    private func make() {
        guard !busy else { return }; busy = true; problem = nil
        Task {
            defer { busy = false }
            do { let l = try await APIClient.shared?.ok("POST", "/study-guides/\(guideId)/shares", json: ["label": label, "expires_in_days": Int(days) as Any? ?? NSNull()]).decode(GuideShareLink.self); label = ""; await load(); if let l { copy(l) } } catch { problem = error.localizedDescription }
        }
    }
}
