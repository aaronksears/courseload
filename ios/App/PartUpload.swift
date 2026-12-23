import Foundation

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

    var audioURL: URL { JournalStore.dir.appendingPathComponent("\(id).aac") }
    var journalURL: URL { JournalStore.dir.appendingPathComponent("\(id).json") }

    var audioBytes: Int64 {
        (try? FileManager.default.attributesOfItem(atPath: audioURL.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: journalURL, options: .atomic) }
    }
}

/// The recordings folder. The recorder and the uploader both change journals, so a
/// change always starts from the newest saved copy, never one read before a wait.
@MainActor
final class JournalStore {
    nonisolated(unsafe) static var dir: URL = {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        let d = base.appendingPathComponent("recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }()

    private let defaults: UserDefaults
    init(defaults: UserDefaults = AppGroup.defaults) { self.defaults = defaults }

    private func read(_ url: URL) -> PartJournal? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(PartJournal.self, from: $0) }
    }

    func all() -> [PartJournal] {
        let files = (try? FileManager.default.contentsOfDirectory(at: JournalStore.dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap(read).sorted { $0.createdAt < $1.createdAt }
    }

    func get(_ id: String) -> PartJournal? { read(JournalStore.dir.appendingPathComponent("\(id).json")) }

    @discardableResult
    func update(_ id: String, _ change: (inout PartJournal) -> Void) -> PartJournal? {
        guard var j = get(id) else { return nil }
        change(&j)
        j.save()
        return j
    }

    func remove(_ j: PartJournal) {
        try? FileManager.default.removeItem(at: j.journalURL)
        try? FileManager.default.removeItem(at: j.audioURL)
    }

    /// The server can't take the rest of this one. Keep the audio, stop trying.
    func orphan(_ j: PartJournal) {
        try? FileManager.default.moveItem(at: j.journalURL, to: j.journalURL.appendingPathExtension("orphaned"))
    }

    /// Which server recording a new recording became, so later parts of it join the same one.
    func serverRecordingId(for target: RecordTarget) -> String? {
        target.recordingId ?? target.newRecording.flatMap { keys[$0.key] }
    }

    func remember(_ key: String, recordingId: String) {
        var k = keys
        k[key] = recordingId
        defaults.set(k, forKey: "recordingKeys")
    }

    private var keys: [String: String] { defaults.dictionary(forKey: "recordingKeys") as? [String: String] ?? [:] }
}

protocol UploadServer {
    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> APIClient.Response
}

extension APIClient: UploadServer {
    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> Response {
        try await send(method, path, query: [:], json: json, body: body, contentType: nil)
    }
}

/// Sends one part: the same steps and piece sizes as Upload.kt in android/.
/// Tests: ios/tools/upload-tests/run.sh
@MainActor
struct PartUpload {
    static let pieceBytes: Int64 = 8 * 1024 * 1024
    static let minPieceBytes: Int64 = 512 * 1024

    let store: JournalStore
    let server: UploadServer
    var changed: () -> Void = {}

    private func ok(_ method: String, _ path: String, json: Any? = nil) async throws -> APIClient.Response {
        let r = try await server.send(method, path, json: json, body: nil)
        guard r.ok else { throw APIError.http(r.status, r.detail) }
        return r
    }

    /// Returns the part once everything has arrived, or nil if there's more to do.
    /// Marks and Stop can change the journal during any wait, so it's read again after each one.
    func run(_ id: String) async throws -> PartJournal? {
        guard var j = store.get(id) else { return nil }

        // A recording that stopped before any audio was saved (say the microphone
        // failed to start) has nothing to upload: drop it, and its empty part on
        // the server, instead of retrying forever.
        if j.finished && j.uploadedBytes == 0 && j.audioBytes == 0 {
            if let pid = j.partId { _ = try? await server.send("DELETE", "/parts/\(pid)", json: nil, body: nil) }
            store.remove(j)
            return nil
        }

        // 1. The recording on the server.
        if j.recordingId == nil {
            var rid = store.serverRecordingId(for: j.target)
            if rid == nil, let n = j.target.newRecording {
                let r = try await ok("POST", "/recordings", json: [
                    "class_id": n.classId as Any? ?? NSNull(), "title": n.title, "kind": n.kind, "date": n.date,
                ])
                guard let made = r.dict["id"] as? String else { throw APIError.http(500, "The server didn't create the recording") }
                store.remember(n.key, recordingId: made)
                rid = made
            }
            guard let saved = store.update(id, { $0.recordingId = rid }) else { return nil }
            j = saved
        }
        guard let rid = j.recordingId else { return nil }

        // 2. This part of it.
        if j.partId == nil {
            let r = try await server.send("POST", "/recordings/\(rid)/parts", json: [
                "source": "iphone", "original_name": "recording.aac", "content_type": "audio/aac",
                "started_at": ServerDate.iso(j.startedAt),
            ], body: nil)
            if r.status == 404 { store.orphan(j); return nil } // the recording was deleted on the server
            guard r.ok, let pid = r.dict["id"] as? String else { throw APIError.http(r.status, r.detail) }
            guard let saved = store.update(id, { $0.partId = pid }) else { return nil }
            j = saved
        }
        guard let pid = j.partId else { return nil }

        // 3. The audio, in pieces.
        while !j.finishedOnServer {
            let left = j.audioBytes - j.uploadedBytes
            if left <= 0 || (!j.finished && left < PartUpload.minPieceBytes) { break } // wait for more audio
            let fh = try FileHandle(forReadingFrom: j.audioURL)
            defer { try? fh.close() }
            try fh.seek(toOffset: UInt64(j.uploadedBytes))
            let data = try fh.read(upToCount: Int(min(left, PartUpload.pieceBytes))) ?? Data()
            var r = try await server.send("PUT", "/parts/\(pid)/chunks/\(j.chunks)", json: nil, body: data)
            let finishedThere = r.status == 409 && r.detail.contains("finished")
            // The last reply was lost and the piece has grown since, so it isn't the one the
            // server has. Asking for a piece far ahead makes it say where it really is.
            if r.status == 409 && r.dict["expected"] == nil && !finishedThere {
                r = try await server.send("PUT", "/parts/\(pid)/chunks/\(j.chunks + 1000)", json: nil, body: Data())
            }
            let saved: PartJournal?
            if r.status == 200 {
                saved = store.update(id) {
                    $0.uploadedBytes += Int64(data.count)
                    $0.chunks += 1
                    $0.lastError = nil
                }
            } else if r.status == 409, let expected = r.dict["expected"] as? Int, let size = r.dict["size"] as? Int {
                saved = store.update(id) { // a reply was lost: carry on from where the server is
                    $0.chunks = expected
                    $0.uploadedBytes = Int64(size)
                }
            } else if r.status == 404 || finishedThere {
                store.orphan(j)
                return nil
            } else {
                throw APIError.http(r.status, r.detail.isEmpty ? "Upload failed" : r.detail)
            }
            guard let saved else { return nil }
            j = saved
            changed()
        }

        // 4. Finish, then add the marks on the recording's whole timeline.
        guard j.finished, j.audioBytes <= j.uploadedBytes else { return nil }
        if !j.finishedOnServer {
            let r = try await server.send("POST", "/parts/\(pid)/finish", json: ["duration_sec": j.durationSec], body: nil)
            guard r.ok || r.status == 404 else { throw APIError.http(r.status, r.detail) }
            guard let saved = store.update(id, { $0.finishedOnServer = true }) else { return nil }
            j = saved
        }
        if !j.marks.isEmpty {
            let rec = try await ok("GET", "/recordings/\(rid)").decode(RecordingDetail.self)
            let mine = rec.parts.first { $0.id == pid }
            let myStart = ServerDate.utc(mine?.started_at) ?? j.startedAt
            let offset = rec.parts.filter { $0.id != pid && (ServerDate.utc($0.started_at) ?? .distantPast) < myStart }
                .reduce(0) { $0 + $1.duration_sec }
            // Skip any already there, so a lost reply doesn't add them twice.
            let new = j.marks.map { offset + $0 }.filter { m in !rec.marks.contains { abs($0 - m) < 0.05 } }
            if !new.isEmpty { _ = try await ok("PATCH", "/recordings/\(rid)", json: ["marks": rec.marks + new]) }
        }
        store.remove(j)
        return j
    }
}
