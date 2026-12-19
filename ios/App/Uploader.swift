import Foundation
import Network
import UIKit
import WidgetKit

/// What a recording is for: a part of a recording already on the server, or a new
/// recording that's created on the server when there's a connection.
struct NewRecording: Codable, Hashable {
    var key: String = UUID().uuidString // links parts recorded before the server knew about it
    var classId: String?
    var title: String
    var kind: String
    var date: String
}

struct RecordTarget: Codable, Hashable {
    var recordingId: String?
    var newRecording: NewRecording?
    var title: String
    var className: String
    var colorHex: String
}

/// One piece of audio and what's left to send. Saved next to its audio as <id>.json,
/// so nothing is lost to a crash, a dead battery or a classroom with no signal.
struct PartJournal: Codable, Identifiable, Hashable {
    var id: String = UUID().uuidString
    var target: RecordTarget
    var startedAt: Date
    var recordingId: String?
    var partId: String?
    var uploadedBytes: Int64 = 0
    var chunks: Int = 0
    var finished = false
    var finishedOnServer = false
    var durationSec: Double = 0
    var marks: [Double] = [] // seconds into this part
    var createdAt = Date()
    var lastError: String?

    var audioURL: URL { Uploader.dir.appendingPathComponent("\(id).aac") }
    var journalURL: URL { Uploader.dir.appendingPathComponent("\(id).json") }

    func save() {
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: journalURL, options: .atomic) }
    }
}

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

    nonisolated static var dir: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static let pieceBytes: Int64 = 8 * 1024 * 1024
    static let minPieceBytes: Int64 = 512 * 1024

    @Published private(set) var journals: [PartJournal] = []
    @Published private(set) var status = ""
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

    func reload() {
        let files = (try? FileManager.default.contentsOfDirectory(at: Uploader.dir, includingPropertiesForKeys: nil)) ?? []
        journals = files.filter { $0.pathExtension == "json" }.compactMap {
            guard let d = try? Data(contentsOf: $0) else { return nil }
            return try? JSONDecoder().decode(PartJournal.self, from: d)
        }
        .sorted { $0.createdAt < $1.createdAt }
    }

    func journal(_ id: String) -> PartJournal? { journals.first { $0.id == id } }

    func create(_ j: PartJournal) {
        j.save()
        reload()
    }

    func update(_ id: String, _ change: (inout PartJournal) -> Void) {
        reload()
        guard var j = journals.first(where: { $0.id == id }) else { return }
        change(&j)
        j.save()
        reload()
    }

    /// Parts left unfinished by a crash or a dead battery: close them with the audio they have.
    func recover(activeId: String?) {
        reload()
        for var j in journals where !j.finished && j.id != activeId {
            j.finished = true
            j.durationSec = AACWriter.duration(of: j.audioURL)
            j.save()
        }
        reload()
    }

    /// Bytes still to send, for the status line.
    var pendingBytes: Int64 {
        journals.reduce(0) { $0 + max(0, fileSize($1.audioURL) - $1.uploadedBytes) }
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
                try await upload(j.id, api: api)
            } catch {
                update(j.id) { $0.lastError = error.localizedDescription }
                failure = failure ?? error.localizedDescription
            }
        }
        reload()
        status = failure ?? (journals.contains(where: { $0.finished }) ? "Waiting to upload" : "")
    }

    private func fileSize(_ url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    private var recordingKeys: [String: String] {
        get { AppGroup.defaults.dictionary(forKey: "recordingKeys") as? [String: String] ?? [:] }
        set { AppGroup.defaults.set(newValue, forKey: "recordingKeys") }
    }

    func serverRecordingId(for target: RecordTarget) -> String? {
        target.recordingId ?? target.newRecording.flatMap { recordingKeys[$0.key] }
    }

    private func upload(_ id: String, api: APIClient) async throws {
        guard var j = journal(id) else { return }

        // A recording that stopped before any audio was saved (say the microphone
        // failed to start) has nothing to upload: drop it, and its empty part on
        // the server, instead of retrying forever.
        if j.finished && j.uploadedBytes == 0 && fileSize(j.audioURL) == 0 {
            if let pid = j.partId { _ = try? await api.send("DELETE", "/parts/\(pid)") }
            try? FileManager.default.removeItem(at: j.journalURL)
            try? FileManager.default.removeItem(at: j.audioURL)
            reload()
            return
        }

        // 1. The recording on the server.
        if j.recordingId == nil {
            if let rid = serverRecordingId(for: j.target) {
                j.recordingId = rid
            } else if let n = j.target.newRecording {
                let r = try await api.ok("POST", "/recordings", json: [
                    "class_id": n.classId as Any, "title": n.title, "kind": n.kind, "date": n.date,
                ])
                guard let rid = r.dict["id"] as? String else { throw APIError.http(500, "The server didn't create the recording") }
                recordingKeys[n.key] = rid
                j.recordingId = rid
            }
            j.save()
        }
        guard let rid = j.recordingId else { return }

        // 2. This part of it.
        if j.partId == nil {
            let r = try await api.send("POST", "/recordings/\(rid)/parts", json: [
                "source": "iphone", "original_name": "recording.aac", "content_type": "audio/aac",
                "started_at": ServerDate.iso(j.startedAt),
            ])
            if r.status == 404 { return orphan(j) }
            guard r.ok, let pid = r.dict["id"] as? String else { throw APIError.http(r.status, r.detail) }
            j.partId = pid
            j.save()
        }
        guard let pid = j.partId else { return }

        // 3. The audio, in pieces.
        while !j.finishedOnServer {
            let size = fileSize(j.audioURL)
            let left = size - j.uploadedBytes
            if left <= 0 { break }
            if !j.finished && left < Uploader.minPieceBytes { break } // wait for more audio
            let count = min(left, Uploader.pieceBytes)
            guard let fh = try? FileHandle(forReadingFrom: j.audioURL) else { return }
            try fh.seek(toOffset: UInt64(j.uploadedBytes))
            let data = try fh.read(upToCount: Int(count)) ?? Data()
            try? fh.close()
            let r = try await api.send("PUT", "/parts/\(pid)/chunks/\(j.chunks)", body: data)
            if r.status == 200 {
                j.uploadedBytes += Int64(data.count)
                j.chunks += 1
                j.lastError = nil
                j.save()
                reload()
            } else if r.status == 409, let expected = r.dict["expected"] as? Int, let serverSize = r.dict["size"] as? Int {
                j.chunks = expected // a reply was lost: carry on from where the server is
                j.uploadedBytes = Int64(serverSize)
                j.save()
            } else if r.status == 404 {
                return orphan(j)
            } else if r.status == 409 {
                break // already finished on the server
            } else {
                throw APIError.http(r.status, r.detail.isEmpty ? "Upload failed" : r.detail)
            }
        }

        // 4. Finish, then add the marks on the recording's whole timeline.
        guard j.finished, fileSize(j.audioURL) <= j.uploadedBytes else { return }
        if !j.finishedOnServer {
            let r = try await api.send("POST", "/parts/\(pid)/finish", json: ["duration_sec": j.durationSec])
            guard r.ok || r.status == 404 else { throw APIError.http(r.status, r.detail) }
            j.finishedOnServer = true
            j.save()
        }
        if !j.marks.isEmpty {
            let rec = try await api.get("/recordings/\(rid)", as: RecordingDetail.self)
            let mine = rec.parts.first { $0.id == pid }
            let myStart = ServerDate.utc(mine?.started_at) ?? j.startedAt
            let offset = rec.parts.filter { $0.id != pid && (ServerDate.utc($0.started_at) ?? .distantPast) < myStart }
                .reduce(0) { $0 + $1.duration_sec }
            try await api.ok("PATCH", "/recordings/\(rid)", json: ["marks": rec.marks + j.marks.map { offset + $0 }])
        }
        try? FileManager.default.removeItem(at: j.journalURL)
        try? FileManager.default.removeItem(at: j.audioURL)
        rememberDone(j, recordingId: rid)
        reload()
    }

    /// The recording was deleted on the server. Keep the audio, stop trying.
    private func orphan(_ j: PartJournal) {
        try? FileManager.default.moveItem(at: j.journalURL, to: j.journalURL.appendingPathExtension("orphaned"))
        reload()
    }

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
