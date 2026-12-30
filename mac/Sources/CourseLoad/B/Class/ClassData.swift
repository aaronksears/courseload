import SwiftUI
import UniformTypeIdentifiers

/// The parts of a class page.
enum ClassPart: String, CaseIterable {
    case overview = "Overview", assignments = "Assignments", lectures = "Lectures", topics = "Topics", study = "Study"
    var symbol: String { switch self { case .overview: "square.grid.2x2"; case .assignments: "checklist"; case .lectures: "waveform"; case .topics: "point.3.connected.trianglepath.dotted"; case .study: "graduationcap" } }
    /// The website's name for it, from links.
    init?(web: String) { if let p = ClassPart.allCases.first(where: { $0.rawValue.lowercased() == web }) { self = p } else { return nil } }
}

/// A class's recordings, topics and study materials. Kept while the app is open, so going back to a class is instant.
@MainActor
final class ClassData: ObservableObject {
    private static var kept: [String: ClassData] = [:]
    static func of(_ id: String) -> ClassData { if let d = kept[id] { return d }; let d = ClassData(id); kept[id] = d; return d }
    static func clear() { kept = [:] }

    let id: String
    @Published var recs: [ClassRecording]?
    @Published var topics: ClassTopicsData?
    @Published var study: ClassStudyData?
    @Published var failed = false
    private init(_ id: String) { self.id = id }

    func load() async {
        async let r: Void = loadRecordings()
        async let t: Void = loadTopics()
        async let s: Void = loadStudy()
        _ = await (r, t, s)
        failed = recs == nil && topics == nil && study == nil
    }
    func loadRecordings() async { if let r = await Store.shared.recordings(classId: id) { recs = r } }
    func loadTopics() async { if let t = try? await APIClient.shared?.get("/classes/\(id)/topics", as: ClassTopicsData.self) { topics = t } }
    func loadStudy() async { if let s = try? await APIClient.shared?.get("/classes/\(id)/study", as: ClassStudyData.self) { study = s } }

    /// Every meeting of the class, joined with its recordings and notes, oldest first.
    func schedule(_ k: ClassInfo) -> [Lectures.Row] {
        Lectures.schedule(k, Store.shared.terms.first { $0.name == k.term }, recs ?? [], today: Day.today, notes: NoteStore.shared.inClass(k.id))
    }
}
extension Notification.Name { static let materialsChanged = Notification.Name("materialsChanged") }

/// A class's files. One kept with a lecture is the same file, with that lecture's day on it.
@MainActor
enum Materials {
    typealias File = ClassStudyData.Material
    static let limit = 50 << 20
    static let oldServer = "Files on lectures need the newest server. Open Settings, then Server, and press Update now."

    static func of(_ classId: String, _ date: String) async throws -> [File] {
        guard let api = APIClient.shared else { throw APIError.offline }
        let r = try await api.send("GET", "/classes/\(classId)/materials", query: ["lecture_date": date])
        if r.status == 405 || r.status == 404 && r.detail == "Not Found" { throw APIError.http(r.status, oldServer) }
        guard r.ok else { throw APIError.http(r.status, r.detail) }
        return try r.decode([File].self)
    }

    /// Asks for files, then adds them.
    static func choose(_ classId: String, date: String? = nil) {
        let p = NSOpenPanel(); p.allowsMultipleSelection = true; p.canChooseDirectories = false; p.prompt = "Add"
        if p.runModal() == .OK { let urls = p.urls; Task { await add(classId, urls, date: date) } }
    }

    @discardableResult
    static func add(_ classId: String, _ urls: [URL], date: String? = nil) async -> Bool {
        let store = Store.shared
        // One at a time: each saves on its own, and a big one can't hold up the rest.
        var added = 0
        for u in urls where u.isFileURL {
            let info = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if info?.isDirectory == true { store.say("\(u.lastPathComponent) is a folder. Add the files inside it instead.", error: true); continue }
            if (info?.fileSize ?? 0) > limit { store.say("\(u.lastPathComponent) is larger than 50 MB.", error: true); continue }
            guard let data = await Task.detached(operation: { try? Data(contentsOf: u) }).value else { store.say("Couldn't read \(u.lastPathComponent).", error: true); continue }
            do {
                // An older server would quietly keep it without its lecture.
                if let date, added == 0 { _ = try await of(classId, date) }
                var fields = ["kind": guess(u.lastPathComponent)]
                if let date { fields["lecture_date"] = date }
                let form = Store.form(fields, files: [.init(filename: u.lastPathComponent, contentType: UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream", data: data)])
                guard let r = try await APIClient.shared?.send("POST", "/classes/\(classId)/materials", body: form.body, contentType: form.type) else { throw APIError.offline }
                guard r.ok else { throw APIError.http(r.status, r.detail) }
                added += 1
            } catch { store.say(error.localizedDescription, error: true); break }
        }
        if added > 0 { changed(classId); if store.notice?.isError != true { store.say(added == 1 ? "File added." : "\(added) files added.") } }
        return added > 0
    }

    /// What a file probably is, from its name. You can change it.
    nonisolated static func guess(_ name: String) -> String {
        let n = name.lowercased(), ext = (n as NSString).pathExtension
        if ["ppt", "pptx", "key"].contains(ext) || n.contains("slide") { return "slides" }
        if ["exam", "midterm", "quiz", "final"].contains(where: n.contains) { return "old_exam" }
        if ["chapter", "reading", "textbook"].contains(where: n.contains) { return "reading" }
        return n.contains("notes") ? "notes" : "other"
    }

    static func open(_ m: File) {
        Task {
            do {
                guard let r = try await APIClient.shared?.ok("GET", "/materials/\(m.id)/file") else { return }
                let folder = FileManager.default.temporaryDirectory.appendingPathComponent("materials/\(m.id)", isDirectory: true)
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                let name = (m.filename.isEmpty ? m.title + ".txt" : m.filename).replacingOccurrences(of: "/", with: "-"), url = folder.appendingPathComponent(name)
                try r.data.write(to: url, options: .atomic)
                NSWorkspace.shared.open(url)
            } catch { Store.shared.say(error.localizedDescription, error: true) }
        }
    }
    static func change(_ classId: String, _ m: File, _ json: [String: Any]) {
        Task { do { try await APIClient.shared?.ok("PATCH", "/materials/\(m.id)", json: json); changed(classId) } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
    static func remove(_ classId: String, _ m: File) {
        Task { do { try await APIClient.shared?.ok("DELETE", "/materials/\(m.id)"); changed(classId) } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
    private static func changed(_ classId: String) { NotificationCenter.default.post(name: .materialsChanged, object: classId) }

    static func symbol(_ kind: String) -> String {
        switch kind { case "slides": "rectangle.on.rectangle"; case "reading": "book"; case "old_exam": "doc.questionmark"; case "notes": "note.text"; default: "doc" }
    }
    static let kinds = [("slides", "Slides"), ("reading", "Reading"), ("old_exam", "Old exam"), ("notes", "Notes"), ("other", "Other")]
}
