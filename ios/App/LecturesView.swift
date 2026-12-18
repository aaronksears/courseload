import SwiftUI

struct LecturesView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject var model: AppModel
    @EnvironmentObject var uploader: Uploader
    @EnvironmentObject var photos: PhotoUploader

    var body: some View {
        NavigationStack {
            List {
                if photos.busy {
                    Section("Photos") {
                        let failed = photos.queue.filter { $0.error != nil }
                        HStack {
                            ProgressView().opacity(failed.count == photos.queue.count ? 0 : 1)
                            Text("Sending \(photos.queue.count) photo\(photos.queue.count == 1 ? "" : "s")")
                        }
                        if let e = failed.first?.error {
                            Text(e).font(.caption).foregroundStyle(Theme.danger)
                            Button("Try again") { photos.retry() }
                        }
                    }
                }
                if !uploader.journals.isEmpty {
                    Section {
                        ForEach(uploader.journals) { j in
                            VStack(alignment: .leading, spacing: 3) {
                                HStack {
                                    Circle().fill(Color(hex: j.target.colorHex)).frame(width: 8, height: 8)
                                    Text("\(j.target.className) · \(j.target.title)").font(.subheadline)
                                }
                                Text(detail(j)).font(.caption).foregroundStyle(j.lastError == nil ? Color.secondary : Theme.danger)
                            }
                        }
                    } header: {
                        Text("On this phone")
                    } footer: {
                        Text(uploader.status.isEmpty ? "Uploads continue whenever CourseLoad is open or recording." : uploader.status)
                    }
                }
                Section("Recent") {
                    if model.recordings.isEmpty {
                        Text(model.loadError ?? "No recordings in the last 60 days.").foregroundStyle(.secondary)
                    }
                    ForEach(model.recordings) { r in
                        NavigationLink(value: r) { RecordingRow(recording: r) }
                    }
                }
            }
            .navigationTitle("Lectures")
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .navigationDestination(for: RecordingSummary.self) { LectureDetailView(summary: $0) }
            .refreshable { await model.refresh(); uploader.kick() }
            .onReceive(NotificationCenter.default.publisher(for: .recordingUploaded)) { _ in
                Task { await model.refresh() }
            }
        }
    }

    private func detail(_ j: PartJournal) -> String {
        let size = (try? FileManager.default.attributesOfItem(atPath: j.audioURL.path)[.size] as? NSNumber)?.int64Value ?? 0
        if let e = j.lastError { return e }
        if !j.finished { return "Recording now · \(ByteCountFormatter.string(fromByteCount: size, countStyle: .file))" }
        let pct = size > 0 ? Int(Double(j.uploadedBytes) / Double(size) * 100) : 0
        return "\(Clock.format(j.durationSec)) · \(pct)% uploaded"
    }
}

struct RecordingRow: View {
    @EnvironmentObject var model: AppModel
    let recording: RecordingSummary

    var body: some View {
        let c = model.classInfo(recording.class_id)
        HStack(spacing: 10) {
            RoundedRectangle(cornerRadius: 2).fill(Color(hex: c?.color)).frame(width: 4, height: 36)
            VStack(alignment: .leading, spacing: 2) {
                Text(recording.title.isEmpty ? "Recording" : recording.title).font(.body)
                Text([c?.name ?? "No class", ServerDate.day(recording.date)?.formatted(.dateTime.weekday(.abbreviated).month().day()) ?? recording.date,
                      Clock.format(recording.duration_sec)].joined(separator: " · "))
                    .font(.caption).foregroundStyle(.secondary)
            }
            Spacer()
            Text(statusLabel).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var statusLabel: String {
        switch recording.status {
        case "transcribed": return "Ready"
        case "waiting": return "Waiting"
        case "transcribing": return "Transcribing"
        case "recording": return "Uploading"
        case "failed": return "Failed"
        default: return ""
        }
    }
}

struct LectureDetailView: View {
    @EnvironmentObject var model: AppModel
    let summary: RecordingSummary
    @State private var detail: RecordingDetail?
    @State private var showPhotos = false
    @State private var error: String?

    var body: some View {
        List {
            Section {
                LabeledContent("Class", value: model.classInfo(summary.class_id)?.name ?? "No class")
                LabeledContent("Date", value: ServerDate.day(summary.date)?.formatted(date: .complete, time: .omitted) ?? summary.date)
                LabeledContent("Length", value: Clock.format(detail?.duration_sec ?? summary.duration_sec))
                if let d = detail {
                    LabeledContent("Important moments", value: "\(d.marks.count)")
                    LabeledContent("Photos", value: "\((d.photos ?? []).filter { $0.deleted != true }.count)")
                }
            }
            Section {
                Button {
                    showPhotos = true
                } label: {
                    Label("Add photos from this class", systemImage: "photo.on.rectangle.angled")
                }
                if let base = SharedStore.serverURL {
                    Link(destination: base.appendingPathComponent("recordings/\(summary.id)")) {
                        Label("Open transcript and summary", systemImage: "safari")
                    }
                }
            } footer: {
                Text("Photos taken with the Camera during class are found by the time they were taken and pinned to that moment in the recording.")
            }
            if let error { Section { Text(error).foregroundStyle(Theme.danger) } }
        }
        .navigationTitle(summary.title.isEmpty ? "Recording" : summary.title)
        .task { await load() }
        .sheet(isPresented: $showPhotos, onDismiss: { Task { await load() } }) {
            PhotoMatchView(recordingId: summary.id, title: summary.title, className: model.classInfo(summary.class_id)?.name ?? "")
        }
    }

    private func load() async {
        do {
            detail = try await APIClient.shared?.get("/recordings/\(summary.id)", as: RecordingDetail.self)
        } catch {
            self.error = error.localizedDescription
        }
    }
}
