import SwiftUI

/// Getting a study guide ready, across the whole page: what goes into it, then who writes it and what that costs.
struct GuideAsk: View {
    @ObservedObject private var desk = ClaudeDesk.shared
    var examId: String, cancel: (() -> Void)?, sent: (StudyGuide) -> Void
    @State private var guide: StudyGuide?
    @State private var study: ClassStudyData?
    @State private var lectures: [String] = []
    @State private var files: [String] = []
    @State private var notes: [String] = []
    @State private var notesPicked = false
    @State private var source = "summaries"
    @State private var words = ""
    @State private var earlier = false
    @State private var olderNotes = false
    @State private var choice: ClaudeChoice?
    @State private var problem: String?
    @State private var busy = false
    @State private var saving: Task<Void, Never>?

    var body: some View {
        Group {
            if let guide, let study {
                GeometryReader { g in
                    if g.size.width > 760 {
                        HStack(alignment: .top, spacing: 14) {
                            ScrollView { sources(guide, study, across: g.size.width > 1010) }.scrollIndicators(.never).modifier(EdgeFade())
                            writing(guide, fills: true).frame(width: 350)
                        }
                    } else {
                        ScrollView { VStack(spacing: 14) { sources(guide, study, across: false); writing(guide, fills: false) } }.scrollIndicators(.never).modifier(EdgeFade())
                    }
                }
            } else if let problem {
                VStack(spacing: 14) { Text(problem).foregroundStyle(Ink.late); Button("Try Again") { Task { await load() } } }.frame(maxWidth: .infinity, maxHeight: .infinity)
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task { await load() }
        .onChange(of: desk.usual, initial: true) { if choice == nil { choice = $1 } }
        .onChange(of: [lectures, files, notes, [source, words]]) { was, _ in if !was[3][1].isEmpty { keep() } }
    }

    // MARK: what goes in

    private func sources(_ g: StudyGuide, _ s: ClassStudyData, across: Bool) -> some View {
        // Ones already in the guide always show, wherever they're from.
        let near = { (l: ClassStudyData.Lecture) in g.recording_ids.contains(l.id) || GuideText.covers(l.date, g.default_start, g.default_end) }, inside = s.lectures.filter(near), outside = s.lectures.filter { !near($0) }
        let mine = (s.notes ?? []).filter { (g.note_ids ?? []).contains($0.id) || GuideText.covers($0.date, g.default_start, g.default_end) }, older = (s.notes ?? []).filter { n in !mine.contains { $0.id == n.id } }
        let days = Set(s.lectures.map(\.date)), loose = s.materials.filter { m in m.lecture_date == nil || !days.contains(m.lecture_date!) }
        let sides = across ? AnyLayout(HStackLayout(alignment: .top, spacing: 14)) : AnyLayout(VStackLayout(spacing: 14))
        return sides {
            part("Lectures", s.lectures.filter { GuideText.covers($0.date, g.default_start, g.default_end) }.map(\.id), s.lectures.map(\.id)) { ids in
                for l in s.lectures where lectures.contains(l.id) != ids.contains(l.id) { files = GuideText.files(files, lecture: l.date, on: ids.contains(l.id), all: kept(s)) }
                lectures = ids
            } rows: {
                if inside.isEmpty { none(s.lectures.isEmpty ? "No lectures with a transcript or summary yet." : "No lectures since the last test.") }
                ForEach(inside) { lecture($0, s) }
                if !outside.isEmpty { more("lecture", outside.count, $earlier); if earlier { ForEach(outside) { lecture($0, s) } } }
            }
            if !mine.isEmpty || !older.isEmpty || !loose.isEmpty {
                VStack(spacing: 14) {
                    if !mine.isEmpty || !older.isEmpty {
                        part("Your notes", mine.map(\.id), (s.notes ?? []).map(\.id)) { notes = $0; notesPicked = true } rows: {
                            if mine.isEmpty { none("No notes since the last test.") }
                            ForEach(mine) { note($0) }
                            if !older.isEmpty { more("note", older.count, $olderNotes); if olderNotes { ForEach(older) { note($0) } } }
                        }
                    }
                    if !loose.isEmpty { Panel(title: "Class files") { VStack(spacing: 6) { ForEach(loose) { file($0) } } } }
                }
            }
        }
    }
    private func part<R: View>(_ t: String, _ since: [String], _ all: [String], _ set: @escaping ([String]) -> Void, @ViewBuilder rows: @escaping () -> R) -> some View {
        Panel(title: t) { VStack(alignment: .leading, spacing: 6) { rows() } }
            .overlay(alignment: .topTrailing) {
                Menu("Choose") { Button("Since the Last Test") { set(since) }; Button("All") { set(all) }; Button("None") { set([]) } }
                    .menuStyle(.button).buttonStyle(ClearGlass(height: 28)).menuIndicator(.hidden).fixedSize().padding(.top, 10).padding(.trailing, 14).accessibilityLabel("Choose \(t.lowercased())")
            }
    }
    private func none(_ t: String) -> some View { Text(t).foregroundStyle(Ink.quiet).padding(.horizontal, 4).padding(.vertical, 6) }
    private func more(_ what: String, _ n: Int, _ open: Binding<Bool>) -> some View {
        Button(open.wrappedValue ? "Hide Earlier Ones" : "Show \(TopicWords.plural(n, "Earlier " + what.capitalized))") { withAnimation(.snappy(duration: 0.25)) { open.wrappedValue.toggle() } }.padding(.vertical, 6)
    }
    private func kept(_ s: ClassStudyData) -> [(id: String, date: String?, usable: Bool)] { s.materials.map { ($0.id, $0.lecture_date, $0.usable) } }

    private func lecture(_ l: ClassStudyData.Lecture, _ s: ClassStudyData) -> some View {
        let on = lectures.contains(l.id), (n, summary) = l.words(source)
        return VStack(alignment: .leading, spacing: 6) {
            check(l.title, Day.format(l.date, "MMMd"), "\(summary ? "Summary" : "Transcript"), \(n.formatted()) words", on) {
                lectures = on ? lectures.filter { $0 != l.id } : lectures + [l.id]
                files = GuideText.files(files, lecture: l.date, on: !on, all: kept(s))
            }
            // Its own files, once it's picked.
            if on { ForEach(s.materials.filter { $0.lecture_date == l.date }) { file($0).padding(.leading, 28) } }
        }
    }
    private func note(_ n: ClassStudyData.Note) -> some View {
        let on = notes.contains(n.id)
        return check(n.kind == "lecture" ? "Your notes from \(n.name)" : n.name, Day.format(n.date, "MMMd"), "\(n.words.formatted()) words", on) { notes = on ? notes.filter { $0 != n.id } : notes + [n.id]; notesPicked = true }
    }
    private func file(_ m: ClassStudyData.Material) -> some View {
        let on = files.contains(m.id)
        return check(m.title, "", m.usable ? "\(m.kind_label), \(m.words.formatted()) words" : m.note.isEmpty ? "Can't be read" : m.note, on && m.usable) { files = on ? files.filter { $0 != m.id } : files + [m.id] }.disabled(!m.usable)
    }
    private func check(_ title: String, _ day: String, _ detail: String, _ on: Bool, _ act: @escaping () -> Void) -> some View { PickRow(title: title, detail: [day, detail].filter { !$0.isEmpty }.joined(separator: ", "), on: on, act: act) }

    // MARK: how it's written

    private func writing(_ g: StudyGuide, fills: Bool) -> some View {
        let again = !g.content_md.isEmpty, empty = lectures.isEmpty && notes.isEmpty, cost = empty ? nil : price(choice)
        return Panel(title: again ? "Write it again" : "Write it") {
            VStack(alignment: .leading, spacing: 14) {
                if again { Text(g.edited ? "This replaces the guide you have, including your own edits." : "This replaces the guide you have.").foregroundStyle(g.edited ? Ink.late : Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                ClaudeNotice()
                form
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Instructions").foregroundStyle(Ink.quiet); Spacer()
                        if words != g.default_instructions { Button("Use the Usual Ones") { words = g.default_instructions } }
                    }.frame(minHeight: 30)
                    WordsBox(text: $words, name: "Instructions")
                    .frame(minHeight: 90, maxHeight: fills ? .infinity : 200).background(Ink.row, in: .rect(cornerRadius: 12))
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let cost { Text("About \(cost)").font(.system(size: 24, weight: .bold)).foregroundStyle(Ink.ink).contentTransition(.numericText()) }
                    Text(empty ? "Pick a lecture or a note to write from." : going).font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true)
                }
                if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
                HStack(spacing: 10) {
                    if let cancel { Button("Cancel", action: cancel).keyboardShortcut(.cancelAction) }
                    Button { write() } label: { MainLabel(busy ? "Sending" : "Write the Guide").frame(maxWidth: .infinity) }.buttonStyle(.glassProminent).disabled(busy || choice == nil || desk.settings?.has_key != true || empty)
                }.controlSize(.large)
                Text("Nothing is sent to Claude until you press Write.").font(.callout).foregroundStyle(Ink.quiet)
            }.padding(.horizontal, 4).padding(.bottom, 4)
        }
        .animation(.snappy(duration: 0.2), value: cost)
    }
    /// "Uses 6 lectures, 4 notes and 2 files."
    private var going: String {
        let f = (study?.materials ?? []).filter { $0.usable && files.contains($0.id) }.count
        let l = [(lectures.count, "lecture"), (notes.count, "note"), (f, "file")].filter { $0.0 > 0 }.map { TopicWords.plural($0.0, $0.1) }
        return "Uses " + (l.count < 2 ? l.first ?? "" : l.dropLast().joined(separator: ", ") + " and " + l.last!) + "."
    }
    private var form: some View {
        let s = desk.settings, model = s?.models.first { $0.id == choice?.model }
        return VStack(spacing: 9) {
            FormLine(name: "Lectures") { Segments(items: [("summaries", "Summaries"), ("transcripts", "Transcripts")], choice: source, name: "Use") { source = $0 } }
            FormLine(name: "Model") {
                GlassMenu(label: model?.name ?? "Choose", size: 13, weight: .medium,
                          items: (s?.models ?? []).map { m in .init(id: m.id, title: m.name + (price(.init(model: m.id, mode: choice?.mode ?? "standard")).map { ", about \($0)" } ?? ""), symbol: "sparkle", on: m.id == choice?.model) }, wide: true) { choice?.model = $0 }
            }
            FormLine(name: "Speed") {
                GlassMenu(label: s?.modes.first { $0.id == choice?.mode }?.name ?? "Choose", size: 13, weight: .medium,
                          items: (s?.modes ?? []).map { m in .init(id: m.id, title: m.name + (price(choice.map { .init(model: $0.model, mode: m.id) }).map { ", about \($0)" } ?? ""), symbol: m.id == "standard" ? "hare" : "tortoise", on: m.id == choice?.mode) }, wide: true) { choice?.mode = $0 }
            }
        }
    }

    private func price(_ c: ClaudeChoice?) -> String? {
        guard let s = study else { return nil }
        let l = s.lectures.filter { lectures.contains($0.id) }, m = s.materials.filter { $0.usable && files.contains($0.id) }, n = (s.notes ?? []).filter { notes.contains($0.id) }
        guard let base = desk.settings?.guide_estimate else {
            let w = l.reduce(0) { $0 + $1.words(source).0 } + m.reduce(0) { $0 + $1.words } + n.reduce(0) { $0 + $1.words }
            return desk.price(c, Int(Double(w) * 2.2) + 1500, 12000)
        }
        let chars = l.reduce(0) { $0 + (($1.words(source).1 ? $1.summary_chars : $1.transcript_chars) ?? 0) } + m.reduce(0) { $0 + ($1.chars ?? 0) } + n.reduce(0) { $0 + $1.chars }
        return desk.price(c, base.input_tokens + Int(Double(chars) / base.chars_per_token), base.output_tokens)
    }

    private func load() async {
        if desk.settings == nil { await desk.load() }
        guard let api = APIClient.shared else { return }
        do {
            let g = try await api.get("/exams/\(examId)/guide", as: StudyGuide.self), s = try await api.get("/classes/\(g.class_id)/study", as: ClassStudyData.self)
            lectures = g.recording_ids; files = g.material_ids; notes = g.note_ids ?? []; source = g.source
            // A guide nobody has touched yet starts with its lectures' files too.
            if g.status == "none", g.material_ids.isEmpty { for l in s.lectures where lectures.contains(l.id) { files = GuideText.files(files, lecture: l.date, on: true, all: kept(s)) } }
            words = g.instructions.isEmpty ? g.default_instructions : g.instructions
            // With nothing since the last test, the earlier ones are what you'd pick from.
            if guide == nil { earlier = !s.lectures.contains { g.recording_ids.contains($0.id) || GuideText.covers($0.date, g.default_start, g.default_end) } }
            study = s; guide = g; problem = nil
        } catch { problem = error.localizedDescription }
    }
    private var picks: [String: Any] {
        var p: [String: Any] = ["recording_ids": lectures, "material_ids": files, "source": source, "instructions": words]
        // Only once you've changed them: until then, new notes join in by themselves.
        if notesPicked { p["note_ids"] = notes }
        return p
    }
    private func keep() {
        guard let id = guide?.id else { return }
        saving?.cancel(); let p = picks
        saving = Task { try? await Task.sleep(for: .milliseconds(700)); guard !Task.isCancelled else { return }; _ = try? await APIClient.shared?.ok("PATCH", "/study-guides/\(id)", json: p) }
    }
    private func write() {
        guard let g = guide, let c = choice, let api = APIClient.shared, !busy else { return }
        busy = true; problem = nil; saving?.cancel()
        Task {
            defer { busy = false }
            do {
                var p = picks
                // Exactly the notes shown and priced here, and no others.
                if study?.notes != nil { p["note_ids"] = notes }
                try await api.ok("PATCH", "/study-guides/\(g.id)", json: p)
                sent(try await api.ok("POST", "/study-guides/\(g.id)/build", json: ["model": c.model, "mode": c.mode]).decode(StudyGuide.self))
            } catch { problem = error.localizedDescription }
        }
    }
}

/// Something that can go in the guide. The whole row turns it on and off.
private struct PickRow: View {
    @Environment(\.isEnabled) private var enabled
    var title: String, detail: String, on: Bool, act: () -> Void
    var body: some View {
        Button(action: act) {
            HStack(spacing: 12) {
                Image(systemName: on ? "checkmark.square.fill" : "square").font(.system(size: 16)).foregroundStyle(on ? Ink.accent : Ink.quiet).frame(width: 18)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.body.weight(.semibold)).foregroundStyle(enabled ? Ink.ink : Ink.quiet).lineLimit(1).truncationMode(.middle)
                    Text(detail).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1)
                }
                Spacer(minLength: 0)
            }
            .padding(.horizontal, 12).padding(.vertical, 8).background(Ink.row.opacity(on ? 1 : 0.5), in: .rect(cornerRadius: 11)).contentShape(.rect)
        }
        .buttonStyle(.plain).modifier(Outline()).accessibilityAddTraits(on ? .isSelected : []).accessibilityLabel(title).accessibilityValue(detail)
    }
}

/// Plain text to edit, that scrolls after the cursor and fades where there's more.
private struct WordsBox: View {
    @Binding var text: String
    var name: String
    @State private var ends = CGSize.zero
    var body: some View { Editor(text: $text, ends: $ends, name: name).mask { FadeMask(ends: ends) } }

    private struct Editor: NSViewRepresentable {
        @Binding var text: String
        @Binding var ends: CGSize
        var name: String
        func makeCoordinator() -> Keeper { Keeper(self) }
        func makeNSView(context: Context) -> NSScrollView {
            let s = NSTextView.scrollableTextView(), t = s.documentView as! NSTextView, look = NSMutableParagraphStyle()
            look.lineSpacing = 3
            s.drawsBackground = false; s.hasVerticalScroller = false; t.drawsBackground = false
            t.isRichText = false; t.allowsUndo = true; t.isAutomaticQuoteSubstitutionEnabled = false; t.isAutomaticDashSubstitutionEnabled = false
            t.font = .systemFont(ofSize: 13); t.textColor = NSColor(Ink.ink); t.insertionPointColor = NSColor(Ink.accent)
            t.defaultParagraphStyle = look; t.typingAttributes = [.font: NSFont.systemFont(ofSize: 13), .foregroundColor: NSColor(Ink.ink), .paragraphStyle: look]
            t.textContainerInset = NSSize(width: 8, height: 12); t.setAccessibilityLabel(name); t.delegate = context.coordinator
            s.contentView.postsBoundsChangedNotifications = true; t.postsFrameChangedNotifications = true
            for (n, o) in [(NSView.boundsDidChangeNotification, s.contentView as NSView), (NSView.frameDidChangeNotification, t)] { NotificationCenter.default.addObserver(context.coordinator, selector: #selector(Keeper.moved), name: n, object: o) }
            context.coordinator.scroll = s
            return s
        }
        func updateNSView(_ s: NSScrollView, context: Context) {
            context.coordinator.mine = self
            guard let t = s.documentView as? NSTextView, t.string != text else { return }
            t.textStorage?.setAttributedString(NSAttributedString(string: text, attributes: t.typingAttributes))
        }
        @MainActor final class Keeper: NSObject, NSTextViewDelegate {
            var mine: Editor
            weak var scroll: NSScrollView?
            init(_ e: Editor) { mine = e }
            func textDidChange(_ n: Notification) { if let t = n.object as? NSTextView { mine.text = t.string } }
            @objc func moved() {
                // After the current layout pass: changing what's on screen during one is not allowed.
                DispatchQueue.main.async { [weak self] in
                    guard let self, let s = scroll, let d = s.documentView else { return }
                    let r = s.contentView.bounds, new = CGSize(width: min(24, max(0, r.minY)), height: min(24, max(0, d.frame.height - r.maxY)))
                    if new != mine.ends { mine.ends = new }
                }
            }
        }
    }
}
