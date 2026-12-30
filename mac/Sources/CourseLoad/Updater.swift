import AppKit
import Foundation

/// Rebuilds the app from your copy of the CourseLoad repository when the code
/// it's built from has new commits there (after you pull or merge), then relaunches it.
@MainActor
final class Updater: ObservableObject {
    @Published private(set) var latest: String?
    @Published private(set) var building = false
    @Published private(set) var log: [String] = []
    @Published private(set) var error: String?

    var current: String { AppModel.shared.version }
    var available: Bool {
        guard let latest else { return false }
        return latest != current.replacingOccurrences(of: "+local", with: "")
    }

    func snapshot() -> [String: Any] {
        [
            "current": current, "latest": latest as Any, "available": available, "building": building,
            "repoPath": AppModel.shared.repoPath, "log": log.suffix(15).joined(separator: "\n"),
            "error": error as Any, "blockedBy": blockedBy() as Any,
        ]
    }

    /// What's stopping an update right now, if anything.
    func blockedBy() -> String? {
        if AppModel.shared.recorder.state != .idle { return "Stop recording first" }
        if AppModel.shared.engine.isBusy { return "Wait for the transcript that's in progress" }
        return nil
    }

    /// The last commit that changed the app's code (mac/build.sh has the same list) in the repo on disk.
    func check() async -> [String: Any] {
        let repo = AppModel.shared.repoPath
        error = nil
        if repo.isEmpty || !FileManager.default.fileExists(atPath: repo + "/mac/build.sh") {
            error = "Can't find the CourseLoad folder. Set it in Settings > Updates."
            latest = nil
            return snapshot()
        }
        let (code, out) = await Updater.run("/usr/bin/git", ["-C", repo, "log", "-1", "--format=%h", "--", "mac", "ios/Core", "ios/Shared", "ios/Glass"])
        latest = code == 0 ? out.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        if code != 0 { error = "git couldn't read the repository" }
        return snapshot()
    }

    func update() async throws {
        if let why = blockedBy() { throw MacAPIError.http(409, why) }
        guard !building else { return }
        building = true
        log = []
        error = nil
        AppModel.shared.emit("updater", snapshot())
        defer {
            building = false
            AppModel.shared.emit("updater", snapshot())
        }
        let repo = AppModel.shared.repoPath
        let (code, _) = await Updater.run("/bin/bash", [repo + "/mac/build.sh"]) { [weak self] line in
            Task { @MainActor in
                guard let self else { return }
                self.log.append(line)
                if self.log.count > 300 { self.log.removeFirst(100) }
                AppModel.shared.emit("updater", self.snapshot())
            }
        }
        guard code == 0 else {
            error = "The build failed. The log below says why."
            throw MacAPIError.http(500, error!)
        }
        // Open the new copy once this one has quit.
        let dest = NSHomeDirectory() + "/Applications/CourseLoad.app"
        let relaunch = Process()
        relaunch.executableURL = URL(fileURLWithPath: "/bin/sh")
        relaunch.arguments = ["-c", "sleep 1; /usr/bin/open \"$0\"", dest]
        try relaunch.run()
        NSApp.terminate(nil)
    }

    /// Run a command, streaming its output lines. Returns the exit code and all output.
    static func run(_ exe: String, _ args: [String], onLine: (@Sendable (String) -> Void)? = nil) async -> (Int32, String) {
        await withCheckedContinuation { cont in
            let p = Process()
            p.executableURL = URL(fileURLWithPath: exe)
            p.arguments = args
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = "/usr/bin:/bin:/usr/sbin:/sbin:/opt/homebrew/bin:/usr/local/bin"
            p.environment = env
            let pipe = Pipe()
            p.standardOutput = pipe
            p.standardError = pipe
            let collected = LockedText()
            pipe.fileHandleForReading.readabilityHandler = { h in
                let d = h.availableData
                guard !d.isEmpty else { return }
                let s = String(decoding: d, as: UTF8.self)
                collected.append(s)
                if let onLine { s.split(separator: "\n").forEach { onLine(String($0)) } }
            }
            p.terminationHandler = { proc in
                pipe.fileHandleForReading.readabilityHandler = nil
                let rest = pipe.fileHandleForReading.readDataToEndOfFile()
                if !rest.isEmpty { collected.append(String(decoding: rest, as: UTF8.self)) }
                cont.resume(returning: (proc.terminationStatus, collected.value))
            }
            do { try p.run() } catch { cont.resume(returning: (-1, error.localizedDescription)) }
        }
    }
}

final class LockedText: @unchecked Sendable {
    private var text = ""
    private let lock = NSLock()
    func append(_ s: String) { lock.lock(); text += s; lock.unlock() }
    var value: String { lock.lock(); defer { lock.unlock() }; return text }
}
