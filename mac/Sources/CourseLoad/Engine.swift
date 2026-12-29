import Foundation
import IOKit.ps

/// Transcribes waiting recording parts on this Mac, one at a time, with the
/// local Python engine (Whisper + speaker labels). Only runs while plugged in
/// or above 40% battery, never while recording, and backs off when the Mac is hot.
@MainActor
final class Engine: ObservableObject {
    enum Status: String { case idle, paused, transcribing, installing, setupNeeded }

    @Published private(set) var status: Status = .idle
    @Published private(set) var reason = ""
    @Published private(set) var progress = 0
    @Published private(set) var current: [String: Any]?
    @Published private(set) var queue: [[String: Any]] = []
    @Published private(set) var lastError: String?
    private var setupLog: [String] = []

    static let minBattery = 40
    private let api: API
    private var timer: Timer?
    private var running: Process?
    private var busy = false
    private var overridePower = false

    init(api: API) { self.api = api }

    static var engineDir: URL { AppModel.supportDir.appendingPathComponent("engine", isDirectory: true) }
    static var python: URL { engineDir.appendingPathComponent("venv/bin/python") }
    static var tokenFile: URL { AppModel.supportDir.appendingPathComponent("hf_token") }
    static var workDir: URL {
        let d = AppModel.supportDir.appendingPathComponent("work", isDirectory: true)
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }
    static var bundledEngine: URL? { Bundle.main.resourceURL?.appendingPathComponent("engine", isDirectory: true) }
    static var readyMarker: URL { engineDir.appendingPathComponent("ready") }

    var isInstalled: Bool {
        FileManager.default.fileExists(atPath: Engine.readyMarker.path)
            && FileManager.default.fileExists(atPath: Engine.tokenFile.path)
    }

    func start() {
        timer = Timer.scheduledTimer(withTimeInterval: 60, repeats: true) { _ in
            Task { @MainActor in await AppModel.shared.engine.tick() }
        }
        kick()
    }

    func kick() { Task { await tick() } }

    func snapshot() -> [String: Any] {
        [
            "status": status.rawValue, "reason": reason, "progress": progress,
            "current": current as Any, "queue": queue, "lastError": lastError as Any,
            "installed": isInstalled, "setupLog": setupLog.suffix(12).joined(separator: "\n"),
            "power": Power.describe(),
        ]
    }

    private func publish() {
        AppModel.shared.emit("engine", snapshot())
        MenuBar.shared?.refresh()
    }

    /// "Process now": ignore the battery rule for this run of the queue.
    func processNow() {
        overridePower = true
        kick()
    }

    // MARK: queue

    func tick() async {
        guard !busy, status != .installing else { return }
        busy = true
        defer { busy = false }

        if let q = try? await api.ok("GET", "/engine/queue").list { queue = q }
        let waiting = queue.filter { ($0["status"] as? String) == "waiting" }

        guard isInstalled else {
            status = .setupNeeded
            reason = "Set up transcription in CourseLoad's recording settings"
            publish()
            return
        }
        if waiting.isEmpty {
            status = .idle
            reason = ""
            overridePower = false
            publish()
            return
        }
        if let why = blockReason() {
            status = .paused
            reason = why
            publish()
            return
        }
        guard let part = waiting.first, let pid = part["id"] as? String else { return }
        // Only go straight to the next one if this one actually ran; otherwise
        // (server unreachable, claim refused) wait for the next one-minute check.
        guard await transcribe(part: part, partId: pid) else { return }
        busy = false
        await tick() // next in line
    }

    /// Why we shouldn't transcribe right now, or nil if it's fine.
    private func blockReason() -> String? {
        if AppModel.shared.recorder.state != .idle { return "Waiting until recording stops" }
        let thermal = ProcessInfo.processInfo.thermalState
        if thermal == .serious || thermal == .critical { return "Waiting for the Mac to cool down" }
        if !overridePower, !Power.ok(minBattery: Engine.minBattery) {
            return "Waiting for power: plug in or charge above \(Engine.minBattery)%"
        }
        return nil
    }

    /// Returns false if it couldn't start (so the caller doesn't retry right away).
    @discardableResult
    private func transcribe(part: [String: Any], partId pid: String) async -> Bool {
        let ext = (part["ext"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "m4a"
        let audio = Engine.workDir.appendingPathComponent("\(pid).\(ext)")
        let outJSON = Engine.workDir.appendingPathComponent("\(pid).json")
        defer {
            try? FileManager.default.removeItem(at: audio)
            try? FileManager.default.removeItem(at: outJSON)
        }
        do {
            try await api.ok("POST", "/parts/\(pid)/claim")
        } catch {
            lastError = error.localizedDescription
            return false
        }
        status = .transcribing
        reason = ""
        progress = 0
        current = part
        publish()
        let began = Date()
        do {
            try await api.download("/parts/\(pid)/audio", to: audio)
            guard let script = Engine.bundledEngine?.appendingPathComponent("transcribe.py") else {
                throw MacAPIError.http(500, "The transcription script is missing from the app")
            }
            let result = try await runPython(script: script, args: [
                "--audio", audio.path, "--out", outJSON.path, "--hf-token-file", Engine.tokenFile.path,
            ], partId: pid)
            if result == .stoppedForPower {
                try? await api.request("POST", "/parts/\(pid)/release")
                status = .paused
                reason = blockReason() ?? "Paused"
                current = nil
                publish()
                return false
            }
            let data = try Data(contentsOf: outJSON)
            guard var body = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                throw MacAPIError.http(500, "The transcription engine wrote an unreadable result")
            }
            body["processing_sec"] = Date().timeIntervalSince(began)
            try await api.ok("POST", "/parts/\(pid)/transcript", json: body)
            lastError = nil
            // A family member's recording: say whose it is, and don't link to a page this account can't open.
            let owner = (part["owner_name"] as? String).flatMap { $0.isEmpty ? nil : $0 }
            Notifier.post(title: owner.map { "Transcript ready for \($0)" } ?? "Transcript ready",
                          body: [part["class_name"] as? String, part["recording_title"] as? String]
                              .compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · "),
                          path: owner == nil ? "/recordings/\(part["recording_id"] as? String ?? "")" : "/settings#recordings")
            AppModel.shared.emit("transcribed", ["partId": pid, "recordingId": part["recording_id"] as Any])
        } catch {
            lastError = error.localizedDescription
            try? await api.request("POST", "/parts/\(pid)/fail", json: ["error": error.localizedDescription])
        }
        status = .idle
        current = nil
        progress = 0
        publish()
        return true
    }

    // MARK: running Python

    enum RunResult { case done, stoppedForPower }

    private func runPython(script: URL, args: [String], partId: String) async throws -> RunResult {
        let p = Process()
        p.executableURL = Engine.python
        p.arguments = [script.path] + args
        p.qualityOfService = .utility
        var env = ProcessInfo.processInfo.environment
        env["PYTHONUNBUFFERED"] = "1"
        env["HF_HOME"] = Engine.engineDir.appendingPathComponent("models").path
        env["PATH"] = Engine.python.deletingLastPathComponent().path + ":/usr/bin:/bin"
        p.environment = env
        let out = Pipe()
        let err = Pipe()
        p.standardOutput = out
        p.standardError = err
        var stderrTail = ""
        var lastSent = 0
        var lastSentAt = Date.distantPast
        var stoppedForPower = false

        let lines = AsyncLines(out.fileHandleForReading)
        let errLines = AsyncLines(err.fileHandleForReading)
        try p.run()
        running = p

        // Watch power and recording while it runs.
        let watch = Timer.scheduledTimer(withTimeInterval: 15, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.running === p else { return }
                if let why = self.blockReason() {
                    stoppedForPower = true
                    self.reason = why
                    p.terminate()
                }
            }
        }
        defer { watch.invalidate() }

        async let errDone: Void = {
            for await line in errLines {
                await MainActor.run { stderrTail = String((stderrTail + line + "\n").suffix(4000)) }
            }
        }()
        for await line in lines {
            if line.hasPrefix("PROGRESS "), let n = Int(line.dropFirst(9).trimmingCharacters(in: .whitespaces)) {
                progress = n
                publish()
                if n - lastSent >= 5 || Date().timeIntervalSince(lastSentAt) > 60 {
                    lastSent = n
                    lastSentAt = Date()
                    try? await api.request("POST", "/parts/\(partId)/progress", json: ["progress": n])
                }
            }
        }
        _ = await errDone
        p.waitUntilExit()
        running = nil
        if stoppedForPower { return .stoppedForPower }
        guard p.terminationStatus == 0 else {
            let msg = stderrTail.split(separator: "\n").last(where: { $0.hasPrefix("ERROR ") })
                .map { String($0.dropFirst(6)) } ?? stderrTail.split(separator: "\n").suffix(3).joined(separator: " ")
            throw MacAPIError.http(500, msg.isEmpty ? "Transcription stopped (exit \(p.terminationStatus))" : msg)
        }
        return .done
    }

    /// Stop transcribing now (the app is quitting or updating). The part goes back in line.
    func stopCurrent() async {
        guard let p = running, let pid = current?["id"] as? String else { return }
        p.terminate()
        try? await api.request("POST", "/parts/\(pid)/release")
    }

    var isBusy: Bool { status == .transcribing || status == .installing }

    // MARK: setup

    /// Save the Hugging Face token and install the engine (Python, Whisper, pyannote).
    func setup(token: String?) async throws {
        if let token, !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let t = token.trimmingCharacters(in: .whitespacesAndNewlines)
            try t.write(to: Engine.tokenFile, atomically: true, encoding: .utf8)
            try FileManager.default.setAttributes([.posixPermissions: 0o600], ofItemAtPath: Engine.tokenFile.path)
        }
        guard FileManager.default.fileExists(atPath: Engine.tokenFile.path) else {
            throw MacAPIError.http(400, "Paste your Hugging Face token first")
        }
        guard let setupScript = Engine.bundledEngine?.appendingPathComponent("setup.sh") else {
            throw MacAPIError.http(500, "The setup script is missing from the app")
        }
        status = .installing
        reason = "Installing the transcription engine (a few GB, one time)"
        setupLog = []
        publish()
        defer { if status == .installing { status = .idle } }

        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/bash")
        p.arguments = [setupScript.path, Engine.engineDir.path, Engine.tokenFile.path]
        let pipe = Pipe()
        p.standardOutput = pipe
        p.standardError = pipe
        let lines = AsyncLines(pipe.fileHandleForReading)
        try p.run()
        for await line in lines {
            setupLog.append(line)
            if setupLog.count > 200 { setupLog.removeFirst(100) }
            if line.hasPrefix("STEP ") { reason = String(line.dropFirst(5)) }
            publish()
        }
        p.waitUntilExit()
        guard p.terminationStatus == 0 else {
            status = .setupNeeded
            let msg = setupLog.last(where: { $0.hasPrefix("ERROR ") }).map { String($0.dropFirst(6)) }
                ?? "Setup failed. See the log below."
            reason = msg
            publish()
            throw MacAPIError.http(500, msg)
        }
        status = .idle
        reason = ""
        publish()
        kick()
    }
}

/// Reads a pipe line by line.
struct AsyncLines: AsyncSequence {
    typealias Element = String
    let handle: FileHandle
    init(_ h: FileHandle) { handle = h }

    func makeAsyncIterator() -> AsyncStream<String>.Iterator {
        let h = handle
        return AsyncStream<String> { cont in
            var buffer = Data()
            h.readabilityHandler = { fh in
                let chunk = fh.availableData
                if chunk.isEmpty {
                    if !buffer.isEmpty, let s = String(data: buffer, encoding: .utf8) { cont.yield(s) }
                    h.readabilityHandler = nil
                    cont.finish()
                    return
                }
                buffer.append(chunk)
                while let nl = buffer.firstIndex(of: 0x0A) {
                    let lineData = buffer[buffer.startIndex..<nl]
                    buffer.removeSubrange(buffer.startIndex...nl)
                    let s = String(decoding: lineData, as: UTF8.self)
                    // tqdm uses \r for redraws; keep the last segment.
                    cont.yield(s.split(separator: "\r").last.map(String.init) ?? s)
                }
            }
        }.makeAsyncIterator()
    }
}

/// Battery and charger state.
enum Power {
    static func info() -> (onAC: Bool, percent: Int?) {
        guard let blob = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let list = IOPSCopyPowerSourcesList(blob)?.takeRetainedValue() as? [CFTypeRef] else {
            return (true, nil)
        }
        let providing = IOPSGetProvidingPowerSourceType(blob)?.takeUnretainedValue() as String?
        let onAC = providing == kIOPSACPowerValue
        for src in list {
            guard let d = IOPSGetPowerSourceDescription(blob, src)?.takeUnretainedValue() as? [String: Any] else { continue }
            if let cur = d[kIOPSCurrentCapacityKey] as? Int, let max = d[kIOPSMaxCapacityKey] as? Int, max > 0 {
                return (onAC, cur * 100 / max)
            }
        }
        return (onAC, nil) // a Mac with no battery
    }

    static func ok(minBattery: Int) -> Bool {
        let i = info()
        return i.onAC || (i.percent ?? 100) >= minBattery
    }

    static func describe() -> [String: Any] {
        let i = info()
        return ["onAC": i.onAC, "percent": i.percent as Any]
    }
}
