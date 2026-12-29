import SwiftUI

/// What goes into a study guide, which model writes it, and the price, before anything is sent.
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
    @State private var showWords = false
    @State private var others = false
    @State private var choice: ClaudeChoice?
    @State private var problem: String?
    @State private var busy = false
    @State private var tall: CGFloat = 200
    @State private var saving: Task<Void, Never>?

    var body: some View {
        let again = !(guide?.content_md ?? "").isEmpty
        VStack(alignment: .leading, spacing: 14) {
            Text(guide.map { "\(again ? "Write it again" : "Guide") for \($0.exam?.title ?? $0.title)" } ?? "Study guide").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
            if again { Text(guide?.edited == true ? "This replaces the guide you have, including your own edits." : "This replaces the guide you have.").foregroundStyle(guide?.edited == true ? Ink.late : Ink.quiet) }
            ClaudeNotice()
            if let guide, let study {
                ScrollView { sources(guide, study).padding(.horizontal, 2).onGeometryChange(for: CGFloat.self) { $0.size.height } action: { tall = $0 } }
                    .scrollIndicators(.never).modifier(EdgeFade(depth: 22)).frame(height: min(tall, 300)).padding(.horizontal, -2)
                form
                VStack(alignment: .leading, spacing: 8) {
                    Button { withAnimation(.snappy(duration: 0.2)) { showWords.toggle() } } label: { HStack(spacing: 6) { Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).rotationEffect(.degrees(showWords ? 90 : 0)); Text("Change the instructions") }.foregroundStyle(Ink.accent).contentShape(.rect) }.buttonStyle(.plain)
                    if showWords {
                        TextEditor(text: $words).font(.system(size: 13)).scrollContentBackground(.hidden).foregroundStyle(Ink.ink).frame(height: 120).padding(8).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 10)).accessibilityLabel("Instructions")
                        if words != guide.default_instructions { Button("Use the Usual Instructions") { words = guide.default_instructions } }
                    }
                }
                Text("Nothing is sent until you press Write.").font(.callout).foregroundStyle(Ink.quiet)
            } else if problem == nil { ProgressView().controlSize(.small).frame(maxWidth: .infinity).padding(30) }
            if let problem { Text(problem).foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            HStack {
                Spacer()
                if let cancel { Button("Cancel", action: cancel).keyboardShortcut(.cancelAction) }
                Button { write() } label: { MainLabel(busy ? "Sending" : "Write\(price(choice).map { ", about \($0)" } ?? "")") }.buttonStyle(.glassProminent).disabled(busy || choice == nil || desk.settings?.has_key != true || (lectures.isEmpty && notes.isEmpty) || study == nil)
            }.controlSize(.large)
        }
        .task { await load() }
        .onChange(of: desk.usual, initial: true) { if choice == nil { choice = $1 } }
        .onChange(of: [lectures, files, notes, [source, words]]) { was, _ in if !was[3][1].isEmpty { keep() } }
    }

    @ViewBuilder private func sources(_ g: StudyGuide, _ s: ClassStudyData) -> some View {
        // Ones already in the guide always show, wherever they're from.
        let near = { (l: ClassStudyData.Lecture) in g.recording_ids.contains(l.id) || GuideText.covers(l.date, g.default_start, g.default_end) }, inside = s.lectures.filter(near), outside = s.lectures.filter { !near($0) }
        let mine = (s.notes ?? []).filter { (g.note_ids ?? []).contains($0.id) || GuideText.covers($0.date, g.default_start, g.default_end) }, older = (s.notes ?? []).filter { n in !mine.contains { $0.id == n.id } }
        let days = Set(s.lectures.map(\.date)), loose = s.materials.filter { m in m.lecture_date == nil || !days.contains(m.lecture_date!) }
        VStack(alignment: .leading, spacing: 9) {
            head("Use these", s.lectures.filter { GuideText.covers($0.date, g.default_start, g.default_end) }.map(\.id), s.lectures.map(\.id)) { ids in
                for l in s.lectures where lectures.contains(l.id) != ids.contains(l.id) { files = GuideText.files(files, lecture: l.date, on: ids.contains(l.id), all: kept(s)) }
                lectures = ids
            }
            if inside.isEmpty { Text(s.lectures.isEmpty ? "No lectures with a transcript or summary yet." : "No lectures since the last test.").foregroundStyle(Ink.quiet) }
            ForEach(inside) { lecture($0, s) }
            if !mine.isEmpty || !older.isEmpty { head("Your notes", mine.map(\.id), (s.notes ?? []).map(\.id)) { notes = $0; notesPicked = true }.padding(.top, 4) }
            ForEach(mine) { note($0) }
            if !loose.isEmpty { Text("Class files").font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet).padding(.top, 4) }
            ForEach(loose) { file($0) }
            if !outside.isEmpty || !older.isEmpty {
                Button { withAnimation(.snappy(duration: 0.2)) { others.toggle() } } label: { Text(others ? "Hide the ones from other times" : "Show \(outside.count + older.count) from other times").foregroundStyle(Ink.accent) }.buttonStyle(.plain).pointerStyle(.link).padding(.top, 2)
                if others { ForEach(outside) { lecture($0, s) }; ForEach(older) { note($0) } }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    private func kept(_ s: ClassStudyData) -> [(id: String, date: String?, usable: Bool)] { s.materials.map { ($0.id, $0.lecture_date, $0.usable) } }

    private func head(_ t: String, _ since: [String], _ all: [String], _ set: @escaping ([String]) -> Void) -> some View {
        HStack {
            Text(t).font(.callout.weight(.semibold)).foregroundStyle(Ink.quiet)
            Spacer()
            Menu("Choose") { Button("Since the Last Test") { set(since) }; Button("All") { set(all) }; Button("None") { set([]) } }.menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).font(.callout).foregroundStyle(Ink.accent).fixedSize()
        }
    }
    private func lecture(_ l: ClassStudyData.Lecture, _ s: ClassStudyData) -> some View {
        let on = lectures.contains(l.id), (n, summary) = l.words(source)
        return VStack(alignment: .leading, spacing: 9) {
            check(l.title, Day.format(l.date, "MMMd"), "\(summary ? "Summary" : "Transcript"), \(n.formatted()) words", on) {
                lectures = on ? lectures.filter { $0 != l.id } : lectures + [l.id]
                files = GuideText.files(files, lecture: l.date, on: !on, all: kept(s))
            }
            // Its own files, once it's picked.
            if on { ForEach(s.materials.filter { $0.lecture_date == l.date }) { file($0).padding(.leading, 25) } }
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
    private func check(_ title: String, _ day: String, _ detail: String, _ on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(alignment: .firstTextBaseline, spacing: 9) {
                Image(systemName: on ? "checkmark.square.fill" : "square").foregroundStyle(on ? Ink.accent : Ink.quiet).frame(width: 16)
                Text(day.isEmpty ? title : "\(title), \(day)").foregroundStyle(Ink.ink).lineLimit(1)
                Spacer(minLength: 6)
                Text(detail).font(.callout.monospacedDigit()).foregroundStyle(Ink.quiet).lineLimit(1).fixedSize()
            }.contentShape(.rect)
        }
        .buttonStyle(.plain).accessibilityAddTraits(on ? .isSelected : []).accessibilityLabel(title).accessibilityValue(detail)
    }

    private var form: some View {
        let s = desk.settings, model = s?.models.first { $0.id == choice?.model }
        return VStack(spacing: 9) {
            FormLine(name: "Lectures") { Segments(items: [("summaries", "Summaries"), ("transcripts", "Transcripts")], choice: source, name: "Use") { source = $0 } }
            FormLine(name: "Model") {
                GlassMenu(label: model.map { m in m.name + (price(choice).map { ", about \($0)" } ?? "") } ?? "Choose", size: 13, weight: .medium,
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
