import Foundation

extension API: UploadServer {
    func send(_ method: String, _ path: String, json: Any?, body: Data?) async throws -> UploadReply {
        let r = try await request(method, path, json: json, body: body)
        return UploadReply(status: r.status, dict: r.dict)
    }
}

/// Sends recorded audio to the server in pieces while recording, and finishes
/// each part when it's complete. Keeps the local copy until the server has all of it.
@MainActor
final class Uploader: ObservableObject {
    @Published private(set) var pendingBytes: Int64 = 0
    @Published private(set) var lastError: String?
    let store: JournalStore
    private let api: API
    private var timer: Timer?
    private var busy = false

    init(api: API) {
        self.api = api
        let d = AppModel.supportDir.appendingPathComponent("recordings", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        store = JournalStore(dir: d)
    }

    func start() {
        store.recover()
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.tick() }
        }
    }

    func journals() -> [UploadJournal] { store.all() }

    func update(_ partId: String, _ change: (inout UploadJournal) -> Void) { store.update(partId, change) }

    func kick() { Task { await tick() } }

    func tick() async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        var failure: String?
        for j in store.all() {
            do {
                if try await PartUpload(store: store, server: api).run(j.partId) != nil {
                    AppModel.shared.emit("uploaded", ["partId": j.partId, "recordingId": j.recordingId])
                    AppModel.shared.engine.kick()
                }
            } catch {
                failure = failure ?? error.localizedDescription
            }
        }
        lastError = failure
        pendingBytes = store.all().reduce(0) { $0 + max(0, store.audioBytes($1.partId) - $1.uploadedBytes) }
    }
}
