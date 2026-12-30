import Foundation

/// The files a lecture's side view can show: that lecture's own first, then everything else in its class.
@MainActor
final class FileShelf: ObservableObject {
    struct WorkFile: Decodable { var file: AssignmentFile; var assignment: String }
    /// The last one shown beside each lecture, while the app is open.
    private static var kept: [String: FileSpot] = [:]
    static func clear() { kept = [:] }

    @Published private(set) var lecture: [FileSpot] = []
    @Published private(set) var others: [FileSpot] = []
    @Published private(set) var work: [FileSpot] = []
    @Published private(set) var ready = false
    @Published private(set) var problem: String?
    @Published private(set) var now: FileSpot?
    private(set) var classId: String?
    private(set) var date = ""
    private var key: String { (classId ?? "") + date }

    func load(_ c: String?, _ d: String) async {
        if c != classId || d != date { classId = c; date = d; lecture = []; others = []; work = []; now = Self.kept[key]; ready = false }
        guard let c, let api = APIClient.shared else { ready = true; return }
        do {
            var all: [Materials.File]
            do { all = try await api.get("/classes/\(c)/materials", as: [Materials.File].self) }
            catch APIError.http(let code, _) where code == 405 || code == 404 { all = try await api.get("/classes/\(c)/study", as: ClassStudyData.self).materials } // a server from before files on lectures
            // Older servers don't list these. The rest still works.
            let w = (try? await api.get("/classes/\(c)/files", as: [WorkFile].self)) ?? []
            guard c == classId, d == date, !Task.isCancelled else { return }
            // Slides first, since they're what you'd follow along with. The syllabus leads the rest.
            let first = { (l: [Materials.File], k: String) in (l.filter { $0.kind == k } + l.filter { $0.kind != k }).map { FileSpot($0, c) } }
            all = all.filter { $0.has_file || $0.usable }
            lecture = first(all.filter { $0.lecture_date == d }.reversed(), "slides"); others = first(all.filter { $0.lecture_date != d }, "syllabus"); work = w.map { FileSpot($0.file, c, work: $0.assignment) }
            problem = nil
            if let n = now { now = (lecture + others + work).first { $0 == n } }
            if now == nil { now = lecture.first }
        } catch { if !Task.isCancelled, c == classId { problem = error.localizedDescription } }
        ready = true
    }
    func show(_ f: FileSpot) { now = f; Self.kept[key] = f }
}
