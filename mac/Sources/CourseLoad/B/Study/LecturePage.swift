import SwiftUI
import UniformTypeIdentifiers

/// One lecture: any two of its transcript, notes, summary, topics and explanations side by side, with the player below.
struct LecturePage: View {
    enum Side: String, CaseIterable {
        case transcript = "Transcript", notes = "Your notes", hand = "Handwriting", summary = "Summary", topics = "Topics", explained = "Explanations", file = "File"
        var symbol: String { switch self { case .transcript: "text.quote"; case .notes: "note.text"; case .hand: "pencil.and.scribble"; case .summary: "text.alignleft"; case .topics: "tag"; case .explained: "lightbulb"; case .file: "doc" } }
    }
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    @StateObject private var player = LecturePlayerModel()
    @StateObject private var one = FileShelf()
    @StateObject private var two = FileShelf("2")
    /// Files move with their side when the sides trade places.
    @AppStorage("b.lecture.traded") private var traded = false
    @AppStorage("b.lecture.left") private var left = Side.transcript
    @AppStorage("b.lecture.right") private var right = Side.notes
    @AppStorage("b.lecture.share") private var share = 0.54
    @State private var rec: FullRecording?
    @State private var problem: String?
    @State private var editing = false
    @State private var deleting = false
    @State private var again: FullRecording.Part?
    @State private var fixing = false
    @State private var dropping: FullRecording.Part?
    @FocusState private var focused: Bool
    var id: String

    var body: some View {
        Group {
            if let rec { page(rec) } else if let problem {
                ContentUnavailableView { Label(problem, systemImage: "waveform").foregroundStyle(Ink.ink) } actions: { Button("Try Again") { Task { await load() } }.controlSize(.large).padding(.top, 8) }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: id) {
            Task { await notes.refresh() }; Task { await ClaudeDesk.shared.load() }
            repeat { await load(); try? await Task.sleep(for: .seconds(15)) } while !Task.isCancelled && (rec == nil || rec!.summary_status == "queued" || rec!.parts.contains { FullRecording.busy.contains($0.status) })
        }
        .onDisappear { player.stop() }
        .task(id: [rec?.class_id, rec?.date]) { if let rec { await loadFiles(rec) } }
        .onReceive(NotificationCenter.default.publisher(for: .materialsChanged)) { if let rec, $0.object as? String == rec.class_id { Task { await loadFiles(rec) } } }
        .onChange(of: [nav.fileBeside?.id, rec?.id], initial: true) { if let f = nav.fileBeside, let rec { nav.fileBeside = nil; beside(f, rec) } }
        .onReceive(NotificationCenter.default.publisher(for: .lectureChanged)) { if $0.object as? String == id { Task { await load() } } }
        .onChange(of: nav.seek) { if let t = $1, rec != nil { nav.seek = nil; player.seek(t, play: false) } }
        .onChange(of: recorder.state) { if $1 == .recording { player.pause() } }
    }

    private func load() async {
        guard let api = APIClient.shared else { return }
        do { set(rec?.summary_status == "queued" ? try await api.ok("POST", "/recordings/\(id)/summary/check").decode(FullRecording.self) : try await api.get("/recordings/\(id)", as: FullRecording.self)) }
        catch APIError.http(404, _) { rec = nil; problem = "This recording was deleted." } catch { if rec == nil { problem = "Couldn't load this lecture." } }
    }
    private func set(_ r: FullRecording) {
        rec = r; problem = nil; player.configure(r); nav.heading = r.title
        if let t = nav.seek { nav.seek = nil; player.seek(t, play: false) }
    }
    private func patch(_ body: [String: Any]) {
        Task { do { if let r = try await APIClient.shared?.ok("PATCH", "/recordings/\(id)", json: body).decode(FullRecording.self) { set(r) } } catch { store.say(error.localizedDescription, error: true) } }
    }

    /// Space and the arrows belong to the text while you're typing.
    private var writing: Bool { NSApp.keyWindow?.firstResponder is NSText }

    private func page(_ rec: FullRecording) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .title, spacing: 10) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(rec.title.isEmpty ? "Untitled recording" : rec.title).font(.system(size: 34, weight: .bold)).tracking(-0.5).foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader).alignmentGuide(.title) { $0[VerticalAlignment.center] }
                    Text([store.klass(rec.class_id)?.name ?? "No class", Day.format(rec.date, "EEEEMMMMd")].joined(separator: ", ") + "." + (rec.duration_sec > 0 ? " \(lectureLength(rec.duration_sec))." : "")).font(.title3).foregroundStyle(Ink.quiet)
                }
                Spacer()
                Button("Swap Sides", systemImage: "arrow.left.arrow.right") { trade() }.buttonStyle(RoundGlass()).help("Swap sides")
                if let c = rec.class_id { LectureFilesButton(classId: c, date: rec.date) }
                more(rec)
            }
            GeometryReader { g in
                HStack(spacing: 0) {
                    side(left, rec, true).frame(width: max(280, min(g.size.width - 294, (g.size.width - 14) * share)))
                    Grip().gesture(DragGesture(minimumDistance: 1, coordinateSpace: .named("sides")).onChanged { share = min(0.75, max(0.25, $0.location.x / g.size.width)) })
                        .onTapGesture(count: 2) { withAnimation(.snappy) { share = 0.5 } }
                    side(right, rec, false)
                }
                .coordinateSpace(.named("sides"))
            }
            .padding(.top, 18)
            PlayerBar(rec: rec, player: player) { t in patch(["marks": rec.marks + [t]]) }.frame(maxWidth: 780).frame(maxWidth: .infinity).padding(.top, 8)
        }
        .padding(.horizontal, 26).padding(.bottom, 18).padding(.top, 24)
        .modifier(TakesFiles(classId: rec.class_id, date: rec.date))
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }.onChange(of: nav.shown) { focused = $1 }
        .onKeyPress(.space) { writing ? .ignored : { player.toggle(); return .handled }() }
        .onKeyPress(.leftArrow) { writing ? .ignored : { player.skip(-15); return .handled }() }.onKeyPress(.rightArrow) { writing ? .ignored : { player.skip(15); return .handled }() }
        .popover(isPresented: $editing, arrowEdge: .top) { RecordingForm(rec: rec) { patch($0); editing = false }.buttonStyle(ClearGlass()) }
        .confirmationDialog("Transcribe this again?", isPresented: Binding(get: { again != nil }, set: { if !$0 { again = nil } }), presenting: again) { p in Button("Transcribe Again", role: .destructive) { retry(p) } } message: { _ in Text("The new transcript replaces the lines you corrected.") }
        .confirmationDialog("Delete this part?", isPresented: Binding(get: { dropping != nil }, set: { if !$0 { dropping = nil } }), presenting: dropping) { p in
            Button("Delete Part", role: .destructive) { Task { do { try await APIClient.shared?.ok("DELETE", "/parts/\(p.id)"); await load() } catch { store.say(error.localizedDescription, error: true) } } }
        } message: { _ in Text("Its audio and its share of the transcript are deleted. This can't be undone.") }
        .confirmationDialog("Delete this recording?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { Task { do { try await APIClient.shared?.ok("DELETE", "/recordings/\(id)"); player.stop(); nav.go(.recordings) } catch { store.say("Couldn't delete it. Check your connection.", error: true) } } }
        } message: { Text("Its audio and transcript are deleted too. This can't be undone.") }
    }

    private func more(_ rec: FullRecording) -> some View {
        Menu {
            Button("Edit Details…") { editing = true }
            Button("Record Another Part…") { nav.recordOnto = rec; nav.recording = true }.disabled(recorder.state != .idle)
            Button("Add Audio…") { nav.uploadOnto = rec; nav.uploading = true }
            Button("Open in New Tab") { DesignSwitch.newWindow(.lecture(id), tab: true) }
            Button("Open in New Window") { DesignSwitch.newWindow(.lecture(id)) }
            Menu("Export") {
                Button("Transcript…") { export("/recordings/\(id)/transcript.txt", "\(rec.title) transcript.txt") }.disabled(!rec.hasLines)
                Button("Subtitles…") { export("/recordings/\(id)/transcript.srt", "\(rec.title).srt") }.disabled(!rec.hasLines)
                Button("Summary…") { export("/recordings/\(id)/summary.md", "\(rec.title) summary.md") }.disabled((rec.summary_md ?? "").isEmpty)
                ForEach(Array(rec.parts.filter(\.playable).enumerated()), id: \.element.id) { i, p in Button("Audio\(rec.parts.count > 1 ? ", Part \(i + 1)" : "")…") { export("/parts/\(p.id)/audio", "\(rec.title)\(rec.parts.count > 1 ? " part \(i + 1)" : "").\(p.ext ?? "m4a")") } }
            }
            ForEach(Array(rec.parts.enumerated()), id: \.element.id) { i, p in
                if p.audio_deleted_at == nil, ["failed", "transcribed"].contains(p.status) { Button("Transcribe\(rec.parts.count > 1 ? " Part \(i + 1)" : "") Again") { if (p.lines ?? []).contains(where: { $0.original != nil }) { again = p } else { retry(p) } } }
            }
            if rec.parts.count > 1 { Menu("Delete a Part") { ForEach(Array(rec.parts.enumerated()), id: \.element.id) { i, p in Button("Part \(i + 1), \(lectureLength(p.duration_sec))…", role: .destructive) { dropping = p } } } }
            Divider()
            Button("Delete…", role: .destructive) { deleting = true }
        } label: { Image(systemName: "ellipsis") }
            .menuStyle(.button).buttonStyle(RoundGlass()).menuIndicator(.hidden).accessibilityLabel("Lecture options")
    }
    private func retry(_ p: FullRecording.Part) { Task { do { try await APIClient.shared?.ok("POST", "/parts/\(p.id)/retry"); await load() } catch { store.say(error.localizedDescription, error: true) } } }
    private func export(_ path: String, _ name: String) {
        let s = NSSavePanel(); s.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
        guard s.runModal() == .OK, let url = s.url else { return }
        Task { do { if let r = try await APIClient.shared?.ok("GET", path) { try r.data.write(to: url); store.say("Saved \(url.lastPathComponent).") } } catch { store.say(error.localizedDescription, error: true) } }
    }

    // MARK: the two sides

    /// Shows a file next to your notes if they're here, otherwise on the right.
    private func beside(_ f: FileSpot, _ rec: FullRecording) {
        if left != .file, right != .file { pick(.file, right == .notes) }
        let s = shelf(right != .file)
        Task { await loadFiles(rec); s.show(f) }
    }
    private func shelf(_ onLeft: Bool) -> FileShelf { onLeft != traded ? one : two }
    private func loadFiles(_ rec: FullRecording) async {
        await shelf(true).load(rec.class_id, rec.date)
        await shelf(false).load(rec.class_id, rec.date, beside: left == .file && right == .file ? shelf(true) : nil)
    }
    private func trade() { withAnimation(.snappy) { (left, right) = (right, left); traded.toggle() } }
    private func pick(_ s: Side, _ onLeft: Bool) {
        // Files can be on both sides. Anything else trades places.
        if s != .file, s == (onLeft ? right : left) { trade(); return }
        if s == .file, (onLeft ? right : left) == .file, (onLeft ? left : right) != .file { shelf(onLeft).part(from: shelf(!onLeft)) }
        withAnimation(.snappy) { if onLeft { left = s } else { right = s } }
    }
    private func side(_ s: Side, _ rec: FullRecording, _ onLeft: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GlassMenu(label: s.rawValue, size: 16, weight: .bold, items: Side.allCases.map { .init(id: $0.rawValue, title: $0.rawValue, symbol: $0.symbol, on: $0 == s) }) { t in if let o = Side(rawValue: t) { pick(o, onLeft) } }
                .help("Choose what's on this side").frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) { if s == .notes, let c = rec.class_id, let n = notes.lecture(c, rec.date) { SavingText(id: n.id).font(.callout).padding(.leading, 170) } else if s == .transcript, rec.hasLines {
                    Button(fixing ? "Done" : "Fix Typos", systemImage: fixing ? "checkmark" : "pencil") { fixing.toggle() }.buttonStyle(ClearGlass(height: 32)).background(fixing ? Ink.accent.opacity(0.3) : .clear, in: .capsule).help(fixing ? "Stop fixing" : "Correct the transcript")
                } else if s == .file { FilePick(shelf: shelf(onLeft)).padding(.leading, 100) } }
                .padding(.leading, 14).padding(.trailing, 20).padding(.top, 14).padding(.bottom, 14)
            Group {
                switch s {
                case .transcript: TranscriptSide(rec: rec, player: player, fixing: $fixing, set: set, patch: patch)
                case .notes: notesSide(rec)
                case .hand: HandSide(classId: rec.kind == "other" ? nil : rec.class_id, date: rec.date)
                case .summary: SummarySide(rec: rec, set: set) { player.seek($0) }
                case .topics: TopicsSide(rec: rec) { player.seek($0) }
                case .explained: ExplanationsSide(rec: rec) { player.seek($0) }
                case .file: FileSide(shelf: shelf(onLeft))
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .background(Ink.page, in: .rect(cornerRadius: 18)).overlay { RoundedRectangle(cornerRadius: 18).strokeBorder(Ink.line) }.clipShape(.rect(cornerRadius: 18))
    }
    @ViewBuilder private func notesSide(_ rec: FullRecording) -> some View {
        if let c = rec.class_id, rec.kind != "other" {
            if let n = notes.lecture(c, rec.date) { NotePane(id: n.id, bare: true) } else {
                VStack(alignment: .leading, spacing: 12) {
                    Text("No notes yet.").foregroundStyle(Ink.quiet)
                    Button("Start Notes") { Task { do { _ = try await notes.openLecture(c, rec.date) } catch { store.say(error.localizedDescription, error: true) } } }.controlSize(.large)
                }.padding(.horizontal, 24)
            }
        } else { Text("To add notes, choose a class in Edit Details.").foregroundStyle(Ink.quiet).padding(.horizontal, 24) }
    }
}

/// The handle between the two sides. Double-click makes them equal.
private struct Grip: View {
    @State private var hover = false
    var body: some View {
        Color.clear.frame(width: 14).overlay { Capsule().fill(Ink.ink.opacity(hover ? 0.5 : 0.22)).frame(width: 4, height: 40) }
            .contentShape(.rect).onHover { hover = $0 }.pointerStyle(.columnResize).accessibilityLabel("Resize sides")
    }
}

private struct PlayerBar: View {
    var rec: FullRecording
    @ObservedObject var player: LecturePlayerModel
    var mark: (Double) -> Void
    @State private var held: Double?

    var body: some View {
        if player.anyPlayable {
            HStack(spacing: 8) {
                Button("Back 15 Seconds", systemImage: "gobackward.15") { player.skip(-15) }.help("Back 15 seconds (Left Arrow)")
                Button(player.playing ? "Pause" : "Play", systemImage: player.playing ? "pause.fill" : "play.fill") {
                    if AppModel.shared.recorder.state != .idle { Store.shared.say("Stop recording before playing a lecture back.") } else { player.toggle() }
                }.font(.title2).help("Play or pause (Space)")
                Button("Forward 15 Seconds", systemImage: "goforward.15") { player.skip(15) }.help("Forward 15 seconds (Right Arrow)")
                Text(timestamp(held ?? player.time)).font(.callout.monospacedDigit()).frame(minWidth: 44, alignment: .trailing)
                bar.padding(.horizontal, 6)
                Text(timestamp(player.total)).font(.callout.monospacedDigit())
                Button { player.cycleRate() } label: { Text("\(player.rate.formatted())x").font(.callout.weight(.semibold)).frame(width: 44) }.buttonStyle(InPill(width: 48)).help("Speed").accessibilityLabel("Speed, \(player.rate.formatted()) times")
                Button("Mark This Moment", systemImage: "star") { mark(player.time.rounded()) }.help("Mark this moment")
            }
            .labelStyle(.iconOnly).buttonStyle(InPill()).foregroundStyle(Ink.ink).padding(.horizontal, 14).frame(height: 50).background(Ink.veil, in: .capsule).glassEffect(.regular, in: .capsule)
        } else {
            Text(rec.parts.isEmpty ? "No audio yet." : rec.parts.contains { $0.status == "recording" } ? "The audio is still uploading." : "This recording's audio was deleted. The transcript is kept.").foregroundStyle(Ink.quiet).padding(.horizontal, 24).frame(height: 50).background(Ink.under, in: .capsule).glassEffect(.regular, in: .capsule)
        }
    }
    private var bar: some View {
        GeometryReader { g in
            let w = g.size.width, total = max(player.total, 0.1), x = { (t: Double) in w * CGFloat(min(1, max(0, t / total))) }
            ZStack(alignment: .leading) {
                Capsule().fill(Ink.ink.opacity(0.16)).frame(height: 5)
                Capsule().fill(Ink.accent).frame(width: max(5, x(held ?? player.time)), height: 5)
                ForEach(rec.marks, id: \.self) { m in Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Ink.accent).offset(x: x(m) - 5, y: -11) }
                Circle().fill(.white).shadow(color: .black.opacity(0.3), radius: 2, y: 1).frame(width: 15, height: 15).offset(x: x(held ?? player.time) - 7.5)
            }
            .frame(maxHeight: .infinity).contentShape(.rect)
            .gesture(DragGesture(minimumDistance: 0).onChanged { held = total * min(1, max(0, $0.location.x / w)) }.onEnded { player.seek(total * min(1, max(0, $0.location.x / w)), play: player.playing); held = nil })
        }
        .accessibilityElement().accessibilityLabel("Position").accessibilityValue("\(timestamp(player.time)) of \(timestamp(player.total))").accessibilityAdjustableAction { player.skip($0 == .increment ? 15 : -15) }
    }
}

private struct SummarySide: View {
    @ObservedObject private var store = Store.shared
    @ObservedObject private var desk = ClaudeDesk.shared
    var rec: FullRecording, set: (FullRecording) -> Void, seek: (Double) -> Void
    @State private var estimate: SummaryEstimate?
    @State private var job: SummaryJob?
    @State private var asking = false
    @State private var editing = false
    @State private var draft = ""
    @State private var picked: Passage?
    @State private var explaining: Passage?

    var body: some View {
        let status = rec.summary_status ?? "none", md = rec.summary_md ?? ""
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                if status == "queued" { HStack(spacing: 10) { ProgressView().controlSize(.small); Text(job?.mode == "standard" ? "Writing the summary, about a minute." : "Writing the summary, a few minutes.").foregroundStyle(Ink.quiet) } }
                else if editing {
                    TextEditor(text: $draft).font(.system(size: 14, design: .monospaced)).scrollContentBackground(.hidden).frame(minHeight: 340).padding(8).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 10))
                    HStack { Spacer(); Button("Cancel") { editing = false }; Button("Save") { save() }.keyboardShortcut("s") }.controlSize(.large)
                } else if !md.isEmpty {
                    SelectText(markdown: md, seek: seek) { t, r in if explaining == nil { picked = t.flatMap { $0.trimmingCharacters(in: .whitespacesAndNewlines).count < 3 ? nil : Passage(text: $0, rect: r, source: "summary") } } }
                        .modifier(ExplainsSelection(rec: rec, seek: seek, picked: $picked, asking: $explaining)).frame(maxWidth: 640, alignment: .leading)
                    HStack {
                        Button("Edit") { draft = md; editing = true }
                        Button("Summarize Again…") { asking = true }.disabled(estimate == nil)
                            .popover(isPresented: $asking, arrowEdge: .top) { if let e = estimate { ask(e) { asking = false }.buttonStyle(ClearGlass()).padding(22).frame(width: 460).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) } } }
                        if rec.summary_edited == true { Text("Edited by you").font(.callout).foregroundStyle(Ink.quiet).padding(.leading, 4) }
                    }.controlSize(.large)
                } else if !rec.hasLines { Text("Needs a transcript first.").foregroundStyle(Ink.quiet) }
                else if let e = estimate { ask(e, nil).frame(maxWidth: 520) } else { ProgressView().controlSize(.small) }
                if job?.status == "failed", let e = job?.error, !e.isEmpty { Text("The last summary didn't work: \(e)").foregroundStyle(Ink.late).fixedSize(horizontal: false, vertical: true) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 24).padding(.top, 8)
        }
        .modifier(EdgeFade())
        .task(id: "\(rec.id):\(status):\(rec.hasLines)") {
            guard rec.hasLines, let api = APIClient.shared else { return }
            estimate = try? await api.get("/recordings/\(rec.id)/summary/estimate", as: SummaryEstimate.self)
            job = (try? await api.get("/recordings/\(rec.id)/summary/jobs", as: [SummaryJob].self))?.first
        }
    }
    private func ask(_ e: SummaryEstimate, _ cancel: (() -> Void)?) -> some View {
        SummaryAsk(rec: rec, estimate: e, cancel: cancel) { json in
            do { if let r = try await APIClient.shared?.ok("POST", "/recordings/\(rec.id)/summarize", json: json).decode(FullRecording.self) { asking = false; set(r) } } catch { store.say(error.localizedDescription, error: true) }
        }
    }
    private func save() {
        Task { do { if let r = try await APIClient.shared?.ok("PATCH", "/recordings/\(rec.id)", json: ["summary_md": draft]).decode(FullRecording.self) { set(r); editing = false } } catch { store.say(error.localizedDescription, error: true) } }
    }
}

private struct TopicsSide: View {
    @Environment(Navigator.self) private var nav
    var rec: FullRecording, seek: (Double) -> Void
    @State private var data: LectureTopics?
    @State private var open: String?
    @State private var asking = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if data?.status == "queued" { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Finding topics.").foregroundStyle(Ink.quiet) } }
                else if let d = data, !d.tags.isEmpty {
                    ForEach(d.tags) { row($0); Divider() }
                    HStack {
                        if let e = d.estimate, rec.hasLines { Button("Find Topics Again…") { asking = true }.popover(isPresented: $asking, arrowEdge: .top) { ask(e, true) { asking = false }.buttonStyle(ClearGlass()).padding(22).frame(width: 460).background { Color(0xFFFFFF, 0x1F2130).opacity(0.55).padding(-40) } } }
                        if let c = rec.class_id { Button("All of This Class's Topics") { nav.go(class: c, .topics) } }
                    }.controlSize(.large).padding(.top, 16)
                }
                else if !rec.hasLines { Text("Needs a transcript first.").foregroundStyle(Ink.quiet) }
                else if let e = data?.estimate { ask(e, false, nil).frame(maxWidth: 520).padding(.top, 8) }
                else if data == nil { ProgressView().controlSize(.small) }
                if data?.status == "failed", let e = data?.error { Text(e).foregroundStyle(Ink.late).padding(.top, 12) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 20)
        }
        .modifier(EdgeFade())
        // A summary can find topics along the way, so look again when the lecture's own status changes.
        .task(id: "\(rec.id):\(rec.topics_status ?? "")") { if let d = try? await APIClient.shared?.get("/recordings/\(rec.id)/topics", as: LectureTopics.self) { data = d } }
        .task(id: data?.status == "queued") {
            while data?.status == "queued", !Task.isCancelled { try? await Task.sleep(for: .seconds(30)); if let d = try? await APIClient.shared?.ok("POST", "/recordings/\(rec.id)/topics/check").decode(LectureTopics.self) { data = d } }
        }
    }
    private func ask(_ e: LectureTopics.Estimate, _ again: Bool, _ cancel: (() -> Void)?) -> some View {
        TopicsAsk(estimate: e, again: again, cancel: cancel) { c in
            do { data = try await APIClient.shared?.ok("POST", "/recordings/\(rec.id)/topics", json: ["model": c.model, "mode": c.mode]).decode(LectureTopics.self); asking = false } catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }
    private func row(_ t: LectureTopics.Tag) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button { withAnimation(.snappy(duration: 0.2)) { open = open == t.id ? nil : t.id } } label: {
                HStack(spacing: 10) {
                    Text(t.name).font(.system(size: 15, weight: .medium)).foregroundStyle(Ink.ink)
                    Spacer()
                    Text([t.exam == true ? "On a test" : (t.emphasis ?? 1) >= 4 ? "Stressed" : "", TopicWords.plural(t.moments.count, "moment")].filter { !$0.isEmpty }.joined(separator: ", ")).font(.callout).foregroundStyle(Ink.quiet)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .bold)).foregroundStyle(Ink.quiet).rotationEffect(.degrees(open == t.id ? 90 : 0))
                }.padding(.vertical, 6).contentShape(.rect)
            }.buttonStyle(.plain).padding(.horizontal, 8).modifier(Outline(radius: 9)).padding(.horizontal, -8)
                .contextMenu { Button("Remove from This Lecture", role: .destructive) { untag(t) } }
            if open == t.id {
                if let d = t.description, !d.isEmpty { Text(d).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                if let w = t.why, let f = w.first { Text(f.uppercased() + w.dropFirst() + (w.hasSuffix(".") ? "" : ".")).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                ForEach(t.moments, id: \.self) { m in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Button(timestamp(m.t)) { seek(m.t) }.buttonStyle(.plain).font(.callout.monospacedDigit().weight(.medium)).foregroundStyle(Ink.accent).frame(width: 46, alignment: .leading)
                        Text(m.note ?? "").foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
                HStack {
                    if let n = t.minutes, n > 0 { Text("About \(max(1, Int(n.rounded()))) min in this lecture").font(.callout).foregroundStyle(Ink.quiet) }
                    Spacer()
                    Button("Remove from This Lecture") { untag(t) }.buttonStyle(.link).font(.callout)
                }.padding(.top, 2)
            }
        }
        .padding(.vertical, 6)
    }
    private func untag(_ t: LectureTopics.Tag) {
        Task { do { data = try await APIClient.shared?.ok("DELETE", "/recordings/\(rec.id)/topics/\(t.topic_id)").decode(LectureTopics.self) } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
}

private struct RecordingForm: View {
    @ObservedObject private var store = Store.shared
    var rec: FullRecording, save: ([String: Any]) -> Void
    @State private var title = ""
    @State private var klass = ""
    @State private var kind = "lecture"
    @State private var date = Date()
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Edit details").font(.system(size: 21, weight: .bold)).foregroundStyle(Ink.ink)
            VStack(spacing: 9) {
                FormLine(name: "Title") { FormField(hint: "Title", text: $title) }
                FormLine(name: "Class") { FormMenu(name: "Class", items: FormMenu.classes(store.classes, none: "No class"), choice: klass, wide: true) { klass = $0 } }
                FormLine(name: "Type") { FormMenu(name: "Type", items: FormMenu.recordings, choice: kind, wide: true) { kind = $0 } }
                FormLine(name: "Date") { DatePill(date: Day.string(date)) { date = Day.date($0) ?? date } }
            }
            HStack { Spacer(); Button("Save") { save(["title": title, "class_id": klass.isEmpty ? NSNull() as Any : klass, "kind": kind, "date": Day.string(date)]) }.keyboardShortcut(.defaultAction).controlSize(.large) }
        }
        .padding(22).frame(width: 360)
        .onAppear { title = rec.title; klass = rec.class_id ?? ""; kind = rec.kind; date = Day.date(rec.date) ?? Date() }
    }
}
