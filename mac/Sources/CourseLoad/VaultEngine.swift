import CryptoKit
import Foundation

struct VaultReply { let status: Int; let data: Data }

/// What the engine needs from the server, so the tests can stand in front of it.
protocol VaultServer: Sendable {
    func send(_ method: String, _ path: String, body: Data?) async throws -> VaultReply
}

struct VaultError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// Keeps your notes on the server and in an Obsidian vault the same, both ways.
///
/// Each pass: put the folders where the server says they are, look through the files, send what
/// changed here, then bring over what changed there. The server settles clashes by keeping both
/// texts. The rules that keep writing safe:
///  - A file is only overwritten or removed if its text is what was last synced. Anything newer
///    is sent first.
///  - Removed files with writing in them go to the Trash.
///  - A missing file counts as deleted only after it's been gone for a few seconds. Many gone at
///    once, or a whole folder, stops everything until you say what you meant.
///  - Only folders CourseLoad made (or you said to use) are read. The rest of the vault isn't.
actor VaultEngine {
    /// One note as it was when both sides last agreed.
    struct Entry: Codable {
        var folder: String, path: String  // where its file is
        var serverFolder: String, serverPath: String  // where the server has it
        var base: Int  // the server's body_rev
        var hash: String
        var inode: UInt64
        var written: Bool
    }

    struct State: Codable {
        var client = "mac-" + UUID().uuidString.lowercased()
        var folder: String?  // the vault
        var enabled = false
        var transcripts = false
        var rev = 0
        var folders: [String: Folder] = [:]
        var notes: [String: Entry] = [:]
        var accepted: [String] = []  // folders that were there before, and you said to use
        var refetch: Set<String> = []  // notes to ask for again: they had to wait for something here
        var stamp = ""
        var generated: [String: [String: String]] = [:]  // folder id -> path -> hash
        var pdfs: [String: [String: Page]]?  // the same, for handwritten pages. Optional: older state files don't have it
    }
    struct Page: Codable { var id: String, rev: Int, hash: String }

    struct Folder: Codable {
        var kind: String, path: String
        var inode: UInt64 = 0
    }

    enum Paused: Equatable {
        case missing(String)
        case vanished(Int)
        case existing([String])
    }

    struct Skip: Equatable { let path: String, reason: String }
    struct Result { var paused: Paused?; var skipped: [Skip] = []; var again = false; var notes = 0 }

    private struct ServerNote: Decodable {
        var id: String, folder_id: String, path: String, body: String, body_rev: Int, deleted_at: String?
    }
    private struct ServerFolder: Decodable { var id: String, kind: String, path: String }
    private struct Changes: Decodable {
        var user: String, rev: Int, reset: Bool, folders: [ServerFolder], notes: [ServerNote], drawings_rev: Int?
    }
    private struct Saved: Decodable { var note: ServerNote; var copy: ServerNote? }
    private struct Generated: Decodable { var stamp: String, changed: Bool, folders: [String: [String: String]]?, pdfs: [String: [String: PDF]]? }
    private struct PDF: Decodable { var id: String, rev: Int }

    private struct File { var folder: String, path: String, inode: UInt64, size: Int, modified: Date, ready: Bool }
    private struct Seen { var inode: UInt64, size: Int, modified: Date, hash: String, written: Bool }

    static let general = "General", generatedFolder = "CourseLoad", handwriting = "Handwriting"
    static let maxBytes = 1024 * 1024
    static let manyGone = 10

    private let server: VaultServer
    private let stateURL: URL
    private let settle: TimeInterval  // a file changed this recently may still be being written
    private let goneAfter: TimeInterval
    private let trash: @Sendable (URL) throws -> Void
    private(set) var state: State
    private var gone: [String: Date] = [:]
    private var cache: [String: Seen] = [:]
    private var refused: [String: String] = [:]  // path -> hash and why, so it isn't sent every pass
    private var allowDeletes = false
    private var skipped: [Skip] = []
    private var again = false
    private var lastGenerated = Date.distantPast
    private let fm = FileManager.default
    /// Tests stop a pass partway with this.
    var checkpoint: (@Sendable (String) throws -> Void)?

    init(server: VaultServer, stateURL: URL, settle: TimeInterval = 2.5, goneAfter: TimeInterval = 5,
         trash: @escaping @Sendable (URL) throws -> Void = { try FileManager.default.trashItem(at: $0, resultingItemURL: nil) }) {
        self.trash = trash
        self.server = server
        self.stateURL = stateURL
        self.settle = settle
        self.goneAfter = goneAfter
        state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: stateURL))) ?? State()
    }

    func setCheckpoint(_ f: (@Sendable (String) throws -> Void)?) { checkpoint = f }

    // MARK: settings

    /// Another vault starts over: the files in the old one are left as they are.
    func use(folder: String) throws {
        if state.folder != folder {
            var fresh = State()
            fresh.client = state.client
            fresh.transcripts = state.transcripts
            state = fresh
            gone = [:]; cache = [:]; refused = [:]
        }
        state.folder = folder
        state.enabled = true
        try save()
    }

    func set(enabled: Bool? = nil, transcripts: Bool? = nil) throws {
        if let enabled { state.enabled = enabled }
        if let transcripts, transcripts != state.transcripts {
            state.transcripts = transcripts
            state.stamp = ""
            lastGenerated = .distantPast
        }
        try save()
    }

    /// Your answer to a pause.
    func resume(_ choice: String, names: [String]) throws {
        switch choice {
        case "use": state.accepted += names
        case "delete":
            allowDeletes = true
            for id in gone.keys { gone[id] = .distantPast }
        case "restore":
            for (id, _) in gone { state.notes[id] = nil; state.refetch.insert(id) }
            gone = [:]
        default: break
        }
        try save()
    }

    private func save() throws {
        try JSONEncoder().encode(state).write(to: stateURL, options: .atomic)
    }

    // MARK: talking to the server

    private func call<T: Decodable>(_ method: String, _ path: String, _ json: [String: Any]? = nil, as: T.Type) async throws -> (Int, T?, String) {
        let r = try await server.send(method, path, body: try json.map { try JSONSerialization.data(withJSONObject: $0) })
        if (200..<300).contains(r.status) { return (r.status, try JSONDecoder().decode(T.self, from: r.data), "") }
        let detail = ((try? JSONSerialization.jsonObject(with: r.data)) as? [String: Any])?["detail"] as? String
        // Anything but a plain "no" about this one note stops the pass; the next one tries again.
        guard [400, 404, 409, 413, 422].contains(r.status) else {
            throw VaultError(message: detail ?? "The server had a problem (\(r.status)).")
        }
        return (r.status, nil, detail ?? "The server didn't accept it.")
    }

    private var expected: String?  // the account this vault belongs to

    private func changes() async throws -> Changes {
        let (status, d, why) = try await call("GET", "/notes/changes?since=\(state.rev)", as: Changes.self)
        guard let d else {
            throw VaultError(message: status == 404 ? "Update your CourseLoad server to sync notes." : why)
        }
        if let expected, d.user != expected { throw VaultError(message: "Someone else signed in.") }
        return d
    }

    // MARK: files

    private var root: URL { URL(fileURLWithPath: state.folder ?? "/nonexistent", isDirectory: true) }

    private static func nfc(_ s: String) -> String { s.precomposedStringWithCanonicalMapping }
    private static func key(_ s: String) -> String { nfc(s).lowercased() }
    static func hash(_ d: Data) -> String { SHA256.hash(data: d).map { String(format: "%02x", $0) }.joined() }
    private static func isWritten(_ d: Data) -> Bool {
        !String(decoding: d, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private static func info(_ url: URL) -> stat? {
        var s = stat()
        return lstat(url.path, &s) == 0 ? s : nil
    }
    private static func isFolder(_ url: URL) -> Bool { info(url).map { $0.st_mode & S_IFMT == S_IFDIR } ?? false }
    private static func inode(_ url: URL) -> UInt64 { info(url).map { UInt64($0.st_ino) } ?? 0 }

    /// A plain path inside a folder: nothing hidden, nothing that climbs out.
    private static func safe(_ path: String) -> Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return !parts.isEmpty && !parts.contains { $0.isEmpty || $0.hasPrefix(".") }
    }

    private func url(_ folder: String, _ path: String) -> URL? {
        guard let f = state.folders[folder], Self.safe(f.path), Self.safe(path) else { return nil }
        return root.appendingPathComponent(f.path + "/" + path)
    }

    /// Make the folder for a file, and be sure it's really inside the vault (not through a link).
    private func makeParent(of url: URL) throws {
        let parent = url.deletingLastPathComponent()
        var up = parent
        while !fm.fileExists(atPath: up.path) { up = up.deletingLastPathComponent() }
        let inside = root.resolvingSymlinksInPath().path
        let real = up.resolvingSymlinksInPath().path
        guard real == inside || real.hasPrefix(inside + "/") else {
            throw VaultError(message: "\(parent.lastPathComponent) is a link to somewhere outside the vault.")
        }
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
    }

    /// Rename without ever replacing something else.
    private func move(_ from: URL, _ to: URL) throws {
        try makeParent(of: to)
        let same = Self.inode(from) == Self.inode(to)  // only the capitals change
        let failed = same ? rename(from.path, to.path) : renamex_np(from.path, to.path, UInt32(RENAME_EXCL))
        guard failed == 0 else { throw VaultError(message: "Couldn't rename \(from.lastPathComponent): \(String(cString: strerror(errno))).") }
    }

    private func write(_ text: String, to url: URL) throws -> UInt64 { try write(Data(text.utf8), to: url) }
    private func write(_ data: Data, to url: URL) throws -> UInt64 {
        try makeParent(of: url)
        try data.write(to: url, options: .atomic)
        return Self.inode(url)
    }

    private func discard(_ url: URL, written: Bool) throws {
        guard written else { return try fm.removeItem(at: url) }
        do { try trash(url) } catch {
            // Some disks have no Trash. Obsidian's own is a hidden folder in the vault, which is never read here.
            let bin = root.appendingPathComponent(".trash", isDirectory: true)
            try fm.createDirectory(at: bin, withIntermediateDirectories: true)
            var to = bin.appendingPathComponent(url.lastPathComponent)
            if Self.info(to) != nil { to = bin.appendingPathComponent("\(UUID().uuidString.prefix(8)) \(url.lastPathComponent)") }
            try fm.moveItem(at: url, to: to)
        }
    }

    /// A free name beside this one, for something that's in the way for a moment.
    private func aside(_ url: URL) -> URL {
        let ext = url.pathExtension.isEmpty ? "" : "." + url.pathExtension
        let base = url.deletingPathExtension().path
        var n = 1
        while true {
            let u = URL(fileURLWithPath: "\(base) (moving\(n == 1 ? "" : " \(n)"))\(ext)")
            if Self.info(u) == nil { return u }
            n += 1
        }
    }

    private func hashOf(_ url: URL) throws -> String { Self.hash(try Data(contentsOf: url)) }

    // MARK: a pass

    /// The account this vault belongs to, asked before anything is touched.
    func account() async throws -> String {
        expected = nil
        return try await changes().user
    }

    func sync(user: String? = nil, force: Bool = false) async throws -> Result {
        guard state.enabled, state.folder != nil else { return Result() }
        skipped = []
        again = false
        expected = user
        defer { allowDeletes = false }
        guard Self.isFolder(root.resolvingSymlinksInPath()) else {
            return Result(paused: .missing("The vault folder isn't there. If it's on another disk, connect it; if you moved it, choose it again."))
        }
        var feed = try await changes()
        if feed.reset {
            afterRestoredBackup(feed)
            feed = try await changes()
        }
        if let paused = try placeFolders(feed.folders) { return Result(paused: paused) }

        let files = try scan()
        let (sent, paused) = try await push(files, known: Set(feed.folders.map(\.id)))
        if let paused { try save(); return Result(paused: paused, skipped: skipped) }
        if sent { feed = try await changes() }
        try await pull(feed)
        try removeOldFolders(feed.folders)
        try save()
        let now = [feed.rev, feed.drawings_rev ?? 0]
        if force || now != generatedRev && Date().timeIntervalSince(lastGenerated) > 5 * 60 || Date().timeIntervalSince(lastGenerated) > 15 * 60 {
            try await writeGenerated(force: force)
            generatedRev = now
        }
        return Result(skipped: skipped, again: again, notes: state.notes.count)
    }
    private var generatedRev: [Int] = []

    /// The server went back to a backup, so it may be behind this Mac. Nothing here is replaced by
    /// what it has: notes that differ are sent as if both sides had changed.
    private func afterRestoredBackup(_ feed: Changes) {
        let there = Dictionary(uniqueKeysWithValues: feed.notes.map { ($0.id, $0) })
        for (id, e) in state.notes {
            guard let n = there[id] else { state.notes[id] = nil; continue }
            if Self.hash(Data(n.body.utf8)) != e.hash && e.written || n.deleted_at != nil && e.written {
                state.notes[id]?.hash = ""
                state.notes[id]?.base = -1
            }
        }
        state.rev = 0
    }

    // MARK: folders

    private func placeFolders(_ wanted: [ServerFolder]) throws -> Paused? {
        // One you renamed or moved by hand goes back: folder names follow the class and semester names.
        for (_, f) in state.folders.sorted(by: { $0.value.path.count < $1.value.path.count }) where !Self.isFolder(root.appendingPathComponent(f.path)) {
            var places = [root]
            if f.kind == "class" { places += state.folders.values.filter { $0.kind == "term" }.map { root.appendingPathComponent($0.path) } }
            let found = places.lazy.flatMap { p in ((try? self.fm.contentsOfDirectory(atPath: p.path)) ?? []).map { p.appendingPathComponent($0) } }
                .first { f.inode != 0 && Self.isFolder($0) && Self.inode($0) == f.inode }
            if let found { try move(found, root.appendingPathComponent(f.path)) }
        }

        let known = Set(state.folders.values.filter { $0.kind == "term" }.map { Self.key($0.path) })
        let accepted = Set(state.accepted.map(Self.key))
        let inTheWay = wanted.filter { f in
            f.kind == "term" && !known.contains(Self.key(f.path)) && !accepted.contains(Self.key(f.path))
                && !((try? fm.contentsOfDirectory(atPath: root.appendingPathComponent(f.path).path)) ?? []).filter { !$0.hasPrefix(".") }.isEmpty
        }
        if !inTheWay.isEmpty { return .existing(inTheWay.map(\.path)) }

        for f in wanted.sorted(by: { ($0.kind == "term" ? 0 : 1, $0.path) < ($1.kind == "term" ? 0 : 1, $1.path) }) {
            guard Self.safe(f.path) else { throw VaultError(message: "The server sent a folder name that can't be used.") }
            let to = root.appendingPathComponent(f.path)
            if let old = state.folders[f.id], old.path != f.path {
                let from = root.appendingPathComponent(old.path)
                if Self.isFolder(from) {
                    if Self.info(to) != nil, Self.inode(to) != Self.inode(from) {
                        if let other = state.folders.first(where: { $0.key != f.id && Self.key($0.value.path) == Self.key(f.path) }) {
                            let spare = aside(to)  // two folders trading names
                            try move(to, spare)
                            moved(other.value.path, String(spare.path.dropFirst(root.path.count + 1)))
                        } else if try isEmpty(to) {
                            try fm.removeItem(at: to)
                        } else {
                            throw VaultError(message: "There's already a folder called \(f.path) in your vault. Rename it, and syncing will carry on.")
                        }
                    }
                    try move(from, to)
                }
                moved(old.path, f.path)
                try save()
            }
            if state.folders[f.id] == nil {
                state.folders[f.id] = Folder(kind: f.kind, path: f.path)
            }
            // A folder that's gone with writing in it is dealt with in `push`; it isn't quietly remade here.
            if Self.info(to) == nil, !state.notes.values.contains(where: { $0.folder == f.id && $0.written }) {
                for (id, e) in state.notes where e.folder == f.id { state.notes[id] = nil; state.refetch.insert(id) }
                try makeParent(of: to.appendingPathComponent("x"))
                if f.kind == "term" { try fm.createDirectory(at: to.appendingPathComponent(Self.general), withIntermediateDirectories: true) }
            }
            guard Self.info(to) == nil || Self.isFolder(to) else { throw VaultError(message: "\(f.path) in your vault isn't a folder.") }
            if Self.isFolder(to) { state.folders[f.id]?.inode = Self.inode(to) }
        }
        return nil
    }

    private func moved(_ from: String, _ to: String) {
        for (id, f) in state.folders {
            if f.path == from { state.folders[id]?.path = to }
            else if f.path.hasPrefix(from + "/") { state.folders[id]?.path = to + f.path.dropFirst(from.count) }
        }
    }

    private func isEmpty(_ url: URL) throws -> Bool {
        guard let all = fm.enumerator(at: url, includingPropertiesForKeys: [.isDirectoryKey]) else { return false }
        for case let u as URL in all where u.lastPathComponent != ".DS_Store" {
            if (try u.resourceValues(forKeys: [.isDirectoryKey])).isDirectory != true { return false }
        }
        return true
    }

    /// A class or semester that no longer exists. Its folder goes once nothing of yours is in it.
    private func removeOldFolders(_ wanted: [ServerFolder]) throws {
        let ids = Set(wanted.map(\.id))
        for (id, f) in state.folders.sorted(by: { $0.value.path.count > $1.value.path.count }) where !ids.contains(id) {
            if state.notes.values.contains(where: { $0.folder == id }) { again = true; continue }
            for (path, h) in state.generated[id] ?? [:] {
                if let u = url(id, path), (try? hashOf(u)) == h { try discard(u, written: true) }
            }
            for (path, p) in state.pdfs?[id] ?? [:] {
                if let u = url(id, path), (try? hashOf(u)) == p.hash { try discard(u, written: true) }
            }
            state.generated[id] = nil
            state.pdfs?[id] = nil
            let u = root.appendingPathComponent(f.path)
            if Self.isFolder(u), try isEmpty(u) { try fm.removeItem(at: u) }
            state.folders[id] = nil
        }
    }

    // MARK: looking through the files

    /// CourseLoad's own folder in a class, and its handwritten pages in a semester's.
    private func generatedHere(_ folder: String, _ path: String) -> Bool {
        let own = state.folders[folder]?.kind == "class" ? Self.generatedFolder : Self.generatedFolder + "/" + Self.handwriting
        return Self.key(path) == Self.key(own)
    }

    /// Every Markdown file in the folders CourseLoad looks after, except the ones it writes itself.
    private func scan() throws -> [File] {
        var out: [File] = []
        let classes = state.folders.filter { $0.value.kind == "class" }
        let classByPath = Dictionary(classes.map { (Self.key($0.value.path), $0.key) }, uniquingKeysWith: { a, _ in a })

        func walk(_ dir: URL, folder: String, prefix: String, vaultPath: String) throws {
            for raw in try fm.contentsOfDirectory(atPath: dir.path) {
                var name = raw
                var ready = true
                if raw.hasPrefix("."), raw.lowercased().hasSuffix(".md.icloud") {  // in iCloud, not on this Mac
                    name = String(raw.dropFirst().dropLast(7))
                    ready = false
                }
                if name.hasPrefix(".") { continue }
                let u = dir.appendingPathComponent(raw)
                guard let s = Self.info(u) else { continue }
                name = Self.nfc(name)
                let inVault = vaultPath + "/" + name
                if s.st_mode & S_IFMT == S_IFDIR {
                    if let id = classByPath[Self.key(inVault)] {
                        try walk(u, folder: id, prefix: "", vaultPath: inVault)
                    } else if !generatedHere(folder, prefix + name) {
                        try walk(u, folder: folder, prefix: prefix + name + "/", vaultPath: inVault)
                    }
                } else if s.st_mode & S_IFMT == S_IFREG, name.lowercased().hasSuffix(".md") {
                    if ready, s.st_flags & UInt32(SF_DATALESS) != 0 { ready = false }
                    if !ready { try? fm.startDownloadingUbiquitousItem(at: u) }
                    let t = s.st_mtimespec
                    out.append(File(folder: folder, path: prefix + name, inode: UInt64(s.st_ino), size: Int(s.st_size),
                                    modified: Date(timeIntervalSince1970: Double(t.tv_sec) + Double(t.tv_nsec) / 1e9), ready: ready))
                }
            }
        }
        for (id, f) in state.folders where f.kind == "term" {
            let dir = root.appendingPathComponent(f.path)
            if Self.isFolder(dir) { try walk(dir, folder: id, prefix: "", vaultPath: f.path) }
        }
        return out
    }

    private func name(_ folder: String, _ path: String) -> String { (state.folders[folder]?.path ?? "") + "/" + path }

    /// A file's text and hash, or nil with the reason noted if it can't be a note.
    private func read(_ f: File) throws -> (text: String, seen: Seen)? {
        guard let u = url(f.folder, f.path) else { return nil }
        if f.size > Self.maxBytes { skip(f, "It's over 1 MB."); return nil }
        guard let data = try? Data(contentsOf: u) else { skip(f, "It couldn't be read."); return nil }
        let text = String(decoding: data, as: UTF8.self)
        guard Data(text.utf8) == data else { skip(f, "It isn't plain text."); return nil }
        let seen = Seen(inode: f.inode, size: f.size, modified: f.modified, hash: Self.hash(data), written: Self.isWritten(data))
        cache[name(f.folder, f.path)] = seen
        return (text, seen)
    }

    private func unchangedSinceRead(_ f: File) -> Seen? {
        guard let c = cache[name(f.folder, f.path)], c.inode == f.inode, c.size == f.size, c.modified == f.modified else { return nil }
        return c
    }

    private func skip(_ f: File, _ reason: String) { skipped.append(Skip(path: name(f.folder, f.path), reason: reason)) }

    // MARK: sending

    private func push(_ files: [File], known: Set<String>) async throws -> (sent: Bool, paused: Paused?) {
        // Which file is which note: the same file first, wherever it is now, then the same place.
        var fileOf: [String: File] = [:]
        var left = Dictionary(files.map { (name($0.folder, $0.path), $0) }, uniquingKeysWith: { a, _ in a })
        for (id, e) in state.notes {
            if let f = left[name(e.folder, e.path)], f.inode == e.inode { fileOf[id] = f; left[name(e.folder, e.path)] = nil }
        }
        let byInode = Dictionary(grouping: left.values, by: \.inode)
        for (id, e) in state.notes where fileOf[id] == nil {
            if let f = byInode[e.inode], f.count == 1 { fileOf[id] = f[0]; left[name(f[0].folder, f[0].path)] = nil }
        }
        let byKey = Dictionary(left.values.map { (Self.key(name($0.folder, $0.path)), $0) }, uniquingKeysWith: { a, _ in a })
        for (id, e) in state.notes where fileOf[id] == nil {
            if let f = byKey[Self.key(name(e.folder, e.path))] { fileOf[id] = f; left[name(f.folder, f.path)] = nil }
        }
        // Moved in a way that made a new file (another sync service): the same text somewhere new.
        for (id, e) in state.notes where fileOf[id] == nil && e.written {
            let same = left.values.filter { f in f.ready && (unchangedSinceRead(f)?.hash ?? (try? read(f))??.seen.hash) == e.hash }
            if same.count == 1 { fileOf[id] = same[0]; left[name(same[0].folder, same[0].path)] = nil }
        }

        // Gone. Wait a moment first: some apps save by removing the file and putting a new one there.
        let missing = state.notes.filter { fileOf[$0.key] == nil }
        gone = gone.filter { missing[$0.key] != nil }
        for id in missing.keys where gone[id] == nil { gone[id] = Date() }
        let due = missing.filter { Date().timeIntervalSince(gone[$0.key]!) >= goneAfter }
        if due.count < missing.count { again = true }
        let written = missing.filter(\.value.written)
        let folderGone = written.contains { e in state.folders[e.value.folder].map { !Self.isFolder(root.appendingPathComponent($0.path)) } ?? false }
        if !allowDeletes, written.count > Self.manyGone || folderGone {
            for id in missing.keys { gone[id] = gone[id] ?? Date() }
            return (false, .vanished(written.count))
        }

        var sent = false
        func patch(_ id: String, _ json: [String: Any]) async throws -> (Saved?, Int, String) {
            var body = json
            body["client"] = state.client
            let (status, saved, why) = try await call("PATCH", "/notes/\(id)", body, as: Saved.self)
            sent = true
            try checkpoint?("sent")
            return (saved, status, why)
        }

        // Renames first, so a name that was freed is free on the server too.
        for (id, f) in fileOf {
            guard let e = state.notes[id] else { continue }
            state.notes[id]?.inode = f.inode
            guard f.folder != e.folder || f.path != e.path else { continue }
            let (_, status, why) = try await patch(id, ["folder_id": f.folder, "path": f.path])
            state.notes[id]?.folder = f.folder
            state.notes[id]?.path = f.path
            // Taken as asked, or given a free name: either way `pull` compares with where the server had it.
            if status == 404 { state.notes[id] = nil } else if status != 200 { skip(f, why) } else {
                state.notes[id]?.serverFolder = ""
                state.refetch.insert(id)
            }
            try save()
        }

        for (id, f) in fileOf {
            guard let e = state.notes[id] else { continue }
            if !f.ready { continue }
            if let c = unchangedSinceRead(f), c.hash == e.hash { continue }
            guard let (text, seen) = try read(f) else { continue }
            if seen.hash == e.hash { continue }
            if Date().timeIntervalSince(f.modified) < settle { again = true; continue }
            if refused[name(f.folder, f.path)] == seen.hash { skip(f, "The server didn't accept it."); continue }
            let (saved, status, why) = try await patch(id, ["body": text, "base_rev": e.base])
            guard let saved else {
                if status == 404 { state.notes[id] = nil } else { refused[name(f.folder, f.path)] = seen.hash; skip(f, why) }
                continue
            }
            // This text is on the server now, in the note or in its other copy.
            state.notes[id]?.hash = seen.hash
            state.notes[id]?.written = seen.written
            if saved.note.body == text { state.notes[id]?.base = saved.note.body_rev } else { state.refetch.insert(id) }
            try save()
        }

        for (id, e) in due {
            let (status, _, _) = try await call("DELETE", "/notes/\(id)?base_rev=\(e.base)", as: Saved.self)
            sent = true
            state.notes[id] = nil
            gone[id] = nil
            if status == 409 { state.refetch.insert(id) }  // it has newer writing in it, so it comes back
            try save()
        }

        for f in left.values where f.ready {
            guard known.contains(f.folder) else { again = true; continue }  // its folder is on its way out
            if Date().timeIntervalSince(f.modified) < settle { again = true; continue }
            guard let (text, seen) = try read(f) else { continue }
            if refused[name(f.folder, f.path)] == seen.hash { skip(f, "The server didn't accept it."); continue }
            let (status, saved, why) = try await call(
                "POST", "/notes", ["folder_id": f.folder, "path": f.path, "body": text, "client": state.client], as: Saved.self)
            sent = true
            try checkpoint?("sent")
            guard let saved else {
                if status != 404 { refused[name(f.folder, f.path)] = seen.hash; skip(f, why) }
                continue
            }
            // If another note has that name, this file is its other copy, and `pull` gives it the copy's name.
            let n = saved.copy ?? saved.note
            if state.notes[n.id] == nil {
                state.notes[n.id] = Entry(folder: f.folder, path: f.path, serverFolder: saved.copy == nil ? n.folder_id : "",
                                          serverPath: saved.copy == nil ? f.path : "", base: n.body == text ? n.body_rev : 0,
                                          hash: seen.hash, inode: f.inode, written: seen.written)
            }
            if saved.copy != nil || n.path != f.path || n.body != text { state.refetch.insert(n.id) }
            if saved.copy != nil { state.refetch.insert(saved.note.id) }
            try save()
        }
        return (sent, nil)
    }

    // MARK: bringing over

    private func pull(_ feed: Changes) async throws {
        var notes = feed.notes
        let have = Set(notes.map(\.id))
        for id in state.refetch where !have.contains(id) {
            let (_, n, _) = try await call("GET", "/notes/\(id)", as: ServerNote.self)
            if let n { notes.append(n) }
        }
        let known = Set(feed.folders.map(\.id))
        var waiting = Set<String>()
        // Removals and renames first, so names are free when new files need them.
        for n in notes where n.deleted_at != nil { try remove(n) }
        let live = notes.filter { $0.deleted_at == nil }
        for n in live where state.notes[n.id] != nil {
            guard known.contains(n.folder_id), state.folders[n.folder_id] != nil else { waiting.insert(n.id); continue }
            if try !place(n) { waiting.insert(n.id) }
        }
        for (i, n) in live.enumerated() {
            guard known.contains(n.folder_id), state.folders[n.folder_id] != nil else { waiting.insert(n.id); continue }
            if try !fill(n) { waiting.insert(n.id) }
            if i % 25 == 24 { try save() }
            try checkpoint?("wrote")
        }
        state.refetch = waiting
        again = again || !waiting.isEmpty
        state.rev = feed.rev
    }

    private func remove(_ n: ServerNote) throws {
        guard let e = state.notes[n.id], let u = url(e.folder, e.path) else { return }
        if let data = try? Data(contentsOf: u) {
            guard Self.hash(data) == e.hash else { again = true; return }  // newer writing here: sent next time, which brings it back
            try discard(u, written: Self.isWritten(data))
        }
        state.notes[n.id] = nil
    }

    /// Move the note's file to where the server has it. False if something else is there for now.
    private func place(_ n: ServerNote) throws -> Bool {
        guard let e = state.notes[n.id] else { return true }
        if e.serverFolder == n.folder_id && e.serverPath == n.path { return true }
        if e.folder != n.folder_id || e.path != n.path {
            guard let from = url(e.folder, e.path), let to = url(n.folder_id, n.path) else { return true }
            guard Self.info(from) != nil else { return false }
            if Self.info(to) != nil, Self.inode(to) != Self.inode(from) {
                guard let other = state.notes.first(where: { $0.key != n.id && $0.value.folder == n.folder_id && Self.key($0.value.path) == Self.key(n.path) }) else { return false }
                let spare = aside(to)  // two notes trading names; the other one gets its own name in its turn
                try move(to, spare)
                state.notes[other.key]?.path = (n.path as NSString).deletingLastPathComponent.isEmpty
                    ? spare.lastPathComponent : (n.path as NSString).deletingLastPathComponent + "/" + spare.lastPathComponent
                state.notes[other.key]?.serverFolder = ""
                state.refetch.insert(other.key)
            }
            try move(from, to)
        }
        state.notes[n.id]?.folder = n.folder_id
        state.notes[n.id]?.path = n.path
        state.notes[n.id]?.serverFolder = n.folder_id
        state.notes[n.id]?.serverPath = n.path
        try save()
        return true
    }

    /// Put the server's text in the note's file. False if it has to wait for something here to be sent.
    private func fill(_ n: ServerNote) throws -> Bool {
        let theirs = Self.hash(Data(n.body.utf8))
        let written = Self.isWritten(Data(n.body.utf8))
        if let e = state.notes[n.id] {
            guard let u = url(e.folder, e.path) else { return true }
            if e.hash != theirs {
                guard (try? hashOf(u)) == e.hash else { again = true; return true }  // newer writing here goes first
                let inode = try write(n.body, to: u)  // on its own line: write reads `state` too
                state.notes[n.id]?.inode = inode
                state.notes[n.id]?.hash = theirs
                state.notes[n.id]?.written = written
            }
            state.notes[n.id]?.base = n.body_rev
            return true
        }
        guard let u = url(n.folder_id, n.path) else { return true }
        var entry = Entry(folder: n.folder_id, path: n.path, serverFolder: n.folder_id, serverPath: n.path,
                          base: n.body_rev, hash: theirs, inode: 0, written: written)
        if Self.info(u) != nil {
            // A file nobody has told the server about. The same text, or nothing on the server to lose: it's this note.
            guard !state.notes.values.contains(where: { $0.folder == n.folder_id && Self.key($0.path) == Self.key(n.path) }),
                  let now = try? hashOf(u), now == theirs || !written else { return false }
            entry.inode = Self.inode(u)
        } else {
            entry.inode = try write(n.body, to: u)
        }
        state.notes[n.id] = entry
        return true
    }

    // MARK: CourseLoad's own notes

    /// Summaries and topics, one way, into each class's CourseLoad folder. Ones you changed are left alone.
    private func writeGenerated(force: Bool) async throws {
        let (_, d, why) = try await call("GET", "/notes/vault?transcripts=\(state.transcripts)&drawings=true&since=\(force ? "" : state.stamp)", as: Generated.self)
        guard let d else { throw VaultError(message: why) }
        lastGenerated = Date()
        guard d.changed, let folders = d.folders else { return }
        for (id, files) in folders where state.folders[id] != nil {
            let before = state.generated[id] ?? [:]
            var now: [String: String] = [:]
            for (path, text) in files where path.hasPrefix(Self.generatedFolder + "/") {
                guard let u = url(id, path) else { continue }
                let h = Self.hash(Data(text.utf8))
                if let have = try? hashOf(u), have != h, have != before[path] {
                    now[path] = before[path] ?? ""  // changed in Obsidian
                    continue
                } else if (try? hashOf(u)) != h {
                    _ = try write(text, to: u)
                }
                now[path] = h
            }
            for (path, h) in before where files[path] == nil {
                if let u = url(id, path), (try? hashOf(u)) == h { try discard(u, written: true) }
            }
            state.generated[id] = now
        }
        let whole = try await writePages(d.pdfs ?? [:])
        state.stamp = whole ? d.stamp : ""
        try save()
    }

    /// The handwritten pages those notes show. False if one changed while they were being fetched.
    private func writePages(_ wanted: [String: [String: PDF]]) async throws -> Bool {
        var whole = true
        for id in Set(wanted.keys).union((state.pdfs ?? [:]).keys) where state.folders[id] != nil {
            let files = wanted[id] ?? [:]
            for (path, p) in files where path.hasPrefix("\(Self.generatedFolder)/\(Self.handwriting)/") {
                guard let u = url(id, path) else { continue }
                let before = state.pdfs?[id]?[path], have = try? hashOf(u)
                if let before, before.id == p.id, before.rev == p.rev, have == before.hash { continue }
                if have != nil, have != before?.hash { continue }  // drawn on in another app
                let r = try await server.send("GET", "/drawings/\(p.id)/pdf?rev=\(p.rev)", body: nil)
                guard r.status == 200 else {
                    guard [404, 409].contains(r.status) else { throw VaultError(message: "The server had a problem (\(r.status)).") }
                    whole = false
                    continue
                }
                _ = try write(r.data, to: u)
                state.pdfs = state.pdfs ?? [:]
                state.pdfs?[id, default: [:]][path] = Page(id: p.id, rev: p.rev, hash: Self.hash(r.data))
                try save()
            }
            for (path, p) in state.pdfs?[id] ?? [:] where files[path] == nil {
                if let u = url(id, path), (try? hashOf(u)) == p.hash { try discard(u, written: true) }
                state.pdfs?[id]?[path] = nil
            }
        }
        return whole
    }
}
