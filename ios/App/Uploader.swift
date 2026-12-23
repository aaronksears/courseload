import Foundation
import Network
import UIKit
import WidgetKit

/// Watches the connection, so uploads can wait for Wi-Fi when you want them to.
final class NetworkWatch: @unchecked Sendable {
    static let shared = NetworkWatch()
    private let monitor = NWPathMonitor()
    private(set) var online = true
    private(set) var expensive = false

    init() {
        monitor.pathUpdateHandler = { [weak self] path in
            self?.online = path.status == .satisfied
            self?.expensive = path.isExpensive || path.isConstrained
            if path.status == .satisfied {
                Task { @MainActor in Uploader.shared.kick() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "app.courseload.network"))
    }
}

@MainActor
final class Uploader: ObservableObject {
    static let shared = Uploader()

    @Published private(set) var journals: [PartJournal] = []
    @Published private(set) var status = ""
    private let store = JournalStore()
    private var busy = false
    private var again = false
    private var timer: Timer?
    private var bgTask: UIBackgroundTaskIdentifier = .invalid

    static var allowCellular: Bool {
        get { AppGroup.defaults.object(forKey: "allowCellular") as? Bool ?? true }
        set { AppGroup.defaults.set(newValue, forKey: "allowCellular") }
    }
    static var uploadDuringClass: Bool {
        get { AppGroup.defaults.object(forKey: "uploadDuringClass") as? Bool ?? true }
        set { AppGroup.defaults.set(newValue, forKey: "uploadDuringClass") }
    }

    func start() {
        _ = NetworkWatch.shared
        reload()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { _ in
            Task { @MainActor in Uploader.shared.kick() }
        }
        kick()
    }

    func reload() { journals = store.all() }

    func journal(_ id: String) -> PartJournal? { journals.first { $0.id == id } }

    func create(_ j: PartJournal) {
        j.save()
        reload()
    }

    func update(_ id: String, _ change: (inout PartJournal) -> Void) {
        store.update(id, change)
        reload()
    }

    /// Parts left unfinished by a crash or a dead battery: close them with the audio they have.
    func recover(activeId: String?) {
        for j in store.all() where !j.finished && j.id != activeId {
            store.update(j.id) {
                $0.finished = true
                $0.durationSec = AACWriter.duration(of: j.audioURL)
            }
        }
        reload()
    }

    /// Bytes still to send, for the status line.
    var pendingBytes: Int64 {
        journals.reduce(0) { $0 + max(0, $1.audioBytes - $1.uploadedBytes) }
    }

    func kick() {
        if busy {
            again = true
            return
        }
        // Claim the run now, not when the task starts: two kicks in a row (launch
        // and the network coming up) would otherwise both upload the same audio.
        busy = true
        Task { await run() }
    }

    /// Keep uploading for a little while after you stop recording and lock the phone.
    func kickInBackground() {
        if bgTask == .invalid {
            bgTask = UIApplication.shared.beginBackgroundTask(withName: "Upload recording") { [weak self] in
                self?.endBackground()
            }
        }
        kick()
    }

    private func endBackground() {
        if bgTask != .invalid {
            UIApplication.shared.endBackgroundTask(bgTask)
            bgTask = .invalid
        }
    }

    private func run() async {
        busy = true
        defer {
            busy = false
            if again {
                again = false
                kick()
            } else if journals.isEmpty || !NetworkWatch.shared.online {
                endBackground()
            }
        }
        reload()
        guard !journals.isEmpty else { status = ""; return }
        guard let api = APIClient.shared, SharedStore.signedIn else { status = "Sign in to upload"; return }
        guard NetworkWatch.shared.online else { status = "Waiting for a connection"; return }
        if NetworkWatch.shared.expensive && !Uploader.allowCellular { status = "Waiting for Wi-Fi"; return }
        let recordingNow = Recorder.shared.activeJournalId
        status = "Uploading"
        // One piece that won't upload must not hold up the others behind it.
        var failure: String?
        for j in journals {
            if j.id == recordingNow && !Uploader.uploadDuringClass { continue }
            do {
                let done = try await PartUpload(store: store, server: api, changed: { self.reload() }).run(j.id)
                reload()
                if let done, let rid = done.recordingId { rememberDone(done, recordingId: rid) }
            } catch {
                update(j.id) { $0.lastError = error.localizedDescription }
                failure = failure ?? error.localizedDescription
            }
        }
        reload()
        status = failure ?? (journals.contains(where: { $0.finished }) ? "Waiting to upload" : "")
    }

    func serverRecordingId(for target: RecordTarget) -> String? { store.serverRecordingId(for: target) }

    // Recently finished uploads, so "Add photos" works right after class.
    struct Done: Codable, Hashable {
        var recordingId: String
        var title: String
        var className: String
        var startedAt: Date
        var endedAt: Date
    }

    @Published private(set) var recentlyDone: [Done] = AppGroup.defaults.data(forKey: "recentUploads")
        .flatMap { try? JSONDecoder().decode([Done].self, from: $0) } ?? []

    private func rememberDone(_ j: PartJournal, recordingId: String) {
        let d = Done(recordingId: recordingId, title: j.target.title, className: j.target.className,
                     startedAt: j.startedAt, endedAt: j.startedAt.addingTimeInterval(j.durationSec))
        recentlyDone = ([d] + recentlyDone.filter { $0 != d }).prefix(10).map { $0 }
        if let data = try? JSONEncoder().encode(recentlyDone) { AppGroup.defaults.set(data, forKey: "recentUploads") }
        NotificationCenter.default.post(name: .recordingUploaded, object: recordingId)
    }
}

extension Notification.Name {
    static let recordingUploaded = Notification.Name("CourseLoadRecordingUploaded")
}
