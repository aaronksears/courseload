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
    /// The list of files is open in place of the file (iPad).
    @Published var listing = false
    private(set) var classId: String?
    private(set) var date = ""
    /// A lecture can show two files at once, each side with its own.
    private let slot: String
    init(_ slot: String = "") { self.slot = slot }
    private var key: String { (classId ?? "") + date + slot }

    func load(_ c: String?, _ d: String, beside other: FileShelf? = nil) async {
        if c != classId || d != date { classId = c; date = d; lecture = []; others = []; work = []; now = Self.kept[key]; ready = false; listing = false }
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
            if let other { part(from: other) }
        } catch { if !Task.isCancelled, c == classId { problem = error.localizedDescription } }
        ready = true
    }
    /// Two files side by side start out as different ones. A file you chose yourself stays.
    func part(from other: FileShelf) { if now != nil, now == other.now, Self.kept[key] == nil { now = lecture.first { $0 != other.now } } }
    func show(_ f: FileSpot) { now = f; listing = false; Self.kept[key] = f }
}
