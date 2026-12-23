import SwiftUI
import AVFoundation
import UniformTypeIdentifiers

// Every recording (pages/Recordings.jsx and components/RecordingList.jsx), a
// lecture that wasn't recorded (pages/Lecture.jsx), and uploading audio from
// Files (components/UploadRecording.jsx).

/// A lecture from a class's schedule that has no recording yet.
struct MissedLectureRoute: Hashable {
    var classId: String
    var date: String
    var number: Int?
}

/// "Lecture 3", "Review session" or "Recording" (recordingTitle in lib/lectures.js).
func recordingTitle(_ klass: ClassInfo?, _ term: TermInfo?, date: String, kind: String) -> String {
    if kind == "review" { return "Review session" }
    if kind != "lecture" { return "Recording" }
    let n = klass.flatMap { k in Lectures.dates(k, term).first { $0.date == date }?.number }
    return n.map { "Lecture \($0)" } ?? "Lecture"
}

// MARK: list

struct RecordingsSheet: View {
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @Environment(\.dismiss) private var dismiss
    @State private var rows: [ClassRecording]?
    @State private var classId = ""
    @State private var text = ""
    @State private var uploading = false

    private var shown: [ClassRecording] {
        let visible = Set(store.visibleClasses.map(\.id))
        let q = text.trimmingCharacters(in: .whitespaces).lowercased()
        return (rows ?? []).filter { r in
            if !classId.isEmpty { return r.class_id == classId }
            if let c = r.class_id, !visible.contains(c) { return false }
            return q.isEmpty || r.title.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: Space.card) {
                    HStack(spacing: 10) {
                        Menu {
                            Button("All classes") { classId = "" }
                            ForEach(store.visibleClasses) { c in Button(c.name) { classId = c.id } }
                        } label: {
                            HStack(spacing: 6) {
                                Text(store.klass(classId)?.name ?? "All classes").lineLimit(1)
                                Image(systemName: "chevron.down").font(.caption.weight(.semibold))
                            }
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(Theme.ink)
                            .padding(.horizontal, 14).frame(height: 44)
                            .background(Theme.surface, in: Capsule())
                            .overlay(Capsule().strokeBorder(Theme.line))
                        }
                        HStack(spacing: 6) {
                            Image(systemName: "magnifyingglass").foregroundStyle(Theme.ink.opacity(0.4))
                            TextField("", text: $text, prompt: Text("Filter by title").foregroundStyle(Theme.ink.opacity(0.4)))
                                .submitLabel(.search)
                        }
                        .padding(.horizontal, 14).frame(height: 44)
                        .background(Theme.surface, in: Capsule())
                        .overlay(Capsule().strokeBorder(Theme.line))
                    }

                    if rows == nil {
                        ProgressView().frame(maxWidth: .infinity).padding(.top, 40)
                    } else if shown.isEmpty {
                        EmptyStateView(symbol: "waveform", title: "No recordings yet",
                                       message: "Record a lecture on the Record tab, or upload a Voice Memo.")
                            .card()
                    } else {
                        LazyVStack(spacing: 8) {
                            ForEach(shown) { r in
                                Button {
                                    dismiss()
                                    router.push(LectureRoute(id: r.id))
                                } label: { RecordingListRow(recording: r, klass: store.klass(r.class_id)) }
                                .buttonStyle(PressableStyle(scale: 0.98))
                            }
                        }
                    }
                }
                .padding(16)
            }
            .paperBackground()
            .navigationTitle("Recordings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                ToolbarItem(placement: .primaryAction) {
                    Button("Upload") { uploading = true }.fontWeight(.semibold)
                }
            }
            .refreshable { await load() }
            .task { await poll() }
            .sheet(isPresented: $uploading) {
                UploadAudioSheet(defaultClassId: classId.isEmpty ? nil : classId) { id in
                    dismiss()
                    router.push(LectureRoute(id: id))
                }
            }
        }
        .presentationBackground(Theme.paper)
    }

    private func load() async {
        rows = try? await APIClient.shared?.get("/recordings", as: [ClassRecording].self) ?? rows ?? []
        if rows == nil { rows = [] }
    }

    /// Checks again every 15 seconds while anything is uploading or being transcribed.
    private func poll() async {
        while !Task.isCancelled {
            await load()
            guard (rows ?? []).contains(where: { FullRecording.busy.contains($0.status) }) else { return }
            try? await Task.sleep(for: .seconds(15))
        }
    }
}

struct RecordingListRow: View {
    var recording: ClassRecording
    var klass: ClassInfo?

    var body: some View {
        let r = recording
        let color = klass.map { Color(hex: $0.color) } ?? Theme.ink.opacity(0.5)
        let kind = r.kind == "review" ? "Review" : r.kind == "other" ? "Other" : nil
        let meta = [Day.format(r.date, "EEEMMMd"), klass?.name ?? "No class", lectureLength(r.duration_sec ?? 0),
                    (r.parts_count ?? 0) > 1 ? "\(r.parts_count!) parts" : "", kind ?? ""]
            .filter { !$0.isEmpty }.joined(separator: " · ")
        return HStack(spacing: 12) {
            Image(systemName: "waveform")
                .font(.system(size: 16, weight: .semibold))
                .foregroundStyle(color)
                .frame(width: 40, height: 40)
                .background(color.opacity(0.13), in: Circle())
            VStack(alignment: .leading, spacing: 3) {
                Text(r.title.isEmpty ? "Untitled recording" : r.title)
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                Text(meta).font(.caption).foregroundStyle(Theme.ink.opacity(0.55)).lineLimit(1)
                RecordingStatusPill(status: r.status, progress: r.progress)
            }
            Spacer(minLength: 4)
            if r.summary_status == "done" {
                Image(systemName: "sparkles").font(.caption).foregroundStyle(Theme.accent)
                    .accessibilityLabel("Has a summary")
            }
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.3))
        }
        .padding(.horizontal, 14).padding(.vertical, 12)
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(Theme.line))
        .accessibilityElement(children: .combine)
    }
}

// MARK: a lecture with no recording

struct MissedLecturePage: View {
    var route: MissedLectureRoute
    @EnvironmentObject var store: Store
    @EnvironmentObject var router: Router
    @EnvironmentObject var model: AppModel
    @State private var uploading = false
    @State private var redirected = false

    private var klass: ClassInfo? { store.klass(route.classId) }
    private var title: String { route.number.map { "Lecture \($0)" } ?? "Lecture" }
    private var today: String { Day.today }

    var body: some View {
        ScrollView {
            if let klass {
                let color = Color(hex: klass.color)
                let future = route.date > today
                let isToday = route.date == today
                VStack(alignment: .leading, spacing: Space.card) {
                    VStack(alignment: .leading, spacing: 0) {
                        Rectangle().fill(color).frame(height: 8)
                        VStack(alignment: .leading, spacing: Space.subtitle) {
                            VStack(alignment: .leading, spacing: Space.eyebrow) {
                                Eyebrow("\(klass.name) · Lecture", color: color)
                                Text(title).displayFont(32, relativeTo: .largeTitle).foregroundStyle(Theme.ink)
                                    .accessibilityAddTraits(.isHeader)
                            }
                            FlowRow(spacing: 10, lineSpacing: 6) {
                                Text(Day.format(route.date, "EEEEMMMMdyyyy"))
                                if let s = Day.time(klass.start_time) {
                                    Label(s + (Day.time(klass.end_time).map { " to \($0)" } ?? ""), systemImage: "clock")
                                        .labelStyle(TightLabel())
                                }
                                let place = [klass.location, klass.room].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " ")
                                if !place.isEmpty { Label(place, systemImage: "mappin").labelStyle(TightLabel()) }
                                Text(future ? "Upcoming" : "Not recorded")
                                    .font(.caption.weight(.semibold)).foregroundStyle(Theme.ink.opacity(0.55))
                                    .padding(.horizontal, 10).padding(.vertical, 3)
                                    .background(Theme.ink.opacity(0.06), in: Capsule())
                            }
                            .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.6))
                            if !future {
                                HStack(spacing: 8) {
                                    if isToday {
                                        Button {
                                            model.recordClass = route.classId
                                            model.tab = .record
                                        } label: { Label("Record", systemImage: "mic.fill") }
                                            .buttonStyle(.primary(fullWidth: true))
                                    }
                                    if isToday {
                                        Button { uploading = true } label: { Label("Upload audio", systemImage: "square.and.arrow.up") }
                                            .buttonStyle(.ghost(fullWidth: true))
                                    } else {
                                        Button { uploading = true } label: { Label("Upload audio", systemImage: "square.and.arrow.up") }
                                            .buttonStyle(.primary(fullWidth: true))
                                    }
                                }
                                .padding(.top, Space.actions - Space.subtitle)
                            }
                        }
                        .padding(20)
                    }
                    .background(Theme.surface)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                    .card(padding: 0)

                    Text(future
                         ? "This lecture hasn't happened yet. On the day, record it on the Record tab."
                         : isToday
                         ? "Record it on the Record tab, or upload audio afterwards. The transcript and summary will appear here."
                         : "This lecture wasn't recorded. If you have audio from it (a Voice Memo, a classmate's recording), upload it and the transcript and summary will appear here.")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .card(padding: 20)
                    LectureNoteCard(classId: route.classId, date: route.date)
                }
                .pageInsets()
            } else {
                EmptyStateView(symbol: "questionmark", title: "Class not found", message: "It may have been deleted.").card().padding(16)
            }
        }
        .paperBackground()
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(Theme.paper, for: .navigationBar)
        .dockSpace()
        .task { await redirectIfRecorded() }
        .sheet(isPresented: $uploading) {
            UploadAudioSheet(defaultClassId: route.classId, defaultDate: route.date, defaultTitle: title) { id in
                replace(with: id)
            }
        }
    }

    /// Recorded meanwhile (on the Mac, or by an upload): show that recording instead.
    private func redirectIfRecorded() async {
        guard !redirected, let recs = try? await APIClient.shared?.get(
            "/recordings", query: ["class_id": route.classId, "date_from": route.date, "date_to": route.date], as: [ClassRecording].self),
              let best = recs.max(by: { ($0.duration_sec ?? 0) < ($1.duration_sec ?? 0) }) else { return }
        redirected = true
        replace(with: best.id)
    }

    private func replace(with id: String) {
        let tab = model.tab
        var p = router.paths[tab] ?? NavigationPath()
        if !p.isEmpty { p.removeLast() }
        p.append(LectureRoute(id: id))
        router.paths[tab] = p
    }
}

// MARK: upload

/// Sends a file as a new part of a recording: create the part, send it in 8 MB
/// pieces, then finish it so the Mac picks it up (uploadAudioFile in lib/recordingApi.js).
/// A lost reply is safe: the server takes a re-sent last piece, and on 409 says which it expects.
enum AudioFileUpload {
    static let pieceBytes = 8 * 1024 * 1024

    static func send(_ file: URL, name: String, recordingId: String, duration: Double, startedAt: Date,
                     partId: String?, onPart: (String) -> Void, onProgress: @escaping (Double) -> Void) async throws {
        guard let api = APIClient.shared else { throw APIError.offline }
        var pid = partId
        if pid == nil {
            let type = UTType(filenameExtension: file.pathExtension)?.preferredMIMEType ?? ""
            let r = try await api.ok("POST", "/recordings/\(recordingId)/parts", json: [
                "source": "upload", "original_name": name, "content_type": type, "started_at": ServerDate.iso(startedAt),
            ])
            guard let id = r.dict["id"] as? String else { throw APIError.http(500, "The server didn't create the part") }
            pid = id
            onPart(id)
        }
        guard let pid else { return }
        let size = (try? FileManager.default.attributesOfItem(atPath: file.path)[.size] as? NSNumber)?.intValue ?? 0
        let count = max(1, Int((Double(size) / Double(pieceBytes)).rounded(.up)))
        let fh = try FileHandle(forReadingFrom: file)
        defer { try? fh.close() }
        var index = 0
        var tries = 0
        while index < count {
            try fh.seek(toOffset: UInt64(index * pieceBytes))
            let data = try fh.read(upToCount: pieceBytes) ?? Data()
            let r = try await api.send("PUT", "/parts/\(pid)/chunks/\(index)", body: data)
            if r.status == 200 {
                index += 1
                tries = 0
                onProgress(Double(index) / Double(count))
            } else if r.status == 409, let expected = r.dict["expected"] as? Int {
                index = expected
            } else if r.status == 409 {
                break // already finished
            } else {
                tries += 1
                if tries > 3 { throw APIError.http(r.status, r.detail.isEmpty ? "Upload failed" : r.detail) }
                try await Task.sleep(for: .seconds(Double(tries)))
            }
        }
        try await api.ok("POST", "/parts/\(pid)/finish", json: ["duration_sec": duration > 0 ? duration as Any : NSNull()])
    }
}

/// Upload a Voice Memo or any audio or video file: a new recording, another part
/// of one from the same day, or (with recordingId) the next part of that recording.
struct UploadAudioSheet: View {
    var recordingId: String? = nil
    var defaultClassId: String? = nil
    var defaultDate: String? = nil
    var defaultTitle: String? = nil
    var onDone: (String) -> Void

    @EnvironmentObject var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var picking = false
    @State private var file: URL?
    @State private var fileName = ""
    @State private var fileSize = 0
    @State private var duration: Double = 0
    @State private var classId = ""
    @State private var date = Date()
    @State private var title = ""
    @State private var kind = "lecture"
    @State private var sameDay: [ClassRecording] = []
    @State private var target = "new"
    @State private var progress: Double?
    @State private var error: String?
    @State private var resumeRecording: String?
    @State private var resumePart: String?
    @State private var loaded = false

    private var classes: [ClassInfo] { store.classes.filter { $0.archived != true || $0.id == defaultClassId } }
    private var busy: Bool { progress != nil }
    private var dateString: String { Day.string(date) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Button { picking = true } label: {
                        HStack(spacing: 12) {
                            Image(systemName: "waveform.badge.plus").font(.system(size: 22)).foregroundStyle(Theme.accent)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(file == nil ? "Choose an audio or video file" : fileName)
                                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink).lineLimit(1)
                                Text(file == nil ? "Voice Memos (m4a), mp3, wav, mov, mp4 and more"
                                     : [lectureLength(duration), String(format: "%.1f MB", Double(fileSize) / 1_048_576)].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                            }
                            Spacer(minLength: 0)
                        }
                        .padding(16)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .background(Theme.wash.opacity(0.4), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(Theme.line, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4])))
                    }
                    .buttonStyle(PressableStyle(scale: 0.98))
                    .disabled(busy)

                    if recordingId == nil && file != nil { details }

                    if let progress {
                        VStack(alignment: .leading, spacing: 6) {
                            ProgressView(value: progress).tint(Theme.accent)
                            Text("Uploading… \(Int(progress * 100))%. Keep the app open.")
                                .font(.caption).foregroundStyle(Theme.ink.opacity(0.55))
                        }
                    }
                    if let error {
                        Label(error, systemImage: "exclamationmark.triangle").font(.subheadline).foregroundStyle(Theme.danger)
                    }
                    Button { Task { await submit() } } label: {
                        Label(error != nil && resumeRecording != nil ? "Try again" : "Upload", systemImage: "square.and.arrow.up")
                    }
                    .buttonStyle(.primary(fullWidth: true))
                    .disabled(file == nil || busy)
                    Text("It's transcribed on \(MacOwner.mac) the next time the CourseLoad app is open there.")
                        .font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                }
                .padding(16)
            }
            .background(Theme.surface)
            .navigationTitle(recordingId != nil ? "Add audio" : defaultDate != nil && defaultTitle != nil ? "Upload \(defaultTitle!)" : "Upload a recording")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() }.disabled(busy) }
            }
            .fileImporter(isPresented: $picking, allowedContentTypes: [.audio, .movie, .audiovisualContent]) { result in
                if case .success(let url) = result { Task { await pick(url) } }
            }
            .task(id: "\(classId)|\(dateString)|\(file?.path ?? "")") { await loadSameDay() }
        }
        .presentationBackground(Theme.surface)
        .interactiveDismissDisabled(busy)
        .onAppear {
            guard !loaded else { return }
            loaded = true
            classId = defaultClassId ?? ""
            if let d = defaultDate.flatMap(Day.date) { date = d }
            title = defaultTitle ?? ""
        }
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Class")
                    Menu {
                        Button("No class") { setClass("") }
                        ForEach(classes) { c in Button(c.name) { setClass(c.id) } }
                    } label: {
                        HStack {
                            Text(store.klass(classId)?.name ?? "No class").foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer(minLength: 2)
                            Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                        }
                        .modifier(InputFieldStyle(focused: false))
                    }
                    .disabled(busy)
                }
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Date")
                    DatePicker("Date", selection: $date, displayedComponents: .date).labelsHidden().disabled(busy)
                        .frame(minHeight: 48)
                }
            }
            if !sameDay.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Add to")
                    Menu {
                        Button("A new recording") { target = "new" }
                        ForEach(sameDay) { r in Button("Part \((r.parts_count ?? 0) + 1) of \"\(r.title)\"") { target = r.id } }
                    } label: {
                        HStack {
                            Text(target == "new" ? "A new recording" : sameDay.first { $0.id == target }.map { "Part \(($0.parts_count ?? 0) + 1) of \"\($0.title)\"" } ?? "A new recording")
                                .foregroundStyle(Theme.ink).lineLimit(1)
                            Spacer()
                            Image(systemName: "chevron.up.chevron.down").font(.caption).foregroundStyle(Theme.ink.opacity(0.5))
                        }
                        .modifier(InputFieldStyle(focused: false))
                    }
                    .disabled(busy)
                }
            }
            if target == "new" {
                InputField(label: "Title", text: $title, prompt: "Lecture title").disabled(busy)
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Type")
                    PillSegmented(selection: Binding(get: { kind }, set: { k in
                        if title.isEmpty || title == titleFor(classId, kind) { title = titleFor(classId, k) }
                        kind = k
                    }), options: FullRecording.kinds.map { ($0.0, $0.1) })
                    .disabled(busy)
                }
            }
        }
    }

    private func titleFor(_ cid: String, _ k: String, _ d: String? = nil) -> String {
        let c = store.klass(cid)
        return recordingTitle(c, store.terms.first { $0.name == c?.term }, date: d ?? dateString, kind: k)
    }

    private func setClass(_ id: String) {
        classId = id
        title = titleFor(id, kind)
    }

    /// Copies the picked file in (Files may only lend it), reads its length and
    /// guesses the class and day from when it was recorded.
    private func pick(_ url: URL) async {
        error = nil
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("uploads", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let copy = dir.appendingPathComponent(UUID().uuidString + "." + url.pathExtension)
        do {
            try FileManager.default.copyItem(at: url, to: copy)
        } catch {
            self.error = "Couldn't read that file."
            return
        }
        let attrs = try? FileManager.default.attributesOfItem(atPath: copy.path)
        let modified = (try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? (attrs?[.modificationDate] as? Date) ?? Date()
        let length = (try? await AVURLAsset(url: copy).load(.duration).seconds).flatMap { $0.isFinite ? $0 : nil } ?? 0
        file = copy
        fileName = url.lastPathComponent
        fileSize = (attrs?[.size] as? NSNumber)?.intValue ?? 0
        duration = length
        resumeRecording = nil
        resumePart = nil
        if recordingId != nil { return }
        if defaultDate != nil {
            if title.isEmpty { title = defaultTitle ?? titleFor(classId, kind) }
            return
        }
        // Voice Memos are saved when recording stops, so match the class at the start.
        let started = modified.addingTimeInterval(-length)
        let guess = Schedule.classMeeting(at: started, in: classes)?.id ?? defaultClassId ?? ""
        classId = guess
        date = started
        title = titleFor(guess, kind, Day.string(started))
    }

    /// Recordings from that class and day, so a second file can join one.
    private func loadSameDay() async {
        guard recordingId == nil, file != nil else { return }
        var q = ["date_from": dateString, "date_to": dateString]
        if !classId.isEmpty { q["class_id"] = classId }
        let recs = (try? await APIClient.shared?.get("/recordings", query: q, as: [ClassRecording].self)) ?? []
        sameDay = recs.filter { classId.isEmpty ? $0.class_id == nil : true }
        if target != "new" && !sameDay.contains(where: { $0.id == target }) { target = "new" }
    }

    private func submit() async {
        guard let file, let api = APIClient.shared else { return }
        error = nil
        progress = 0
        do {
            var rid = resumeRecording ?? recordingId ?? (target != "new" ? target : nil)
            if rid == nil {
                let t = title.trimmingCharacters(in: .whitespaces)
                let r = try await api.ok("POST", "/recordings", json: [
                    "class_id": classId.isEmpty ? NSNull() : classId as Any, "title": t.isEmpty ? titleFor(classId, kind) : t,
                    "kind": kind, "date": dateString,
                ])
                rid = r.dict["id"] as? String
            }
            guard let rid else { throw APIError.http(500, "The server didn't create the recording") }
            resumeRecording = rid
            let modified = (try? FileManager.default.attributesOfItem(atPath: file.path)[.modificationDate] as? Date) ?? Date()
            try await AudioFileUpload.send(file, name: fileName, recordingId: rid, duration: duration,
                                           startedAt: modified.addingTimeInterval(-duration), partId: resumePart,
                                           onPart: { resumePart = $0 }, onProgress: { p in progress = p })
            try? FileManager.default.removeItem(at: file)
            store.say("Uploaded \(fileName)")
            dismiss()
            onDone(rid)
        } catch {
            progress = nil
            self.error = (error as? LocalizedError)?.errorDescription ?? "Upload failed."
        }
    }
}
