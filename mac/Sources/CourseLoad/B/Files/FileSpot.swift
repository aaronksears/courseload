import AppKit

/// One file to look at: something kept with a class, or attached to an assignment.
struct FileSpot: Hashable, Identifiable {
    enum Home: Hashable { case materials, assignment }
    var id: String, home: Home, title: String, filename: String, symbol: String, classId: String?
    /// A line under its title on its own page.
    var detail = ""

    init(_ m: Materials.File, _ classId: String) {
        id = m.id; home = .materials; title = m.title; filename = m.filename; symbol = Materials.symbol(m.kind); self.classId = classId; detail = m.kind_label
    }
    init(_ f: AssignmentFile, _ classId: String?, work: String) {
        id = f.id; home = .assignment; title = f.filename; filename = f.filename; symbol = FileKind.symbol(f.filename); self.classId = classId; detail = work
    }
    // The same file under a new name is still that file, so a tab showing it stays put.
    static func == (a: Self, b: Self) -> Bool { a.id == b.id && a.home == b.home }
    func hash(into h: inout Hasher) { h.combine(id); h.combine(home) }

    /// Pasted text has no file of its own.
    var name: String {
        let n = (filename.isEmpty ? title + ".txt" : filename).replacingOccurrences(of: "/", with: "-").replacingOccurrences(of: ":", with: "-")
        return n.isEmpty || n.hasPrefix(".") ? "file" + n : n
    }
    fileprivate var path: String { home == .materials ? "/materials/\(id)/file" : "/files/\(id)" }
}

enum FileKind {
    case pdf, text, other
    static func of(_ name: String) -> FileKind { switch (name as NSString).pathExtension.lowercased() { case "pdf": .pdf; case "txt", "text", "md", "markdown", "tex", "": .text; default: .other } }
    static func symbol(_ filename: String) -> String {
        switch (filename as NSString).pathExtension.lowercased() {
        case "pdf": "doc.richtext"; case "png", "jpg", "jpeg", "heic", "gif", "webp": "photo"; case "ppt", "pptx", "key": "rectangle.on.rectangle"; case "xls", "xlsx", "csv", "numbers": "tablecells"
        case "mp3", "m4a", "wav": "waveform"; case "mp4", "mov": "film"; case "zip": "doc.zipper"; default: "doc.text" }
    }
}

/// Files you've looked at, kept in the temporary folder so going back to one is instant. They never change once uploaded.
@MainActor
enum FileCache {
    private static let root = FileManager.default.temporaryDirectory.appendingPathComponent("courseload-files", isDirectory: true)
    private static var coming: [FileSpot: Task<URL, Error>] = [:]

    static func url(_ f: FileSpot) async throws -> URL {
        let folder = root.appendingPathComponent(f.id, isDirectory: true), url = folder.appendingPathComponent(f.name)
        if FileManager.default.fileExists(atPath: url.path) { return url }
        // Both sides, or a page and a side, can ask for the same one at once.
        if let t = coming[f] { return try await t.value }
        let t = Task {
            guard let api = APIClient.shared else { throw APIError.offline }
            let r = try await api.ok("GET", f.path, query: f.home == .assignment ? ["download": "true"] : [:])
            try await Task.detached { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true); try r.data.write(to: url, options: .atomic) }.value
            return url
        }
        coming[f] = t; defer { coming[f] = nil }
        return try await t.value
    }
    static func clear() { try? FileManager.default.removeItem(at: root) }

    /// Another app gets a copy of its own, so changes made there can't look like they were saved here.
    static func openElsewhere(_ f: FileSpot) {
        Task {
            do {
                let from = try await url(f), folder = root.appendingPathComponent("opened/" + UUID().uuidString, isDirectory: true), to = folder.appendingPathComponent(f.name)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: from, to: to)
                if !NSWorkspace.shared.open(to) { Store.shared.say("No app on this Mac opens \(f.name).", error: true) }
            } catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }
    static func save(_ f: FileSpot) {
        let s = NSSavePanel(); s.nameFieldStringValue = f.name
        guard s.runModal() == .OK, let to = s.url else { return }
        Task { do { try Data(contentsOf: try await url(f)).write(to: to, options: .atomic); Store.shared.say("Saved \(to.lastPathComponent).") } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
}
