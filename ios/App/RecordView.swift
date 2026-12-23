import SwiftUI

struct RecordView: View {
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var recorder: Recorder
    @EnvironmentObject var uploader: Uploader

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.card) {
                PageHeader(eyebrow: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()),
                           title: recorder.isActive ? "Recording" : "Record")
                if recorder.isActive {
                    RecordingPanel()
                } else {
                    if let done = recorder.justFinished { SavedCard(journal: done) }
                    StartCard()
                }
                UploadStatusRow()
            }
            .pageInsets()
            .padding(.bottom, Space.section)
        }
        .paperBackground()
        .refreshable { await model.refresh() }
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
    @FocusState private var titleFocused: Bool

    private var klass: ClassInfo? { model.classInfo(classId.isEmpty ? nil : classId) }
    private var today: String { ServerDate.dayString(Date()) }
    private var sameDay: [RecordingSummary] {
        model.recordings.filter { $0.date == today && ($0.class_id ?? "") == classId }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Space.heading + 4) {
            CardTitle(text: "New recording", symbol: "mic")
            if let now = Schedule.classMeeting(at: Date(), in: model.activeClasses) {
                HStack(spacing: 8) {
                    Circle().fill(Color(hex: now.color)).frame(width: 8, height: 8)
                    Text("Meeting now: **\(now.name)** · \(Schedule.timeRange(now))")
                        .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.8))
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.wash, in: Capsule())
            }

            VStack(alignment: .leading, spacing: 6) {
                FieldLabel("Class")
                MenuField(label: klass?.name ?? "No class", dot: klass?.color) {
                    Picker("Class", selection: $classId) {
                        Text("No class").tag("")
                        ForEach(model.activeClasses) { c in Text(c.name).tag(c.id) }
                    }
                }
            }

            VStack(alignment: .leading, spacing: 6) {
                FieldLabel("Kind")
                PillSegmented(selection: $kind, options: [("lecture", "Lecture"), ("review", "Review"), ("other", "Other")])
            }

            if !sameDay.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Save to")
                    MenuField(label: addTo == "new" ? "A new recording" : "Add to today's \(sameDay.first { $0.id == addTo }?.title ?? "recording")", dot: nil) {
                        Picker("Save to", selection: $addTo) {
                            Text("A new recording").tag("new")
                            ForEach(sameDay) { r in Text("Add to today's \(r.title)").tag(r.id) }
                        }
                    }
                }
            }
            if addTo == "new" {
                VStack(alignment: .leading, spacing: 6) {
                    FieldLabel("Title")
                    TextField("", text: $title, prompt: Text("Title").foregroundStyle(Theme.ink.opacity(0.35)))
                        .focused($titleFocused)
                        .modifier(InputFieldStyle(focused: titleFocused))
                        .onChange(of: titleFocused) { _, editing in if editing { titleTouched = true } }
                }
            }
            if let error { Text(error).font(.footnote).foregroundStyle(Theme.danger) }

            Button {
                Task { await start() }
            } label: {
                Label(busy ? "Starting…" : "Start recording", systemImage: "record.circle.fill")
            }
            .buttonStyle(RecordButtonStyle())
            .disabled(busy)
            .padding(.top, 4)

            Text("Recording keeps going with the screen off, and saves on your \(Device.name) first, so it works with no signal.")
                .font(.footnote).foregroundStyle(Theme.muted)
                .fixedSize(horizontal: false, vertical: true)
        }
        .card(padding: 20)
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
        VStack(spacing: Space.heading + 6) {
            if let t = recorder.target {
                VStack(spacing: Space.eyebrow) {
                    HStack(spacing: 6) {
                        Circle().fill(Color(hex: t.colorHex)).frame(width: 8, height: 8)
                        Text(t.className.uppercased())
                            .font(.caption.weight(.semibold)).tracking(1.2)
                            .foregroundStyle(Theme.ink.opacity(0.68))
                    }
                    Text(t.title).displayFont(24, relativeTo: .title2).foregroundStyle(Theme.ink)
                        .multilineTextAlignment(.center).lineLimit(2)
                }
                .frame(maxWidth: .infinity)
            }
            StatePill(state: recorder.state)
            Text(Clock.format(recorder.elapsed))
                .font(.system(size: 64, weight: .semibold, design: .rounded).monospacedDigit())
                .foregroundStyle(recorder.state == .recording ? Theme.ink : Theme.muted)
                .contentTransition(.numericText())
            LevelBars(levels: recorder.levels, color: recorder.state == .recording ? Theme.record : Theme.muted.opacity(0.6))
                .frame(height: 44)
            Text(statusText).font(.footnote).foregroundStyle(Theme.muted).multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if let notice = recorder.notice {
                Text(notice).font(.footnote).foregroundStyle(Theme.danger).multilineTextAlignment(.center)
            }

            Button {
                recorder.mark()
            } label: {
                Label(recorder.marks.isEmpty ? "Mark important" : "Mark important (\(recorder.marks.count))", systemImage: "star.fill")
            }
            .buttonStyle(.primary(fullWidth: true))
            .sensoryFeedback(.impact, trigger: recorder.marks.count)

            HStack(spacing: 10) {
                Button {
                    recorder.state == .recording ? recorder.pause() : recorder.resume()
                } label: {
                    Label(recorder.state == .recording ? "Pause" : "Resume",
                          systemImage: recorder.state == .recording ? "pause.fill" : "play.fill")
                }
                .buttonStyle(.ghost(fullWidth: true))
                Button {
                    model.darkRoom = true
                } label: {
                    Label("Dark room", systemImage: "moon.fill")
                }
                .buttonStyle(.ghost(fullWidth: true))
            }

            Button {
                confirmStop = true
            } label: {
                Label("Stop and save", systemImage: "stop.fill")
            }
            .buttonStyle(.danger(fullWidth: true))
            .confirmationDialog("Stop recording?", isPresented: $confirmStop, titleVisibility: .visible) {
                Button("Stop and save", role: .destructive) { recorder.stop() }
                Button("Keep recording", role: .cancel) {}
            } message: {
                Text("It uploads to CourseLoad when you have a connection. You can add whiteboard photos after class.")
            }
        }
        .card(padding: 20)
    }

    private var statusText: String {
        switch recorder.state {
        case .recording: return "You can lock your \(Device.name). Recording keeps going, and the lock screen shows the timer."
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
        VStack(alignment: .leading, spacing: Space.heading) {
            HStack(alignment: .top) {
                HStack(spacing: 8) {
                    Image(systemName: "checkmark.circle.fill").font(.system(size: 17, weight: .semibold)).foregroundStyle(Theme.success)
                    Text("Saved \(Clock.format(journal.durationSec)) of \(journal.target.className)")
                        .displayFont(20, relativeTo: .title3).foregroundStyle(Theme.ink)
                }
                Spacer(minLength: 8)
                Button { recorder.justFinished = nil } label: {
                    Image(systemName: "xmark").font(.system(size: 14, weight: .semibold)).foregroundStyle(Theme.muted)
                        .frame(width: 44, height: 44).contentShape(Rectangle())
                }
                .padding(.vertical, -12).padding(.trailing, -12)
                .accessibilityLabel("Dismiss")
            }
            Text("Took whiteboard photos with the Camera? Add them now and they'll line up with the recording.")
                .font(.subheadline).foregroundStyle(Theme.ink.opacity(0.65))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 10) {
                Button {
                    showPhotos = true
                } label: {
                    Label("Add photos", systemImage: "photo.on.rectangle.angled").lineLimit(1)
                }
                .buttonStyle(.primary(fullWidth: true))
                .disabled(recordingId == nil)
                if let rid = recordingId {
                    Button {
                        recorder.justFinished = nil
                        model.tab = .home
                        Router.shared.push(LectureRoute(id: rid), on: .home)
                    } label: {
                        Label("Open it", systemImage: "waveform").lineLimit(1)
                    }
                    .buttonStyle(.ghost(fullWidth: true))
                }
            }
            if recordingId == nil {
                Text("Photos can be added once the recording reaches your server.").font(.caption).foregroundStyle(Theme.muted)
            }
        }
        .card(padding: 20)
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
            HStack(spacing: 12) {
                Image(systemName: "icloud.and.arrow.up")
                    .font(.system(size: 16, weight: .semibold)).foregroundStyle(Theme.accent)
                    .frame(width: 36, height: 36)
                    .background(Theme.accent.opacity(0.14), in: Circle())
                VStack(alignment: .leading, spacing: 2) {
                    Text(uploader.journals.count == 1 ? "1 recording to upload" : "\(uploader.journals.count) recordings to upload")
                        .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.ink)
                        .lineLimit(1).minimumScaleFactor(0.85)
                    Text(uploader.status.isEmpty ? ByteCountFormatter.string(fromByteCount: uploader.pendingBytes, countStyle: .file) + " to send" : uploader.status)
                        .font(.caption).foregroundStyle(Theme.muted).lineLimit(2)
                }
                Spacer(minLength: 8)
                Button("Retry") { uploader.kick() }
                    .buttonStyle(.ghost)
            }
            .card(padding: Space.card)
        }
    }
}

/// "Recording" with a red dot, or "Paused".
private struct StatePill: View {
    var state: Recorder.State
    var body: some View {
        let on = state == .recording
        HStack(spacing: 6) {
            Circle().fill(on ? Theme.record : Theme.muted).frame(width: 8, height: 8)
            Text(on ? "Recording" : state == .interrupted ? "Paused by another app" : "Paused")
                .font(.caption.weight(.semibold)).textCase(.uppercase).tracking(0.8)
        }
        .foregroundStyle(on ? Theme.record : Theme.muted)
        .padding(.horizontal, 12).frame(height: 28)
        .background((on ? Theme.record : Theme.muted).opacity(0.14), in: Capsule())
    }
}

/// A menu that looks like the app's text fields, with a chevron.
struct MenuField<Content: View>: View {
    var label: String
    var dot: String?
    @ViewBuilder var content: () -> Content

    var body: some View {
        Menu {
            content()
        } label: {
            HStack(spacing: 8) {
                if let dot { Circle().fill(Color(hex: dot)).frame(width: 10, height: 10) }
                Text(label).foregroundStyle(Theme.ink).lineLimit(1)
                Spacer(minLength: 8)
                Image(systemName: "chevron.up.chevron.down").font(.caption.weight(.semibold)).foregroundStyle(Theme.muted)
            }
            .modifier(InputFieldStyle(focused: false))
            .contentShape(Rectangle())
        }
    }
}

/// The red record button: the same deep red in both modes, so white text reads on it.
struct RecordButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.headline)
            .foregroundStyle(.white)
            .frame(maxWidth: .infinity, minHeight: 54)
            .background {
                Capsule().fill(Theme.record.opacity(configuration.isPressed ? 0.88 : 1))
                    .shadow(color: Theme.record.opacity(0.35), radius: 10, y: 4)
            }
            .scaleEffect(configuration.isPressed ? 0.98 : 1)
            .opacity(enabled ? 1 : 0.6)
    }
}
