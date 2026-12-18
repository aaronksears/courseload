import SwiftUI

struct RecordView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var uploader: Uploader

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 16) {
                    if recorder.isActive {
                        RecordingPanel()
                    } else {
                        if let done = recorder.justFinished { SavedCard(journal: done) }
                        StartCard()
                    }
                    UploadStatusRow()
                }
                .padding()
            }
            .background(Theme.paper.ignoresSafeArea())
            .navigationTitle(recorder.isActive ? "Recording" : "Record")
            .refreshable { await model.refresh() }
        }
    }
}

/// Pick the class and start.
private struct StartCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var recorder: Recorder
    @State private var classId = ""
    @State private var kind = "lecture"
    @State private var title = ""
    @State private var titleTouched = false
    @State private var addTo = "new"
    @State private var busy = false
    @State private var error: String?
    @State private var guessed = false

    private var klass: ClassInfo? { model.classInfo(classId.isEmpty ? nil : classId) }
    private var today: String { ServerDate.dayString(Date()) }
    private var sameDay: [RecordingSummary] {
        model.recordings.filter { $0.date == today && ($0.class_id ?? "") == classId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if let now = Schedule.classMeeting(at: Date(), in: model.activeClasses) {
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: now.color)).frame(width: 10, height: 10)
                    Text("Meeting now: **\(now.name)** · \(Schedule.timeRange(now))")
                        .font(.subheadline)
                }
            }
            Picker("Class", selection: $classId) {
                Text("No class").tag("")
                ForEach(model.activeClasses) { c in Text(c.name).tag(c.id) }
            }
            .pickerStyle(.menu)
            .frame(maxWidth: .infinity, alignment: .leading)

            Picker("Kind", selection: $kind) {
                Text("Lecture").tag("lecture")
                Text("Review").tag("review")
                Text("Other").tag("other")
            }
            .pickerStyle(.segmented)

            if !sameDay.isEmpty {
                Picker("Save to", selection: $addTo) {
                    Text("A new recording").tag("new")
                    ForEach(sameDay) { r in Text("Add to today's \(r.title)").tag(r.id) }
                }
                .pickerStyle(.menu)
            }
            if addTo == "new" {
                TextField("Title", text: $title, onEditingChanged: { if $0 { titleTouched = true } })
                    .textFieldStyle(.roundedBorder)
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }

            Button {
                Task { await start() }
            } label: {
                HStack {
                    Image(systemName: "record.circle.fill")
                    Text(busy ? "Starting…" : "Start recording").bold()
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background(Theme.record, in: Capsule())
                .foregroundStyle(.white)
            }
            .disabled(busy)

            Text("Recording keeps going with the screen off, and saves on your phone first, so it works with no signal.")
                .font(.footnote).foregroundStyle(.secondary)
        }
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
        .onAppear(perform: guess)
        .onChange(of: model.classes) { _, _ in guess() }
        .onChange(of: model.recordClass) { _, _ in takeHint() }
        .onChange(of: classId) { _, _ in addTo = "new"; autoTitle() }
        .onChange(of: kind) { _, _ in autoTitle() }
        .onChange(of: model.terms) { _, _ in autoTitle() }
    }

    private func guess() {
        if !guessed, !model.classes.isEmpty {
            guessed = true
            classId = Schedule.classMeeting(at: Date(), in: model.activeClasses)?.id ?? ""
        }
        takeHint()
        autoTitle()
    }

    /// A lecture page's Record button names its class.
    private func takeHint() {
        guard let id = model.recordClass, !recorder.isActive else { return }
        model.recordClass = nil
        classId = id
    }

    private func autoTitle() {
        if !titleTouched { title = Schedule.title(for: klass, kind: kind, terms: model.terms) }
    }

    private func start() async {
        busy = true
        error = nil
        let name = klass?.name ?? "No class"
        let target: RecordTarget
        if addTo != "new", let r = sameDay.first(where: { $0.id == addTo }) {
            target = RecordTarget(recordingId: r.id, newRecording: nil, title: r.title, className: name, colorHex: klass?.color ?? "")
        } else {
            let t = title.trimmingCharacters(in: .whitespaces).isEmpty ? Schedule.title(for: klass, kind: kind, terms: model.terms) : title
            target = RecordTarget(recordingId: nil,
                                  newRecording: NewRecording(classId: klass?.id, title: t, kind: kind, date: today),
                                  title: t, className: name, colorHex: klass?.color ?? "")
        }
        do {
            try await recorder.start(target)
            titleTouched = false
            if AppModel.startInDarkRoom { model.darkRoom = true }
        } catch {
            self.error = error.localizedDescription
        }
        busy = false
    }
}

/// Timer, meter and controls while recording.
struct RecordingPanel: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var recorder: Recorder
    @State private var confirmStop = false

    var body: some View {
        VStack(spacing: 18) {
            if let t = recorder.target {
                VStack(spacing: 4) {
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: t.colorHex)).frame(width: 10, height: 10)
                        Text(t.className).font(.headline)
                    }
                    Text(t.title).font(.subheadline).foregroundStyle(.secondary)
                }
            }
            Text(Clock.format(recorder.elapsed))
                .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(recorder.state == .recording ? Theme.ink : .secondary)
            LevelBars(levels: recorder.levels, color: recorder.state == .recording ? Theme.danger : .gray)
                .frame(height: 44)
            Text(statusText).font(.footnote).foregroundStyle(.secondary).multilineTextAlignment(.center)
            if let notice = recorder.notice {
                Text(notice).font(.footnote).foregroundStyle(Theme.danger).multilineTextAlignment(.center)
            }

            Button {
                recorder.mark()
            } label: {
                Label(recorder.marks.isEmpty ? "Mark important" : "Mark important (\(recorder.marks.count))", systemImage: "star.fill")
                    .bold().frame(maxWidth: .infinity).padding(.vertical, 14)
                    .background(Theme.accent, in: Capsule()).foregroundStyle(Theme.accentInk)
            }

            HStack(spacing: 12) {
                Button {
                    recorder.state == .recording ? recorder.pause() : recorder.resume()
                } label: {
                    Label(recorder.state == .recording ? "Pause" : "Resume",
                          systemImage: recorder.state == .recording ? "pause.fill" : "play.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.surface, in: Capsule()).overlay(Capsule().stroke(Theme.line))
                }
                Button {
                    model.darkRoom = true
                } label: {
                    Label("Dark room", systemImage: "moon.fill")
                        .frame(maxWidth: .infinity).padding(.vertical, 12)
                        .background(Theme.surface, in: Capsule()).overlay(Capsule().stroke(Theme.line))
                }
            }
            .foregroundStyle(Theme.ink)

            Button(role: .destructive) {
                confirmStop = true
            } label: {
                Label("Stop", systemImage: "stop.fill").frame(maxWidth: .infinity).padding(.vertical, 12)
            }
            .confirmationDialog("Stop recording?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Stop and save", role: .destructive) { recorder.stop() }
                Button("Keep recording", role: .cancel) {}
            } message: {
                Text("It uploads to CourseLoad when you have a connection. You can add whiteboard photos after class.")
            }
        }
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
    }

    private var statusText: String {
        switch recorder.state {
        case .recording: return "You can lock your phone. Recording keeps going, and the lock screen shows the timer."
        case .paused: return "Paused. Nothing is recorded until you resume."
        case .interrupted: return "Paused by another app."
        case .idle: return ""
        }
    }
}

/// After stopping: saved, and a nudge to add photos once it's uploaded.
private struct SavedCard: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var uploader: Uploader
    @EnvironmentObject var recorder: Recorder
    let journal: PartJournal
    @State private var showPhotos = false

    private var recordingId: String? {
        uploader.journal(journal.id)?.recordingId ?? uploader.serverRecordingId(for: journal.target)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(Theme.accent)
                Text("Saved \(Clock.format(journal.durationSec)) of \(journal.target.className)").bold()
                Spacer()
                Button { recorder.justFinished = nil } label: { Image(systemName: "xmark").foregroundStyle(.secondary) }
            }
            Text("Took whiteboard photos with the Camera? Add them now and they'll line up with the recording.")
                .font(.footnote).foregroundStyle(.secondary)
            Button {
                showPhotos = true
            } label: {
                Label("Add photos from this class", systemImage: "photo.on.rectangle.angled")
            }
            .disabled(recordingId == nil)
            if let rid = recordingId {
                Button {
                    recorder.justFinished = nil
                    model.tab = .home
                    Router.shared.push(LectureRoute(id: rid), on: .home)
                } label: {
                    Label("Open the recording", systemImage: "waveform")
                }
            }
            if recordingId == nil {
                Text("Available once the recording reaches your server.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding()
        .background(Theme.surface, in: RoundedRectangle(cornerRadius: 20))
        .overlay(RoundedRectangle(cornerRadius: 20).stroke(Theme.line))
        .sheet(isPresented: $showPhotos) {
            if let rid = recordingId {
                PhotoMatchView(recordingId: rid, title: journal.target.title, className: journal.target.className)
            }
        }
    }
}

struct UploadStatusRow: View {
    @EnvironmentObject var uploader: Uploader

    var body: some View {
        if !uploader.journals.isEmpty {
            HStack(spacing: 10) {
                Image(systemName: "icloud.and.arrow.up")
                VStack(alignment: .leading, spacing: 2) {
                    Text("\(uploader.journals.count) recording piece\(uploader.journals.count == 1 ? "" : "s") on this phone")
                        .font(.subheadline)
                    Text(uploader.status.isEmpty ? ByteCountFormatter.string(fromByteCount: uploader.pendingBytes, countStyle: .file) + " to send" : uploader.status)
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button("Retry") { uploader.kick() }.font(.footnote)
            }
            .padding()
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 16))
        }
    }
}
