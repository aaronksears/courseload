import SwiftUI
import UniformTypeIdentifiers

/// One lecture: any two of its transcript, notes, summary and topics side by side, with the player below.
struct LecturePage: View {
    enum Side: String, CaseIterable {
        case transcript = "Transcript", notes = "Your notes", summary = "Summary", topics = "Topics"
        var symbol: String { switch self { case .transcript: "text.quote"; case .notes: "note.text"; case .summary: "text.alignleft"; case .topics: "tag" } }
    }
    @Environment(Navigator.self) private var nav
    @ObservedObject private var store = Store.shared
    @ObservedObject private var notes = NoteStore.shared
    @ObservedObject private var recorder = AppModel.shared.recorder
    @StateObject private var player = LecturePlayerModel()
    @AppStorage("b.lecture.left") private var left = Side.transcript
    @AppStorage("b.lecture.right") private var right = Side.notes
    @AppStorage("b.lecture.share") private var share = 0.54
    @State private var rec: FullRecording?
    @State private var problem: String?
    @State private var editing = false
    @State private var deleting = false
    @State private var again: FullRecording.Part?
    @FocusState private var focused: Bool
    var id: String

    var body: some View {
        Group {
            if let rec { page(rec) } else if let problem {
                ContentUnavailableView { Label(problem, systemImage: "waveform").foregroundStyle(Ink.ink) } actions: { Button("Try Again") { Task { await load() } } }
            } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .task(id: id) {
            Task { await notes.refresh() }
            repeat { await load(); try? await Task.sleep(for: .seconds(15)) } while !Task.isCancelled && (rec == nil || rec!.summary_status == "queued" || rec!.parts.contains { FullRecording.busy.contains($0.status) })
        }
        .onDisappear { player.stop() }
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

    private func page(_ rec: FullRecording) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(rec.title.isEmpty ? "Untitled recording" : rec.title).font(.system(size: 34, weight: .bold)).tracking(-0.5).foregroundStyle(Ink.ink).lineLimit(1).minimumScaleFactor(0.7).accessibilityAddTraits(.isHeader)
                    Text([store.klass(rec.class_id)?.name ?? "No class", Day.format(rec.date, "EEEEMMMMd")].joined(separator: ", ") + "." + (rec.duration_sec > 0 ? " \(lectureLength(rec.duration_sec))." : "")).font(.title3).foregroundStyle(Ink.quiet)
                }
                Spacer()
                Button("Swap Sides", systemImage: "arrow.left.arrow.right") { withAnimation(.snappy) { (left, right) = (right, left) } }.labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.ink).frame(width: 36, height: 36).glassEffect(.regular.interactive(), in: .circle).help("Swap sides")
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
        .focusable().focusEffectDisabled().focused($focused).onAppear { focused = true }
        .onKeyPress(.space) { player.toggle(); return .handled }
        .onKeyPress(.leftArrow) { player.skip(-15); return .handled }.onKeyPress(.rightArrow) { player.skip(15); return .handled }
        .popover(isPresented: $editing, arrowEdge: .top) { RecordingForm(rec: rec) { patch($0); editing = false } }
        .confirmationDialog("Transcribe this again?", isPresented: Binding(get: { again != nil }, set: { if !$0 { again = nil } }), presenting: again) { p in Button("Transcribe Again", role: .destructive) { retry(p) } } message: { _ in Text("The new transcript replaces the lines you corrected.") }
        .confirmationDialog("Delete this recording?", isPresented: $deleting) {
            Button("Delete", role: .destructive) { Task { do { try await APIClient.shared?.ok("DELETE", "/recordings/\(id)"); player.stop(); nav.go(.recordings) } catch { store.say("Couldn't delete it. Check your connection.", error: true) } } }
        } message: { Text("Its audio and transcript are deleted too. This can't be undone.") }
    }

    private func more(_ rec: FullRecording) -> some View {
        Menu {
            Button("Edit Details…") { editing = true }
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
            Divider()
            Button("Open in Design A") { DesignSwitch.openInA("/recordings/\(id)") }
            Button("Delete…", role: .destructive) { deleting = true }
        } label: { Image(systemName: "ellipsis").foregroundStyle(Ink.ink).frame(width: 36, height: 36) }
            .menuStyle(.button).buttonStyle(.plain).menuIndicator(.hidden).glassEffect(.regular.interactive(), in: .circle).accessibilityLabel("Lecture options")
    }
    private func retry(_ p: FullRecording.Part) { Task { do { try await APIClient.shared?.ok("POST", "/parts/\(p.id)/retry"); await load() } catch { store.say(error.localizedDescription, error: true) } } }
    private func export(_ path: String, _ name: String) {
        let s = NSSavePanel(); s.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: " -")
        guard s.runModal() == .OK, let url = s.url else { return }
        Task { do { if let r = try await APIClient.shared?.ok("GET", path) { try r.data.write(to: url); store.say("Saved \(url.lastPathComponent).") } } catch { store.say(error.localizedDescription, error: true) } }
    }

    // MARK: the two sides

    private func pick(_ s: Side, _ onLeft: Bool) {
        withAnimation(.snappy) { if onLeft { if s == right { right = left }; left = s } else { if s == left { left = right }; right = s } }
    }
    private func side(_ s: Side, _ rec: FullRecording, _ onLeft: Bool) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            GlassMenu(label: s.rawValue, size: 16, weight: .bold, items: Side.allCases.map { .init(id: $0.rawValue, title: $0.rawValue, symbol: $0.symbol, on: $0 == s) }) { t in if let o = Side(rawValue: t) { pick(o, onLeft) } }
                .help("Choose what's on this side").frame(maxWidth: .infinity, alignment: .leading)
                .overlay(alignment: .trailing) { if s == .notes, let c = rec.class_id, let n = notes.lecture(c, rec.date) { SavingText(id: n.id).font(.callout).padding(.leading, 170) } }
                .padding(.leading, 14).padding(.trailing, 20).padding(.top, 14).padding(.bottom, 10)
            Group {
                switch s {
                case .transcript: TranscriptSide(rec: rec, player: player, set: set, patch: patch)
                case .notes: notesSide(rec)
                case .summary: SummarySide(rec: rec, set: set) { player.seek($0) }
                case .topics: TopicsSide(rec: rec) { player.seek($0) }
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
                    Text("No notes for this lecture yet.").foregroundStyle(Ink.quiet)
                    Button("Start Notes") { Task { do { _ = try await notes.openLecture(c, rec.date) } catch { store.say(error.localizedDescription, error: true) } } }.controlSize(.large)
                }.padding(.horizontal, 24)
            }
        } else { Text("Give this recording a class in Edit Details to keep notes with it.").foregroundStyle(Ink.quiet).padding(.horizontal, 24) }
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
            HStack(spacing: 14) {
                Button("Back 15 Seconds", systemImage: "gobackward.15") { player.skip(-15) }.help("Back 15 seconds (Left Arrow)")
                Button(player.playing ? "Pause" : "Play", systemImage: player.playing ? "pause.fill" : "play.fill") {
                    if AppModel.shared.recorder.state != .idle { Store.shared.say("Stop recording before playing a lecture back.") } else { player.toggle() }
                }.font(.title2).frame(width: 24).help("Play or pause (Space)")
                Button("Forward 15 Seconds", systemImage: "goforward.15") { player.skip(15) }.help("Forward 15 seconds (Right Arrow)")
                Text(timestamp(held ?? player.time)).font(.callout.monospacedDigit()).frame(minWidth: 44, alignment: .trailing)
                bar
                Text(timestamp(player.total)).font(.callout.monospacedDigit())
                Button { player.cycleRate() } label: { Text("\(player.rate.formatted())x").font(.callout.weight(.semibold)).frame(width: 44) }.help("Speed").accessibilityLabel("Speed, \(player.rate.formatted()) times")
                Button("Mark This Moment", systemImage: "star") { mark(player.time.rounded()) }.help("Mark this moment")
            }
            .labelStyle(.iconOnly).buttonStyle(.plain).foregroundStyle(Ink.ink).padding(.horizontal, 24).frame(height: 50).glassEffect(.regular, in: .capsule)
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

private struct TranscriptSide: View {
    var rec: FullRecording
    @ObservedObject var player: LecturePlayerModel
    var set: (FullRecording) -> Void, patch: ([String: Any]) -> Void
    @State private var follow = true
    @State private var fixing: FullRecording.FlatLine?
    @State private var renaming: String?
    @State private var name = ""

    var body: some View {
        let lines = rec.flatLines, now = player.playing || player.time > 0 ? lines.lastIndex { $0.start <= player.time + 0.05 } : nil
        if lines.isEmpty { Text(waiting).foregroundStyle(Ink.quiet).padding(.horizontal, 24) } else {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) { ForEach(lines) { l in line(l, l.id == now, l.id == 0 || lines[l.id - 1].speaker != l.speaker || lines[l.id - 1].partIndex != l.partIndex) } }
                        .padding(.horizontal, 14).padding(.bottom, 14).padding(.top, 2)
                }
                .modifier(EdgeFade())
                .onScrollPhaseChange { if $1 == .interacting { follow = false } }
                .onChange(of: now) { if player.playing, follow, let n = $1 { withAnimation { proxy.scrollTo(n, anchor: .center) } } }
                .onChange(of: player.playing) { if $1 { follow = true } }
                .overlay(alignment: .bottom) { if player.playing, !follow { Button("Follow Along", systemImage: "arrow.down.to.line") { follow = true; if let now { withAnimation { proxy.scrollTo(now, anchor: .center) } } }.buttonStyle(.plain).foregroundStyle(Ink.ink).padding(.horizontal, 15).padding(.vertical, 8).glassEffect(.regular.interactive(), in: .capsule).padding(.bottom, 12) } }
            }
            .alert("Rename speaker", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
                TextField("Professor, me, classmate", text: $name)
                Button("Save") { if let r = renaming { var n = rec.speaker_names ?? [:]; n[r] = name.trimmingCharacters(in: .whitespaces); patch(["speaker_names": n]) } }
                Button("Cancel", role: .cancel) {}
            } message: { Text("Renames this speaker everywhere in this recording.") }
        }
    }

    private var waiting: String {
        if let p = rec.parts.first(where: { $0.status == "transcribing" }) { return "Transcribing on \(MacOwner.mac), \(p.progress ?? 0)%." }
        switch rec.status {
        case "empty", "recording": return "The audio is still uploading. The transcript appears here once it's ready."
        case "waiting": return "Waiting for \(MacOwner.mac). It's transcribed when the Mac is plugged in or above 40% battery."
        case "failed": return "Transcribing failed. Choose Transcribe Again from the menu at the top."
        default: return "No speech was found in this recording."
        }
    }

    private func line(_ l: FullRecording.FlatLine, _ on: Bool, _ first: Bool) -> some View {
        let marked = rec.marks.contains { l.start <= $0 && l.start >= $0 - 30 }, next = rec.flatLines.indices.contains(l.id + 1) ? rec.flatLines[l.id + 1].start : .infinity
        return VStack(alignment: .leading, spacing: 4) {
            if first, let s = l.speaker {
                Button(rec.speakerName(s)) { name = rec.speaker_names?[s] ?? ""; renaming = s }.buttonStyle(.plain).font(.callout.weight(.semibold)).foregroundStyle(Ink.accent).padding(.leading, 66).padding(.top, 10).help("Rename this speaker")
            }
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text(timestamp(l.start)).font(.callout.monospacedDigit()).foregroundStyle(on ? Ink.accent : Ink.quiet).frame(width: 44, alignment: .trailing)
                Text(l.text).font(.system(size: 15)).lineSpacing(4).foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                if marked { Image(systemName: "star.fill").font(.callout).foregroundStyle(Ink.accent).accessibilityLabel("Marked") }
            }
            .padding(.horizontal, 10).padding(.vertical, 7).background(on ? Ink.accent.opacity(0.12) : .clear, in: .rect(cornerRadius: 10))
            .contentShape(.rect).onTapGesture { player.seek(l.start) }
            .accessibilityElement(children: .combine).accessibilityAddTraits(.isButton)
            .popover(isPresented: Binding(get: { fixing?.id == l.id }, set: { if !$0 { fixing = nil } }), arrowEdge: .trailing) { FixLine(id: rec.id, line: l, set: set) { fixing = nil } }
            .contextMenu {
                Button("Play from Here") { player.seek(l.start) }
                Button("Fix Typos…") { fixing = l }
                Button("Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(l.text, forType: .string) }
                Button("Mark as Important") { patch(["marks": rec.marks + [l.start.rounded()]]) }
                let here = rec.marks.filter { l.start <= $0 && l.start >= $0 - 30 }
                if !here.isEmpty { Button("Remove Mark") { patch(["marks": rec.marks.filter { !here.contains($0) }]) } }
            }
            // Photos taken in class sit where they were taken.
            ForEach(rec.livePhotos.filter { $0.at_sec >= l.start && $0.at_sec < next || l.id == 0 && $0.at_sec < l.start }) { ServerImage(path: "/photos/\($0.id)/image").frame(maxWidth: 340, maxHeight: 230).clipShape(.rect(cornerRadius: 12)).padding(.leading, 66).padding(.vertical, 6).accessibilityLabel($0.caption ?? "Photo from class") }
        }
        .id(l.id)
    }
}

private struct ServerImage: View {
    var path: String
    @State private var image: NSImage?
    var body: some View {
        Group { if let image { Image(nsImage: image).resizable().scaledToFit() } else { RoundedRectangle(cornerRadius: 12).fill(Ink.ink.opacity(0.07)).frame(width: 200, height: 130) } }
            .task(id: path) { if let r = try? await APIClient.shared?.ok("GET", path) { image = NSImage(data: r.data) } }
    }
}

/// Corrects one line, then offers the same fix for the rest of the lecture.
private struct FixLine: View {
    private struct Again: Decodable { var find: String, replace: String, lines: Int }
    private struct Fixed: Decodable { var recording: FullRecording, again: Again? }
    var id: String, line: FullRecording.FlatLine, set: (FullRecording) -> Void, done: () -> Void
    @State private var text = ""
    @State private var again: Again?
    @State private var problem: String?
    @State private var busy = false

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let a = again {
                Text("“\(a.find)” is in \(a.lines) other \(a.lines == 1 ? "line" : "lines"). Change \(a.lines == 1 ? "it" : "them") to “\(a.replace)” too?").foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                HStack { Spacer(); Button("Just That Line", action: done); Button(a.lines == 1 ? "Fix It" : "Fix All \(a.lines)") { send("POST", "/recordings/\(id)/lines/replace", ["find": a.find, "replace": a.replace]) }.keyboardShortcut(.defaultAction) }
            } else {
                Text("Fix the line at \(timestamp(line.start))").font(.headline).foregroundStyle(Ink.ink)
                TextField("What was said", text: $text, axis: .vertical).textFieldStyle(.roundedBorder).lineLimit(2...8)
                if let o = line.original { Text("Originally: \(o)").font(.callout).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                HStack { if let o = line.original { Button("Put Back the Original") { save(o) } }; Spacer(); Button("Cancel", action: done).keyboardShortcut(.cancelAction); Button("Save") { save(text) }.keyboardShortcut(.defaultAction).disabled(busy || clean(text).isEmpty) }
            }
            if let problem { Text(problem).foregroundStyle(Ink.late) }
        }
        .padding(20).frame(width: 400).onAppear { text = line.text }
    }
    private func clean(_ s: String) -> String { s.split(whereSeparator: \.isWhitespace).joined(separator: " ") }
    private func save(_ s: String) {
        guard clean(s) != line.text, let n = line.lineId else { done(); return }
        send("PATCH", "/recordings/\(id)/lines/\(n)", ["was": line.text, "text": clean(s)])
    }
    private func send(_ method: String, _ path: String, _ json: [String: Any]) {
        busy = true; problem = nil
        Task {
            defer { busy = false }
            do {
                guard let r = try await APIClient.shared?.ok(method, path, json: json).decode(Fixed.self) else { return }
                if method == "PATCH", let a = r.again { again = a } else { done() }
                set(r.recording)
            } catch { problem = error.localizedDescription }
        }
    }
}

/// Runs a Claude job. Nothing is sent until you press the button, which says what it should cost.
private struct SummarySide: View {
    @ObservedObject private var store = Store.shared
    var rec: FullRecording, set: (FullRecording) -> Void, seek: (Double) -> Void
    @State private var settings: ClaudeSettings?
    @State private var estimate: SummaryEstimate?
    @State private var job: SummaryJob?
    @State private var busy = false
    @State private var editing = false
    @State private var draft = ""

    var body: some View {
        let status = rec.summary_status ?? "none", cost = estimate.flatMap { e in ClaudeSettings.cost(settings?.models.first { $0.id == e.model }, mode: e.mode, tokensIn: e.input_tokens, tokensOut: e.output_tokens) }
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if status == "queued" { HStack(spacing: 10) { ProgressView().controlSize(.small); Text(job?.mode == "standard" ? "Claude is writing the summary. It should be ready in about a minute." : "Claude is writing the summary. This usually takes a few minutes.").foregroundStyle(Ink.quiet) } }
                else if editing {
                    TextEditor(text: $draft).font(.system(size: 14, design: .monospaced)).scrollContentBackground(.hidden).frame(minHeight: 340).padding(8).background(Ink.ink.opacity(0.05), in: .rect(cornerRadius: 10))
                    HStack { Spacer(); Button("Cancel") { editing = false }; Button("Save") { run { set(try await APIClient.shared!.ok("PATCH", "/recordings/\(rec.id)", json: ["summary_md": draft]).decode(FullRecording.self)); editing = false } }.keyboardShortcut("s") }
                } else if let md = rec.summary_md, !md.isEmpty {
                    ReadText(text: md, seek: seek).frame(maxWidth: 640, alignment: .leading)
                    HStack {
                        Button("Edit") { draft = md; editing = true }
                        if settings?.has_key == true { Button("Summarize Again\(cost.map { ", about \(ClaudeSettings.money($0))" } ?? "")") { summarize() }.disabled(busy).help(rec.summary_edited == true ? "This replaces your edits" : "") }
                    }
                } else if !rec.hasLines { Text("Once the transcript is ready, you can summarize it with Claude here.").foregroundStyle(Ink.quiet) }
                else if settings?.has_key == false { Text("To summarize with Claude, add your Anthropic API key in Settings.").foregroundStyle(Ink.quiet); Button("Open Settings") { DesignSwitch.openInA("/settings") } }
                else if settings != nil {
                    Text("Claude can write a summary with links to the moments it came from.").foregroundStyle(Ink.quiet)
                    Button { summarize() } label: { Text(status == "failed" ? "Try Again" : "Summarize with Claude").foregroundStyle(Ink.onAccent) }.buttonStyle(.borderedProminent).controlSize(.large).disabled(busy)
                    if let cost { Text("About \(ClaudeSettings.money(cost)).").foregroundStyle(Ink.quiet) }
                }
                if job?.status == "failed", let e = job?.error, !e.isEmpty { Text(e).foregroundStyle(Ink.late) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 24).padding(.top, 8)
        }
        .modifier(EdgeFade())
        .task(id: "\(rec.id):\(status):\(rec.hasLines)") {
            guard let api = APIClient.shared else { return }
            settings = try? await api.get("/claude/settings", as: ClaudeSettings.self)
            guard rec.hasLines else { return }
            estimate = try? await api.get("/recordings/\(rec.id)/summary/estimate", as: SummaryEstimate.self)
            job = (try? await api.get("/recordings/\(rec.id)/summary/jobs", as: [SummaryJob].self))?.first
        }
    }
    private func summarize() {
        let e = estimate
        run { set(try await APIClient.shared!.ok("POST", "/recordings/\(rec.id)/summarize", json: ["with_topics": false, "instructions": NSNull(), "model": (e?.model as Any?) ?? NSNull(), "mode": (e?.mode as Any?) ?? NSNull()]).decode(FullRecording.self)) }
    }
    private func run(_ work: @escaping @MainActor () async throws -> Void) { busy = true; Task { defer { busy = false }; do { try await work() } catch { store.say(error.localizedDescription, error: true) } } }
}

private struct TopicsSide: View {
    var rec: FullRecording, seek: (Double) -> Void
    @State private var data: LectureTopics?
    @State private var settings: ClaudeSettings?
    @State private var open: String?
    @State private var busy = false

    var body: some View {
        let cost = data?.estimate.flatMap { e in settings.flatMap { s in ClaudeSettings.cost(s.models.first { $0.id == s.model }, mode: s.mode, tokensIn: e.input_tokens, tokensOut: e.output_tokens) } }
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                if data?.status == "queued" { HStack(spacing: 10) { ProgressView().controlSize(.small); Text("Claude is finding this lecture's topics.").foregroundStyle(Ink.quiet) } }
                else if let tags = data?.tags, !tags.isEmpty { ForEach(tags) { row($0); Divider() } }
                else if !rec.hasLines { Text("Topics can be found once the transcript is ready.").foregroundStyle(Ink.quiet) }
                else if settings?.has_key == false { Text("Add your Anthropic API key in Settings to find topics.").foregroundStyle(Ink.quiet) }
                else if data != nil {
                    Text("Claude can list what this lecture taught, and the moments that cover each.").foregroundStyle(Ink.quiet).padding(.bottom, 14)
                    Button { tag() } label: { Text("Find Topics\(cost.map { ", about \(ClaudeSettings.money($0))" } ?? "")").foregroundStyle(Ink.onAccent) }.buttonStyle(.borderedProminent).controlSize(.large).disabled(busy || settings == nil)
                }
                if data?.status == "failed", let e = data?.error { Text(e).foregroundStyle(Ink.late).padding(.top, 12) }
            }
            .frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 24).padding(.bottom, 20)
        }
        .modifier(EdgeFade())
        .task(id: rec.id) {
            guard let api = APIClient.shared else { return }
            data = try? await api.get("/recordings/\(rec.id)/topics", as: LectureTopics.self); settings = try? await api.get("/claude/settings", as: ClaudeSettings.self)
        }
        .task(id: data?.status == "queued") {
            while data?.status == "queued", !Task.isCancelled { try? await Task.sleep(for: .seconds(30)); if let d = try? await APIClient.shared?.ok("POST", "/recordings/\(rec.id)/topics/check").decode(LectureTopics.self) { data = d } }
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
            if open == t.id {
                if let d = t.description, !d.isEmpty { Text(d).foregroundStyle(Ink.quiet).fixedSize(horizontal: false, vertical: true) }
                ForEach(t.moments, id: \.self) { m in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Button(timestamp(m.t)) { seek(m.t) }.buttonStyle(.plain).font(.callout.monospacedDigit().weight(.medium)).foregroundStyle(Ink.accent).frame(width: 46, alignment: .leading)
                        Text(m.note ?? "").foregroundStyle(Ink.ink).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
        .padding(.vertical, 6)
    }
    private func tag() {
        guard let s = settings else { return }
        busy = true
        Task { defer { busy = false }; do { data = try await APIClient.shared?.ok("POST", "/recordings/\(rec.id)/topics", json: ["model": s.model, "mode": s.mode]).decode(LectureTopics.self) } catch { Store.shared.say(error.localizedDescription, error: true) } }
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
            TextField("Title", text: $title).textFieldStyle(.roundedBorder)
            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 14, verticalSpacing: 10) {
                GridRow { Text("Class").foregroundStyle(Ink.quiet); FormMenu(name: "Class", items: FormMenu.classes(store.classes, none: "No class"), choice: klass) { klass = $0 } }
                GridRow { Text("Type").foregroundStyle(Ink.quiet); FormMenu(name: "Type", items: FormMenu.recordings, choice: kind) { kind = $0 } }
                GridRow { Text("Date").foregroundStyle(Ink.quiet); DatePicker("", selection: $date, displayedComponents: .date).labelsHidden() }
            }
            HStack { Spacer(); Button("Save") { save(["title": title, "class_id": klass.isEmpty ? NSNull() as Any : klass, "kind": kind, "date": Day.string(date)]) }.keyboardShortcut(.defaultAction).controlSize(.large) }
        }
        .padding(22).frame(width: 360)
        .onAppear { title = rec.title; klass = rec.class_id ?? ""; kind = rec.kind; date = Day.date(rec.date) ?? Date() }
    }
}
