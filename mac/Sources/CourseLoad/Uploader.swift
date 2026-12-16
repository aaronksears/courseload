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
    var pendingMarks: [Double] = []
    var createdAt = Date()

    var audioURL: URL { Uploader.dir.appendingPathComponent("\(partId).aac") }
    var journalURL: URL { Uploader.dir.appendingPathComponent("\(partId).json") }

    func save() {
        if let data = try? JSONEncoder().encode(self) { try? data.write(to: journalURL, options: .atomic) }
    }
}

/// Sends recorded audio to the server in pieces while recording, and finishes
/// each part when it's complete. Keeps the local copy until the server has all of it.
@MainActor
final class Uploader: ObservableObject {
    nonisolated static var dir: URL {
        let d = AppModel.supportDir.appendingPathComponent("recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static let pieceBytes: Int64 = 8 * 1024 * 1024
    static let minPieceBytes: Int64 = 256 * 1024

    @Published private(set) var pendingBytes: Int64 = 0
    @Published private(set) var lastError: String?
    private let api: API
    private var timer: Timer?
    private var busy = false

    init(api: API) { self.api = api }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
    }

    func journals() -> [UploadJournal] {
        let files = (try? FileManager.default.contentsOfDirectory(at: Uploader.dir, includingPropertiesForKeys: nil)) ?? []
        return files.filter { $0.pathExtension == "json" }.compactMap {
            guard let d = try? Data(contentsOf: $0) else { return nil }
            return try? JSONDecoder().decode(UploadJournal.self, from: d)
        }
    }

    func update(_ partId: String, _ change: (inout UploadJournal) -> Void) {
        guard var j = journals().first(where: { $0.partId == partId }) else { return }
        change(&j)
        j.save()
    }

    func kick() { Task { await tick() } }

    func tick() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var pending: Int64 = 0
        for var j in journals().sorted(by: { $0.createdAt < $1.createdAt }) {
            do {
                try await upload(&j)
                lastError = nil
            } catch {
                lastError = error.localizedDescription
            }
            let size = fileSize(j.audioURL)
            if FileManager.default.fileExists(atPath: j.journalURL.path) { pending += max(0, size - j.uploadedBytes) }
        }
        pendingBytes = pending
    }

    private func fileSize(_ url: URL) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value ?? 0
    }

    private func upload(_ j: inout UploadJournal) async throws {
        // Marks tapped while offline.
        if !j.pendingMarks.isEmpty {
            try await Recorder.addMarks(api: api, recordingId: j.recordingId, marks: j.pendingMarks)
            j.pendingMarks = []
            j.save()
        }
        while true {
            let size = fileSize(j.audioURL)
            let left = size - j.uploadedBytes
            if left <= 0 { break }
            if !j.finished && left < Uploader.minPieceBytes { return } // wait for more audio
            let count = min(left, Uploader.pieceBytes)
            guard let fh = try? FileHandle(forReadingFrom: j.audioURL) else { return }
            try fh.seek(toOffset: UInt64(j.uploadedBytes))
            let data = try fh.read(upToCount: Int(count)) ?? Data()
            try? fh.close()
            let r = try await api.request("PUT", "/parts/\(j.partId)/chunks/\(j.chunks)", body: data)
            if r.status == 200 {
                j.uploadedBytes += Int64(data.count)
                j.chunks += 1
                j.save()
            } else if r.status == 409, let expected = r.dict["expected"] as? Int, let serverSize = r.dict["size"] as? Int {
                // The server already has more (a reply was lost): carry on from where it is.
                j.chunks = expected
                j.uploadedBytes = Int64(serverSize)
                j.save()
            } else if r.status == 404 {
                // The recording was deleted on the server. Keep the audio, stop trying.
                try? FileManager.default.moveItem(at: j.journalURL, to: j.journalURL.appendingPathExtension("orphaned"))
                return
            } else if r.status == 409 {
                break // already finished on the server
            } else {
                throw APIError.http(r.status, r.dict["detail"] as? String ?? "Upload failed")
            }
        }
        if j.finished && fileSize(j.audioURL) <= j.uploadedBytes {
            let r = try await api.request("POST", "/parts/\(j.partId)/finish", json: ["duration_sec": j.durationSec])
            if (200..<300).contains(r.status) || r.status == 404 {
                try? FileManager.default.removeItem(at: j.journalURL)
                try? FileManager.default.removeItem(at: j.audioURL)
                AppModel.shared.emit("uploaded", ["partId": j.partId, "recordingId": j.recordingId])
                AppModel.shared.engine.kick()
            }
        }
    }
}
