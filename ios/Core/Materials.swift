import Foundation
import UniformTypeIdentifiers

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

    @discardableResult
    static func add(_ classId: String, _ urls: [URL], date: String? = nil, kind: String? = nil) async -> Bool {
        let store = Store.shared
        // One at a time: each saves on its own, and a big one can't hold up the rest.
        var added = 0
        for u in urls where u.isFileURL {
            #if os(iOS)
            // Files picked from another app's folder have to be asked for.
            let lent = u.startAccessingSecurityScopedResource(); defer { if lent { u.stopAccessingSecurityScopedResource() } }
            #endif
            let info = try? u.resourceValues(forKeys: [.isDirectoryKey, .fileSizeKey])
            if info?.isDirectory == true { store.say("\(u.lastPathComponent) is a folder. Add the files inside it instead.", error: true); continue }
            if (info?.fileSize ?? 0) > limit { store.say("\(u.lastPathComponent) is larger than 50 MB.", error: true); continue }
            guard let data = await Task.detached(operation: { try? Data(contentsOf: u) }).value else { store.say("Couldn't read \(u.lastPathComponent).", error: true); continue }
            do {
                // An older server would quietly keep it without its lecture.
                if let date, added == 0 { _ = try await of(classId, date) }
                var fields = ["kind": kind ?? guess(u.lastPathComponent)]
                if let date { fields["lecture_date"] = date }
                let form = Store.form(fields, files: [.init(filename: u.lastPathComponent, contentType: UTType(filenameExtension: u.pathExtension)?.preferredMIMEType ?? "application/octet-stream", data: data)])
                guard let r = try await APIClient.shared?.send("POST", "/classes/\(classId)/materials", body: form.body, contentType: form.type) else { throw APIError.offline }
                guard r.ok else { throw APIError.http(r.status, r.detail) }
                added += 1
                // An older server keeps it, but as an ordinary file.
                if kind == "syllabus", (try? r.decode([File].self))?.first?.kind != kind { store.say("It's in Class materials, but keeping it as the syllabus needs the newest server. Open Settings, then Server, and press Update now.", error: true) }
            } catch { store.say(error.localizedDescription, error: true); break }
        }
        if added > 0 { changed(classId); if store.notice?.isError != true { store.say(added == 1 ? "File added." : "\(added) files added.") } }
        return added > 0
    }

    /// What a file probably is, from its name. You can change it.
    nonisolated static func guess(_ name: String) -> String {
        let n = name.lowercased(), ext = (n as NSString).pathExtension
        if n.contains("syllabus") { return "syllabus" }
        if ["ppt", "pptx", "key"].contains(ext) || n.contains("slide") { return "slides" }
        if ["exam", "midterm", "quiz", "final"].contains(where: n.contains) { return "old_exam" }
        if ["chapter", "reading", "textbook"].contains(where: n.contains) { return "reading" }
        return n.contains("notes") ? "notes" : "other"
    }

    static func change(_ classId: String, _ m: File, _ json: [String: Any]) {
        Task { do { try await APIClient.shared?.ok("PATCH", "/materials/\(m.id)", json: json); changed(classId) } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
    static func remove(_ classId: String, _ m: File) {
        Task { do { try await APIClient.shared?.ok("DELETE", "/materials/\(m.id)"); changed(classId) } catch { Store.shared.say(error.localizedDescription, error: true) } }
    }
    private static func changed(_ classId: String) { NotificationCenter.default.post(name: .materialsChanged, object: classId) }

    nonisolated static func symbol(_ kind: String) -> String {
        switch kind { case "slides": "rectangle.on.rectangle"; case "reading": "book"; case "old_exam": "doc.questionmark"; case "notes": "note.text"; case "syllabus": "list.clipboard"; default: "doc" }
    }
    static let kinds = [("slides", "Slides"), ("reading", "Reading"), ("old_exam", "Old exam"), ("notes", "Notes"), ("syllabus", "Syllabus"), ("other", "Other")]
}
