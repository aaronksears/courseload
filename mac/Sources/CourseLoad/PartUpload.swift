import Foundation

/// What's left to upload for one recording part. Saved next to its audio as
/// <part id>.json, so uploads carry on after a crash or a restart.
struct UploadJournal: Codable {
    var partId: String
    var recordingId: String
    var uploadedBytes: Int64 = 0
    var chunks: Int = 0
    var finished = false
    var durationSec: Double = 0
    var pendingMarks: [Double] = [] // on the recording's whole timeline, not sent yet
    var createdAt = Date()
}

/// The recordings folder. The recorder and the uploader both change journals, so a
/// change always starts from the newest saved copy, never one read before a wait.
@MainActor
struct JournalStore {
    let dir: URL

    func audio(_ partId: String) -> URL { dir.appendingPathComponent("\(partId).aac") }
    private func file(_ partId: String) -> URL { dir.appendingPathComponent("\(partId).json") }

    func audioBytes(_ partId: String) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: audio(partId).path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func read(_ url: URL) -> UploadJournal? {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode(UploadJournal.self, from: $0) }
    }

    func all() -> [UploadJournal] {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap(read).sorted { $0.createdAt < $1.createdAt }
    }

    func get(_ partId: String) -> UploadJournal? { read(file(partId)) }

    func save(_ j: UploadJournal) {
        if let data = try? JSONEncoder().encode(j) { try? data.write(to: file(j.partId), options: .atomic) }
    }

    @discardableResult
    func update(_ partId: String, _ change: (inout UploadJournal) -> Void) -> UploadJournal? {
        guard var j = get(partId) else { return nil }
        change(&j)
        save(j)
        return j
    }

    func remove(_ partId: String) {
        try? FileManager.default.removeItem(at: file(partId))
        try? FileManager.default.removeItem(at: audio(partId))
    }

    /// The server can't take the rest of this one. Keep the audio, stop trying.
    func orphan(_ partId: String) {
        try? FileManager.default.moveItem(at: file(partId), to: file(partId).appendingPathExtension("orphaned"))
    }

    /// Parts left unfinished by a crash or a dead battery: close them with the audio they
    /// have. Only call this at launch, before anything is recording.
    func recover() {
        for j in all() where !j.finished {
            update(j.partId) {
                $0.finished = true
                $0.durationSec = AACWriter.duration(of: audio(j.partId))
            }
        }
    }
}

struct UploadReply {
    let status: Int
    let dict: [String: Any]
    var ok: Bool { (200..<300).contains(status) }
    var detail: String { dict["detail"] as? String ?? "" }
}

struct UploadError: LocalizedError {
    let reply: UploadReply
    var errorDescription: String? { reply.detail.isEmpty ? "Server error \(reply.status)" : reply.detail }
}

protocol UploadServer {
    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> UploadReply
}

/// Sends one part: the same steps as ios/App/PartUpload.swift.
/// Tests: mac/tools/upload-tests/run.sh
@MainActor
struct PartUpload {
    static let pieceBytes: Int64 = 8 * 1024 * 1024
    static let minPieceBytes: Int64 = 256 * 1024

    let store: JournalStore
    let server: UploadServer

    /// Returns the part once everything has arrived, or nil if there's more to do.
    /// Marks and Stop can change the journal during any wait, so it's read again after each one.
    func run(_ id: String) async throws -> UploadJournal? {
        guard var j = store.get(id) else { return nil }

        // A recording that stopped before any audio was saved has nothing to upload.
        if j.finished && j.uploadedBytes == 0 && store.audioBytes(id) == 0 {
            _ = try? await server.send("DELETE", "/parts/\(id)", json: nil, body: nil)
            store.remove(id)
            return nil
        }

        guard try await sendMarks(id) else { return nil }
        guard let fresh = store.get(id) else { return nil }
        j = fresh

        while true {
            let left = store.audioBytes(id) - j.uploadedBytes
            if left <= 0 || (!j.finished && left < PartUpload.minPieceBytes) { break } // wait for more audio
            let fh = try FileHandle(forReadingFrom: store.audio(id))
            defer { try? fh.close() }
            try fh.seek(toOffset: UInt64(j.uploadedBytes))
            let data = try fh.read(upToCount: Int(min(left, PartUpload.pieceBytes))) ?? Data()
            var r = try await server.send("PUT", "/parts/\(id)/chunks/\(j.chunks)", json: nil, body: data)
            let finishedThere = r.status == 409 && r.detail.contains("finished")
            // The last reply was lost and the piece has grown since, so it isn't the one the
            // server has. Asking for a piece far ahead makes it say where it really is.
            if r.status == 409 && r.dict["expected"] == nil && !finishedThere {
                r = try await server.send("PUT", "/parts/\(id)/chunks/\(j.chunks + 1000)", json: nil, body: Data())
            }
            let saved: UploadJournal?
            if r.status == 200 {
                saved = store.update(id) {
                    $0.uploadedBytes += Int64(data.count)
                    $0.chunks += 1
                }
            } else if r.status == 409, let expected = r.dict["expected"] as? Int, let size = r.dict["size"] as? Int {
                saved = store.update(id) { // a reply was lost: carry on from where the server is
                    $0.chunks = expected
                    $0.uploadedBytes = Int64(size)
                }
            } else if r.status == 404 || finishedThere {
                store.orphan(id)
                return nil
            } else {
                throw UploadError(reply: r)
            }
            guard let saved else { return nil }
            j = saved
        }

        guard j.finished, store.audioBytes(id) <= j.uploadedBytes else { return nil }
        // Marks made during the upload, before the journal goes away.
        guard try await sendMarks(id) else { return nil }
        let r = try await server.send("POST", "/parts/\(id)/finish", json: ["duration_sec": j.durationSec], body: nil)
        guard r.ok || r.status == 404 else { throw UploadError(reply: r) }
        store.remove(id)
        return j
    }

    /// Adds waiting marks to the recording (the server ignores repeats). False if the recording is gone.
    private func sendMarks(_ id: String) async throws -> Bool {
        while let j = store.get(id), !j.pendingMarks.isEmpty {
            let path = "/recordings/\(j.recordingId)", sent = j.pendingMarks
            var r = try await server.send("GET", path, json: nil, body: nil)
            if r.ok {
                let have = r.dict["marks"] as? [Double] ?? []
                r = try await server.send("PATCH", path, json: ["marks": have + sent], body: nil)
            }
            if r.status == 404 { store.orphan(id); return false }
            guard r.ok else { throw UploadError(reply: r) }
            store.update(id) { $0.pendingMarks.removeAll { sent.contains($0) } }
        }
        return true
    }
}
