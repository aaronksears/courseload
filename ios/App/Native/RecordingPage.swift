import SwiftUI
import AVFoundation

// One recording (the web's pages/RecordingDetail.jsx): the header with edit,
// share and delete, its parts, a player that plays the parts as one timeline
// (LecturePlayer.jsx), important moments, photos (LecturePhotos.jsx), the Claude
// summary (SummaryCard.jsx), topics (LectureTopics.jsx) and the transcript
// (TranscriptView.jsx).

// MARK: model

struct FullRecording: Decodable, Identifiable {
    struct Line: Decodable {
        var id: Int?
        var start: Double
        var end: Double
        var speaker: String?
        var text: String
        var original: String?  // what the machine heard, on a line you've corrected
    }

    struct Part: Decodable, Identifiable {
        let id: String
        var duration_sec: Double
        var status: String
        var progress: Int?
        var error: String?
        var original_name: String?
        var ext: String?
        var size: Int?
        var audio_deleted_at: String?
        var lines: [Line]?

        var playable: Bool { audio_deleted_at == nil && status != "recording" }
    }

    struct Photo: Decodable, Identifiable, Hashable {
        let id: String
        var at_sec: Double
        var caption: String?
        var deleted: Bool?
    }

    let id: String
    var class_id: String?
    var title: String
    var kind: String
    var date: String
    var duration_sec: Double
    var status: String
    var progress: Int?
    var speaker_names: [String: String]?
    var marks: [Double]
    var summary_md: String?
    var summary_status: String?
    var summary_edited: Bool?
    var topics_status: String?
    var parts: [Part]
    var photos: [Photo]?

    var hasLines: Bool { parts.contains { !($0.lines ?? []).isEmpty } }
    var livePhotos: [Photo] { (photos ?? []).filter { $0.deleted != true }.sorted { $0.at_sec < $1.at_sec } }

    /// Where each part starts on the combined timeline.
    var offsets: [Double] {
        var o = 0.0
        return parts.map { p in defer { o += p.duration_sec }; return o }
    }

    struct FlatLine: Identifiable {
        var id: Int
        var start: Double
        var speaker: String?
        var text: String
        var partIndex: Int
        var lineId: Int?
        var original: String?
    }

    /// Every transcript line on the combined timeline (flattenLines in lib/recordings.js).
    var flatLines: [FlatLine] {
        let offs = offsets
        var out: [FlatLine] = []
        for (i, p) in parts.enumerated() {
            for l in p.lines ?? [] {
                out.append(FlatLine(id: out.count, start: offs[i] + l.start, speaker: l.speaker, text: l.text, partIndex: i, lineId: l.id, original: l.original))
            }
        }
        return out
    }

    func speakerName(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "" }
        if let n = speaker_names?[id], !n.isEmpty { return n }
        if let m = id.firstMatch(of: /(\d+)/), let n = Int(m.1) { return "Speaker \(n + 1)" }
        return id
    }

    static let kinds = [("lecture", "Lecture"), ("review", "Review"), ("other", "Other")]
    static let busy: Set<String> = ["recording", "waiting", "transcribing"]
}

/// "1:02:03" or "4:05" (formatTimestamp).
func timestamp(_ sec: Double) -> String {
    let s = max(0, Int(sec))
    let h = s / 3600, m = (s % 3600) / 60, r = s % 60
    return h > 0 ? String(format: "%d:%02d:%02d", h, m, r) : String(format: "%d:%02d", m, r)
}

/// "1 h 5 min", "45 min", "<1 min" (formatDuration).
func lectureLength(_ sec: Double) -> String {
    let mins = Int((sec / 60).rounded())
    if mins < 1 { return sec > 0 ? "<1 min" : "" }
    return mins >= 60 ? "\(mins / 60) h \(mins % 60) min" : "\(mins) min"
}

// MARK: player

/// Plays a recording's parts back to back as one timeline. Parts whose audio was
/// deleted, or that are still uploading, are skipped.
@MainActor
final class LecturePlayerModel: ObservableObject {
    @Published var time: Double = 0
    @Published var playing = false
    @Published var rate: Float = 1
    @Published var error: String?

    private(set) var parts: [FullRecording.Part] = []
    private var offsets: [Double] = []
    private var player: AVPlayer?
    private var index = -1
    private var observer: Any?
    private var endObserver: NSObjectProtocol?

    static let rates: [Float] = [1, 1.25, 1.5, 2]

    var total: Double { (offsets.last ?? 0) + (parts.last?.duration_sec ?? 0) }
    var anyPlayable: Bool { parts.contains { $0.playable } }

    func configure(_ rec: FullRecording) {
        let same = rec.parts.map { "\($0.id):\($0.playable)" } == parts.map { "\($0.id):\($0.playable)" }
        parts = rec.parts
        offsets = rec.offsets
        if !same { stop(); index = -1 }
    }

    func toggle() {
        if playing { pause(); return }
        if player == nil || index < 0 {
            seek(time, play: true)
        } else {
            startSession()
            player?.playImmediately(atRate: rate)
            playing = true
        }
    }

    func pause() {
        player?.pause()
        playing = false
    }

    func skip(_ d: Double) { seek(time + d, play: playing) }

    func cycleRate() {
        let i = Self.rates.firstIndex(of: rate) ?? 0
        rate = Self.rates[(i + 1) % Self.rates.count]
        if playing { player?.rate = rate }
    }

    /// Jumps to t seconds on the combined timeline.
    func seek(_ t: Double, play: Bool = true) {
        let target = max(0, min(t, total > 0 ? total : t))
        guard !parts.isEmpty else { return }
        var i = parts.indices.last!
        for (j, o) in offsets.enumerated() where target < o + parts[j].duration_sec { i = j; break }
        var offset = target - offsets[i]
        if !parts[i].playable {
            guard let next = parts.indices.first(where: { $0 > i && parts[$0].playable }) else { return }
            i = next
            offset = 0
        }
        time = offsets[i] + offset
        load(i)
        player?.seek(to: CMTime(seconds: offset, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        if play {
            startSession()
            player?.playImmediately(atRate: rate)
            playing = true
        }
    }

    private func load(_ i: Int) {
        guard i != index || player == nil, let api = APIClient.shared else { return }
        stop()
        index = i
        let req = api.makeRequest("GET", "/parts/\(parts[i].id)/audio")
        let asset = AVURLAsset(url: req.url!, options: ["AVURLAssetHTTPHeaderFieldsKey": req.allHTTPHeaderFields ?? [:]])
        let item = AVPlayerItem(asset: asset)
        let p = AVPlayer(playerItem: item)
        p.automaticallyWaitsToMinimizeStalling = true
        player = p
        let base = offsets[i]
        observer = p.addPeriodicTimeObserver(forInterval: CMTime(seconds: 0.25, preferredTimescale: 600), queue: .main) { [weak self] t in
            MainActor.assumeIsolated {
                guard let self, self.index == i else { return }
                self.time = base + t.seconds
            }
        }
        endObserver = NotificationCenter.default.addObserver(forName: .AVPlayerItemDidPlayToEndTime, object: item, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if let next = self.parts.indices.first(where: { $0 > i && self.parts[$0].playable }) {
                    self.seek(self.offsets[next], play: true)
                } else {
                    self.playing = false
                }
            }
        }
    }

    func stop() {
        if let observer { player?.removeTimeObserver(observer) }
        if let endObserver { NotificationCenter.default.removeObserver(endObserver) }
        observer = nil
        endObserver = nil
        player?.pause()
        player = nil
        playing = false
    }

    private func startSession() {
        // The recorder owns the audio session while it records; leave it alone then.
        let s = AVAudioSession.sharedInstance()
        if s.category == .record || s.category == .playAndRecord { return }
        try? s.setCategory(.playback, mode: .spokenAudio)
        try? s.setActive(true)
    }
}

// MARK: page

struct RecordingPage: View {
    var id: String
    /// Where to start, in seconds from the lecture's start (a study guide's citation).
    var at: Double? = nil
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @EnvironmentObject var recorder: Recorder
    @Environment(\.dismiss) private var dismiss

    @StateObject private var player = LecturePlayerModel()
    @State private var rec: FullRecording?
    @State private var missing = false
    @State private var error: String?
    @State private var editing = false
    @State private var deleting = false
    @State private var photo: FullRecording.Photo?
    @State private var renaming: String?
    @State private var newName = ""
    @State private var shareItem: SharedFile?
    @State private var followPlayback = true
    @State private var addingAudio = false

    var body: some View {
        Group {
            if let rec {
                page(rec)
            } else if missing {
                ScrollView {
                    EmptyStateView(symbol: "waveform", title: "Recording not found", message: "It may have been deleted.")
                        .card().padding(16)
                }
            } else {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .paperBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.paper, for: .navigationBar)
        .task(id: id) { await poll() }
        .onDisappear { player.stop() }
    }

    /// Loads it, and while a part is uploading or being transcribed, checks again every 15 seconds.
    private func poll() async {
        while !Task.isCancelled {
            guard let r = await load() else { return }
            if !r.parts.contains(where: { FullRecording.busy.contains($0.status) }) { return }
            try? await Task.sleep(for: .seconds(15))
        }
    }

    @discardableResult
    private func load() async -> FullRecording? {
        guard let api = APIClient.shared else { return nil }
        do {
            let r = try await api.get("/recordings/\(id)", as: FullRecording.self)
            set(r)
            return r
        } catch APIError.http(404, _) {
            missing = true
        } catch {
            self.error = error.localizedDescription
        }
        return nil
    }

    @State private var jumped = false
    @State private var fixing = false  // tapping a transcript line corrects it
    @State private var fixLine: FullRecording.FlatLine?
    @State private var retrying: FullRecording.Part?  // asked first, because it has corrected lines

    private func set(_ r: FullRecording) {
        rec = r
        player.configure(r)
        if let at, !jumped {
            jumped = true
            player.seek(at, play: false)
        }
    }

    private func patch(_ body: [String: Any]) async {
        guard let api = APIClient.shared else { return }
        error = nil
        do {
            let r = try await api.ok("PATCH", "/recordings/\(id)", json: body).decode(FullRecording.self)
            set(r)
        } catch {
            self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't save that change."
        }
    }

    private func page(_ rec: FullRecording) -> some View {
        let klass = store.klass(rec.class_id)
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: Space.card) {
                    header(rec, klass)
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.danger)
                    }
                    if !rec.marks.isEmpty { marks(rec) }
                    if !rec.livePhotos.isEmpty { photos(rec) }
                    if let c = rec.class_id, rec.kind != "other" { LectureNoteCard(classId: c, date: rec.date) }
                    // Same order as the web: summary, then topics right under it.
                    SummarySection(recording: rec, onChange: set, onSeek: { player.seek($0) })
                    if rec.hasLines {
                        TopicsSection(recording: rec, onSeek: { player.seek($0) })
                    }
                    if rec.hasLines || !(rec.summary_md ?? "").isEmpty {
                        ExplanationsSection(recording: rec)
                    }
                    transcript(rec)
                }
                .pageInsets()
                .padding(.bottom, 24)
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                playerBar(rec)
                    .padding(.bottom, 22)
                    .dockSpace()
                    .background(.regularMaterial, ignoresSafeAreaEdges: .bottom)
                    .overlay(alignment: .top) { Divider().overlay(Theme.line) }
            }
            .scrollDismissesKeyboard(.interactively)
            .simultaneousGesture(DragGesture(minimumDistance: 8).onChanged { _ in followPlayback = false })
            .onChange(of: activeLine(rec)) { _, line in
                guard player.playing, let line else { return }
                if followPlayback { withAnimation { proxy.scrollTo("line-\(line)", anchor: .center) } }
            }
            .onChange(of: player.playing) { _, on in if on { followPlayback = true } }
            .refreshable { await load() }
        }
        .sheet(isPresented: $editing) {
            RecordingEditSheet(recording: rec) { body in Task { await patch(body) } }
        }
        .sheet(item: $fixLine) { l in
            FixLineSheet(recordingId: id, line: l, onListen: { player.seek(l.start) }, onChange: set)
        }
        .sheet(item: $photo) { p in
            PhotoViewer(recording: rec, start: p, onSeek: { t in photo = nil; player.seek(t) }, onChange: { await load() })
        }
        .sheet(item: $shareItem) { item in ActivitySheet(items: [item.url]) }
        .sheet(isPresented: $addingAudio) {
            UploadAudioSheet(recordingId: rec.id) { _ in Task { await poll() } }
        }
        .confirmationDialog("Transcribe this again?", isPresented: Binding(get: { retrying != nil }, set: { if !$0 { retrying = nil } }),
                            titleVisibility: .visible, presenting: retrying) { p in
            Button("Transcribe again", role: .destructive) { retry(p) }
        } message: { _ in
            Text("The new transcript replaces the lines you corrected.")
        }
        .confirmationDialog("Delete this recording?", isPresented: $deleting, titleVisibility: .visible) {
            Button("Delete", role: .destructive) {
                Task {
                    player.stop()
                    if (try? await APIClient.shared?.ok("DELETE", "/recordings/\(id)")) != nil {
                        store.say("Deleted \(rec.title)")
                        dismiss()
                    } else {
                        error = "Couldn't delete it. Check your connection."
                    }
                }
            }
        } message: {
            Text("Its audio and transcript are deleted too. This can't be undone.")
        }
        .alert("Rename speaker", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Professor, Me, Classmate…", text: $newName)
            Button("Save") {
                if let id = renaming {
                    var names = rec.speaker_names ?? [:]
                    names[id] = newName.trimmingCharacters(in: .whitespaces)
                    Task { await patch(["speaker_names": names]) }
                }
                renaming = nil
            }
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: {
            Text("Renames this speaker everywhere in this recording.")
        }
    }

    // MARK: header

    private func header(_ rec: FullRecording, _ klass: ClassInfo?) -> some View {
        let color = klass.map { Color(hex: $0.color) } ?? Theme.accent
        let kind = FullRecording.kinds.first { $0.0 == rec.kind }?.1 ?? "Recording"
        return VStack(alignment: .leading, spacing: 0) {
            Rectangle().fill(color).frame(height: 8)
            VStack(alignment: .leading, spacing: Space.subtitle) {
                VStack(alignment: .leading, spacing: Space.eyebrow) {
                    Eyebrow("\(klass?.name ?? "No class") · \(kind)", color: color)
                    Text(rec.title.isEmpty ? "Untitled recording" : rec.title)
                        .displayFont(32, relativeTo: .largeTitle).foregroundStyle(Theme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                }
                FlowRow(spacing: 10, lineSpacing: 6) {
                    Text(Day.format(rec.date, "EEEEMMMMdyyyy")).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    if rec.duration_sec > 0 {
                        Text(lectureLength(rec.duration_sec)).font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                    }
                    RecordingStatusPill(status: rec.status, progress: rec.progress)
                }
                HStack(spacing: 8) {
                    Button { editing = true } label: { Label("Edit", systemImage: "pencil").lineLimit(1) }
                        .buttonStyle(.ghost(fullWidth: true))
                    Menu {
                        Button { addingAudio = true } label: { Label("Add audio from Files", systemImage: "waveform.badge.plus") }
                        Section("Share") { shareMenu(rec) }
                    } label: {
                        Image(systemName: "ellipsis").font(.system(size: 16, weight: .semibold))
                            .foregroundStyle(Theme.ink.opacity(0.75))
                            .frame(width: 44, height: 44)
                            .background(Theme.surface, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.line))
                    }
                    .accessibilityLabel("More: add audio, share")
                    Button { deleting = true } label: {
                        Image(systemName: "trash").font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.danger)
                            .frame(width: 44, height: 44)
                            .background(Theme.surface, in: Circle())
                            .overlay(Circle().strokeBorder(Theme.danger.opacity(0.25)))
                    }
                    .buttonStyle(PressableStyle(scale: 0.9))
                    .accessibilityLabel("Delete recording")
                }
                .padding(.top, Space.actions - Space.subtitle)
            }
            .padding(20)
            if !rec.parts.isEmpty {
                VStack(spacing: 0) {
                    ForEach(Array(rec.parts.enumerated()), id: \.element.id) { i, p in
                        Divider().overlay(Theme.line)
                        partRow(p, index: i, count: rec.parts.count)
                    }
                }
            }
        }
        .background(Theme.surface)
        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
        .card(padding: 0)
    }

    @ViewBuilder
    private func shareMenu(_ rec: FullRecording) -> some View {
        let audio = rec.parts.filter(\.playable)
        ForEach(Array(audio.enumerated()), id: \.element.id) { i, p in
            Button {
                share("/parts/\(p.id)/audio", name: "\(rec.title)\(audio.count > 1 ? " part \(i + 1)" : "").\(p.ext ?? "m4a")")
            } label: {
                Label("Audio\(audio.count > 1 ? ", part \(i + 1)" : "")", systemImage: "waveform")
            }
        }
        Button { share("/recordings/\(rec.id)/transcript.txt", name: "\(rec.title) transcript.txt") } label: {
            Label("Transcript", systemImage: "text.alignleft")
        }
        .disabled(!rec.hasLines)
        Button { share("/recordings/\(rec.id)/transcript.srt", name: "\(rec.title).srt") } label: {
            Label("Transcript (subtitles)", systemImage: "captions.bubble")
        }
        .disabled(!rec.hasLines)
        Button { share("/recordings/\(rec.id)/summary.md", name: "\(rec.title) summary.md") } label: {
            Label("Summary (Markdown)", systemImage: "doc.richtext")
        }
        .disabled((rec.summary_md ?? "").isEmpty)
    }

    /// Downloads a file to a temporary folder and opens the share sheet with it.
    private func share(_ path: String, name: String) {
        Task {
            guard let api = APIClient.shared else { return }
            do {
                let r = try await api.ok("GET", path)
                let safe = name.replacingOccurrences(of: "/", with: "-")
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(safe)
                try r.data.write(to: url)
                shareItem = SharedFile(url: url)
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't get that file."
            }
        }
    }

    private func retry(_ p: FullRecording.Part) {
        Task {
            do { try await APIClient.shared?.ok("POST", "/parts/\(p.id)/retry") }
            catch { self.error = (error as? LocalizedError)?.errorDescription ?? "Couldn't retry." }
            await poll()
        }
    }

    private func partRow(_ p: FullRecording.Part, index: Int, count: Int) -> some View {
        let details = [lectureLength(p.duration_sec), p.original_name ?? "", p.audio_deleted_at != nil ? "audio deleted" : ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 10) {
                Text(count > 1 ? "Part \(index + 1)" : "Audio").font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                Text(details).font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(1)
                Spacer(minLength: 4)
                RecordingStatusPill(status: p.status, progress: p.progress)
                if (p.status == "failed" || p.status == "transcribed") && p.audio_deleted_at == nil {
                    Button {
                        if (p.lines ?? []).contains(where: { $0.original != nil }) { retrying = p } else { retry(p) }
                    } label: { Image(systemName: "arrow.clockwise").frame(width: 36, height: 36) }
                        .foregroundStyle(Theme.ink.opacity(0.65))
                        .accessibilityLabel(p.status == "failed" ? "Try again" : "Transcribe again")
                }
                if count > 1 {
                    Button {
                        Task {
                            _ = try? await APIClient.shared?.ok("DELETE", "/parts/\(p.id)")
                            await load()
                        }
                    } label: { Image(systemName: "trash").frame(width: 36, height: 36) }
                        .foregroundStyle(Theme.ink.opacity(0.65))
                        .accessibilityLabel("Delete part \(index + 1)")
                }
            }
            if p.status == "failed", let e = p.error, !e.isEmpty {
                Text(e).font(.caption).foregroundStyle(Theme.danger)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: player

    @ViewBuilder
    private func playerBar(_ rec: FullRecording) -> some View {
        if player.anyPlayable {
            VStack(spacing: 6) {
                HStack(spacing: 10) {
                    Text(timestamp(player.time)).font(.caption).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.6))
                        .frame(width: 52, alignment: .trailing)
                    Scrubber(time: player.time, total: player.total, marks: rec.marks,
                             photos: rec.livePhotos.map(\.at_sec), breaks: Array(rec.offsets.dropFirst())) { t in
                        player.seek(t, play: player.playing)
                    }
                    Text(timestamp(player.total)).font(.caption).monospacedDigit().foregroundStyle(Theme.ink.opacity(0.6))
                        .frame(width: 52, alignment: .leading)
                }
                HStack(spacing: 4) {
                    Button { player.cycleRate() } label: {
                        Text(player.rate == 1 ? "1x" : String(format: "%gx", player.rate))
                            .font(.caption.weight(.semibold)).monospacedDigit()
                            .foregroundStyle(Theme.ink.opacity(0.7))
                            .frame(width: 52, height: 32)
                            .overlay(Capsule().strokeBorder(Theme.line))
                    }
                    .accessibilityLabel("Playback speed \(player.rate)x")
                    Spacer()
                    RoundIconButton(symbol: "gobackward.15", label: "Back 15 seconds") { player.skip(-15) }
                    Button {
                        if recorder.isActive {
                            error = "Stop recording before playing a lecture back."
                        } else {
                            player.toggle()
                        }
                    } label: {
                        Image(systemName: player.playing ? "pause.fill" : "play.fill")
                            .font(.system(size: 20, weight: .bold))
                            .foregroundStyle(Theme.accentInk)
                            .frame(width: 52, height: 52)
                            .background(Theme.accent, in: Circle())
                    }
                    .buttonStyle(PressableStyle(scale: 0.92))
                    .accessibilityLabel(player.playing ? "Pause" : "Play")
                    RoundIconButton(symbol: "goforward.15", label: "Forward 15 seconds") { player.skip(15) }
                    Spacer()
                    Button {
                        let t = (player.time).rounded()
                        Task { await patch(["marks": rec.marks + [t]]) }
                    } label: {
                        Image(systemName: "star").font(.system(size: 17, weight: .semibold))
                            .foregroundStyle(Theme.accent).frame(width: 52, height: 32)
                    }
                    .accessibilityLabel("Mark this moment as important")
                }
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
        } else if !rec.parts.isEmpty || rec.status == "empty" {
            Text(rec.parts.isEmpty ? "No audio yet." : rec.parts.contains { $0.status == "recording" } ? "The audio is still uploading."
                 : "The audio for this recording was deleted. The transcript is kept below.")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.55))
                .frame(maxWidth: .infinity)
                .padding(14)
        }
    }

    // MARK: marks and photos

    private func marks(_ rec: FullRecording) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            FieldLabel("Important moments")
            FlowRow(spacing: 8, lineSpacing: 8) {
                ForEach(rec.marks.sorted(), id: \.self) { m in
                    HStack(spacing: 0) {
                        Button { player.seek(max(0, m - 30)) } label: {
                            Label(timestamp(m), systemImage: "star.fill").labelStyle(TightLabel())
                                .padding(.leading, 12).padding(.trailing, 4).frame(minHeight: 36)
                        }
                        .accessibilityLabel("Play from 30 seconds before \(timestamp(m))")
                        Button { Task { await patch(["marks": rec.marks.filter { $0 != m }]) } } label: {
                            Image(systemName: "xmark").font(.system(size: 11, weight: .bold)).opacity(0.6)
                                .frame(width: 30, height: 36)
                        }
                        .accessibilityLabel("Remove the mark at \(timestamp(m))")
                    }
                    .font(.subheadline.weight(.semibold)).monospacedDigit()
                    .foregroundStyle(Theme.accent)
                    .background(Theme.accent.opacity(0.1), in: Capsule())
                    .overlay(Capsule().strokeBorder(Theme.accent.opacity(0.3)))
                }
            }
        }
    }

    private func photos(_ rec: FullRecording) -> some View {
        let current = rec.livePhotos.lastIndex { $0.at_sec <= player.time + 0.5 }
        return VStack(alignment: .leading, spacing: 10) {
            CardTitle(text: "Photos", symbol: "camera")
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(Array(rec.livePhotos.enumerated()), id: \.element.id) { i, p in
                        Button { photo = p } label: {
                            AuthImage(path: "/photos/\(p.id)/image")
                                .frame(width: 144, height: 96)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .strokeBorder(i == current ? Theme.accent : .clear, lineWidth: 2))
                                .overlay(alignment: .bottomLeading) {
                                    Text(timestamp(p.at_sec)).font(.caption2.weight(.semibold)).monospacedDigit()
                                        .foregroundStyle(.white)
                                        .padding(.horizontal, 7).padding(.vertical, 2)
                                        .background(.black.opacity(0.6), in: Capsule())
                                        .padding(5)
                                }
                        }
                        .buttonStyle(PressableStyle(scale: 0.96))
                        .accessibilityLabel(p.caption.flatMap { $0.isEmpty ? nil : $0 } ?? "Photo at \(timestamp(p.at_sec))")
                    }
                }
            }
        }
        .card(padding: 16)
    }

    // MARK: transcript

    private func activeLine(_ rec: FullRecording) -> Int? {
        guard player.playing || player.time > 0 else { return nil }
        return rec.flatLines.lastIndex { $0.start <= player.time + 0.05 }
    }

    private func transcript(_ rec: FullRecording) -> some View {
        let lines = rec.flatLines
        let active = activeLine(rec)
        let speakers = Array(Set(lines.compactMap(\.speaker))).sorted()
        let tones: [Color] = [Theme.accent, Theme.success, Theme.ink.opacity(0.75), Theme.bloom]
        // Group by speaker, and start again where a new part begins.
        var blocks: [(speaker: String?, newPart: Bool, items: [FullRecording.FlatLine])] = []
        for l in lines {
            if let last = blocks.last, last.speaker == l.speaker, last.items.last?.partIndex == l.partIndex {
                blocks[blocks.count - 1].items.append(l)
            } else {
                blocks.append((l.speaker, !blocks.isEmpty && blocks.last?.items.last?.partIndex != l.partIndex, [l]))
            }
        }
        let marks = rec.marks
        return VStack(alignment: .leading, spacing: 12) {
            HStack {
                CardTitle(text: "Transcript")
                Spacer()
                if !lines.isEmpty {
                    Button { withAnimation(.snappy) { fixing.toggle() } } label: {
                        if fixing { Text("Done") } else { Label("Fix typos", systemImage: "pencil") }
                    }
                    .buttonStyle(.ghost)
                }
            }
            if lines.isEmpty {
                transcriptPlaceholder(rec)
            } else {
                Text(fixing ? "Tap a line to correct it." : "Tap a line to play from there. Tap a speaker's name to rename them.")
                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                LazyVStack(alignment: .leading, spacing: 14) {
                    ForEach(Array(blocks.enumerated()), id: \.offset) { _, b in
                        VStack(alignment: .leading, spacing: 2) {
                            if b.newPart {
                                HStack(spacing: 10) {
                                    Rectangle().fill(Theme.line).frame(height: 1)
                                    Text("RECORDING RESUMED").font(.caption2.weight(.semibold)).tracking(0.6).foregroundStyle(Theme.ink.opacity(0.4))
                                        .fixedSize()
                                    Rectangle().fill(Theme.line).frame(height: 1)
                                }
                                .padding(.bottom, 10)
                            }
                            Button {
                                guard let s = b.speaker else { return }
                                newName = rec.speaker_names?[s] ?? ""
                                renaming = s
                            } label: {
                                Text(rec.speakerName(b.speaker).isEmpty ? "Unknown speaker" : rec.speakerName(b.speaker))
                                    .font(.subheadline.weight(.bold))
                                    .foregroundStyle(b.speaker.flatMap { s in speakers.firstIndex(of: s).map { tones[$0 % tones.count] } } ?? Theme.ink.opacity(0.7))
                            }
                            .disabled(b.speaker == nil)
                            .accessibilityHint("Double-tap to rename this speaker")
                            ForEach(b.items) { l in
                                let on = l.id == active
                                let marked = marks.contains { l.start <= $0 && l.start >= $0 - 30 }
                                Button { if fixing { fixLine = l } else { player.seek(l.start) } } label: {
                                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                                        Text(timestamp(l.start)).font(.caption).monospacedDigit()
                                            .foregroundStyle(Theme.ink.opacity(0.45))
                                            .frame(width: 48, alignment: .trailing)
                                        (marked ? Text(Image(systemName: "star.fill")).foregroundStyle(Theme.accent).font(.caption) + Text(" ") : Text(""))
                                        + Text(l.text).foregroundStyle(Theme.ink.opacity(on ? 1 : 0.85))
                                        if fixing {
                                            Spacer(minLength: 0)
                                            Image(systemName: "pencil").font(.caption).foregroundStyle(Theme.accent)
                                        }
                                    }
                                    .font(.body)
                                    .multilineTextAlignment(.leading)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .padding(.horizontal, 6).padding(.vertical, 3)
                                    .background(on ? Theme.accent.opacity(0.15) : .clear, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .id("line-\(l.id)")
                                .accessibilityLabel("\(timestamp(l.start)), \(l.text)")
                                .accessibilityHint(fixing ? "Double-tap to correct this line" : "Double-tap to play from here")
                                .contextMenu {
                                    Button { player.seek(l.start) } label: { Label("Play from here", systemImage: "play") }
                                    Button { fixLine = l } label: { Label("Fix typos", systemImage: "pencil") }
                                    Button { UIPasteboard.general.string = l.text } label: { Label("Copy", systemImage: "doc.on.doc") }
                                    Button { Task { await patch(["marks": rec.marks + [l.start.rounded()]]) } } label: {
                                        Label("Mark as important", systemImage: "star")
                                    }
                                }
                            }
                        }
                    }
                }
            }
        }
        .card(padding: 20)
    }

    @ViewBuilder
    private func transcriptPlaceholder(_ rec: FullRecording) -> some View {
        let s = rec.status
        Group {
            if s == "empty" || s == "recording" {
                Text("The audio is still uploading. The transcript appears here once it's transcribed.")
            } else if let busy = rec.parts.first(where: { $0.status == "transcribing" }) {
                Label("Transcribing on \(MacOwner.mac)… \(busy.progress.map { "\($0)%" } ?? "")", systemImage: "hourglass")
            } else if s == "waiting" {
                Label("Waiting for \(MacOwner.mac). It's transcribed the next time the CourseLoad app is open there and the Mac is plugged in or above 40% battery.",
                      systemImage: "laptopcomputer")
            } else if s == "failed" {
                Label("Transcription failed. Use the retry button above to try again.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Theme.danger)
            } else {
                Text("No speech was found in this recording.")
            }
        }
        .font(.subheadline)
        .foregroundStyle(Theme.ink.opacity(0.6))
    }
}

// MARK: fixing typos

/// Corrects one transcript line, then offers the same correction for the rest of the lecture
/// (LineEditor in TranscriptView.jsx).
private struct FixLineSheet: View {
    let recordingId: String
    let line: FullRecording.FlatLine
    let onListen: () -> Void
    let onChange: (FullRecording) -> Void

    private struct Again: Decodable { var find: String; var replace: String; var lines: Int }
    private struct Fixed: Decodable { var recording: FullRecording; var again: Again? }

    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var busy = false
    @State private var error: String?
    @State private var again: Again?
    @FocusState private var typing: Bool

    private var clean: String { text.split(whereSeparator: \.isWhitespace).joined(separator: " ") }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    if let again { rest(again) } else { editor }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.danger)
                    }
                }
                .padding(20)
            }
            .paperBackground()
            .navigationTitle(again == nil ? "Fix the line at \(timestamp(line.start))" : "Saved")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if again == nil {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { Task { await save(clean) } }.fontWeight(.semibold).disabled(busy || clean.isEmpty)
                    }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .interactiveDismissDisabled(again == nil && clean != line.text && !text.isEmpty)
        .onAppear { text = line.text; typing = true }
    }

    @ViewBuilder private var editor: some View {
        TextField("What was said", text: $text, axis: .vertical)
            .focused($typing)
            .font(.body).foregroundStyle(Theme.ink)
            .padding(14)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
        HStack(spacing: 10) {
            Button(action: onListen) { Label("Listen", systemImage: "play") }.buttonStyle(.ghost)
            if let original = line.original {
                Button { Task { await save(original) } } label: { Label("Put back the original", systemImage: "arrow.uturn.backward") }
                    .buttonStyle(.ghost).disabled(busy)
            }
        }
        if let original = line.original {
            Text("Originally: \(original)").font(.footnote).foregroundStyle(Theme.ink.opacity(0.6))
        }
    }

    @ViewBuilder private func rest(_ a: Again) -> some View {
        let one = a.lines == 1
        Text("“\(a.find)” is in \(a.lines) other \(one ? "line" : "lines"). Change \(one ? "it" : "them") to “\(a.replace)” too?")
            .font(.body).foregroundStyle(Theme.ink)
        Button(one ? "Fix it" : "Fix all \(a.lines)") { Task { await fixRest(a) } }
            .buttonStyle(.primary(fullWidth: true)).disabled(busy)
        Button("No, just that line") { dismiss() }.buttonStyle(.ghost(fullWidth: true))
    }

    private func save(_ value: String) async {
        guard value != line.text else { dismiss(); return }
        guard let api = APIClient.shared, let lineId = line.lineId else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let r = try await api.ok("PATCH", "/recordings/\(recordingId)/lines/\(lineId)", json: ["was": line.text, "text": value]).decode(Fixed.self)
            onChange(r.recording)
            if let more = r.again { typing = false; withAnimation(.snappy) { again = more } } else { dismiss() }
        } catch { self.error = errorText(error) }
    }

    private func fixRest(_ a: Again) async {
        struct Changed: Decodable { var recording: FullRecording }
        guard let api = APIClient.shared else { return }
        busy = true
        error = nil
        defer { busy = false }
        do {
            let r = try await api.ok("POST", "/recordings/\(recordingId)/lines/replace", json: ["find": a.find, "replace": a.replace]).decode(Changed.self)
            onChange(r.recording)
            dismiss()
        } catch { self.error = errorText(error) }
    }
}

// MARK: pieces

struct RecordingStatusPill: View {
    var status: String
    var progress: Int?

    var body: some View {
        let tone: Color? = ["transcribed": Theme.success, "failed": Theme.danger, "transcribing": Theme.accent][status]
        var label = ClassRecording.statusLabels[status] ?? status
        if status == "transcribing", let p = progress, p > 0 { label += " \(p)%" }
        return Text(label)
            .font(.caption.weight(.semibold))
            .foregroundStyle(tone ?? Theme.ink.opacity(0.6))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 10).padding(.vertical, 3)
            .background((tone ?? Theme.ink).opacity(tone == nil ? 0.1 : 0.15), in: Capsule())
    }
}

/// The player's position bar with part breaks, photo ticks and stars for marks.
private struct Scrubber: View {
    var time: Double
    var total: Double
    var marks: [Double]
    var photos: [Double]
    var breaks: [Double]
    var onSeek: (Double) -> Void
    @State private var dragging: Double?

    /// The thumb's radius. The track runs between the thumb's centers at 0 and at
    /// the end, so the thumb never pokes past the track onto the time labels.
    private let r: CGFloat = 8

    var body: some View {
        GeometryReader { g in
            let w = max(1, g.size.width - r * 2)
            let frac = total > 0 ? min(1, (dragging ?? time) / total) : 0
            let x = { (t: Double) -> CGFloat in r + w * CGFloat(t / max(total, 0.1)) }
            ZStack(alignment: .leading) {
                Capsule().fill(Theme.ink.opacity(0.14)).frame(width: w, height: 6).offset(x: r)
                Capsule().fill(Theme.accent).frame(width: max(6, w * frac), height: 6).offset(x: r)
                ForEach(breaks, id: \.self) { b in
                    Rectangle().fill(Theme.ink.opacity(0.4)).frame(width: 2, height: 10).offset(x: x(b) - 1, y: -8)
                }
                ForEach(photos, id: \.self) { p in
                    RoundedRectangle(cornerRadius: 1).fill(Theme.ink.opacity(0.5)).frame(width: 5, height: 5)
                        .offset(x: x(p) - 2.5, y: -9)
                }
                ForEach(marks, id: \.self) { m in
                    Image(systemName: "star.fill").font(.system(size: 8)).foregroundStyle(Theme.accent)
                        .offset(x: x(m) - 4, y: -10)
                }
                Circle().fill(Theme.accent).frame(width: r * 2, height: r * 2)
                    .shadow(color: Theme.shadow.opacity(0.25), radius: 3, y: 1)
                    .offset(x: w * frac)
            }
            .frame(height: 32)
            .contentShape(Rectangle())
            .gesture(DragGesture(minimumDistance: 0)
                .onChanged { v in dragging = max(0, min(1, (v.location.x - r) / w)) * total }
                .onEnded { v in
                    onSeek(max(0, min(1, (v.location.x - r) / w)) * total)
                    dragging = nil
                })
        }
        .frame(height: 32)
        .accessibilityElement()
        .accessibilityLabel("Position")
        .accessibilityValue("\(timestamp(time)) of \(timestamp(total))")
        .accessibilityAdjustableAction { dir in
            onSeek(time + (dir == .increment ? 15 : -15))
        }
    }
}

/// An image from the API, fetched with the sign-in header.
struct AuthImage: View {
    var path: String
    var contentMode: ContentMode = .fill
    @State private var image: UIImage?
    @State private var failed = false

    private static let cache = NSCache<NSString, UIImage>()

    var body: some View {
        ZStack {
            if contentMode == .fill || image == nil { Theme.wash }
            if let image {
                Image(uiImage: image).resizable().aspectRatio(contentMode: contentMode)
            } else if failed {
                Image(systemName: "photo").foregroundStyle(Theme.ink.opacity(0.35))
            } else {
                ProgressView()
            }
        }
        .task(id: path) {
            if let c = Self.cache.object(forKey: path as NSString) { image = c; return }
            guard let api = APIClient.shared, let r = try? await api.ok("GET", path), let img = UIImage(data: r.data) else {
                failed = true
                return
            }
            Self.cache.setObject(img, forKey: path as NSString)
            image = img
        }
    }
}

struct SharedFile: Identifiable {
    let url: URL
    var id: String { url.path }
}

struct ActivitySheet: UIViewControllerRepresentable {
    var items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ vc: UIActivityViewController, context: Context) {}
}

/// Title, class, date and type (EditDialog in RecordingDetail.jsx).
struct RecordingEditSheet: View {
    var recording: FullRecording
    var onSave: ([String: Any]) -> Void
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var title = ""
    @State private var classId = ""
    @State private var date = Date()
    @State private var kind = "lecture"
    @State private var loaded = false

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    InputField(label: "Title", text: $title)
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Class")
                        Menu {
                            Button("No class") { classId = "" }
                            ForEach(store.classes) { c in
                                Button(c.name + (c.archived == true ? " (archived)" : "")) { classId = c.id }
                            }
                        } label: {
                            HStack {
                                Text(store.klass(classId)?.name ?? "No class").foregroundStyle(Theme.ink)
                                Spacer()
                                Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                            }
                            .modifier(InputFieldStyle(focused: false))
                        }
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Date")
                        DatePicker("Date", selection: $date, displayedComponents: .date)
                            .labelsHidden()
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        FieldLabel("Type")
                        PillSegmented(selection: $kind, options: FullRecording.kinds.map { ($0.0, $0.1) })
                    }
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle("Edit recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(["title": title, "class_id": classId.isEmpty ? NSNull() : classId,
                                "date": Day.string(date), "kind": kind])
                        dismiss()
                    }
                    .fontWeight(.semibold)
                }
            }
        }
        .presentationDetents([.medium, .large])
        .presentationBackground(Theme.surface)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            title = recording.title
            classId = recording.class_id ?? ""
            date = Day.date(recording.date) ?? Date()
            kind = recording.kind
        }
    }
}

/// One photo, big: swipe between them, caption it, play from that moment, share or delete it.
struct PhotoViewer: View {
    var recording: FullRecording
    var start: FullRecording.Photo
    var onSeek: (Double) -> Void
    var onChange: () async -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var current: String = ""
    @State private var captions: [String: String] = [:]
    @State private var deleting = false
    @State private var shareItem: SharedFile?

    private var photos: [FullRecording.Photo] { recording.livePhotos }
    private var photo: FullRecording.Photo? { photos.first { $0.id == current } }

    var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                TabView(selection: $current) {
                    ForEach(photos) { p in
                        AuthImage(path: "/photos/\(p.id)/image", contentMode: .fit)
                            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                            .padding(.horizontal, 16)
                            .tag(p.id)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: photos.count > 1 ? .always : .never))
                if let p = photo {
                    TextField("", text: Binding(get: { captions[p.id] ?? p.caption ?? "" }, set: { captions[p.id] = $0 }),
                              prompt: Text("Add a caption").foregroundStyle(Theme.ink.opacity(0.35)))
                        .submitLabel(.done)
                        .onSubmit { Task { await saveCaption(p) } }
                        .modifier(InputFieldStyle(focused: false))
                        .padding(.horizontal, 16)
                    HStack(spacing: 8) {
                        Button { onSeek(max(0, p.at_sec - 15)) } label: { Label("Play from here", systemImage: "play.fill") }
                            .buttonStyle(.primary(fullWidth: true))
                        Button { Task { await sharePhoto(p) } } label: { Image(systemName: "square.and.arrow.up").frame(width: 24) }
                            .buttonStyle(.ghost)
                            .accessibilityLabel("Share photo")
                        Button { deleting = true } label: { Image(systemName: "trash").frame(width: 24) }
                            .buttonStyle(.danger)
                            .accessibilityLabel("Delete photo")
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.bottom, 12)
            .background(Theme.surface)
            .navigationTitle(photo.map { "Photo at \(timestamp($0.at_sec))" } ?? "Photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        Task {
                            for p in photos where captions[p.id] != nil { await saveCaption(p) }
                            dismiss()
                        }
                    }
                    .fontWeight(.semibold)
                }
            }
            .confirmationDialog("Delete this photo?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    Task {
                        if let p = photo { _ = try? await APIClient.shared?.ok("DELETE", "/photos/\(p.id)") }
                        await onChange()
                        dismiss()
                    }
                }
            }
            .sheet(item: $shareItem) { ActivitySheet(items: [$0.url]) }
        }
        .presentationBackground(Theme.surface)
        .onAppear { if current.isEmpty { current = start.id } }
    }

    private func saveCaption(_ p: FullRecording.Photo) async {
        guard let c = captions[p.id], c != (p.caption ?? "") else { return }
        _ = try? await APIClient.shared?.ok("PATCH", "/photos/\(p.id)", json: ["caption": c])
        await onChange()
    }

    private func sharePhoto(_ p: FullRecording.Photo) async {
        guard let r = try? await APIClient.shared?.ok("GET", "/photos/\(p.id)/image") else { return }
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("Lecture photo \(timestamp(p.at_sec).replacingOccurrences(of: ":", with: ".")).jpg")
        try? r.data.write(to: url)
        shareItem = SharedFile(url: url)
    }
}
