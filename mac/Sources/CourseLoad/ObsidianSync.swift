import AppKit
import CryptoKit
import Foundation

/// Keeps a folder (your Obsidian vault) up to date with CourseLoad's lecture and topic
/// notes. Every 15 minutes, and when you press Sync now, it asks the server whether
/// anything changed and writes only the notes that did, into <folder>/CourseLoad/.
///
/// Your edits are safe: a note you changed in Obsidian since CourseLoad last wrote it is
/// left alone (delete it to get CourseLoad's version back). Notes CourseLoad wrote that no
/// longer exist go to the Trash. Nothing outside the CourseLoad folder is touched.
@MainActor
final class ObsidianSync {
    static let shared = ObsidianSync()
    private var api: API?
    private var timer: Timer?
    private(set) var running = false
    private(set) var lastSync: Date?
    private(set) var lastError: String?
    private(set) var noteCount = 0
    private(set) var written = 0
    private(set) var keptEdits: [String] = []

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "obsidianEnabled") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "obsidianEnabled") }
    }
    static var folder: String? {
        get { UserDefaults.standard.string(forKey: "obsidianFolder") }
        set { UserDefaults.standard.set(newValue, forKey: "obsidianFolder") }
    }
    static var transcripts: Bool {
        get { UserDefaults.standard.object(forKey: "obsidianTranscripts") as? Bool ?? false }
        set { UserDefaults.standard.set(newValue, forKey: "obsidianTranscripts") }
    }

    /// What was written last time: the folder, the server's stamp, and a hash of each note.
    private struct Manifest: Codable {
        var folder: String = ""
        var transcripts: Bool = false
        var stamp: String = ""
        var files: [String: String] = [:]
    }

    private var manifestURL: URL { AppModel.supportDir.appendingPathComponent("obsidian-sync.json") }

    func start(api: API) {
        self.api = api
        timer = Timer.scheduledTimer(withTimeInterval: 15 * 60, repeats: true) { _ in
            Task { @MainActor in await ObsidianSync.shared.sync() }
        }
        Task { @MainActor in
            try? await Task.sleep(nanoseconds: 30_000_000_000)  // after you've signed in
            await ObsidianSync.shared.sync()
        }
    }

    func snapshot() -> [String: Any] {
        [
            "enabled": ObsidianSync.enabled, "folder": ObsidianSync.folder as Any,
            "transcripts": ObsidianSync.transcripts, "running": running, "lastSync": lastSync as Any,
            "lastError": lastError as Any, "notes": noteCount, "written": written, "keptEdits": keptEdits,
        ]
    }

    private func emit() { AppModel.shared.emit("obsidian", snapshot()) }

    /// Ask where the vault is. Returns the chosen path, or nil if you cancelled.
    func chooseFolder() async -> String? {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.canCreateDirectories = true
        panel.allowsMultipleSelection = false
        panel.prompt = "Use This Folder"
        panel.message = "Choose your Obsidian vault. CourseLoad keeps its notes in a CourseLoad folder inside it."
        if let f = ObsidianSync.folder { panel.directoryURL = URL(fileURLWithPath: f, isDirectory: true) }
        NSApp.activate(ignoringOtherApps: true)
        let response: NSApplication.ModalResponse = await withCheckedContinuation { cont in
            panel.begin { cont.resume(returning: $0) }
        }
        guard response == .OK, let url = panel.url else { return nil }
        ObsidianSync.folder = url.path
        return url.path
    }

    private func loadManifest() -> Manifest {
        guard let data = try? Data(contentsOf: manifestURL),
              let m = try? JSONDecoder().decode(Manifest.self, from: data) else { return Manifest() }
        return m
    }

    private func save(_ m: Manifest) {
        if let data = try? JSONEncoder().encode(m) { try? data.write(to: manifestURL, options: .atomic) }
    }

    private static func hash(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    /// Only plain relative paths inside the CourseLoad folder.
    private static func allowed(_ path: String) -> Bool {
        path.hasPrefix("CourseLoad/") && !path.hasPrefix("/") && !path.split(separator: "/").contains("..")
    }

    func sync(force: Bool = false) async {
        guard ObsidianSync.enabled, let folder = ObsidianSync.folder, let api, !running else { return }
        running = true
        lastError = nil
        emit()
        defer { running = false; emit() }

        var manifest = loadManifest()
        let sameSetup = manifest.folder == folder && manifest.transcripts == ObsidianSync.transcripts
        let since = (force || !sameSetup) ? "" : manifest.stamp
        do {
            let r = try await api.ok("GET", "/obsidian/sync?transcripts=\(ObsidianSync.transcripts)&since=\(since)")
            let d = r.dict
            guard let stamp = d["stamp"] as? String else { throw MacAPIError.http(r.status, "The server didn't send the notes.") }
            if (d["changed"] as? Bool) == false {
                lastSync = Date()
                written = 0
                return
            }
            let files = d["files"] as? [String: String] ?? [:]
            let root = URL(fileURLWithPath: folder, isDirectory: true)
            let fm = FileManager.default
            guard fm.fileExists(atPath: root.path) else {
                throw MacAPIError.http(0, "The vault folder isn't there any more. Choose it again.")
            }
            var hashes: [String: String] = [:]
            var kept: [String] = []
            var wrote = 0
            for (path, text) in files where ObsidianSync.allowed(path) {
                let url = root.appendingPathComponent(path)
                let data = Data(text.utf8)
                let h = ObsidianSync.hash(data)
                if let existing = try? Data(contentsOf: url) {
                    let now = ObsidianSync.hash(existing)
                    if now == h {
                        hashes[path] = h
                        continue
                    }
                    // Changed in Obsidian since CourseLoad wrote it: keep your version.
                    if manifest.folder == folder, let before = manifest.files[path], before != now {
                        kept.append(path)
                        hashes[path] = before
                        continue
                    }
                }
                try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try data.write(to: url, options: .atomic)
                hashes[path] = h
                wrote += 1
            }
            // Notes for lectures or topics that are gone: to the Trash, unless you edited them.
            if manifest.folder == folder {
                for (path, before) in manifest.files where files[path] == nil && ObsidianSync.allowed(path) {
                    let url = root.appendingPathComponent(path)
                    if let existing = try? Data(contentsOf: url), ObsidianSync.hash(existing) == before {
                        try? fm.trashItem(at: url, resultingItemURL: nil)
                    }
                }
            }
            manifest = Manifest(folder: folder, transcripts: ObsidianSync.transcripts, stamp: stamp, files: hashes)
            save(manifest)
            noteCount = files.count
            written = wrote
            keptEdits = kept.sorted()
            lastSync = Date()
        } catch {
            lastError = error.localizedDescription
        }
    }
}
