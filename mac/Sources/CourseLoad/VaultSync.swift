import AppKit
import CoreServices
import Foundation

/// The sign-in the app window uses, as the engine wants it.
private struct AppServer: VaultServer {
    let api: API
    func send(_ method: String, _ path: String, body: Data?) async throws -> VaultReply {
        let r = try await api.request(method, path, body: body, contentType: "application/json")
        return VaultReply(status: r.status, data: r.data)
    }
}

/// Runs VaultEngine for whoever is signed in: a few seconds after you stop typing in Obsidian,
/// and every 15 seconds to see what changed on the server. The choice of vault is kept per
/// account and server, so two people sharing a Mac never mix notes.
@MainActor
final class VaultSync {
    static let shared = VaultSync()
    private var api: API?
    private var account: (key: String, user: String)?
    private var engine: VaultEngine?
    private var settings = VaultEngine.State()  // the engine's, as last seen
    private var last: Task<Void, Never>?  // engine work happens one at a time, in order
    private var passWaiting = false
    private var running = false
    private var force = false
    private var lastSync: Date?
    private var lastError: String?
    private var result = VaultEngine.Result()
    private var stream: FSEventStreamRef?
    private var watching: String?
    private var soon: Timer?
    private var awake: NSObjectProtocol?

    func start(api: API) {
        self.api = api
        let t = Timer(timeInterval: 15, repeats: true) { _ in Task { @MainActor in await VaultSync.shared.sync() } }
        t.tolerance = 2
        RunLoop.main.add(t, forMode: .common)
        NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            Task { @MainActor in VaultSync.shared.syncSoon() }
        }
        syncSoon()
    }

    func snapshot() -> [String: Any] {
        var paused: [String: Any]?
        switch result.paused {
        case .missing(let text): paused = ["kind": "missing", "text": text]
        case .vanished(let n): paused = ["kind": "vanished", "count": n]
        case .existing(let names): paused = ["kind": "existing", "names": names]
        case nil: break
        }
        return [
            "folder": settings.folder as Any, "enabled": settings.enabled, "transcripts": settings.transcripts,
            "running": running, "lastSync": lastSync as Any, "lastError": lastError as Any, "notes": result.notes,
            "skipped": result.skipped.map { ["path": $0.path, "reason": $0.reason] }, "paused": paused as Any,
        ]
    }

    private func emit() { AppModel.shared.emit("vaults", snapshot()) }

    // MARK: whose vault

    /// See who's signed in, and load their settings.
    func findAccount() async {
        guard let api, let server = AppModel.shared.serverURL?.absoluteString,
              let me = try? await api.ok("GET", "/auth/me").dict["id"] else { return }
        let user = "\(me)", key = server + "|" + user
        guard account?.key != key else { return }
        let name = "vault-" + VaultEngine.hash(Data(key.utf8)).prefix(16) + ".json"
        let e = VaultEngine(server: AppServer(api: api), stateURL: AppModel.supportDir.appendingPathComponent(name))
        let s = await e.state
        guard account?.key != key else { return }
        account = (key, user)
        engine = e
        settings = s
        result = .init(notes: s.notes.count)
        lastSync = nil
        lastError = nil
        watch()
    }

    // MARK: passes

    /// Run something on the engine after whatever it's doing now.
    private func inTurn(_ work: @escaping @MainActor () async -> Void) async {
        let before = last
        let t = Task { @MainActor in
            await before?.value
            await work()
        }
        last = t
        await t.value
    }

    private func syncSoon() {
        soon?.invalidate()
        let t = Timer(timeInterval: 3, repeats: false) { _ in Task { @MainActor in await VaultSync.shared.sync() } }
        RunLoop.main.add(t, forMode: .common)
        soon = t
    }

    func sync(asked: Bool = false) async {
        if asked { force = true }
        if account == nil || lastError != nil || asked { await findAccount() }
        guard settings.enabled, !passWaiting else { return }
        passWaiting = true
        await inTurn {
            self.passWaiting = false
            await self.pass()
        }
    }

    private func pass() async {
        guard let engine, let account, settings.enabled else { return }
        let forced = force
        force = false
        running = true
        if forced { emit() }
        do {
            let r = try await engine.sync(user: account.user, force: forced)
            guard self.account?.key == account.key else { running = false; return }
            result = r
            if r.paused != nil { result.notes = await engine.state.notes.count }
            lastError = nil
            if r.paused == nil { lastSync = Date() }
            if r.again { syncSoon() }
        } catch {
            if self.account?.key == account.key { lastError = error.localizedDescription }
        }
        running = false
        emit()
    }

    // MARK: settings

    /// Ask which vault to use. Cancelling changes nothing.
    func choose() async throws {
        await findAccount()
        guard let engine else { throw MacAPIError.notSignedIn }
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use This Vault"
        panel.message = "Choose your Obsidian vault, or make a new folder for one. CourseLoad makes a folder in it for each semester."
        if let f = settings.folder { panel.directoryURL = URL(fileURLWithPath: f, isDirectory: true) }
        NSApp.activate(ignoringOtherApps: true)
        let response: NSApplication.ModalResponse = await withCheckedContinuation { cont in
            panel.begin { cont.resume(returning: $0) }
        }
        guard response == .OK, let url = panel.url else { return }
        try await change { try await engine.use(folder: url.path) }
    }

    func set(enabled: Bool?, transcripts: Bool?) async throws {
        guard let engine else { throw MacAPIError.notSignedIn }
        try await change { try await engine.set(enabled: enabled, transcripts: transcripts) }
    }

    func resume(_ choice: String) async throws {
        guard let engine else { throw MacAPIError.notSignedIn }
        var names: [String] = []
        if case .existing(let n)? = result.paused { names = n }
        try await change { try await engine.resume(choice, names: names) }
    }

    private func change(_ work: @escaping @MainActor () async throws -> Void) async throws {
        var failed: Error?
        await inTurn {
            do { try await work() } catch { failed = error }
            if let s = await self.engine?.state { self.settings = s }
            self.result = .init(notes: self.settings.notes.count)
            self.lastError = nil
        }
        watch()
        if let failed { throw failed }
        emit()
        Task { await self.sync() }
    }

    func reveal() {
        guard let f = settings.folder else { return }
        NSWorkspace.shared.open(URL(fileURLWithPath: f, isDirectory: true))
    }

    // MARK: watching the vault

    private func watch() {
        let folder = settings.enabled ? settings.folder : nil
        // Without this, macOS slows the timers down while the window is hidden.
        if folder != nil, awake == nil {
            awake = ProcessInfo.processInfo.beginActivity(options: .userInitiatedAllowingIdleSystemSleep, reason: "Keeping your notes in step")
        } else if folder == nil, let a = awake {
            ProcessInfo.processInfo.endActivity(a)
            awake = nil
        }
        guard folder != watching else { return }
        if let s = stream {
            FSEventStreamStop(s)
            FSEventStreamInvalidate(s)
            FSEventStreamRelease(s)
            stream = nil
        }
        watching = folder
        guard let folder else { return }
        let changed: FSEventStreamCallback = { _, _, count, paths, _, _ in
            let list = unsafeBitCast(paths, to: NSArray.self) as? [String] ?? []
            // Obsidian saves its own window layout all the time; that isn't a note.
            guard count > 0, list.contains(where: { !$0.contains("/.obsidian/") && !$0.contains("/.trash/") && !$0.hasSuffix("/.DS_Store") }) else { return }
            Task { @MainActor in VaultSync.shared.syncSoon() }
        }
        let flags = kFSEventStreamCreateFlagUseCFTypes | kFSEventStreamCreateFlagFileEvents | kFSEventStreamCreateFlagWatchRoot
        guard let s = FSEventStreamCreate(nil, changed, nil, [folder] as CFArray, FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                                          0.5, FSEventStreamCreateFlags(flags)) else { return }
        FSEventStreamSetDispatchQueue(s, .main)
        FSEventStreamStart(s)
        stream = s
    }
}
